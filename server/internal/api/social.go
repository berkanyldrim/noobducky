package api

import (
	"net/http"

	"github.com/berkanyldrim/noobducky/server/internal/mail"
	"github.com/berkanyldrim/noobducky/server/internal/store"
)

/* ---- chat, blocks and reports ---- */

func (s *server) say(w http.ResponseWriter, r *http.Request, id string) {
	var q struct {
		Text  string `json:"text"`
		Emote string `json:"emote"`
	}
	if !read(w, r, &q) || !allow(w, s.talk, id) {
		return
	}
	room, err := s.hub.Room(r.PathValue("code"))
	if err == nil {
		err = room.Say(id, q.Text, q.Emote)
	}
	done(w, err)
}

func done(w http.ResponseWriter, err error) {
	if err != nil {
		fail(w, err, nil)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

// block keeps the rival of this match away for good.
func (s *server) block(w http.ResponseWriter, r *http.Request, id string) {
	room, err := s.hub.Room(r.PathValue("code"))
	if err != nil {
		fail(w, err, nil)
		return
	}
	rival, err := room.Rival(id)
	if err == nil {
		err = s.players.Block(r.Context(), id, rival.ID)
	}
	if err == nil {
		room.Hush()
	}
	done(w, err)
}

// report hands the chat of this match to the operator.
func (s *server) report(w http.ResponseWriter, r *http.Request, id string) {
	room, err := s.hub.Room(r.PathValue("code"))
	if err != nil {
		fail(w, err, nil)
		return
	}
	players, seat, talk, err := room.Report(id)
	if err != nil {
		fail(w, err, nil)
		return
	}
	said := make([]store.Said, len(talk))
	for i, l := range talk {
		said[i] = store.Said{By: players[l.Seat].Name, Text: l.Text}
	}
	me, rival := players[seat], players[1-seat]
	report, err := s.players.Report(r.Context(), id, rival.ID, said)
	if err == nil && s.Mail != nil && s.Reports != "" {
		s.post(mail.Reported(s.Reports, report, me.Name, rival.Name))
	}
	done(w, err)
}

func (s *server) blocks(w http.ResponseWriter, r *http.Request, id string) {
	names, err := s.players.Blocked(r.Context(), id)
	if err != nil {
		fail(w, err, nil)
		return
	}
	reply(w, 200, map[string][]string{"blocks": names})
}

func (s *server) unblock(w http.ResponseWriter, r *http.Request, id string) {
	done(w, s.players.Unblock(r.Context(), id, r.PathValue("username")))
}

/* ---- the end of an account ---- */

func (s *server) erase(w http.ResponseWriter, r *http.Request, id string) {
	var q struct {
		Username string `json:"username"` // typed again, as a safeguard
	}
	if !read(w, r, &q) {
		return
	}
	err := s.hub.Free(id) // a match that is on has to end first
	var email string
	if err == nil {
		email, err = s.players.Delete(r.Context(), id, q.Username)
	}
	if err == nil && email != "" && s.Mail != nil {
		s.post(mail.Deleted(email, q.Username))
	}
	done(w, err)
}
