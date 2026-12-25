package match

import (
	"crypto/rand"
	"errors"
	"sync"

	"github.com/berkanyldrim/noobducky/server/internal/cosmetics"
	"github.com/berkanyldrim/noobducky/server/internal/duel"
)

const maxRooms = 10_000

var (
	ErrNoRoom = errors.New("no such room")
	ErrBusy   = errors.New("player is already in a match")
	ErrCrowd  = errors.New("the server is full")
)

// Hub holds the open rooms.
// shortcut: rooms live in this process and end when it restarts, share them (e.g. Redis) before running a second server.
type Hub struct {
	mu     sync.Mutex
	rooms  map[string]*Room
	player map[string]*Room // the room each player was last seated in
}

func NewHub() *Hub { return &Hub{rooms: map[string]*Room{}, player: map[string]*Room{}} }

// Open makes a room. With a bot level the match starts at once; otherwise it
// waits for a friend to join by code. ErrBusy comes with the current room.
func (h *Hub) Open(host Player, bot duel.Level, botLook cosmetics.Loadout) (*Room, error) {
	h.mu.Lock()
	defer h.mu.Unlock()
	if old := h.player[host.ID]; old != nil {
		if old.leaveIfIdle() {
			delete(h.rooms, old.code)
		} else {
			return old, ErrBusy
		}
	}
	if len(h.rooms) >= maxRooms {
		return nil, ErrCrowd
	}
	code := newCode()
	for h.rooms[code] != nil {
		code = newCode()
	}
	r := newRoom(code, host, h.remove)
	h.rooms[code], h.player[host.ID] = r, r
	if bot != "" {
		return r, r.Join(Player{Name: "Bot", Bot: bot, Loadout: botLook})
	}
	return r, nil
}

func (h *Hub) Join(code string, p Player) (*Room, error) {
	h.mu.Lock()
	defer h.mu.Unlock()
	r := h.rooms[code]
	if r == nil {
		return nil, ErrNoRoom
	}
	if old := h.player[p.ID]; old != nil && old != r {
		if !old.leaveIfIdle() {
			return old, ErrBusy
		}
		delete(h.rooms, old.code)
	}
	if err := r.Join(p); err != nil {
		return nil, err
	}
	h.player[p.ID] = r
	return r, nil
}

func (h *Hub) Room(code string) (*Room, error) {
	h.mu.Lock()
	defer h.mu.Unlock()
	if r := h.rooms[code]; r != nil {
		return r, nil
	}
	return nil, ErrNoRoom
}

func (h *Hub) remove(r *Room) {
	h.mu.Lock()
	defer h.mu.Unlock()
	if h.rooms[r.code] == r {
		delete(h.rooms, r.code)
	}
	for _, p := range r.players { // closed: seats no longer change
		if h.player[p.ID] == r {
			delete(h.player, p.ID)
		}
	}
}

// leaveIfIdle closes a room that has not started, and reports whether its
// player is free to go: a match that is on keeps them.
func (r *Room) leaveIfIdle() bool {
	r.mu.Lock()
	defer r.mu.Unlock()
	if r.phase == Waiting {
		r.changed(afterEnd, func() {})
		r.close()
	}
	return r.phase == Finished
}

// newCode has no letters or digits that are easily mixed up.
func newCode() string {
	const abc = "ABCDEFGHJKMNPQRSTUVWXYZ23456789"
	b := make([]byte, 6)
	rand.Read(b)
	for i := range b {
		b[i] = abc[int(b[i])%len(abc)]
	}
	return string(b)
}
