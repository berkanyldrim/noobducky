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
	Boss  Reason = "boss"  // the king jumped on the loser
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
	King   King
}

// King is the boss who makes a round harder for both players: a frog that
// moves like a duck, and sinks the leaves it leaves too. It shows where it will
// jump before both ducks move, and then jumps. Nobody can land on it, and a
// duck that waits on its target loses. Cell 0 is a corner without a leaf, so 0
// stands for no king and for no target.
type King struct {
	At     int
	Target int
	Wait   int // duck moves until it jumps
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

// Crown puts the king on a leaf that neither duck can reach at once.
func (s *State) Crown(rng *rand.Rand) {
	var free []int
	for c := range Cells {
		if !s.Sunk[c] && !slices.Contains(s.Pos[:], c) && !slices.Contains(reach[c], s.Pos[0]) && !slices.Contains(reach[c], s.Pos[1]) {
			free = append(free, c)
		}
	}
	if len(free) > 0 {
		s.King.At = free[rng.IntN(len(free))]
		s.Aim(rng)
	}
}

// Aim gives a king without a target its next one: a leaf with no duck on it,
// and if it can one that a duck could go to, so that it is in the way.
func (s *State) Aim(rng *rand.Rand) {
	if s.King.At == 0 || s.King.Target != 0 || s.Reason != "" {
		return
	}
	var free, wanted []int
	for _, c := range reach[s.King.At] {
		if s.Sunk[c] || slices.Contains(s.Pos[:], c) {
			continue
		}
		free = append(free, c)
		if slices.Contains(reach[c], s.Pos[0]) || slices.Contains(reach[c], s.Pos[1]) {
			wanted = append(wanted, c)
		}
	}
	if len(wanted) > 0 {
		free = wanted
	}
	if len(free) > 0 { // otherwise it stays where it is
		s.King.Target, s.King.Wait = free[rng.IntN(len(free))], 2
	}
}

// Moves lists the cells a seat's duck can go to, the rival's own included.
func (s *State) Moves(seat int) []int {
	out := make([]int, 0, 10)
	for _, c := range reach[s.Pos[seat]] {
		if !s.Sunk[c] && (s.King.At == 0 || c != s.King.At) {
			out = append(out, c)
		}
	}
	return out
}

// Play moves the duck whose turn it is; the leaf it leaves sinks. The king
// jumps after the second duck; Aim gives it a new target.
func (s *State) Play(to int) error {
	if s.Reason != "" || !slices.Contains(s.Moves(s.Turn), to) {
		return ErrIllegal
	}
	me, rival := s.Turn, 1-s.Turn
	s.Sunk[s.Pos[me]] = true
	s.Pos[me] = to
	if to == s.Pos[rival] {
		s.Winner, s.Reason = me, Cup
		return nil
	}
	caught := s.jump()
	switch {
	case caught >= 0:
		s.Winner, s.Reason = 1-caught, Boss
	case len(s.Moves(rival)) == 0:
		s.Winner, s.Reason = me, Stuck
	default:
		s.Turn = rival
	}
	return nil
}

// jump moves the king when it is time, and returns the seat it lands on or -1.
func (s *State) jump() int {
	if s.King.Target == 0 {
		return -1
	}
	if s.King.Wait--; s.King.Wait > 0 {
		return -1
	}
	s.Sunk[s.King.At] = true
	s.King = King{At: s.King.Target}
	return slices.Index(s.Pos[:], s.King.At)
}
