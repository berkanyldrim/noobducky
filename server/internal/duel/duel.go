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
	None  = -1 // no cell
)

// Reason says how a round ended.
type Reason string

const (
	Hit    Reason = "hit"   // landed on the rival
	Stuck  Reason = "stuck" // the rival had no tile left to go to
	Caught Reason = "boss"  // the boss struck the loser
)

var ErrIllegal = errors.New("duel: illegal move")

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

// wide lists where wings can take a chicken: up to three cells in any of the
// eight directions.
var wide = func() (r [Cells][]int) {
	for a := range Cells {
		for b := range Cells {
			x, y := abs(a%Size-b%Size), abs(a/Size-b/Size)
			if a != b && max(x, y) <= 3 && (x*y == 0 || x == y) {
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
	Broken  uint64  // the blocked cells that a boss broke, for the picture; the others hold eggs
	Bales   uint64  // the blocked cells with a bale of straw, a bit each
	Items   [2]Item // on the board; Kind empty: none
	Next    int     // chicken moves until another item appears
	Shield  [2]Guard
	Wings   [2]bool // this seat has wings for one move
}

// Power says what an item does for the chicken that lands on it.
type Power string

const (
	Wings  Power = "wings"  // one move of up to three cells in any direction
	Shield Power = "shield" // the first time it is in danger, nothing can harm it for one turn
	Corn   Power = "corn"   // it moves again at once
)

var powers = [...]Power{Wings, Shield, Corn}

const itemEvery = 4 // chicken moves between two items

// Guard says what a chicken's shield does.
type Guard int

const (
	Held   Guard = 1 // waits for the rival to be in reach, or for a boss to strike
	Raised Guard = 2 // protects from both until the chicken moves again, and is used up
)

// Item lies on a tile until a chicken lands on it, or a stone.
type Item struct {
	Kind Power
	At   int
}

// Kind says which boss it is.
type Kind string

const (
	Frog Kind = "frog" // jumps to a tile a chicken could reach from its own, dangerous under its way too, and breaks the one it leaves
	Bull Kind = "bull" // charges in any of the eight directions, and breaks nothing
	Mole Kind = "mole" // comes up anywhere, dangerous next to it too, and leaves a hole
	Crow Kind = "crow" // is not on the board; drops two stones that break the tiles they hit
)

// Bosses are all of them; the rounds of a match take turns.
var Bosses = [...]Kind{Frog, Bull, Mole, Crow}

// Boss makes a round harder for both players. It shows the cells it will strike
// before both chickens move, and then strikes: a chicken on one of them loses.
// Nobody can land on the boss itself.
type Boss struct {
	Kind   Kind   // empty: no boss
	At     int    // None: not on the board
	Goal   int    // where it will be after the strike
	Danger uint64 // the cells it strikes, a bit each; 0 while it has not aimed
	Wait   int    // chicken moves until it strikes
	Was    int    // where it stood before its last strike
}

// Bales places four bales of straw for a match: two anywhere, and two opposite
// them, so that both sides are alike. No tile gets closed in.
func Bales(rng *rand.Rand) uint64 {
next:
	for {
		a, b := rng.IntN(Cells), rng.IntN(Cells)
		if a == b || a == Cells-1-b {
			continue
		}
		bales := uint64(1<<a | 1<<b | 1<<(Cells-1-a) | 1<<(Cells-1-b))
		for c := range Cells {
			ways := 0
			for _, to := range reach[c] {
				ways += int(^bales >> to & 1)
			}
			if ways < 3 {
				continue next
			}
		}
		return bales
	}
}

// New starts a round: the chickens face each other through the centre, out of
// each other's reach.
func New(rng *rand.Rand, first int, bales uint64) State {
	s := State{Turn: first, Bales: bales}
	for c := range Cells {
		s.Blocked[c] = bales>>c&1 == 1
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
	s.Boss = Boss{Kind: k, At: None, Was: None}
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

// Drop puts a new item on the board when it is time for one, if it can out of
// both chickens' reach.
func (s *State) Drop(rng *rand.Rand) {
	if s.Next > 0 || s.Reason != "" {
		return
	}
	s.Next = itemEvery
	slot := slices.IndexFunc(s.Items[:], func(i Item) bool { return i.Kind == "" })
	if slot < 0 {
		return
	}
	other := s.Items[1-slot]
	var free, far []int
	for c := range Cells {
		if s.stands(c) && (s.Boss.Danger == 0 || c != s.Boss.Goal) {
			free = append(free, c)
			if !s.near(c) {
				far = append(far, c)
			}
		}
	}
	if len(far) > 0 {
		free = far
	}
	if len(free) == 0 {
		return
	}
	k := powers[rng.IntN(len(powers))]
	for k == other.Kind {
		k = powers[rng.IntN(len(powers))]
	}
	s.Items[slot] = Item{k, free[rng.IntN(len(free))]}
}

// clear takes the item off a tile and says what it was.
func (s *State) clear(c int) (k Power) {
	for i, it := range s.Items {
		if it.Kind != "" && it.At == c {
			k, s.Items[i] = it.Kind, Item{}
		}
	}
	return k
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
			if s.stands(c) {
				a := aim{c, 1 << c}
				if step := (c - at) / 3; abs(c%Size-at%Size) == 3 || abs(c/Size-at/Size) == 3 { // the tiles it flies over
					for _, under := range [...]int{at + step, c - step} {
						if !s.Blocked[under] {
							a.danger |= 1 << under
						}
					}
				}
				out = append(out, a)
			}
		}
	case Bull:
		for _, step := range [...]int{1, -1, Size, -Size, Size + 1, Size - 1, 1 - Size, -Size - 1} {
			a := aim{goal: None}
			// A step that wraps around the edge would cross more than one column.
			for c := at + step; c >= 0 && c < Cells && abs(c%Size-(c-step)%Size) <= 1 && s.Bales>>c&1 == 0; c += step {
				if !s.Blocked[c] {
					a.danger |= 1 << c
				}
				if s.stands(c) { // it runs on to the last tile where it can stand
					a.goal = c
				}
			}
			if a.goal != None {
				out = append(out, a)
			}
		}
		// It does not run straight back while it can go elsewhere.
		if on := slices.DeleteFunc(slices.Clone(out), func(a aim) bool { return a.goal == s.Boss.Was }); len(on) > 0 {
			out = on
		}
	case Mole:
		for c := range Cells {
			if !s.stands(c) {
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
				out = append(out, aim{None, 1 << c})
			}
		}
	}
	return out
}

// free reports whether a tile is there with nobody and nothing on it.
func (s *State) free(c int) bool {
	return !s.Blocked[c] && !slices.Contains(s.Pos[:], c) && c != s.lair()
}

// lair is the cell the boss stands on, or None.
func (s *State) lair() int {
	if s.Boss.Kind == "" {
		return None
	}
	return s.Boss.At
}

// stands reports whether a boss can end a strike on c. With corn there, a chicken
// could land and leave an egg before the boss comes.
func (s *State) stands(c int) bool {
	return s.free(c) && !slices.ContainsFunc(s.Items[:], func(i Item) bool { return i.Kind != "" && i.At == c })
}

// near reports whether a chicken could go to c on an empty board.
func (s *State) near(c int) bool {
	return slices.Contains(reach[c], s.Pos[0]) || slices.Contains(reach[c], s.Pos[1])
}

// ways lists the cells a seat's chicken could go to on an empty board.
func (s *State) ways(seat int) []int {
	if s.Wings[seat] {
		return wide[s.Pos[seat]]
	}
	return reach[s.Pos[seat]]
}

// guard raises a shield when the chicken whose turn it is could land on its holder.
func (s *State) guard() {
	if other := 1 - s.Turn; s.Shield[other] == Held && slices.Contains(s.ways(s.Turn), s.Pos[other]) {
		s.Shield[other] = Raised
	}
}

// Moves lists the cells a seat's chicken can go to, the rival's own included.
func (s *State) Moves(seat int) []int {
	out := make([]int, 0, 24)
	for _, c := range s.ways(seat) {
		if !s.Blocked[c] && c != s.lair() && (s.Shield[1-seat] == 0 || c != s.Pos[1-seat]) {
			out = append(out, c)
		}
	}
	return out
}

// Play moves the chicken whose turn it is; an egg blocks the tile it leaves.
// The boss strikes after the second chicken. Aim gives it its next strike, and
// Drop brings new items. With corn the turn stays, unless no move is left.
func (s *State) Play(to int) error {
	if s.Reason != "" || !slices.Contains(s.Moves(s.Turn), to) {
		return ErrIllegal
	}
	me, rival := s.Turn, 1-s.Turn
	s.Blocked[s.Pos[me]] = true
	if !slices.Contains(reach[s.Pos[me]], to) {
		s.Wings[me] = false
	}
	if s.Shield[me] == Raised {
		s.Shield[me] = 0
	}
	s.Next = max(0, s.Next-1)
	s.Pos[me] = to
	if to == s.Pos[rival] {
		s.Winner, s.Reason = me, Hit
		return nil
	}
	switch s.clear(to) {
	case Wings:
		s.Wings[me] = true
	case Shield:
		s.Shield[me] = Held
	case Corn:
		if len(s.Moves(me)) > 0 {
			s.guard()
			return nil // the boss does not count this move: the rival has yet to answer
		}
	}
	caught := s.strike()
	switch {
	case caught >= 0:
		s.Winner, s.Reason = 1-caught, Caught
	case len(s.Moves(rival)) == 0:
		s.Winner, s.Reason = me, Stuck
	default:
		s.Turn = rival
		s.guard()
	}
	return nil
}

// strike lets the boss act when it is time, and returns the seat it catches or
// -1. When it catches both, whoever has just moved loses: it saw the most. A
// shield saves its holder, its tile stays whole, and a boss that would have landed
// there goes back to where it was.
func (s *State) strike() int {
	b := s.Boss
	if b.Danger == 0 {
		return -1
	}
	if s.Boss.Wait--; s.Boss.Wait > 0 {
		return -1
	}
	caught, end, broken := -1, b.Goal, b.wreck()
	for _, seat := range [...]int{s.Turn, 1 - s.Turn} {
		at := s.Pos[seat]
		if b.Danger>>at&1 == 0 || caught >= 0 {
			continue
		}
		if s.Shield[seat] == 0 {
			caught = seat
			continue
		}
		s.Shield[seat] = Raised
		if at == b.Goal {
			end, broken = b.At, 0
		}
		broken &^= 1 << at
	}
	s.Boss = Boss{Kind: b.Kind, At: end, Was: b.At}
	s.Broken |= broken
	for c := range Cells {
		if broken>>c&1 == 1 {
			s.Blocked[c] = true
			s.clear(c)
		}
	}
	return caught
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
