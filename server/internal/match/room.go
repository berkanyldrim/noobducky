// Package match runs matches: seats, rounds, turn clocks and the live state
// each player watches.
package match

import (
	"errors"
	"log/slog"
	"math/rand/v2"
	"slices"
	"sync"
	"time"

	"github.com/berkanyldrim/noobducky/server/internal/cosmetics"
	"github.com/berkanyldrim/noobducky/server/internal/duel"
	"github.com/berkanyldrim/noobducky/server/internal/league"
)

const (
	TurnTime   = 10 * time.Second
	grace      = 1500 * time.Millisecond // the last move's animation and the network
	betweenGap = 4 * time.Second
	startWait  = 5 * time.Second // the players see each other
	botPause   = 1600 * time.Millisecond
	bossPause  = 1200 * time.Millisecond // the boss's strike, shown after the chicken's move
	joinWait   = 10 * time.Minute
	seekWait   = 10 * time.Second // for a rival, before a bot sits down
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
	Starting Phase = "starting" // counting down
	Playing  Phase = "playing"
	RoundEnd Phase = "round_end"
	Finished Phase = "finished"
)

// Mode says how the players met and what is at stake.
type Mode string

const (
	Practice Mode = "bot"
	Friend   Mode = "friend"
	Online   Mode = "online" // a stranger, or a bot when nobody comes
	Ranked   Mode = "ranked" // a stranger, for league points
)

type Player struct {
	ID      string            `json:"-"`
	Name    string            `json:"name"`
	Bot     duel.Level        `json:"bot,omitempty"`
	Loadout cosmetics.Loadout `json:"loadout"`
	Rank    *league.Rank      `json:"rank,omitempty"`  // when the match began
	Place   int               `json:"place,omitempty"` // in the world, when the match began
	Muted   bool              `json:"-"`               // may not chat
	Avoid   []string          `json:"-"`               // ids of players not to meet, and not to chat with
}

type Last struct {
	Seat int  `json:"seat"`
	From int  `json:"from"`
	To   int  `json:"to"`
	Auto bool `json:"auto,omitempty"` // the clock ran out and the server moved
}

type Result struct {
	Winner int    `json:"winner"`
	Reason string `json:"reason"` // hit, stuck, boss or forfeit
	// These come a moment after the end, in a snapshot of their own, by seat:
	// where a ranked match left the players, and the crumbs they earned.
	Ranks  *[2]league.Rank `json:"ranks,omitempty"`
	Earned *[2]int         `json:"earned,omitempty"`
}

// Boss is in the way in every mode but ranked.
type Boss struct {
	Kind   duel.Kind `json:"kind"`
	At     int       `json:"at"` // -1: not on the board
	Goal   int       `json:"goal"`
	Danger []int     `json:"danger"` // empty while it has nothing to strike
	Wait   int       `json:"wait"`   // chicken moves until it strikes
	Broken []int     `json:"broken"` // the blocked tiles without an egg
}

// Item lies on the board in every mode but ranked.
type Item struct {
	Kind duel.Power `json:"kind"`
	At   int        `json:"at"`
}

// Snapshot is everything a client needs to draw the match, so one that
// reconnects or misses an update needs nothing else.
type Snapshot struct {
	Code    string        `json:"code"`
	Mode    Mode          `json:"mode"`
	Seq     int           `json:"seq"`
	You     int           `json:"you"`
	Phase   Phase         `json:"phase"`
	Players []Player      `json:"players"`
	Score   [2]int        `json:"score"`
	Round   int           `json:"round"`
	Blocked []int         `json:"blocked"`
	Pos     [2]int        `json:"pos"`
	Turn    int           `json:"turn"`
	Moves   [2][]int      `json:"moves"`
	Last    *Last         `json:"last,omitempty"`
	Boss    *Boss         `json:"boss,omitempty"`
	Items   []Item        `json:"items"`
	Shield  [2]duel.Guard `json:"shield"` // 1: in hand, 2: protects until the next move
	Bales   []int         `json:"bales"`  // the blocked tiles with straw, the same for a whole match
	Wings   [2]bool       `json:"wings"`
	Result  *Result       `json:"result,omitempty"`
	MsLeft  int64         `json:"ms_left"`
	Talk    []Line        `json:"talk"`            // newest last, gone when the match ends
	Chat    bool          `json:"chat"`            // text may be sent
	Quiet   bool          `json:"quiet,omitempty"` // one blocked the other: no emotes either
	due     time.Time     // for MsLeft
}

type Room struct {
	hub  *Hub
	code string
	mode Mode

	mu      sync.Mutex
	rng     *rand.Rand
	players []Player
	state   duel.State
	phase   Phase
	seq     int
	round   int
	first   int
	bales   uint64
	boss    int // the first round's, less one; each round has the next
	score   [2]int
	missed  [2]int
	last    *Last
	result  *Result
	due     time.Time
	timer   *time.Timer
	watch   [2]chan Snapshot
	talk    []Line
	said    int // lines so far
	quiet   bool
	told    [2]bool // reported the rival
}

func newRoom(h *Hub, code string, m Mode, host Player) *Room {
	r := &Room{hub: h, code: code, mode: m, players: []Player{host}, phase: Waiting,
		rng: rand.New(rand.NewPCG(rand.Uint64(), rand.Uint64()))}
	r.first, r.boss = r.rng.IntN(2), r.rng.IntN(len(duel.Bosses))
	r.bales = duel.Bales(r.rng)
	r.mu.Lock()
	defer r.mu.Unlock()
	if m == Online || m == Ranked {
		r.changed(seekWait, r.seek)
	} else {
		r.changed(joinWait, r.close)
	}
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
	r.start(p)
	return nil
}

// leave gives up a match, or a room that still waits.
func (r *Room) leave(playerID string) error {
	r.mu.Lock()
	defer r.mu.Unlock()
	seat := r.seat(playerID)
	switch {
	case seat < 0:
		return ErrNotHere
	case r.phase == Waiting:
		r.close()
	case r.phase != Finished:
		r.forfeit(seat)
	}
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
			if r.phase == Waiting && r.mode != Friend {
				r.close() // nobody should be matched with someone who left
			}
		}
	}, nil
}

// The methods below expect r.mu to be held.

func (r *Room) seat(playerID string) int {
	return slices.IndexFunc(r.players, func(p Player) bool { return p.Bot == "" && p.ID == playerID })
}

func (r *Room) bot(l duel.Level) Player { return Player{Name: "Bot", Bot: l, Loadout: r.hub.botLook} }

func (r *Room) start(p Player) {
	r.players = append(r.players, p)
	r.quiet = r.players[0].avoids(p)
	if r.mode == Practice {
		r.startRound()
		return
	}
	r.phase = Starting
	r.changed(startWait, r.startRound)
}

// seek runs while a room waits for a stranger.
func (r *Room) seek() {
	switch {
	case r.watch[0] == nil: // asked for a match and went away
		r.close()
	case r.mode == Online:
		r.start(r.bot(duel.Medium))
	default:
		r.changed(seekWait, r.seek)
	}
}

func (r *Room) startRound() {
	r.round++
	r.state = duel.New(r.rng, r.first, r.bales)
	r.first = 1 - r.first
	if r.mode != Ranked {
		r.state.Enter(duel.Bosses[(r.boss+r.round)%len(duel.Bosses)], r.rng)
		r.state.Drop(r.rng)
	}
	r.phase, r.last, r.result = Playing, nil, nil
	r.nextTurn(0)
}

// nextTurn starts the clock, after a pause for what the players still watch.
func (r *Room) nextTurn(pause time.Duration) {
	if l := r.players[r.state.Turn].Bot; l != "" {
		r.changed(botPause+pause, func() { r.mustPlay(l, false) })
		return
	}
	r.changed(TurnTime+grace+pause, r.timeout)
}

// timeout covers slow and disconnected players alike: the server moves for
// them, and gives up after a few turns in a row.
func (r *Room) timeout() {
	seat := r.state.Turn
	if r.missed[seat]++; r.missed[seat] >= maxMissed {
		r.forfeit(seat)
		return
	}
	r.mustPlay(duel.Easy, true)
}

func (r *Room) forfeit(seat int) {
	r.result = &Result{Winner: 1 - seat, Reason: "forfeit"}
	r.score[1-seat] = winsNeeded
	r.finish()
}

func (r *Room) mustPlay(l duel.Level, auto bool) {
	if err := r.play(duel.Choose(r.state, l, r.rng), auto); err != nil {
		panic(err) // Choose returns legal moves
	}
}

func (r *Room) play(to int, auto bool) error {
	seat := r.state.Turn
	from, aimed := r.state.Pos[seat], r.state.Boss.Danger
	if err := r.state.Play(to); err != nil {
		return err
	}
	r.last = &Last{Seat: seat, From: from, To: to, Auto: auto}
	if r.state.Reason == "" {
		var pause time.Duration
		if r.state.Boss.Danger != aimed {
			pause = bossPause
		}
		r.state.Aim(r.rng)
		if r.mode != Ranked {
			r.state.Drop(r.rng)
		}
		r.nextTurn(pause)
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
	if r.mode != Practice {
		go r.save(*r.result)
	}
}

// save records the match without holding the room, then tells the players
// what it brought them.
func (r *Room) save(res Result) {
	out, err := r.hub.record(r.mode, r.players[res.Winner].ID, r.players[1-res.Winner].ID, res.Reason == "forfeit") // seats no longer change
	if err != nil {
		slog.Error("match not recorded", "mode", r.mode, "err", err)
		return
	}
	if res.Winner == 1 {
		out[0], out[1] = out[1], out[0]
	}
	res.Earned = &[2]int{out[0].Earned, out[1].Earned}
	if r.mode == Ranked {
		res.Ranks = &[2]league.Rank{out[0].Rank, out[1].Rank}
	}
	r.mu.Lock()
	defer r.mu.Unlock()
	r.result = &res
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
	go r.hub.remove(r) // the hub takes its own lock
}

// changed publishes the new state and sets what happens if nothing else does.
func (r *Room) changed(after time.Duration, then func()) {
	r.seq++
	r.due = time.Now().Add(after)
	if r.timer != nil {
		r.timer.Stop()
	}
	r.publish()
	seq := r.seq
	r.timer = time.AfterFunc(after, func() {
		r.mu.Lock()
		defer r.mu.Unlock()
		if r.seq == seq {
			then()
		}
	})
}

// publish sends the state to whoever watches.
func (r *Room) publish() {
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
	s := Snapshot{Code: r.code, Mode: r.mode, Seq: r.seq, You: seat, Phase: r.phase, Players: slices.Clone(r.players), Score: r.score,
		Round: r.round, Blocked: []int{}, Pos: r.state.Pos, Turn: r.state.Turn, Moves: [2][]int{{}, {}}, Items: []Item{}, Bales: cells(r.bales), Shield: r.state.Shield, Wings: r.state.Wings, Last: r.last, Result: r.result, due: r.due,
		Talk: []Line{}, Chat: r.chat(), Quiet: r.quiet}
	if r.phase != Finished && !r.quiet {
		s.Talk = append(s.Talk, r.talk...)
	}
	if r.round > 0 {
		for c, blocked := range r.state.Blocked {
			if blocked {
				s.Blocked = append(s.Blocked, c)
			}
		}
		s.Moves = [2][]int{r.state.Moves(0), r.state.Moves(1)}
		for _, it := range r.state.Items {
			if it.Kind != "" {
				s.Items = append(s.Items, Item{it.Kind, it.At})
			}
		}
		if b := r.state.Boss; b.Kind != "" {
			s.Boss = &Boss{b.Kind, b.At, b.Goal, cells(b.Danger), b.Wait, cells(r.state.Broken)}
		}
	}
	return s
}

// cells lists the bits that are set.
func cells(mask uint64) []int {
	out := []int{}
	for c := range duel.Cells {
		if mask>>c&1 == 1 {
			out = append(out, c)
		}
	}
	return out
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
