package duel

import (
	"math/rand/v2"
	"slices"
	"testing"
)

func rng(seed uint64) *rand.Rand { return rand.New(rand.NewPCG(seed, 1)) }

func TestMoves(t *testing.T) {
	s := State{Pos: [2]int{14, 20}} // row 2, column 2; the rival is just below
	s.Sunk[15] = true               // sinks the leaf to the right, which flying passes over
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
	if err := s.Play(13); err != nil || !s.Sunk[14] || s.Turn != 1 || s.Reason != "" {
		t.Fatalf("after a swim: %v %+v", err, s)
	}
	if err := s.Play(13); err != nil || s.Reason != Cup || s.Winner != 1 {
		t.Fatalf("after landing on the rival: %v %+v", err, s)
	}
	if s.Play(12) == nil {
		t.Error("a move was allowed after the round ended")
	}
}

func TestStuck(t *testing.T) {
	s := State{Pos: [2]int{14, 1}}
	for _, c := range reach[1] {
		s.Sunk[c] = true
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
				t.Fatal("a round started with the ducks in reach")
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
