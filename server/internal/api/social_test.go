package api

import (
	"context"
	"testing"

	"github.com/jackc/pgx/v5"
)

func TestChatBlockReportDelete(t *testing.T) {
	box := make(inbox, 10)
	srv, db := serve(t, Config{Mail: box, Reports: "op@example.com"})
	ann, bob := signUp(t, srv.URL, box, "Ann"), signUp(t, srv.URL, box, "Bob")
	meet := func() string {
		code := ann.call(200, "/v1/rooms", obj{"mode": "friend"})["code"].(string)
		bob.call(200, "/v1/rooms/"+code+"/join", nil)
		return "/v1/rooms/" + code
	}
	room := meet()
	bob.call(422, room+"/say", obj{"text": " "})
	bob.call(204, room+"/say", obj{"text": "kötü söz"})
	bob.call(204, room+"/say", obj{"emote": "angry"})
	bob.call(204, room+"/say", obj{"emote": "angry"})
	bob.call(429, room+"/say", obj{"emote": "angry"})

	ann.call(204, room+"/block", nil)
	ann.call(204, room+"/report", nil)
	ann.call(409, room+"/report", nil)
	if m := <-box; m.To != "op@example.com" {
		t.Fatalf("%+v", m)
	}
	conn, err := pgx.Connect(context.Background(), db)
	if err != nil {
		t.Fatal(err)
	}
	defer conn.Close(context.Background())
	count := func(sql string) (n int) {
		t.Helper()
		if err := conn.QueryRow(context.Background(), sql).Scan(&n); err != nil {
			t.Fatal(err)
		}
		return n
	}
	if count(`SELECT count(*) FROM reports WHERE talk = '[{"by": "Bob", "text": "kötü söz"}]'`) != 1 {
		t.Fatal("the report has no chat")
	}

	// the block outlives the match, until it is taken back
	bob.call(409, "/v1/rooms", obj{"mode": "ranked"})
	bob.send(409, "DELETE", "/v1/me", obj{"username": "Bob"})
	bob.call(204, room+"/leave", nil)
	room = meet()
	ann.call(403, room+"/say", obj{"text": "selam"})
	ann.call(204, room+"/leave", nil)
	if got := ann.send(200, "GET", "/v1/blocks", nil)["blocks"].([]any); len(got) != 1 || got[0] != "Bob" {
		t.Fatal(got)
	}
	ann.send(204, "DELETE", "/v1/blocks/Bob", nil)
	room = meet()
	ann.call(204, room+"/say", obj{"text": "selam"})
	ann.call(204, room+"/leave", nil)

	// deleting an account
	bob.send(422, "DELETE", "/v1/me", obj{"username": "Ann"})
	bob.send(204, "DELETE", "/v1/me", obj{"username": "bob"})
	if m := <-box; m.To != "Bob@example.com" && m.To != "bob@example.com" {
		t.Fatalf("%+v", m)
	}
	bob.send(401, "GET", "/v1/me", nil)
	if n := count(`SELECT (SELECT count(*) FROM players) + (SELECT count(*) FROM reports) + (SELECT count(*) FROM email_codes WHERE email LIKE 'bob%')`); n != 1 {
		t.Fatal("something of the account is left", n)
	}
	signUp(t, srv.URL, box, "Bob") // the name and the address are free again
}
