package api

import (
	"bufio"
	"bytes"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"

	"github.com/berkanyldrim/noobducky/server/internal/cosmetics"
	"github.com/berkanyldrim/noobducky/server/internal/match"
	"github.com/berkanyldrim/noobducky/server/internal/store/storetest"
)

type client struct {
	t     *testing.T
	base  string
	token string
}

func (c client) do(method, path string, body any) *http.Response {
	c.t.Helper()
	b, _ := json.Marshal(body)
	q, _ := http.NewRequest(method, c.base+path, bytes.NewReader(b))
	q.Header.Set("Authorization", "Bearer "+c.token)
	res, err := http.DefaultClient.Do(q)
	if err != nil {
		c.t.Fatal(err)
	}
	c.t.Cleanup(func() { res.Body.Close() })
	return res
}

func (c client) call(want int, path string, body any) obj {
	c.t.Helper()
	return c.send(want, "POST", path, body)
}

func (c client) send(want int, method, path string, body any) obj {
	c.t.Helper()
	res := c.do(method, path, body)
	out := obj{}
	json.NewDecoder(res.Body).Decode(&out)
	if res.StatusCode != want {
		c.t.Fatalf("%s = %d %v, want %d", path, res.StatusCode, out, want)
	}
	return out
}

type obj = map[string]any

func TestMatchOverHTTP(t *testing.T) {
	raw, err := os.ReadFile("../../../config/cosmetics.json")
	if err != nil {
		t.Fatal(err)
	}
	looks, err := cosmetics.Parse(raw)
	if err != nil {
		t.Fatal(err)
	}
	players, db := storetest.NewURL(t)
	srv := httptest.NewServer(New(match.NewHub(players.Record, looks.Default), looks, players, []byte("test")))
	defer srv.Close()
	guest := func() client {
		c := client{t: t, base: srv.URL}
		c.token = c.call(200, "/v1/guests", nil)["token"].(string)
		return c
	}
	ann, bob := guest(), guest()

	forged := ann
	forged.token = strings.Replace(ann.token, ".", "x.", 1)
	forged.send(401, "GET", "/v1/me", nil)
	ann.send(422, "PUT", "/v1/me", obj{"name": "  "})
	ann.send(422, "PUT", "/v1/me", obj{"name": "Ann", "loadout": obj{"hat": "crown"}})
	ann.call(422, "/v1/rooms", obj{"mode": "bot", "bot": "god"})
	ann.call(422, "/v1/rooms", obj{"mode": "chess"})
	ann.call(400, "/v1/rooms", "junk")
	if me := bob.send(200, "PUT", "/v1/me", obj{"name": " Bob "}); me["name"] != "Bob" || me["rank"].(obj)["league"] != "bronze" {
		t.Fatalf("profile %v", me)
	}
	if me := ann.send(200, "PUT", "/v1/me", obj{"name": "Ann", "loadout": obj{"hat": "straw"}}); me["loadout"].(obj)["hat"] != "straw" {
		t.Fatalf("profile %v", me)
	}
	storetest.Exec(t, db, `INSERT INTO player_items (player_id, slot, item_id) SELECT id, 'hat', 'crown' FROM players WHERE name = 'Ann'`)
	if me := ann.send(200, "GET", "/v1/me", nil); len(me["owned"].([]any)) != 1 {
		t.Fatalf("owned %v", me)
	}

	code := ann.call(200, "/v1/rooms", obj{"mode": "friend"})["code"].(string)
	bob.call(404, "/v1/rooms/NOPE/join", nil)
	bob.call(403, "/v1/rooms/"+code+"/moves", obj{"seq": 1, "to": 1})
	bob.call(200, "/v1/rooms/"+strings.ToLower(code)+"/join", nil)
	if got := bob.call(409, "/v1/rooms", obj{"mode": "ranked"}); got["room"] != code {
		t.Fatalf("busy reply %v", got)
	}

	res := ann.do("GET", "/v1/rooms/"+code+"/stream", nil)
	defer res.Body.Close() // before srv.Close, which waits for open requests
	if ct := res.Header.Get("Content-Type"); ct != "text/event-stream" {
		t.Fatal(ct)
	}
	lines, played := bufio.NewScanner(res.Body), 0
	for lines.Scan() {
		data, ok := strings.CutPrefix(lines.Text(), "data: ")
		if !ok {
			continue
		}
		var s match.Snapshot
		if err := json.Unmarshal([]byte(data), &s); err != nil {
			t.Fatal(err)
		}
		if s.You != 0 || s.Players[0].Loadout["hat"] != "straw" || s.Players[1].Name != "Bob" {
			t.Fatalf("snapshot %s", data)
		}
		if s.Phase != match.Playing {
			if s.Result == nil || played == 0 {
				t.Fatalf("round ended with %s", data)
			}
			bob.call(204, "/v1/rooms/"+code+"/leave", nil)
			return // the first round is over; rounds are covered in package match
		}
		if s.MsLeft < 9000 {
			t.Fatalf("ms_left %d", s.MsLeft)
		}
		[]client{ann, bob}[s.Turn].call(204, "/v1/rooms/"+code+"/moves", obj{"seq": s.Seq, "to": s.Moves[s.Turn][0]})
		played++
	}
	t.Fatal("the stream ended early", lines.Err())
}
