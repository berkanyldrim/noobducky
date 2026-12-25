// Package duel holds the rules of one round of "Yüz ya da Uç". It does no I/O.
package duel

import (
	"errors"
	"math/rand/v2"
	"slices"
)

const (
	Size  = 6
	Cells = Size * Size
)

// Reason says how a round ended.
type Reason string

const (
	Hit    Reason = "hit"   // landed on the rival
	Stuck  Reason = "stuck" // the rival had no tile left to go to
	Caught Reason = "boss"  // the boss struck the loser
)

var ErrIllegal = errors.New("duel: illegal move")

// missing are the corners, which hold no tile.
var missing = [...]int{0, Size - 1, Cells - Size, Cells - 1}

// reach lists where a chicken can go from each cell of an empty board: walk one
// cell in any direction, or fly exactly three in a straight line.
var reach = func() (r [Cells][]int) {
	for a := range Cells {
		for b := range Cells {
			x, y := abs(a%Size-b%Size), abs(a/Size-b/Size)
			if a != b && (max(x, y) == 1 || x*y == 0 && x+y == 3) {
				r[a] = append(r[a], b)
			}
		}
	}
	return r
}()

func abs(n int) int { return max(n, -n) }

// State is a round in progress. Seats are 0 and 1.
type State struct {
	Blocked [Cells]bool
	Pos     [2]int
	Turn    int
	Winner  int    // valid once Reason is set
	Reason  Reason // empty while the round goes on
	Boss    Boss
	Broken  uint64 // the blocked cells that a boss broke, for the picture; the others hold eggs
}

// Kind says which boss it is.
type Kind string

const (
	Frog Kind = "frog" // jumps to a tile a chicken could reach from its own, and breaks the one it leaves
	Bull Kind = "bull" // charges along a row or a column, and breaks nothing
	Mole Kind = "mole" // comes up anywhere, dangerous next to it too, and leaves a hole
	Crow Kind = "crow" // is not on the board; drops two stones that break the tiles they hit
)

// Bosses are all of them; the rounds of a match take turns.
var Bosses = [...]Kind{Frog, Bull, Mole, Crow}

// Boss makes a round harder for both players. It shows the cells it will strike
// before both chickens move, and then strikes: a chicken on one of them loses.
// Nobody can land on the boss itself. Cell 0 is a corner without a tile, so 0
// stands for a boss that is not on the board.
type Boss struct {
	Kind   Kind // empty: no boss
	At     int
	Goal   int    // where it will be after the strike
	Danger uint64 // the cells it strikes, a bit each; 0 while it has not aimed
	Wait   int    // chicken moves until it strikes
}

// New starts a round: the chickens face each other through the centre, out of
// each other's reach.
func New(rng *rand.Rand, first int) State {
	s := State{Turn: first}
	for _, c := range missing {
		s.Blocked[c] = true
	}
	for {
		a := rng.IntN(Cells)
		b := Cells - 1 - a
		if !s.Blocked[a] && !slices.Contains(reach[a], b) {
			s.Pos = [2]int{a, b}
			return s
		}
	}
}

// Enter brings a boss into a new round, on a tile that neither chicken can reach at once.
func (s *State) Enter(k Kind, rng *rand.Rand) {
	s.Boss = Boss{Kind: k}
	if k != Crow {
		var free []int
		for c := range Cells {
			if s.free(c) && !s.near(c) {
				free = append(free, c)
			}
		}
		if len(free) == 0 {
			s.Boss = Boss{}
			return
		}
		s.Boss.At = free[rng.IntN(len(free))]
	}
	s.Aim(rng)
}

// aim is a strike a boss can choose.
type aim struct {
	goal   int
	danger uint64
}

// Aim gives a boss that has struck its next strike, if it can one that is in a
// chicken's way. It does not end on a chicken's tile.
func (s *State) Aim(rng *rand.Rand) {
	b := &s.Boss
	if b.Kind == "" || b.Danger != 0 || s.Reason != "" {
		return
	}
	var all, wanted []aim
	for _, a := range s.aims() {
		all = append(all, a)
		for c := range Cells {
			if a.danger>>c&1 == 1 && s.near(c) {
				wanted = append(wanted, a)
				break
			}
		}
	}
	if len(wanted) > 0 {
		all = wanted
	}
	if len(all) == 0 { // it stays where it is
		return
	}
	n := 1
	if b.Kind == Crow {
		n = min(2, len(all))
	}
	for _, i := range rng.Perm(len(all))[:n] {
		b.Goal = all[i].goal
		b.Danger |= all[i].danger
	}
	b.Wait = 2 // with more, a chicken could leave an egg where the boss will stand
}

// aims lists the strikes open to the boss; for the crow they are single stones.
func (s *State) aims() (out []aim) {
	switch at := s.Boss.At; s.Boss.Kind {
	case Frog:
		for _, c := range reach[at] {
			if s.free(c) {
				out = append(out, aim{c, 1 << c})
			}
		}
	case Bull:
		for _, step := range [...]int{1, -1, Size, -Size} {
			var a aim
			var lane uint64
			for c := at + step; c >= 0 && c < Cells && (abs(step) == Size || c/Size == at/Size); c += step {
				if !s.Blocked[c] {
					lane |= 1 << c
				}
				if s.free(c) { // it runs on to the last tile where it can stand
					a = aim{c, lane}
				}
			}
			if a.goal != 0 {
				out = append(out, a)
			}
		}
	case Mole:
		for c := range Cells {
			if !s.free(c) {
				continue
			}
			a := aim{c, 1 << c}
			for _, n := range reach[c] {
				if abs(n%Size-c%Size)+abs(n/Size-c/Size) == 1 && !s.Blocked[n] && n != at {
					a.danger |= 1 << n
				}
			}
			out = append(out, a)
		}
	case Crow:
		for c := range Cells {
			if s.free(c) {
				out = append(out, aim{0, 1 << c})
			}
		}
	}
	return out
}

// free reports whether a tile is there with nobody and nothing on it.
func (s *State) free(c int) bool {
	return !s.Blocked[c] && !slices.Contains(s.Pos[:], c) && c != s.Boss.At
}

// near reports whether a chicken could go to c on an empty board.
func (s *State) near(c int) bool {
	return slices.Contains(reach[c], s.Pos[0]) || slices.Contains(reach[c], s.Pos[1])
}

// Moves lists the cells a seat's chicken can go to, the rival's own included.
func (s *State) Moves(seat int) []int {
	out := make([]int, 0, 10)
	for _, c := range reach[s.Pos[seat]] {
		if !s.Blocked[c] && (s.Boss.At == 0 || c != s.Boss.At) {
			out = append(out, c)
		}
	}
	return out
}

// Play moves the chicken whose turn it is; an egg blocks the tile it leaves.
// The boss strikes after the second chicken; Aim gives it its next strike.
func (s *State) Play(to int) error {
	if s.Reason != "" || !slices.Contains(s.Moves(s.Turn), to) {
		return ErrIllegal
	}
	me, rival := s.Turn, 1-s.Turn
	s.Blocked[s.Pos[me]] = true
	s.Pos[me] = to
	if to == s.Pos[rival] {
		s.Winner, s.Reason = me, Hit
		return nil
	}
	caught := s.strike()
	switch {
	case caught >= 0:
		s.Winner, s.Reason = 1-caught, Caught
	case len(s.Moves(rival)) == 0:
		s.Winner, s.Reason = me, Stuck
	default:
		s.Turn = rival
	}
	return nil
}

// strike lets the boss act when it is time, and returns the seat it catches or
// -1. When it catches both, whoever has just moved loses: it saw the most.
func (s *State) strike() int {
	b := s.Boss
	if b.Danger == 0 {
		return -1
	}
	if s.Boss.Wait--; s.Boss.Wait > 0 {
		return -1
	}
	s.Boss = Boss{Kind: b.Kind, At: b.Goal}
	broken := b.wreck()
	s.Broken |= broken
	for c := range Cells {
		if broken>>c&1 == 1 {
			s.Blocked[c] = true
		}
	}
	for _, seat := range [...]int{s.Turn, 1 - s.Turn} {
		if b.Danger>>s.Pos[seat]&1 == 1 {
			return seat
		}
	}
	return -1
}

// wreck lists the tiles that the strike breaks.
func (b Boss) wreck() uint64 {
	switch b.Kind {
	case Frog, Mole:
		return 1 << b.At
	case Crow:
		return b.Danger
	}
	return 0
}
