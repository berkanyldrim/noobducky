package api

import (
	"bufio"
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"maps"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"

	"github.com/berkanyldrim/noobducky/server/internal/cosmetics"
	"github.com/berkanyldrim/noobducky/server/internal/mail"
	"github.com/berkanyldrim/noobducky/server/internal/match"
	"github.com/berkanyldrim/noobducky/server/internal/oidc"
	"github.com/berkanyldrim/noobducky/server/internal/store/storetest"
)

type client struct {
	t     *testing.T
	base  string
	token string
	ip    string // as the proxy tells it
}

func (c client) do(method, path string, body any) *http.Response {
	c.t.Helper()
	b, _ := json.Marshal(body)
	q, _ := http.NewRequest(method, c.base+path, bytes.NewReader(b))
	q.Header.Set("Authorization", "Bearer "+c.token)
	if c.ip != "" {
		q.Header.Set("X-Forwarded-For", c.ip)
	}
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

// inbox is a mail server that keeps what it is sent.
type inbox chan mail.Mail

func (b inbox) Send(_ context.Context, m mail.Mail) error {
	b <- m
	return nil
}

func serve(t *testing.T, c Config) (srv *httptest.Server, db string) {
	t.Helper()
	raw, err := os.ReadFile("../../../config/cosmetics.json")
	if err != nil {
		t.Fatal(err)
	}
	looks, err := cosmetics.Parse(raw)
	if err != nil {
		t.Fatal(err)
	}
	players, db := storetest.NewURL(t)
	srv = httptest.NewServer(New(match.NewHub(players.Record, looks.Default), looks, players, c))
	t.Cleanup(srv.Close)
	return srv, db
}

func signUp(t *testing.T, base string, box inbox, username string) client {
	t.Helper()
	c, email := client{t: t, base: base}, strings.ReplaceAll(username, "Ö", "o")+"@example.com"
	c.call(204, "/v1/auth/code", obj{"email": email, "purpose": "signup"})
	c.token = c.call(200, "/v1/auth/register", obj{"email": email, "code": (<-box).Code,
		"password": "vak vak vak", "username": username, "name": "Can"})["token"].(string)
	return c
}

func TestAccounts(t *testing.T) {
	box := make(inbox, 10)
	srv, db := serve(t, Config{Mail: box})
	ann := signUp(t, srv.URL, box, "Ördek_1")
	me := ann.send(200, "GET", "/v1/me", nil)
	if me["username"] != "Ördek_1" || me["name"] != "Can" || me["place"] != 1.0 {
		t.Fatalf("profile %v", me)
	}
	phone := func(ip string) client { return client{t: t, base: srv.URL, ip: ip} }

	// signing up
	eve := phone("10.0.0.1")
	eve.call(422, "/v1/auth/code", obj{"email": "eve@example.com\r\nBcc: x@example.com", "purpose": "signup"})
	eve.call(204, "/v1/auth/code", obj{"email": " Eve@Example.com ", "purpose": "signup"})
	m := <-box
	form := func(change obj) obj {
		f := obj{"email": "eve@example.com", "code": m.Code[:4] + " " + m.Code[4:], "password": "quack quack", "username": "Eve", "name": "Eve"}
		maps.Copy(f, change)
		return f
	}
	if m.To != "eve@example.com" {
		t.Fatalf("mail to %q", m.To)
	}
	for want, change := range map[string]obj{"bad_username": {"username": "e v e"}, "bad_password": {"password": "short"},
		"bad_name": {"name": "\u202e"}, "bad_code": {"code": "x"}} {
		if got := eve.call(422, "/v1/auth/register", form(change)); got["error"] != want {
			t.Fatalf("%v instead of %s", got, want)
		}
	}
	eve.call(422, "/v1/auth/register", form(obj{"username": "admin"}))
	eve.call(409, "/v1/auth/register", form(obj{"username": "ORDEK_1"})) // looks like Ann's; the code still works
	eve.call(200, "/v1/auth/register", form(nil))
	eve.call(422, "/v1/auth/register", form(obj{"username": "Eve2"})) // a code works once

	// nobody learns from the answer that an address has an account
	who := phone("10.0.0.2")
	who.call(204, "/v1/auth/code", obj{"email": "nobody@example.com", "purpose": "reset"})
	storetest.Exec(t, db, `UPDATE email_codes SET sent_at = now() - interval '2 minutes'`)
	who.call(204, "/v1/auth/code", obj{"email": "eve@example.com", "purpose": "signup"})
	if m := <-box; m.Code != "" || !strings.Contains(m.Subject, "zaten var") {
		t.Fatalf("a known address got %+v", m)
	}
	a := who.call(401, "/v1/auth/login", obj{"email": "nobody@example.com", "password": "quack quack"})
	b := who.call(401, "/v1/auth/login", obj{"email": "eve@example.com", "password": "wrong"})
	if a["error"] != b["error"] {
		t.Fatal(a, b)
	}

	eve.ip = "10.0.0.5" // the first address used up its tries

	// a new password signs every device out, and tells the owner
	eve.token = who.call(200, "/v1/auth/login", obj{"email": "EVE@example.com", "password": "quack quack"})["token"].(string)
	eve.send(200, "GET", "/v1/me", nil)
	who.call(204, "/v1/auth/code", obj{"email": "eve@example.com", "purpose": "reset"})
	who.call(204, "/v1/auth/code", obj{"email": "eve@example.com", "purpose": "reset"}) // too soon: no second mail
	m = <-box
	eve.call(422, "/v1/auth/reset", obj{"email": "nobody@example.com", "code": m.Code, "password": "new password"})
	who.token = eve.call(200, "/v1/auth/reset", obj{"email": "eve@example.com", "code": m.Code, "password": "new password"})["token"].(string)
	eve.send(401, "GET", "/v1/me", nil)
	if m := <-box; m.Subject != "Noob Ducky şifren değişti" {
		t.Fatalf("%+v", m)
	}
	who.call(401, "/v1/auth/login", obj{"email": "eve@example.com", "password": "quack quack"})
	who.call(204, "/v1/auth/logout", nil)
	who.send(401, "GET", "/v1/me", nil)

	// guessing runs into a wall: a code, and a password from many addresses
	storetest.Exec(t, db, `UPDATE email_codes SET sent_at = now() - interval '2 minutes'`)
	eve.call(204, "/v1/auth/code", obj{"email": "eve@example.com", "purpose": "reset"})
	m = <-box
	for i := range 5 {
		phone(fmt.Sprint("10.0.1.", i)).call(422, "/v1/auth/reset", obj{"email": "eve@example.com", "code": "00000000x", "password": "new password"})
	}
	eve.call(422, "/v1/auth/reset", obj{"email": "eve@example.com", "code": m.Code, "password": "new password"})
	last := obj{}
	for i := range 11 {
		res := phone(fmt.Sprint("10.0.2.", i)).do("POST", "/v1/auth/login", obj{"email": "eve@example.com", "password": "guess"})
		json.NewDecoder(res.Body).Decode(&last)
	}
	if last["error"] != "too_many" {
		t.Fatal(last)
	}
	hammer := phone("10.0.3.1")
	for range 10 {
		hammer.call(422, "/v1/auth/reset", obj{"password": "new password"})
	}
	hammer.call(429, "/v1/auth/reset", obj{"password": "new password"})
	if len(box) != 0 {
		t.Fatalf("an unexpected mail: %+v", <-box)
	}
}

type fakeGoogle map[string]oidc.Identity

func (g fakeGoogle) Verify(_ context.Context, token string) (oidc.Identity, error) {
	if id, ok := g[token]; ok {
		return id, nil
	}
	return oidc.Identity{}, oidc.ErrInvalid
}

func TestSignInWith(t *testing.T) {
	box, nonce := make(inbox, 10), oidc.HashNonce("n")
	srv, _ := serve(t, Config{Mail: box, Providers: map[string]Verifier{"google": fakeGoogle{
		"new":      {Subject: "1", Email: "new@example.com", EmailVerified: true, Nonce: nonce},
		"ann":      {Subject: "2", Email: "ann@example.com", EmailVerified: true, Nonce: nonce},
		"claims":   {Subject: "3", Email: "ann@example.com", Nonce: nonce},
		"no-nonce": {Subject: "1"},
	}}})
	ann := signUp(t, srv.URL, box, "ann")
	c := client{t: t, base: srv.URL, ip: "10.0.0.9"}
	in := func(want int, token, nonce, username string) obj {
		t.Helper()
		return c.call(want, "/v1/auth/with/google", obj{"id_token": token, "nonce": nonce, "username": username, "name": "X"})
	}
	name := func(o obj) any {
		return client{t: t, base: srv.URL, token: o["token"].(string)}.send(200, "GET", "/v1/me", nil)["username"]
	}
	c.call(404, "/v1/auth/with/apple", obj{"id_token": "new"})
	in(401, "forged", "n", "")
	in(401, "new", "stolen", "")
	in(401, "no-nonce", "", "")
	if got := in(404, "new", "n", ""); got["error"] != "sign_up_needed" {
		t.Fatal(got)
	}
	in(409, "new", "n", "ANN")
	in(200, "new", "n", "Newt")
	if got := name(in(200, "new", "n", "")); got != "Newt" {
		t.Fatal("came back as", got)
	}
	if got := name(in(200, "ann", "n", "")); got != "ann" {
		t.Fatal("a proven address opened", got)
	}
	in(404, "claims", "n", "") // an address Google does not vouch for opens nothing
	ann.send(200, "GET", "/v1/me", nil)
}

func TestInvitePage(t *testing.T) {
	srv, _ := serve(t, Config{Links: Links([]string{"AA:BB"}, "TEAM."+appID)})
	c := client{t: t, base: srv.URL}
	get := func(want int, path string) string {
		t.Helper()
		res := c.do("GET", path, nil)
		b, _ := io.ReadAll(res.Body)
		if res.StatusCode != want {
			t.Fatalf("%s = %d", path, res.StatusCode)
		}
		return string(b)
	}
	if page := get(200, "/j/ABC234"); !strings.Contains(page, `href="noobducky://j/ABC234"`) {
		t.Fatal(page)
	}
	get(404, "/j/%3Cb%3Exyz")
	if f := get(200, "/.well-known/assetlinks.json"); !strings.Contains(f, `["AA:BB"]`) {
		t.Fatal(f)
	}
	get(200, "/.well-known/apple-app-site-association")
	get(404, "/.well-known/security.txt")
}

func TestMatchOverHTTP(t *testing.T) {
	box := make(inbox, 10)
	srv, db := serve(t, Config{Mail: box})
	ann, bob := signUp(t, srv.URL, box, "Ann"), signUp(t, srv.URL, box, "Bob")

	forged := ann
	forged.token += "x"
	forged.send(401, "GET", "/v1/me", nil)
	client{t: t, base: srv.URL}.call(401, "/v1/rooms", obj{"mode": "online"})
	ann.send(422, "PUT", "/v1/me", obj{"name": "  "})
	ann.send(422, "PUT", "/v1/me", obj{"name": "Ann", "loadout": obj{"hat": "crown"}})
	ann.call(422, "/v1/rooms", obj{"mode": "bot", "bot": "god"})
	ann.call(422, "/v1/rooms", obj{"mode": "chess"})
	ann.call(400, "/v1/rooms", "junk")
	if me := bob.send(200, "PUT", "/v1/me", obj{"name": " Bobby "}); me["name"] != "Bobby" || me["username"] != "Bob" || me["rank"].(obj)["league"] != "bronze" {
		t.Fatalf("profile %v", me)
	}
	if me := ann.send(200, "PUT", "/v1/me", obj{"name": "Ann", "loadout": obj{"hat": "straw"}}); me["loadout"].(obj)["hat"] != "straw" {
		t.Fatalf("profile %v", me)
	}
	storetest.Exec(t, db, `INSERT INTO player_items (player_id, slot, item_id) SELECT id, 'hat', 'crown' FROM players WHERE username = 'Ann'`)
	if me := ann.send(200, "GET", "/v1/me", nil); len(me["owned"].([]any)) != 1 {
		t.Fatalf("owned %v", me)
	}
	storetest.Exec(t, db, `DELETE FROM player_items`)
	storetest.Exec(t, db, `UPDATE players SET crumbs = 10000 WHERE username = 'Ann'`)
	ann.send(422, "PUT", "/v1/me", obj{"name": "Ann", "loadout": obj{"color": "pink", "hat": "straw"}})
	ann.call(422, "/v1/shop", obj{"slot": "hat", "id": "straw"})
	ann.call(409, "/v1/shop", obj{"slot": "versus", "id": "royal"})
	if me := ann.call(200, "/v1/shop", obj{"slot": "color", "id": "pink"}); me["crumbs"].(float64) >= 10000 || len(me["owned"].([]any)) != 1 {
		t.Fatalf("bought %v", me)
	}
	ann.send(200, "PUT", "/v1/me", obj{"name": "Ann", "loadout": obj{"color": "pink", "hat": "straw"}})
	storetest.Exec(t, db, `UPDATE players SET played = 1, won = 1 WHERE username = 'Bob'`)
	if top := ann.send(200, "GET", "/v1/leaderboard", nil)["players"].([]any); len(top) != 1 || top[0].(obj)["username"] != "Bob" || top[0].(obj)["you"] != nil {
		t.Fatalf("leaderboard %v", top)
	}

	code := ann.call(200, "/v1/rooms", obj{"mode": "friend"})["code"].(string)
	bob.call(404, "/v1/rooms/NOPE/join", nil)
	bob.call(403, "/v1/rooms/"+code+"/moves", obj{"seq": 1, "to": 1})
	bob.call(200, "/v1/rooms/"+strings.ToLower(code)+"/join", nil)
	if got := bob.call(409, "/v1/rooms", obj{"mode": "ranked"}); got["room"] != code {
		t.Fatalf("busy reply %v", got)
	}

	res := ann.do("GET", "/v1/rooms/"+code+"/stream", nil)
	defer res.Body.Close() // before the server closes, which waits for open requests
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
		if s.You != 0 || s.Players[0].Loadout["hat"] != "straw" || s.Players[1].Name != "Bob" || s.Players[1].Place != 1 || s.Players[0].Place != 2 {
			t.Fatalf("snapshot %s", data)
		}
		if s.Phase == match.Starting {
			if s.MsLeft < 4000 {
				t.Fatalf("countdown %d", s.MsLeft)
			}
			continue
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
