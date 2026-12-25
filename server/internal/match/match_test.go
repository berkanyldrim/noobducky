package match

import (
	"errors"
	"testing"
	"testing/synctest"
	"time"

	"github.com/berkanyldrim/noobducky/server/internal/duel"
)

func open(t *testing.T, h *Hub) (*Room, <-chan Snapshot, <-chan Snapshot) {
	t.Helper()
	r, err := h.Open(Player{ID: "a", Name: "A"}, "", nil)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := h.Join(r.Code(), Player{ID: "b", Name: "B"}); err != nil {
		t.Fatal(err)
	}
	a, _, err := r.Watch("a")
	if err != nil {
		t.Fatal(err)
	}
	b, _, err := r.Watch("b")
	if err != nil {
		t.Fatal(err)
	}
	return r, a, b
}

func TestFriendMatch(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		h := NewHub()
		r, a, _ := open(t, h)
		id := [2]string{"a", "b"}
		s := <-a
		for s.Phase != Finished {
			if s.Phase == Playing {
				if err := r.Move(id[1-s.Turn], s.Seq, s.Moves[s.Turn][0]); !errors.Is(err, ErrStale) {
					t.Fatalf("moved out of turn: %v", err)
				}
				if err := r.Move(id[s.Turn], s.Seq, s.Pos[s.Turn]); !errors.Is(err, ErrIllegal) {
					t.Fatalf("stayed in place: %v", err)
				}
				if err := r.Move(id[s.Turn], s.Seq, s.Moves[s.Turn][0]); err != nil {
					t.Fatal(err)
				}
				if err := r.Move(id[s.Turn], s.Seq, s.Moves[s.Turn][0]); !errors.Is(err, ErrStale) {
					t.Fatalf("double tap: %v", err)
				}
			}
			s = <-a // between rounds this waits for the next one
		}
		if s.Score[s.Result.Winner] != 2 || s.Round < 2 {
			t.Fatalf("finished with %+v", s)
		}
		time.Sleep(2 * afterEnd)
		synctest.Wait()
		if len(h.rooms) != 0 || len(h.player) != 0 {
			t.Fatal("the finished room was kept")
		}
		if _, ok := <-a; ok {
			t.Fatal("the stream stayed open")
		}
	})
}

func TestAwayPlayerForfeits(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		r, a, _ := open(t, NewHub())
		autos := 0
		for s := range a {
			if s.Last != nil && s.Last.Auto {
				autos++
				if s.Last.Seat != 1 {
					t.Fatal("moved for the wrong player")
				}
			}
			if s.Phase == Finished {
				if s.Result.Winner != 0 {
					t.Fatalf("result %+v", s.Result)
				}
				if s.Result.Reason == "forfeit" && autos < maxMissed-1 {
					t.Fatalf("forfeit after %d turns", autos)
				}
				return
			}
			if s.Phase == Playing && s.Turn == 0 {
				if err := r.Move("a", s.Seq, s.Moves[0][0]); err != nil {
					t.Fatal(err)
				}
			}
		}
		t.Fatal("the match never finished")
	})
}

func TestReconnectAndBusy(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		h := NewHub()
		r, old, _ := open(t, h)
		<-old
		again, stop, err := r.Watch("a")
		if err != nil {
			t.Fatal(err)
		}
		if _, ok := <-old; ok {
			t.Fatal("two streams for one seat")
		}
		s := <-again
		s.Stamp()
		if s.Phase != Playing || s.MsLeft != TurnTime.Milliseconds() {
			t.Fatalf("after reconnecting: %+v", s)
		}
		stop()
		if _, _, err := r.Watch("stranger"); !errors.Is(err, ErrNotHere) {
			t.Fatal(err)
		}
		if _, err := h.Join(r.Code(), Player{ID: "c"}); !errors.Is(err, ErrFull) {
			t.Fatal(err)
		}
		if cur, err := h.Open(Player{ID: "a"}, duel.Easy, nil); !errors.Is(err, ErrBusy) || cur != r {
			t.Fatal(err)
		}
		// a room nobody joined gives way to a new one, and expires by itself
		w1, _ := h.Open(Player{ID: "d"}, "", nil)
		w2, err := h.Open(Player{ID: "d"}, "", nil)
		if err != nil || w1 == w2 {
			t.Fatal(err)
		}
		synctest.Wait()
		if _, err := h.Room(w1.Code()); !errors.Is(err, ErrNoRoom) {
			t.Fatal(err)
		}
		h.mu.Lock()
		cur := h.player["d"]
		h.mu.Unlock()
		if cur != w2 {
			t.Fatal("closing the old room forgot the new one")
		}
		time.Sleep(joinWait + time.Second)
		synctest.Wait()
		if len(h.rooms) != 0 {
			t.Fatal("rooms were kept")
		}
	})
}
