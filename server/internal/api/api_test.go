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

func (c client) call(want int, path string, body any) map[string]string {
	c.t.Helper()
	res := c.do("POST", path, body)
	out := map[string]string{}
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
	srv := httptest.NewServer(New(match.NewHub(), looks, []byte("test")))
	defer srv.Close()
	guest := func() client {
		c := client{t: t, base: srv.URL}
		c.token = c.call(200, "/v1/guests", nil)["token"]
		return c
	}
	ann, bob := guest(), guest()

	forged := ann
	forged.token = strings.Replace(ann.token, ".", "x.", 1)
	forged.call(401, "/v1/rooms", obj{"name": "X"})
	ann.call(422, "/v1/rooms", obj{"name": "  "})
	ann.call(422, "/v1/rooms", obj{"name": "Ann", "loadout": obj{"hat": "crown"}})
	ann.call(422, "/v1/rooms", obj{"name": "Ann", "bot": "god"})
	ann.call(400, "/v1/rooms", "junk")

	code := ann.call(200, "/v1/rooms", obj{"name": "Ann", "loadout": obj{"hat": "straw"}})["code"]
	bob.call(404, "/v1/rooms/NOPE/join", obj{"name": "Bob"})
	bob.call(403, "/v1/rooms/"+code+"/moves", obj{"seq": 1, "to": 1})
	bob.call(200, "/v1/rooms/"+strings.ToLower(code)+"/join", obj{"name": "Bob"})
	if got := bob.call(409, "/v1/rooms", obj{"name": "Bob"}); got["room"] != code {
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
