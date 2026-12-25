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
	"fmt"
	"log/slog"
	mrand "math/rand/v2"
	"net/http"
	"strings"
	"time"
	"unicode"
	"unicode/utf8"

	"github.com/berkanyldrim/noobducky/server/internal/cosmetics"
	"github.com/berkanyldrim/noobducky/server/internal/duel"
	"github.com/berkanyldrim/noobducky/server/internal/league"
	"github.com/berkanyldrim/noobducky/server/internal/match"
	"github.com/berkanyldrim/noobducky/server/internal/store"
)

const (
	heartbeat  = 15 * time.Second
	writeLimit = 10 * time.Second
	readLimit  = 10 * time.Second
	maxName    = 16
)

type server struct {
	hub     *match.Hub
	looks   *cosmetics.Catalog
	players *store.Store
	secret  []byte
}

// New builds the handler. secret signs the guests' tokens: changing it signs
// everyone out.
func New(hub *match.Hub, looks *cosmetics.Catalog, players *store.Store, secret []byte) http.Handler {
	s := &server{hub, looks, players, secret}
	m := http.NewServeMux()
	m.HandleFunc("GET /healthz", func(w http.ResponseWriter, _ *http.Request) { w.Write([]byte("ok")) })
	m.HandleFunc("GET /v1/cosmetics", func(w http.ResponseWriter, _ *http.Request) { reply(w, 200, s.looks.Raw) })
	m.HandleFunc("POST /v1/guests", s.guest)
	m.HandleFunc("GET /v1/me", s.player(s.me))
	m.HandleFunc("PUT /v1/me", s.player(s.edit))
	m.HandleFunc("POST /v1/rooms", s.player(s.open))
	m.HandleFunc("POST /v1/rooms/{code}/join", s.player(s.join))
	m.HandleFunc("POST /v1/rooms/{code}/moves", s.player(s.move))
	m.HandleFunc("POST /v1/rooms/{code}/leave", s.player(s.leave))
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
		{store.ErrNoPlayer, 401, "signed_out"},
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

/* ---- players ---- */

func (s *server) sign(id string) string {
	h := hmac.New(sha256.New, s.secret)
	h.Write([]byte(id))
	return id + "." + base64.RawURLEncoding.EncodeToString(h.Sum(nil))
}

// guest makes a new player.
// shortcut: anyone can make any number of them, limit it per address at the proxy before release.
func (s *server) guest(w http.ResponseWriter, r *http.Request) {
	id := rand.Text()
	if err := s.players.Create(r.Context(), id, fmt.Sprintf("Ördek %d", 1000+mrand.IntN(9000))); err != nil {
		fail(w, err, nil)
		return
	}
	reply(w, 200, map[string]string{"token": s.sign(id)})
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

type profile struct {
	Name    string            `json:"name"`
	Loadout cosmetics.Loadout `json:"loadout"`
	Owned   []cosmetics.Ref   `json:"owned"` // beyond the starter items
	Rank    league.Rank       `json:"rank"`
	Played  int               `json:"played"`
	Won     int               `json:"won"`
}

// load reads a player, dressed. An item that left the catalog must not lock
// its wearer out, so a look that is no longer valid gives way to the default.
func (s *server) load(r *http.Request, id string) (store.Player, error) {
	p, err := s.players.Player(r.Context(), id)
	if err != nil {
		return p, err
	}
	look, err := s.looks.Dress(p.Loadout, p.Owned)
	if err != nil {
		look = s.looks.Default
	}
	p.Loadout = look
	return p, nil
}

func (s *server) me(w http.ResponseWriter, r *http.Request, id string) {
	p, err := s.load(r, id)
	if err != nil {
		fail(w, err, nil)
		return
	}
	reply(w, 200, profile{p.Name, p.Loadout, p.Owned, p.Rank(), p.Played, p.Won})
}

func (s *server) edit(w http.ResponseWriter, r *http.Request, id string) {
	var q struct {
		Name    string            `json:"name"`
		Loadout cosmetics.Loadout `json:"loadout"`
	}
	if !read(w, r, &q) {
		return
	}
	name := strings.TrimSpace(q.Name)
	if n := utf8.RuneCountInString(name); n == 0 || n > maxName || strings.ContainsFunc(name, func(c rune) bool { return !unicode.IsPrint(c) }) {
		reply(w, 422, failure{Error: "bad_name"})
		return
	}
	p, err := s.players.Player(r.Context(), id)
	if err == nil {
		p.Loadout, err = s.looks.Dress(q.Loadout, p.Owned)
	}
	if err == nil {
		err = s.players.Edit(r.Context(), id, name, p.Loadout)
	}
	if err != nil {
		fail(w, err, nil)
		return
	}
	s.me(w, r, id)
}

/* ---- rooms ---- */

func (s *server) seat(w http.ResponseWriter, r *http.Request, id string) (match.Player, bool) {
	p, err := s.load(r, id)
	if err != nil {
		fail(w, err, nil)
		return match.Player{}, false
	}
	rank := p.Rank()
	return match.Player{ID: id, Name: p.Name, Loadout: p.Loadout, Rank: &rank}, true
}

func (s *server) open(w http.ResponseWriter, r *http.Request, id string) {
	var q struct {
		Mode match.Mode `json:"mode"`
		Bot  duel.Level `json:"bot"` // mode bot only
	}
	if !read(w, r, &q) {
		return
	}
	if (q.Mode == match.Practice) != q.Bot.Valid() {
		reply(w, 422, failure{Error: "bad_bot"})
		return
	}
	p, ok := s.seat(w, r, id)
	if !ok {
		return
	}
	var room *match.Room
	var err error
	switch q.Mode {
	case match.Practice, match.Friend:
		room, err = s.hub.Open(p, q.Bot)
	case match.Online, match.Ranked:
		room, err = s.hub.Seek(p, q.Mode)
	default:
		reply(w, 422, failure{Error: "bad_mode"})
		return
	}
	s.seated(w, room, err)
}

func (s *server) leave(w http.ResponseWriter, r *http.Request, id string) {
	if err := s.hub.Leave(r.PathValue("code"), id); err != nil {
		fail(w, err, nil)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

func (s *server) join(w http.ResponseWriter, r *http.Request, id string) {
	p, ok := s.seat(w, r, id)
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
