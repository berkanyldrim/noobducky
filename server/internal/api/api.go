// Package api is the HTTP face of the server: JSON calls, and one
// server-sent event stream per player with the live match.
package api

import (
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"encoding/json"
	"errors"
	"log/slog"
	"net/http"
	"strings"
	"time"
	"unicode"
	"unicode/utf8"

	"github.com/berkanyldrim/noobducky/server/internal/cosmetics"
	"github.com/berkanyldrim/noobducky/server/internal/duel"
	"github.com/berkanyldrim/noobducky/server/internal/match"
)

const (
	heartbeat  = 15 * time.Second
	writeLimit = 10 * time.Second
	readLimit  = 10 * time.Second
	maxName    = 16
)

type server struct {
	hub    *match.Hub
	looks  *cosmetics.Catalog
	secret []byte
}

// New builds the handler. secret signs the guests' tokens: changing it signs
// everyone out.
func New(hub *match.Hub, looks *cosmetics.Catalog, secret []byte) http.Handler {
	s := &server{hub, looks, secret}
	m := http.NewServeMux()
	m.HandleFunc("GET /healthz", func(w http.ResponseWriter, _ *http.Request) { w.Write([]byte("ok")) })
	m.HandleFunc("GET /v1/cosmetics", func(w http.ResponseWriter, _ *http.Request) { reply(w, 200, s.looks.Raw) })
	m.HandleFunc("POST /v1/guests", s.guest)
	m.HandleFunc("POST /v1/rooms", s.player(s.open))
	m.HandleFunc("POST /v1/rooms/{code}/join", s.player(s.join))
	m.HandleFunc("POST /v1/rooms/{code}/moves", s.player(s.move))
	m.HandleFunc("GET /v1/rooms/{code}/stream", s.player(s.stream))
	return m
}

type failure struct {
	Error string `json:"error"` // a code for the client to translate
	Room  string `json:"room,omitempty"`
}

func reply(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	json.NewEncoder(w).Encode(v)
}

func fail(w http.ResponseWriter, err error, room *match.Room) {
	for _, c := range []struct {
		err    error
		status int
		code   string
	}{
		{match.ErrNoRoom, 404, "no_room"}, {match.ErrNotHere, 403, "not_in_room"}, {match.ErrFull, 409, "room_full"},
		{match.ErrBusy, 409, "in_match"}, {match.ErrStale, 409, "stale"}, {match.ErrIllegal, 422, "illegal_move"},
		{match.ErrCrowd, 503, "server_full"}, {cosmetics.ErrLoadout, 422, "bad_loadout"},
	} {
		if errors.Is(err, c.err) {
			f := failure{Error: c.code}
			if room != nil {
				f.Room = room.Code()
			}
			reply(w, c.status, f)
			return
		}
	}
	slog.Error("request failed", "err", err)
	reply(w, 500, failure{Error: "internal"})
}

func read(w http.ResponseWriter, r *http.Request, v any) bool {
	http.NewResponseController(w).SetReadDeadline(time.Now().Add(readLimit))
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 4<<10)).Decode(v); err != nil {
		reply(w, 400, failure{Error: "bad_request"})
		return false
	}
	return true
}

/* ---- guests ---- */

func (s *server) sign(id string) string {
	h := hmac.New(sha256.New, s.secret)
	h.Write([]byte(id))
	return id + "." + base64.RawURLEncoding.EncodeToString(h.Sum(nil))
}

func (s *server) guest(w http.ResponseWriter, _ *http.Request) {
	reply(w, 200, map[string]string{"token": s.sign(rand.Text())})
}

func (s *server) player(next func(http.ResponseWriter, *http.Request, string)) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		token, _ := strings.CutPrefix(r.Header.Get("Authorization"), "Bearer ")
		id, _, _ := strings.Cut(token, ".")
		if id == "" || !hmac.Equal([]byte(token), []byte(s.sign(id))) {
			reply(w, 401, failure{Error: "signed_out"})
			return
		}
		next(w, r, id)
	}
}

/* ---- rooms ---- */

type seatRequest struct {
	Name    string            `json:"name"`
	Loadout cosmetics.Loadout `json:"loadout"`
	Bot     duel.Level        `json:"bot"` // opening a room only
}

func (s *server) seat(w http.ResponseWriter, r *http.Request, id string) (p match.Player, bot duel.Level, ok bool) {
	var q seatRequest
	if !read(w, r, &q) {
		return p, "", false
	}
	name := strings.TrimSpace(q.Name)
	if n := utf8.RuneCountInString(name); n == 0 || n > maxName || strings.ContainsFunc(name, func(c rune) bool { return !unicode.IsPrint(c) }) {
		reply(w, 422, failure{Error: "bad_name"})
		return p, "", false
	}
	if q.Bot != "" && !q.Bot.Valid() {
		reply(w, 422, failure{Error: "bad_bot"})
		return p, "", false
	}
	look, err := s.looks.Dress(q.Loadout)
	if err != nil {
		fail(w, err, nil)
		return p, "", false
	}
	return match.Player{ID: id, Name: name, Loadout: look}, q.Bot, true
}

func (s *server) open(w http.ResponseWriter, r *http.Request, id string) {
	p, bot, ok := s.seat(w, r, id)
	if !ok {
		return
	}
	look, err := s.looks.Dress(cosmetics.Loadout{"color": "white", "hat": "straw", "neck": "scarf_red"})
	if err != nil {
		fail(w, err, nil)
		return
	}
	room, err := s.hub.Open(p, bot, look)
	s.seated(w, room, err)
}

func (s *server) join(w http.ResponseWriter, r *http.Request, id string) {
	p, _, ok := s.seat(w, r, id)
	if !ok {
		return
	}
	room, err := s.hub.Join(strings.ToUpper(r.PathValue("code")), p)
	s.seated(w, room, err)
}

func (s *server) seated(w http.ResponseWriter, room *match.Room, err error) {
	if err != nil {
		fail(w, err, room)
		return
	}
	reply(w, 200, map[string]string{"code": room.Code()})
}

func (s *server) move(w http.ResponseWriter, r *http.Request, id string) {
	var q struct {
		Seq int  `json:"seq"`
		To  *int `json:"to"`
	}
	if !read(w, r, &q) {
		return
	}
	if q.To == nil {
		reply(w, 400, failure{Error: "bad_request"})
		return
	}
	room, err := s.hub.Room(r.PathValue("code"))
	if err == nil {
		err = room.Move(id, q.Seq, *q.To)
	}
	if err != nil {
		fail(w, err, nil)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

func (s *server) stream(w http.ResponseWriter, r *http.Request, id string) {
	room, err := s.hub.Room(r.PathValue("code"))
	if err != nil {
		fail(w, err, nil)
		return
	}
	updates, stop, err := room.Watch(id)
	if err != nil {
		fail(w, err, nil)
		return
	}
	defer stop()
	w.Header().Set("Content-Type", "text/event-stream")
	w.Header().Set("Cache-Control", "no-store")
	out := http.NewResponseController(w)
	send := func(b []byte) bool {
		out.SetWriteDeadline(time.Now().Add(writeLimit)) // a dead phone must not hold the stream
		_, err := w.Write(b)
		return err == nil && out.Flush() == nil
	}
	beat := time.NewTicker(heartbeat)
	defer beat.Stop()
	for {
		select {
		case snap, ok := <-updates:
			if !ok {
				return
			}
			snap.Stamp()
			b, err := json.Marshal(snap)
			if err != nil {
				slog.Error("snapshot", "err", err)
				return
			}
			if !send([]byte("data: " + string(b) + "\n\n")) {
				return
			}
		case <-beat.C:
			if !send([]byte(": beat\n\n")) {
				return
			}
		case <-r.Context().Done():
			return
		}
	}
}
