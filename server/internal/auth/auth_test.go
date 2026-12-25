package auth

import (
	"bytes"
	"strings"
	"testing"
)

func TestPasswordRoundTrip(t *testing.T) {
	hash, err := HashPassword("yo-ho-ho and a bottle of rum")
	if err != nil {
		t.Fatal(err)
	}
	if !strings.HasPrefix(hash, "$argon2id$v=19$m=19456,t=2,p=1$") {
		t.Errorf("hash = %q", hash)
	}
	for password, want := range map[string]bool{
		"yo-ho-ho and a bottle of rum": true,
		"yo-ho-ho and a bottle of gin": false,
		"":                             false,
	} {
		ok, err := VerifyPassword(hash, password)
		if err != nil {
			t.Fatal(err)
		}
		if ok != want {
			t.Errorf("VerifyPassword(%q) = %v, want %v", password, ok, want)
		}
	}
}

func TestHashesAreSalted(t *testing.T) {
	a, _ := HashPassword("same")
	b, _ := HashPassword("same")
	if a == b {
		t.Error("two hashes of the same password are equal")
	}
}

func TestVerifyRejectsGarbage(t *testing.T) {
	for _, encoded := range []string{"", "plain", "$2a$10$bcrypt", "$argon2id$v=19$m=x$a$b"} {
		if _, err := VerifyPassword(encoded, "pw"); err == nil {
			t.Errorf("VerifyPassword(%q) succeeded", encoded)
		}
	}
}

func TestNewToken(t *testing.T) {
	token, hash, err := NewToken()
	if err != nil {
		t.Fatal(err)
	}
	if len(token) != 43 {
		t.Errorf("token %q has length %d, want 43", token, len(token))
	}
	if !bytes.Equal(hash, HashToken(token)) {
		t.Error("hash does not match HashToken(token)")
	}
	other, _, _ := NewToken()
	if other == token {
		t.Error("two tokens are equal")
	}
}
