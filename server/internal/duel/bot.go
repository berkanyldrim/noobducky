package duel

import (
	"math/rand/v2"
	"slices"
)

// Level is a bot's strength.
type Level string

const (
	Easy   Level = "easy"
	Medium Level = "medium"
	Hard   Level = "hard"
)

var levels = map[Level]struct {
	depth int
	slip  float64 // chance of a random move
}{Easy: {1, .3}, Medium: {2, 0}, Hard: {6, 0}}

func (l Level) Valid() bool { _, ok := levels[l]; return ok }

// Choose picks a move for the chicken whose turn it is. The round must be on.
func Choose(s State, l Level, rng *rand.Rand) int {
	moves, lv := s.Moves(s.Turn), levels[l]
	if rival := s.Pos[1-s.Turn]; slices.Contains(moves, rival) {
		return rival
	}
	if rng.Float64() < lv.slip {
		return moves[rng.IntN(len(moves))]
	}
	best, pick := -1<<30, []int(nil)
	for _, to := range moves {
		next := s
		_ = next.Play(to) // to comes from Moves
		v := value(next, s.Turn, lv.depth-1, -1<<30, 1<<30)
		if v > best {
			best, pick = v, pick[:0]
		}
		if v == best {
			pick = append(pick, to)
		}
	}
	return pick[rng.IntN(len(pick))]
}

// value scores a position for seat me: alpha-beta over the legal moves, then
// the difference in free tiles.
func value(s State, me, depth, lo, hi int) int {
	if s.Reason != "" {
		if s.Winner == me {
			return 1000 + depth
		}
		return -1000 - depth
	}
	if depth == 0 {
		v := len(s.Moves(me)) - len(s.Moves(1-me))
		if waits := 1 - s.Turn; s.Boss.Wait == 1 && s.Boss.Danger>>s.Pos[waits]&1 == 1 && s.Shield[waits] == 0 { // it has moved already and will be struck
			if waits == me {
				v -= 500
			} else {
				v += 500
			}
		}
		return v + 2*(s.gear(me)-s.gear(1-me))
	}
	for _, to := range s.Moves(s.Turn) {
		next := s
		_ = next.Play(to)
		v := value(next, me, depth-1, lo, hi)
		if s.Turn == me {
			lo = max(lo, v)
		} else {
			hi = min(hi, v)
		}
		if lo >= hi {
			break
		}
	}
	if s.Turn == me {
		return lo
	}
	return hi
}

// gear counts the powers that a chicken holds.
func (s *State) gear(seat int) (n int) {
	if s.Wings[seat] {
		n++
	}
	return n + min(1, int(s.Shield[seat]))
}
