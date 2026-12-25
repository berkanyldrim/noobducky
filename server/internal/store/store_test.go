package store_test

import (
	"context"
	"errors"
	"sync"
	"testing"
	"time"

	"github.com/berkanyldrim/noobducky/server/internal/cosmetics"
	"github.com/berkanyldrim/noobducky/server/internal/match"
	"github.com/berkanyldrim/noobducky/server/internal/oidc"
	"github.com/berkanyldrim/noobducky/server/internal/store"
	"github.com/berkanyldrim/noobducky/server/internal/store/storetest"
)

func TestPlayers(t *testing.T) {
	s, db := storetest.NewURL(t)
	ctx := context.Background()
	if _, err := s.Player(ctx, "a"); !errors.Is(err, store.ErrNoPlayer) {
		t.Fatal(err)
	}
	for _, id := range []string{"a", "b"} {
		storetest.Exec(t, db, `INSERT INTO players (id, username, username_key, name) VALUES ($1, $1, $1, 'Ördek')`, id)
	}
	if err := s.Edit(ctx, "a", "Ann", cosmetics.Loadout{"hat": "straw"}); err != nil {
		t.Fatal(err)
	}
	if now, err := s.Record(match.Friend, "a", "b"); err != nil || now[0].Points != 0 {
		t.Fatal(now, err)
	}
	// a and b beat each other at the same time: no deadlock, no lost update
	var wg sync.WaitGroup
	for i := range 20 {
		wg.Go(func() {
			w, l := "a", "b"
			if i%2 == 1 {
				w, l = l, w
			}
			if _, err := s.Record(match.Ranked, w, l); err != nil {
				t.Error(err)
			}
		})
	}
	wg.Wait()
	p, err := s.Player(ctx, "a")
	if err != nil || p.Name != "Ann" || p.Loadout["hat"] != "straw" || p.Played != 21 || p.Won != 11 || len(p.Owned) != 0 {
		t.Fatalf("%+v %v", p, err)
	}
	if p.League == 0 && p.Points == 0 {
		t.Fatal("ranked wins gave no points")
	}
	storetest.Exec(t, db, `UPDATE players SET league = 1, points = 0 WHERE id = 'b'`)
	storetest.Exec(t, db, `UPDATE players SET league = 0, points = 95 WHERE id = 'a'`)
	storetest.Exec(t, db, `INSERT INTO players (id, username, username_key, name) VALUES ('new', 'new', 'new', 'New')`)
	top, err := s.Top(ctx, 10)
	if err != nil || len(top) != 2 || top[0].ID != "b" || top[1].Place != 2 {
		t.Fatalf("%+v %v", top, err)
	}
	if p, err := s.Player(ctx, "new"); err != nil || p.Place != 3 {
		t.Fatalf("%+v %v", p, err)
	}
}

// Two phones sign in with the same new Google account at once.
func TestSignInRace(t *testing.T) {
	s, ctx := storetest.New(t), context.Background()
	who := oidc.Identity{Subject: "1", Email: "a@example.com", EmailVerified: true}
	var players sync.Map
	var wg sync.WaitGroup
	for range 2 {
		wg.Go(func() {
			token, err := s.SignIn(ctx, "google", who, store.NewPlayer{Username: "Ann", Name: "Ann"})
			if err != nil {
				t.Error(err)
				return
			}
			id, err := s.Session(ctx, token)
			if err != nil {
				t.Error(err)
			}
			players.Store(id, true)
		})
	}
	wg.Wait()
	n := 0
	players.Range(func(any, any) bool { n++; return true })
	if n != 1 {
		t.Fatalf("%d accounts", n)
	}
}

func TestSessionsExpire(t *testing.T) {
	s, db := storetest.NewURL(t)
	ctx := context.Background()
	token, err := s.SignIn(ctx, "google", oidc.Identity{Subject: "1"}, store.NewPlayer{Username: "Ann", Name: "Ann"})
	if err != nil {
		t.Fatal(err)
	}
	storetest.Exec(t, db, `UPDATE sessions SET used_at = now() - interval '59 days'`)
	for range 2 { // the first use makes it fresh
		if _, err := s.Session(ctx, token); err != nil {
			t.Fatal(err)
		}
		storetest.Exec(t, db, `UPDATE sessions SET used_at = used_at - interval '58 days'`)
	}
	storetest.Exec(t, db, `UPDATE sessions SET used_at = now() - interval '61 days'`)
	if _, err := s.Session(ctx, token); !errors.Is(err, store.ErrNoPlayer) {
		t.Fatal(err)
	}
}

func TestPlaceMatchesTheLeaderboard(t *testing.T) {
	s, url := storetest.NewURL(t)
	storetest.Exec(t, url, `INSERT INTO players (id, username, username_key, name, league, points, played, won)
		SELECT 'p' || i, 'u' || i, 'u' || i, 'x', i % 3, i % 7, 5, i % 2 FROM generate_series(1, 90) i`)
	top, err := s.Top(t.Context(), 100)
	if err != nil || len(top) != 90 {
		t.Fatal(len(top), err)
	}
	for _, want := range top {
		if p, err := s.Player(t.Context(), want.ID); err != nil || p.Place != want.Place {
			t.Fatalf("%s is %d, the leaderboard says %d (%v)", p.ID, p.Place, want.Place, err)
		}
	}
	s.Fresh = time.Hour // the others' scores are old, one's own is not
	storetest.Exec(t, url, `UPDATE players SET league = 4 WHERE id = $1`, top[80].ID)
	if p, err := s.Player(t.Context(), top[80].ID); err != nil || p.Place != 1 {
		t.Fatal(p.Place, err)
	}
}
