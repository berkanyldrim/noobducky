// Package match runs matches: seats, rounds, turn clocks and the live state
// each player watches.
package match

import (
	"errors"
	"math/rand/v2"
	"slices"
	"sync"
	"time"

	"github.com/berkanyldrim/noobducky/server/internal/cosmetics"
	"github.com/berkanyldrim/noobducky/server/internal/duel"
)

const (
	TurnTime   = 10 * time.Second
	grace      = 1500 * time.Millisecond // the last move's animation and the network
	betweenGap = 4 * time.Second
	botPause   = 1600 * time.Millisecond
	joinWait   = 10 * time.Minute
	afterEnd   = time.Minute
	winsNeeded = 2
	maxMissed  = 3 // turns in a row
)

var (
	ErrFull    = errors.New("room is full")
	ErrNotHere = errors.New("player is not in this room")
	ErrStale   = errors.New("the match has moved on")
	ErrIllegal = duel.ErrIllegal
)

type Phase string

const (
	Waiting  Phase = "waiting"
	Playing  Phase = "playing"
	RoundEnd Phase = "round_end"
	Finished Phase = "finished"
)

type Player struct {
	ID      string            `json:"-"`
	Name    string            `json:"name"`
	Bot     duel.Level        `json:"bot,omitempty"`
	Loadout cosmetics.Loadout `json:"loadout"`
}

type Last struct {
	Seat int  `json:"seat"`
	From int  `json:"from"`
	To   int  `json:"to"`
	Auto bool `json:"auto,omitempty"` // the clock ran out and the server moved
}

type Result struct {
	Winner int    `json:"winner"`
	Reason string `json:"reason"` // cup, stuck or forfeit
}

// Snapshot is everything a client needs to draw the match, so one that
// reconnects or misses an update needs nothing else.
type Snapshot struct {
	Code    string    `json:"code"`
	Seq     int       `json:"seq"`
	You     int       `json:"you"`
	Phase   Phase     `json:"phase"`
	Players []Player  `json:"players"`
	Score   [2]int    `json:"score"`
	Round   int       `json:"round"`
	Sunk    []int     `json:"sunk"`
	Pos     [2]int    `json:"pos"`
	Turn    int       `json:"turn"`
	Moves   [2][]int  `json:"moves"`
	Last    *Last     `json:"last,omitempty"`
	Result  *Result   `json:"result,omitempty"`
	MsLeft  int64     `json:"ms_left"`
	due     time.Time // for MsLeft
}

type Room struct {
	code   string
	closed func(*Room)

	mu      sync.Mutex
	rng     *rand.Rand
	players []Player
	state   duel.State
	phase   Phase
	seq     int
	round   int
	first   int
	score   [2]int
	missed  [2]int
	last    *Last
	result  *Result
	due     time.Time
	timer   *time.Timer
	watch   [2]chan Snapshot
}

func newRoom(code string, host Player, closed func(*Room)) *Room {
	r := &Room{code: code, closed: closed, players: []Player{host}, phase: Waiting,
		rng: rand.New(rand.NewPCG(rand.Uint64(), rand.Uint64()))}
	r.first = r.rng.IntN(2)
	r.mu.Lock()
	defer r.mu.Unlock()
	r.changed(joinWait, r.close)
	return r
}

func (r *Room) Code() string { return r.code }

// Join seats a player; one who is already seated gets the seat back.
func (r *Room) Join(p Player) error {
	r.mu.Lock()
	defer r.mu.Unlock()
	if r.seat(p.ID) >= 0 {
		return nil
	}
	if r.phase != Waiting {
		return ErrFull
	}
	r.players = append(r.players, p)
	r.startRound()
	return nil
}

// Move plays for a player. seq is the snapshot the player was looking at.
func (r *Room) Move(playerID string, seq, to int) error {
	r.mu.Lock()
	defer r.mu.Unlock()
	seat := r.seat(playerID)
	if seat < 0 {
		return ErrNotHere
	}
	if r.phase != Playing || seq != r.seq || seat != r.state.Turn {
		return ErrStale
	}
	if err := r.play(to, false); err != nil {
		return err
	}
	r.missed[seat] = 0
	return nil
}

// Watch streams snapshots to a player, starting with the current one. A slow
// reader only gets the newest. Watching again ends the older watch.
func (r *Room) Watch(playerID string) (<-chan Snapshot, func(), error) {
	r.mu.Lock()
	defer r.mu.Unlock()
	seat := r.seat(playerID)
	if seat < 0 {
		return nil, nil, ErrNotHere
	}
	if old := r.watch[seat]; old != nil {
		close(old)
	}
	ch := make(chan Snapshot, 1)
	r.watch[seat] = ch
	ch <- r.snapshot(seat)
	return ch, func() {
		r.mu.Lock()
		defer r.mu.Unlock()
		if r.watch[seat] == ch {
			r.watch[seat] = nil
			close(ch)
		}
	}, nil
}

// The methods below expect r.mu to be held.

func (r *Room) seat(playerID string) int {
	return slices.IndexFunc(r.players, func(p Player) bool { return p.Bot == "" && p.ID == playerID })
}

func (r *Room) startRound() {
	r.round++
	r.state = duel.New(r.rng, r.first)
	r.first = 1 - r.first
	r.phase, r.last, r.result = Playing, nil, nil
	r.nextTurn()
}

func (r *Room) nextTurn() {
	if l := r.players[r.state.Turn].Bot; l != "" {
		r.changed(botPause, func() { r.mustPlay(l, false) })
		return
	}
	r.changed(TurnTime+grace, r.timeout)
}

// timeout covers slow and disconnected players alike: the server moves for
// them, and gives up after a few turns in a row.
func (r *Room) timeout() {
	seat := r.state.Turn
	if r.missed[seat]++; r.missed[seat] >= maxMissed {
		r.result = &Result{Winner: 1 - seat, Reason: "forfeit"}
		r.score[1-seat] = winsNeeded
		r.finish()
		return
	}
	r.mustPlay(duel.Easy, true)
}

func (r *Room) mustPlay(l duel.Level, auto bool) {
	if err := r.play(duel.Choose(r.state, l, r.rng), auto); err != nil {
		panic(err) // Choose returns legal moves
	}
}

func (r *Room) play(to int, auto bool) error {
	seat := r.state.Turn
	from := r.state.Pos[seat]
	if err := r.state.Play(to); err != nil {
		return err
	}
	r.last = &Last{Seat: seat, From: from, To: to, Auto: auto}
	if r.state.Reason == "" {
		r.nextTurn()
		return nil
	}
	w := r.state.Winner
	r.score[w]++
	r.result = &Result{Winner: w, Reason: string(r.state.Reason)}
	if r.score[w] == winsNeeded {
		r.finish()
		return nil
	}
	r.phase = RoundEnd
	r.changed(betweenGap, r.startRound)
	return nil
}

func (r *Room) finish() {
	r.phase = Finished
	r.changed(afterEnd, r.close)
}

func (r *Room) close() {
	for i, ch := range r.watch {
		if ch != nil {
			close(ch)
			r.watch[i] = nil
		}
	}
	r.phase = Finished
	go r.closed(r) // the hub takes its own lock
}

// changed publishes the new state and sets what happens if nothing else does.
func (r *Room) changed(after time.Duration, then func()) {
	r.seq++
	r.due = time.Now().Add(after)
	if r.timer != nil {
		r.timer.Stop()
	}
	seq := r.seq
	r.timer = time.AfterFunc(after, func() {
		r.mu.Lock()
		defer r.mu.Unlock()
		if r.seq == seq {
			then()
		}
	})
	for seat, ch := range r.watch {
		if ch == nil {
			continue
		}
		select {
		case <-ch: // drop the one the reader has not taken
		default:
		}
		ch <- r.snapshot(seat)
	}
}

func (r *Room) snapshot(seat int) Snapshot {
	s := Snapshot{Code: r.code, Seq: r.seq, You: seat, Phase: r.phase, Players: slices.Clone(r.players), Score: r.score,
		Round: r.round, Sunk: []int{}, Pos: r.state.Pos, Turn: r.state.Turn, Moves: [2][]int{{}, {}}, Last: r.last, Result: r.result, due: r.due}
	if r.round > 0 {
		for c, sunk := range r.state.Sunk {
			if sunk {
				s.Sunk = append(s.Sunk, c)
			}
		}
		s.Moves = [2][]int{r.state.Moves(0), r.state.Moves(1)}
	}
	return s
}

// Stamp sets the time left as of now; call it right before sending.
func (s *Snapshot) Stamp() {
	left := time.Until(s.due)
	if s.Phase == Playing && s.Players[s.Turn].Bot == "" {
		left -= grace // shown as the player's 10 seconds
	}
	s.MsLeft = min(max(left, 0), s.limit()).Milliseconds()
}

func (s *Snapshot) limit() time.Duration {
	if s.Phase == Playing {
		return TurnTime
	}
	return joinWait
}
