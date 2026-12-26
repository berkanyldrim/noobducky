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

func TestBossStrikes(t *testing.T) {
	bits := func(cells ...int) (m uint64) {
		for _, c := range cells {
			m |= 1 << c
		}
		return m
	}
	// a on 14 and b on 21 move to the given tiles; then the boss strikes.
	for _, c := range []struct {
		name   string
		boss   Boss
		a, b   int
		winner int // -1: nobody is caught
		at     int
		broken uint64
	}{
		{"frog misses", Boss{Frog, 8, 26, bits(26), 2, 0}, 13, 22, -1, 26, bits(8)},
		{"frog", Boss{Frog, 8, 26, bits(26), 2, 0}, 13, 26, 0, 26, bits(8)},
		{"bull breaks nothing", Boss{Bull, 24, 29, bits(25, 26, 27, 28, 29), 2, 0}, 13, 22, -1, 29, 0},
		{"bull catches who moved first", Boss{Bull, 12, 17, bits(13, 14, 15, 16, 17), 2, 0}, 13, 22, 1, 17, 0},
		{"bull catches both", Boss{Bull, 12, 17, bits(13, 14, 15, 16, 17), 2, 0}, 13, 15, 0, 17, 0},
		{"mole, next to it", Boss{Mole, 4, 28, bits(22, 27, 28, 29, 34), 2, 0}, 13, 22, 0, 28, bits(4)},
		{"crow", Boss{Crow, 0, 0, bits(13, 25, 33), 2, 0}, 13, 22, 1, 0, bits(13, 25, 33)},
		{"crow misses", Boss{Crow, 0, 0, bits(9, 25, 33), 2, 0}, 13, 22, -1, 0, bits(9, 25, 33)},
	} {
		s := State{Pos: [2]int{14, 21}, Boss: c.boss}
		if at := c.boss.At; at != 0 && slices.Contains(append(s.Moves(0), s.Moves(1)...), at) {
			t.Errorf("%s: a chicken may land on the boss", c.name)
		}
		if err := s.Play(c.a); err != nil || s.Boss.Wait != 1 || s.Broken != 0 || s.Reason != "" {
			t.Fatalf("%s did not wait for the second chicken: %v %+v", c.name, err, s)
		}
		if err := s.Play(c.b); err != nil {
			t.Fatal(c.name, err)
		}
		if (s.Reason == Caught) != (c.winner >= 0) || s.Reason == Caught && s.Winner != c.winner || s.Boss != (Boss{Kind: c.boss.Kind, At: c.at, Was: c.boss.At}) || s.Broken != c.broken {
			t.Errorf("%s: %+v", c.name, s)
		}
		for cell := range Cells {
			if c.broken>>cell&1 == 1 && !s.Blocked[cell] {
				t.Errorf("%s: %d is broken and can be used", c.name, cell)
			}
		}
	}
}

func TestBullLane(t *testing.T) {
	s := State{Pos: [2]int{15, 29}, Boss: Boss{Kind: Bull, At: 12}}
	s.Blocked[17], s.Blocked[14] = true, true // eggs: it runs past the first and stops before the second
	for _, a := range s.aims() {
		if a.goal/Size == 2 {
			if a.goal != 16 || a.danger != 1<<13|1<<15|1<<16 {
				t.Errorf("%+v", a)
			}
			return
		}
	}
	t.Errorf("no lane along the row: %+v", s.aims())
}

func TestBullRunsDiagonally(t *testing.T) {
	s := State{Pos: [2]int{1, 2}, Boss: Boss{Kind: Bull, At: 24}}
	for _, c := range missing {
		s.Blocked[c] = true
	}
	want := []aim{{29, 1<<25 | 1<<26 | 1<<27 | 1<<28 | 1<<29}, {6, 1<<18 | 1<<12 | 1<<6}, {31, 1 << 31}, {4, 1<<19 | 1<<14 | 1<<9 | 1<<4}}
	if got := s.aims(); !slices.Equal(got, want) {
		t.Errorf("%+v", got)
	}
	s.Boss.Was = 4
	if got := s.aims(); !slices.Equal(got, want[:3]) {
		t.Errorf("runs back: %+v", got)
	}
}

// The bull has to use the whole board, not only the edge it starts on.
func TestBullGoesEverywhere(t *testing.T) {
	const games = 300
	r, lanes, slant := rng(9), 0, 0
	var crossed [Cells]int
	for range games {
		s := New(r, 0)
		s.Enter(Bull, r)
		for s.Reason == "" {
			b := s.Boss
			if err := s.Play(Choose(s, Medium, r)); err != nil {
				t.Fatal(err)
			}
			if s.Boss.At != b.At {
				lanes++
				if b.At%Size != b.Goal%Size && b.At/Size != b.Goal/Size {
					slant++
				}
				for c := range Cells {
					crossed[c] += int(b.Danger >> c & 1)
				}
			}
			s.Aim(r)
		}
	}
	t.Logf("%d of %d runs are diagonal, crossed %v", slant, lanes, crossed)
	if slant*3 < lanes {
		t.Errorf("only %d of %d runs are diagonal", slant, lanes)
	}
	for c, n := range crossed {
		if !slices.Contains(missing[:], c) && n*20 < lanes {
			t.Errorf("tile %d was crossed %d times in %d runs", c, n, lanes)
		}
	}
}

func TestItems(t *testing.T) {
	s := State{Pos: [2]int{14, 29}, Items: [2]Item{{Wings, 13}, {Corn, 10}}}
	if err := s.Play(13); err != nil || !s.Wings[0] || s.Items[0] != (Item{}) || s.Turn != 1 {
		t.Fatalf("wings: %v %+v", err, s)
	}
	_ = s.Play(28)
	if m := s.Moves(0); !slices.Contains(m, 15) || !slices.Contains(m, 34) || slices.Contains(m, 26) {
		t.Fatalf("with wings: %v", m)
	}
	kept := s
	if _ = kept.Play(12); !kept.Wings[0] {
		t.Error("a move that needs no wings used them up")
	}
	if err := s.Play(34); err != nil || s.Wings[0] {
		t.Fatalf("three diagonally: %v %+v", err, s)
	}

	// Corn: the same chicken again, and the boss does not count the move.
	s = State{Pos: [2]int{14, 29}, Items: [2]Item{{Corn, 13}}, Boss: Boss{Kind: Crow, Danger: 1 << 29, Wait: 2}}
	if err := s.Play(13); err != nil || s.Turn != 0 || s.Boss.Wait != 2 {
		t.Fatalf("corn: %v %+v", err, s)
	}
	s = State{Pos: [2]int{1, 29}, Items: [2]Item{{Corn, 2}}}
	for _, c := range reach[2] {
		s.Blocked[c] = true
	}
	if err := s.Play(2); err != nil || s.Turn != 1 {
		t.Fatalf("corn with nowhere to go: %v %+v", err, s)
	}
}

func TestShield(t *testing.T) {
	s := State{Pos: [2]int{14, 21}, Items: [2]Item{{Shield, 15}}}
	_ = s.Play(15)
	for i := range shieldTurns {
		if slices.Contains(s.Moves(1), s.Pos[0]) {
			t.Fatalf("turn %d: the rival may land on a shield", i)
		}
		s.Pos[1] = 21
		_ = s.Play(20)
		s.Pos[1], s.Blocked = 21, [Cells]bool{}
		_ = s.Play([]int{14, 15, 14}[i])
	}
	if s.Shield[0] != 0 || !slices.Contains(s.Moves(1), s.Pos[0]) {
		t.Fatalf("the shield never ends: %+v", s)
	}
	// The boss would land on 26, where the second chicken goes.
	s = State{Pos: [2]int{14, 21}, Shield: [2]int{0, 2}, Boss: Boss{Kind: Frog, At: 8, Goal: 26, Danger: 1 << 26, Wait: 2}}
	_, _ = s.Play(13), s.Play(26)
	if s.Reason != "" || s.Shield[1] != 0 || s.Boss.At != 8 || s.Broken != 0 {
		t.Fatalf("the frog on a shield: %+v", s)
	}
	s = State{Pos: [2]int{14, 21}, Shield: [2]int{0, 2}, Boss: Boss{Kind: Crow, Danger: 1<<26 | 1<<4, Wait: 2}}
	_, _ = s.Play(13), s.Play(26)
	if s.Reason != "" || s.Broken != 1<<4 {
		t.Fatalf("a stone on a shield: %+v", s)
	}
}

// A boss must not decide who wins before the round starts, and the rounds must end.
func TestBossesAreFair(t *testing.T) {
	const games = 600
	for _, k := range Bosses {
		r, first, moves, by := rng(3), 0, 0, map[Reason]int{}
		for range games {
			s := New(r, 0)
			s.Enter(k, r)
			s.Drop(r)
			if s.Boss.Kind != k || s.Boss.Danger == 0 {
				t.Fatal("no boss")
			}
			for s.Reason == "" {
				if err := s.Play(Choose(s, Medium, r)); err != nil {
					t.Fatal(err)
				}
				s.Aim(r)
				s.Drop(r)
				moves++
				for i, it := range s.Items {
					if it.At != 0 && (s.Blocked[it.At] || slices.Contains(s.Pos[:], it.At) || it.At == s.Boss.At || it.At == s.Items[1-i].At) {
						t.Fatalf("an item in the way: %+v", s)
					}
				}
				if at := s.Boss.At; s.Reason == "" && at != 0 && (slices.Contains(s.Pos[:], at) || s.Blocked[at]) {
					t.Fatalf("%s shares a tile", k)
				}
			}
			by[s.Reason]++
			if s.Winner == 0 {
				first++
			}
		}
		t.Logf("%s: first won %d%%, %d moves a round, %v", k, first*100/games, moves/games, by)
		if first < games*40/100 || first > games*60/100 {
			t.Errorf("%s: who starts wins %d of %d", k, first, games)
		}
	}
}
