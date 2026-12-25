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
	Cup   Reason = "cup"   // landed on the rival
	Stuck Reason = "stuck" // the rival had no leaf left to go to
)

var ErrIllegal = errors.New("duel: illegal move")

// missing are the corners, which hold no leaf.
var missing = [...]int{0, Size - 1, Cells - Size, Cells - 1}

// reach lists where a duck can go from each cell of a full pond: swim one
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
	Sunk   [Cells]bool
	Pos    [2]int
	Turn   int
	Winner int    // valid once Reason is set
	Reason Reason // empty while the round goes on
}

// New starts a round: the ducks face each other through the centre, out of
// each other's reach.
func New(rng *rand.Rand, first int) State {
	s := State{Turn: first}
	for _, c := range missing {
		s.Sunk[c] = true
	}
	for {
		a := rng.IntN(Cells)
		b := Cells - 1 - a
		if !s.Sunk[a] && !slices.Contains(reach[a], b) {
			s.Pos = [2]int{a, b}
			return s
		}
	}
}

// Moves lists the cells a seat's duck can go to, the rival's own included.
func (s *State) Moves(seat int) []int {
	out := make([]int, 0, 10)
	for _, c := range reach[s.Pos[seat]] {
		if !s.Sunk[c] {
			out = append(out, c)
		}
	}
	return out
}

// Play moves the duck whose turn it is; the leaf it leaves sinks.
func (s *State) Play(to int) error {
	if s.Reason != "" || !slices.Contains(s.Moves(s.Turn), to) {
		return ErrIllegal
	}
	me, rival := s.Turn, 1-s.Turn
	s.Sunk[s.Pos[me]] = true
	s.Pos[me] = to
	switch {
	case to == s.Pos[rival]:
		s.Winner, s.Reason = me, Cup
	case len(s.Moves(rival)) == 0:
		s.Winner, s.Reason = me, Stuck
	default:
		s.Turn = rival
	}
	return nil
}
