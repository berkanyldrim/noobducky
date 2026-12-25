package store_test

import (
	"context"
	"errors"
	"sync"
	"testing"

	"github.com/berkanyldrim/noobducky/server/internal/cosmetics"
	"github.com/berkanyldrim/noobducky/server/internal/match"
	"github.com/berkanyldrim/noobducky/server/internal/store"
	"github.com/berkanyldrim/noobducky/server/internal/store/storetest"
)

func TestPlayers(t *testing.T) {
	s, ctx := storetest.New(t), context.Background()
	if _, err := s.Player(ctx, "a"); !errors.Is(err, store.ErrNoPlayer) {
		t.Fatal(err)
	}
	for _, id := range []string{"a", "b"} {
		if err := s.Create(ctx, id, "Ördek"); err != nil {
			t.Fatal(err)
		}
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
}
