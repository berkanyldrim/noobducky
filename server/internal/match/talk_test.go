package match

import (
	"errors"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"testing/synctest"
	"time"

	"github.com/berkanyldrim/noobducky/server/internal/duel"
)

func TestTalk(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		h := newHub()
		r, a, b := open(t, h)
		time.Sleep(startWait)
		synctest.Wait()
		before := <-b
		for want, line := range map[error][2]string{ErrText: {"", "nope"}, nil: {"selam amk", ""}} {
			if err := r.Say("a", line[0], line[1]); !errors.Is(err, want) {
				t.Fatalf("%q: %v", line, err)
			}
		}
		if err := r.Say("a", strings.Repeat("ş", maxText+1), ""); !errors.Is(err, ErrText) {
			t.Fatal(err)
		}
		if err := r.Say("c", "", "hi"); !errors.Is(err, ErrNotHere) {
			t.Fatal(err)
		}
		s := <-b
		if len(s.Talk) != 1 || s.Talk[0] != (Line{N: 1, Text: "selam ***"}) || !s.Chat || s.Seq != before.Seq || !s.due.Equal(before.due) {
			t.Fatalf("%+v", s)
		}
		if _, _, _, err := r.Report("a"); !errors.Is(err, ErrStale) {
			t.Fatal("reported their own words", err)
		}
		for range 2 * maxTalk {
			r.Say("b", "", "laugh")
		}
		if s = <-b; len(s.Talk) != maxTalk || s.Talk[maxTalk-1].N != 1+2*maxTalk {
			t.Fatalf("%d lines kept", len(s.Talk))
		}

		// the match ends: nobody sees the chat any more, but it can be reported
		r.Say("a", "son söz", "")
		h.Leave(r.Code(), "a")
		<-a
		if s = <-b; s.Phase != Finished || len(s.Talk) != 0 || s.Chat {
			t.Fatalf("%+v", s)
		}
		if err := r.Say("a", "bir şey daha", ""); !errors.Is(err, ErrStale) {
			t.Fatal(err)
		}
		players, seat, talk, err := r.Report("b")
		if err != nil || seat != 1 || players[0].ID != "a" || len(talk) != 1 || talk[0].Text != "son söz" {
			t.Fatal(players, seat, talk, err)
		}
		if _, _, _, err := r.Report("b"); !errors.Is(err, ErrStale) {
			t.Fatal("reported twice", err)
		}
		time.Sleep(2 * afterEnd)
	})
}

func TestNoTalk(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		h := newHub()
		bot, _ := h.Open(Player{ID: "a"}, duel.Easy)
		if err := bot.Say("a", "selam", ""); !errors.Is(err, ErrQuiet) {
			t.Fatal("chat with a bot", err)
		}
		if err := bot.Say("a", "", "hi"); err != nil {
			t.Fatal(err)
		}

		// c blocked b: they never meet as strangers, and both still find others
		c, _ := h.Seek(Player{ID: "c", Avoid: []string{"b"}}, Ranked)
		b, _ := h.Seek(Player{ID: "b"}, Ranked)
		if b == c {
			t.Fatal("met the player they blocked")
		}
		for i, want := range []*Room{c, b} {
			if got, err := h.Seek(Player{ID: string(rune('x' + i)), Muted: i == 0}, Ranked); err != nil || got != want {
				t.Fatal("the line was not kept", i, err)
			}
		}
		if err := c.Say("c", "selam", ""); !errors.Is(err, ErrQuiet) {
			t.Fatal("chat with a muted player", err)
		}
		if err := b.Say("b", "selam", ""); err != nil {
			t.Fatal(err)
		}
		b.Hush()
		if err := b.Say("b", "", "hi"); !errors.Is(err, ErrQuiet) {
			t.Fatal("an emote after a block", err)
		}
		time.Sleep(time.Hour)
		synctest.Wait()
		if len(h.rooms) != 0 || len(h.queue[Ranked]) != 0 {
			t.Fatal(len(h.rooms), "rooms left")
		}
	})
}

func TestTheAppHasEveryEmote(t *testing.T) {
	files, _ := filepath.Glob("../../../app/emotes/*.svg")
	if len(files) != len(Emotes) {
		t.Fatalf("%d pictures for %d emotes", len(files), len(Emotes))
	}
	for _, e := range Emotes {
		if !slices.Contains(files, "../../../app/emotes/"+e+".svg") {
			t.Error("no picture for", e)
		}
	}
}
