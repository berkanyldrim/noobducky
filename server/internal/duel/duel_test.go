package duel

import (
	"math/rand/v2"
	"slices"
	"testing"
)

func rng(seed uint64) *rand.Rand { return rand.New(rand.NewPCG(seed, 1)) }

func TestMoves(t *testing.T) {
	s := State{Pos: [2]int{14, 20}} // row 2, column 2; the rival is just below
	s.Blocked[15] = true            // blocks the tile to the right, which flying passes over
	got := s.Moves(0)
	slices.Sort(got)
	if want := []int{7, 8, 9, 13, 17, 19, 20, 21, 32}; !slices.Equal(got, want) {
		t.Fatalf("moves = %v, want %v", got, want)
	}
}

func TestPlay(t *testing.T) {
	s := State{Pos: [2]int{14, 20}}
	for _, bad := range []int{-1, 14, 16, 26, 99} {
		if s.Play(bad) == nil {
			t.Errorf("move to %d was allowed", bad)
		}
	}
	if err := s.Play(13); err != nil || !s.Blocked[14] || s.Turn != 1 || s.Reason != "" {
		t.Fatalf("after a walk: %v %+v", err, s)
	}
	if err := s.Play(13); err != nil || s.Reason != Hit || s.Winner != 1 {
		t.Fatalf("after landing on the rival: %v %+v", err, s)
	}
	if s.Play(12) == nil {
		t.Error("a move was allowed after the round ended")
	}
}

func TestStuck(t *testing.T) {
	s := State{Pos: [2]int{14, 1}}
	for _, c := range reach[1] {
		s.Blocked[c] = true
	}
	if err := s.Play(13); err != nil || s.Reason != Stuck || s.Winner != 0 {
		t.Fatalf("%v %+v", err, s)
	}
}

func TestBotLevels(t *testing.T) {
	for _, c := range []struct{ strong, weak Level }{{Medium, Easy}, {Hard, Medium}} {
		wins, r := 0, rng(7)
		const games = 200
		for i := range games {
			seat := i % 2
			s := New(r, 0)
			if slices.Contains(s.Moves(0), s.Pos[1]) {
				t.Fatal("a round started with the chickens in reach")
			}
			for s.Reason == "" {
				l := c.weak
				if s.Turn == seat {
					l = c.strong
				}
				if err := s.Play(Choose(s, l, r)); err != nil {
					t.Fatal(err)
				}
			}
			if s.Winner == seat {
				wins++
			}
		}
		if wins < games*70/100 {
			t.Errorf("%s beat %s only %d of %d times", c.strong, c.weak, wins, games)
		}
	}
}

func TestKing(t *testing.T) {
	start := State{Pos: [2]int{14, 21}, King: King{At: 8, Target: 26, Wait: 2}}
	s := start
	if slices.Contains(s.Moves(0), 8) {
		t.Error("a chicken may land on the king")
	}
	s.Play(13)
	if s.King.At != 8 || s.King.Wait != 1 || s.Blocked[8] {
		t.Fatalf("the king did not wait for the second chicken: %+v", s.King)
	}
	s.Play(22)
	if s.King != (King{At: 26}) || !s.Blocked[8] || s.Reason != "" || s.Turn != 0 {
		t.Fatalf("the king did not jump: %+v", s)
	}
	for _, c := range []struct{ a, b, winner int }{{13, 26, 0}, {26, 0, 1}} { // the chicken on the target loses, whoever moved last
		s = start
		s.Pos[0], s.Pos[1] = 20, 27
		if s.Play(c.a) != nil {
			t.Fatal("illegal", c)
		}
		if c.b == 0 {
			c.b = 28
		}
		if s.Play(c.b) != nil || s.Reason != Boss || s.Winner != c.winner {
			t.Errorf("%v: %+v", c, s)
		}
	}
}

// The king must not decide who wins before the round starts.
func TestKingIsFair(t *testing.T) {
	const games = 600
	r, first, moves, by := rng(3), 0, 0, map[Reason]int{}
	for range games {
		s := New(r, 0)
		s.Crown(r)
		if s.King.At == 0 || s.King.Target == 0 {
			t.Fatal("no king")
		}
		for s.Reason == "" {
			if err := s.Play(Choose(s, Medium, r)); err != nil {
				t.Fatal(err)
			}
			s.Aim(r)
			moves++
			if s.Reason == "" && slices.Contains(s.Pos[:], s.King.At) {
				t.Fatal("the king shares a tile with a chicken")
			}
		}
		by[s.Reason]++
		if s.Winner == 0 {
			first++
		}
	}
	t.Logf("first won %d%%, %d moves a round, %v", first*100/games, moves/games, by)
	if first < games*40/100 || first > games*60/100 {
		t.Errorf("who starts wins %d of %d", first, games)
	}
}
