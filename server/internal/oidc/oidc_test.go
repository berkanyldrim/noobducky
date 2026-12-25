package oidc

import (
	"context"
	"crypto"
	"crypto/rand"
	"crypto/rsa"
	"crypto/sha256"
	"encoding/base64"
	"encoding/json"
	"errors"
	"math/big"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"
)

// issuer signs tokens with its own key and publishes it like a provider.
type issuer struct {
	key *rsa.PrivateKey
	kid string
	srv *httptest.Server
}

func newIssuer(t *testing.T) *issuer {
	t.Helper()
	key, err := rsa.GenerateKey(rand.Reader, 2048)
	if err != nil {
		t.Fatal(err)
	}
	is := &issuer{key: key, kid: "k1"}
	is.srv = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		b64 := base64.RawURLEncoding.EncodeToString
		_ = json.NewEncoder(w).Encode(map[string]any{"keys": []map[string]string{{
			"kty": "RSA", "kid": is.kid, "alg": "RS256",
			"n": b64(key.N.Bytes()), "e": b64(big.NewInt(int64(key.E)).Bytes()),
		}}})
	}))
	t.Cleanup(is.srv.Close)
	return is
}

func (is *issuer) sign(t *testing.T, alg string, claims map[string]any) string {
	t.Helper()
	enc := func(v any) string {
		b, err := json.Marshal(v)
		if err != nil {
			t.Fatal(err)
		}
		return base64.RawURLEncoding.EncodeToString(b)
	}
	head := enc(map[string]string{"alg": alg, "kid": is.kid}) + "." + enc(claims)
	digest := sha256.Sum256([]byte(head))
	sig, err := rsa.SignPKCS1v15(rand.Reader, is.key, crypto.SHA256, digest[:])
	if err != nil {
		t.Fatal(err)
	}
	return head + "." + base64.RawURLEncoding.EncodeToString(sig)
}

func TestVerifyChecksSignatureIssuerAudienceAndExpiry(t *testing.T) {
	is := newIssuer(t)
	now := time.Date(2026, 11, 23, 12, 0, 0, 0, time.UTC)
	p := NewApple([]string{"com.example.game"}).WithKeys(is.srv.URL, func() time.Time { return now })
	claims := func(change func(map[string]any)) map[string]any {
		c := map[string]any{
			"iss": "https://appleid.apple.com", "aud": "com.example.game", "sub": "000123.abc",
			"iat": now.Add(-time.Minute).Unix(), "exp": now.Add(time.Hour).Unix(),
			"email": "Captain@Privaterelay.appleid.com", "email_verified": "true", "nonce": HashNonce("raw"),
		}
		if change != nil {
			change(c)
		}
		return c
	}
	id, err := p.Verify(context.Background(), is.sign(t, "RS256", claims(nil)))
	if err != nil {
		t.Fatal(err)
	}
	if id.Subject != "000123.abc" || id.Email != "captain@privaterelay.appleid.com" || !id.EmailVerified || id.Nonce != HashNonce("raw") {
		t.Fatalf("identity %+v", id)
	}
	for name, token := range map[string]string{
		"issuer":    is.sign(t, "RS256", claims(func(c map[string]any) { c["iss"] = "https://evil.example" })),
		"audience":  is.sign(t, "RS256", claims(func(c map[string]any) { c["aud"] = "com.other.app" })),
		"expired":   is.sign(t, "RS256", claims(func(c map[string]any) { c["exp"] = now.Add(-time.Hour).Unix() })),
		"subject":   is.sign(t, "RS256", claims(func(c map[string]any) { delete(c, "sub") })),
		"algorithm": is.sign(t, "HS256", claims(nil)),
		"tampered":  is.sign(t, "RS256", claims(nil))[:40] + "x" + is.sign(t, "RS256", claims(nil))[41:],
		"garbage":   "not.a.token",
	} {
		if _, err := p.Verify(context.Background(), token); !errors.Is(err, ErrInvalid) {
			t.Errorf("%s: %v", name, err)
		}
	}
	// Google's audience may be a list, and its email_verified a boolean.
	g := NewGoogle([]string{"web.apps.googleusercontent.com"}).WithKeys(is.srv.URL, func() time.Time { return now })
	id, err = g.Verify(context.Background(), is.sign(t, "RS256", claims(func(c map[string]any) {
		c["iss"], c["aud"], c["email_verified"] = "accounts.google.com", []string{"x", "web.apps.googleusercontent.com"}, true
	})))
	if err != nil || !id.EmailVerified {
		t.Fatalf("google: %+v %v", id, err)
	}
}
