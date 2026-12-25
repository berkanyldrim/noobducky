// Package api is the HTTP face of the server: JSON calls, and one
// server-sent event stream per player with the live match.
package api

import (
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
	"github.com/berkanyldrim/noobducky/server/internal/league"
	"github.com/berkanyldrim/noobducky/server/internal/mail"
	"github.com/berkanyldrim/noobducky/server/internal/match"
	"github.com/berkanyldrim/noobducky/server/internal/oidc"
	"github.com/berkanyldrim/noobducky/server/internal/store"
	"github.com/berkanyldrim/noobducky/server/internal/words"
)

const (
	heartbeat  = 15 * time.Second
	writeLimit = 10 * time.Second
	readLimit  = 10 * time.Second
	maxName    = 16
	topCount   = 100
)

type server struct {
	Config
	hub     *match.Hub
	looks   *cosmetics.Catalog
	players *store.Store
	limits
}

// Config is what the server may do without.
type Config struct {
	Mail      mail.Sender         // nil: no sign-up by e-mail and no new passwords
	Providers map[string]Verifier // by name, "google" and "apple"
	Links     map[string]string   // files under /.well-known that tie invite links to the app
	Reports   string              // address that hears of reported chats; without it they only wait in the database
}

// New builds the handler.
func New(hub *match.Hub, looks *cosmetics.Catalog, players *store.Store, c Config) http.Handler {
	s := &server{c, hub, looks, players, newLimits()}
	m := http.NewServeMux()
	m.HandleFunc("GET /healthz", func(w http.ResponseWriter, _ *http.Request) { w.Write([]byte("ok")) })
	m.HandleFunc("GET /v1/cosmetics", func(w http.ResponseWriter, _ *http.Request) { reply(w, 200, s.looks.Raw) })
	m.HandleFunc("POST /v1/auth/code", slow(s.send, s.code))
	m.HandleFunc("POST /v1/auth/register", slow(s.enter, s.register))
	m.HandleFunc("POST /v1/auth/reset", slow(s.enter, s.reset))
	m.HandleFunc("POST /v1/auth/login", slow(s.enter, s.login))
	m.HandleFunc("POST /v1/auth/with/{provider}", slow(s.enter, s.signIn))
	m.HandleFunc("POST /v1/auth/logout", s.logout)
	m.HandleFunc("GET /v1/me", s.player(s.me))
	m.HandleFunc("PUT /v1/me", s.player(s.edit))
	m.HandleFunc("DELETE /v1/me", s.player(s.erase))
	m.HandleFunc("GET /v1/blocks", s.player(s.blocks))
	m.HandleFunc("DELETE /v1/blocks/{username}", s.player(s.unblock))
	m.HandleFunc("POST /v1/shop", s.player(s.buy))
	m.HandleFunc("GET /v1/leaderboard", s.player(s.leaderboard))
	m.HandleFunc("POST /v1/rooms", s.player(s.open))
	m.HandleFunc("POST /v1/rooms/{code}/join", s.player(s.join))
	m.HandleFunc("POST /v1/rooms/{code}/moves", s.player(s.move))
	m.HandleFunc("POST /v1/rooms/{code}/leave", s.player(s.leave))
	m.HandleFunc("POST /v1/rooms/{code}/say", s.player(s.say))
	m.HandleFunc("POST /v1/rooms/{code}/block", s.player(s.block))
	m.HandleFunc("POST /v1/rooms/{code}/report", s.player(s.report))
	m.HandleFunc("GET /v1/rooms/{code}/stream", s.player(s.stream))
	m.HandleFunc("GET /j/{code}", s.invite)
	m.HandleFunc("GET /.well-known/{file}", s.link)
	return slow(s.any, m.ServeHTTP)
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
		{match.ErrText, 422, "bad_text"}, {match.ErrQuiet, 403, "no_chat"}, {store.ErrMismatch, 422, "wrong_name"},
		{match.ErrCrowd, 503, "server_full"}, {cosmetics.ErrLoadout, 422, "bad_loadout"},
		{cosmetics.ErrNotForSale, 422, "not_for_sale"}, {store.ErrPoor, 409, "poor"},
		{store.ErrNoPlayer, 401, "signed_out"}, {store.ErrCode, 422, "bad_code"}, {store.ErrUsername, 422, "bad_username"},
		{store.ErrTaken, 409, "username_taken"}, {store.ErrSignUp, 404, "sign_up_needed"}, {oidc.ErrInvalid, 401, "bad_sign_in"},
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

func (s *server) player(next func(http.ResponseWriter, *http.Request, string)) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		id, err := s.players.Session(r.Context(), bearer(r))
		if err != nil {
			fail(w, err, nil)
			return
		}
		next(w, r, id)
	}
}

type profile struct {
	Username string            `json:"username"`
	Name     string            `json:"name"`
	Loadout  cosmetics.Loadout `json:"loadout"`
	Owned    []cosmetics.Ref   `json:"owned"` // beyond the starter items
	Rank     league.Rank       `json:"rank"`
	Played   int               `json:"played"`
	Won      int               `json:"won"`
	Place    int               `json:"place"`
	Crumbs   int               `json:"crumbs"`
	Pearls   int               `json:"pearls"`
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
	reply(w, 200, profile{p.Username, p.Name, p.Loadout, p.Owned, p.Rank(), p.Played, p.Won, p.Place, p.Crumbs, p.Pearls})
}

func cleanName(name string) (string, bool) {
	name = strings.TrimSpace(name)
	n := utf8.RuneCountInString(name)
	return name, n > 0 && n <= maxName && !words.Rude(name) && !strings.ContainsFunc(name, func(c rune) bool { return !unicode.IsPrint(c) })
}

func (s *server) edit(w http.ResponseWriter, r *http.Request, id string) {
	var q struct {
		Name    string            `json:"name"`
		Loadout cosmetics.Loadout `json:"loadout"`
	}
	if !read(w, r, &q) {
		return
	}
	name, ok := cleanName(q.Name)
	if !ok {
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

// buy sells an item for the price in the catalog, and answers with the profile.
func (s *server) buy(w http.ResponseWriter, r *http.Request, id string) {
	var q cosmetics.Ref
	if !read(w, r, &q) {
		return
	}
	it, err := s.looks.ForSale(q)
	if err == nil {
		err = s.players.Buy(r.Context(), id, it)
	}
	if err != nil {
		fail(w, err, nil)
		return
	}
	s.me(w, r, id)
}

// leaderboard lists the best players of the world.
func (s *server) leaderboard(w http.ResponseWriter, r *http.Request, id string) {
	type row struct {
		Place    int               `json:"place"`
		Username string            `json:"username"`
		Name     string            `json:"name"`
		Loadout  cosmetics.Loadout `json:"loadout"`
		Rank     league.Rank       `json:"rank"`
		Won      int               `json:"won"`
		You      bool              `json:"you,omitempty"`
	}
	best, err := s.players.Top(r.Context(), topCount)
	if err != nil {
		fail(w, err, nil)
		return
	}
	rows := make([]row, len(best))
	for i, p := range best {
		rows[i] = row{p.Place, p.Username, p.Name, p.Loadout, p.Rank(), p.Won, p.ID == id}
	}
	reply(w, 200, map[string]any{"players": rows})
}

/* ---- rooms ---- */

func (s *server) seat(w http.ResponseWriter, r *http.Request, id string) (match.Player, bool) {
	p, err := s.load(r, id)
	if err != nil {
		fail(w, err, nil)
		return match.Player{}, false
	}
	rank := p.Rank()
	return match.Player{ID: id, Name: p.Username, Loadout: p.Loadout, Rank: &rank, Place: p.Place, Muted: p.Muted, Avoid: p.Avoid}, true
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
