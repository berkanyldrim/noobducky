package match

import (
	"crypto/rand"
	"errors"
	"sync"

	"github.com/berkanyldrim/noobducky/server/internal/cosmetics"
	"github.com/berkanyldrim/noobducky/server/internal/duel"
	"github.com/berkanyldrim/noobducky/server/internal/league"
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
	record  Record
	botLook cosmetics.Loadout

	mu     sync.Mutex
	rooms  map[string]*Room
	player map[string]*Room // the room each player was last seated in
	queue  map[Mode]*Room   // the last room opened by Seek, maybe still waiting
}

// Record saves a finished match between two people and returns where they now
// stand, the winner first. It may block.
type Record func(m Mode, winner, loser string) ([2]league.Rank, error)

func NewHub(record Record, botLook cosmetics.Loadout) *Hub {
	return &Hub{record: record, botLook: botLook, rooms: map[string]*Room{}, player: map[string]*Room{}, queue: map[Mode]*Room{}}
}

// Open makes a room. With a bot level the match starts at once; otherwise it
// waits for a friend to join by code. ErrBusy comes with the current room.
func (h *Hub) Open(host Player, bot duel.Level) (*Room, error) {
	h.mu.Lock()
	defer h.mu.Unlock()
	if old := h.busy(host.ID); old != nil {
		return old, ErrBusy
	}
	if bot == "" {
		return h.open(host, Friend)
	}
	r, err := h.open(host, Practice)
	if err == nil {
		err = r.Join(r.bot(bot))
	}
	return r, err
}

// Seek finds an online match: against whoever waits for one, or else in a new
// room that waits. Leagues are not compared.
// shortcut: a ranked player meets any league, limit the gap once enough people play at the same time.
func (h *Hub) Seek(p Player, m Mode) (*Room, error) {
	h.mu.Lock()
	defer h.mu.Unlock()
	waiting := h.queue[m]
	if waiting != nil && waiting == h.player[p.ID] {
		waiting = nil // their own, given up below
	}
	if old := h.busy(p.ID); old != nil {
		return old, ErrBusy
	}
	if waiting != nil && waiting.Join(p) == nil {
		h.player[p.ID] = waiting
		return waiting, nil
	}
	r, err := h.open(p, m)
	if err == nil {
		h.queue[m] = r
	}
	return r, err
}

// Leave takes a player out: a match that is on is lost.
func (h *Hub) Leave(code, id string) error {
	r, err := h.Room(code)
	if err != nil {
		return err
	}
	return r.leave(id)
}

// The methods below expect h.mu to be held.

// busy frees a player from a room that has not started, and returns the match
// that keeps them otherwise.
func (h *Hub) busy(id string) *Room {
	old := h.player[id]
	if old == nil {
		return nil
	}
	if !old.leaveIfIdle() {
		return old
	}
	delete(h.rooms, old.code)
	return nil
}

func (h *Hub) open(host Player, m Mode) (*Room, error) {
	if len(h.rooms) >= maxRooms {
		return nil, ErrCrowd
	}
	code := newCode()
	for h.rooms[code] != nil {
		code = newCode()
	}
	r := newRoom(h, code, m, host)
	h.rooms[code], h.player[host.ID] = r, r
	return r, nil
}

// Join seats a friend by code.
func (h *Hub) Join(code string, p Player) (*Room, error) {
	h.mu.Lock()
	defer h.mu.Unlock()
	r := h.rooms[code]
	if r == nil || r.mode != Friend {
		return nil, ErrNoRoom
	}
	if h.player[p.ID] != r {
		if old := h.busy(p.ID); old != nil {
			return old, ErrBusy
		}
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
	if h.queue[r.mode] == r {
		delete(h.queue, r.mode)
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
