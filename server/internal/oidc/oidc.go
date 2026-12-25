// Package oidc checks the identity tokens of Sign in with Google and Sign
// in with Apple.
//
// The app signs the player in with the platform's own sheet and hands the
// server the identity token it got: a JWT signed with RS256 by Google or
// Apple, naming the account (sub), its e-mail address and the app it was
// issued to (aud). The server checks the signature against the provider's
// published keys, the issuer, the audience and the expiry, and only then
// believes what the token says. The keys rotate; a provider fetches them,
// keeps them a day and fetches them again when a token names a key it does
// not know.
package oidc

import (
	"context"
	"crypto"
	"crypto/rsa"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"math/big"
	"net/http"
	"slices"
	"strings"
	"sync"
	"time"
)

// The providers the game signs in with.
const (
	Google = "google"
	Apple  = "apple"
)

// Where the providers publish their keys, and who they say issued a token.
const (
	GoogleKeysURL = "https://www.googleapis.com/oauth2/v3/certs"
	AppleKeysURL  = "https://appleid.apple.com/auth/keys"
)

var (
	googleIssuers = []string{"https://accounts.google.com", "accounts.google.com"}
	appleIssuers  = []string{"https://appleid.apple.com"}
)

// keysLifetime is how long fetched keys are trusted; refetchGap the least
// time between two fetches, so that forged tokens naming unknown keys
// cannot make the server hammer the provider. leeway forgives a little
// clock skew between the provider and the server.
const (
	keysLifetime = 24 * time.Hour
	refetchGap   = 10 * time.Second
	leeway       = 2 * time.Minute
)

// ErrInvalid is a token that is not the provider's, not for this game, or
// expired.
var ErrInvalid = errors.New("oidc: invalid identity token")

// Identity is what a checked token says of the player's account.
type Identity struct {
	// Subject is the provider's stable ID of the account.
	Subject string
	// Email is the account's address, if the token holds one, and
	// EmailVerified whether the provider vouches that it is theirs. Apple
	// gives it only the first time a player signs in, and may give a relay
	// address of its own.
	Email         string
	EmailVerified bool
	// Nonce is the token's nonce claim, empty without one.
	Nonce string
}

// Provider checks the identity tokens of one provider. It is safe for
// concurrent use.
type Provider struct {
	Name      string
	issuers   []string
	audiences []string
	url       string
	client    *http.Client
	now       func() time.Time

	mu      sync.Mutex
	keys    map[string]*rsa.PublicKey
	fetched time.Time
	tried   time.Time
}

// NewGoogle returns a provider for Sign in with Google that accepts tokens
// issued to any of the game's OAuth client IDs (audiences): the web
// client the Android app names as its server client, and the iOS client.
func NewGoogle(audiences []string) *Provider {
	return newProvider(Google, googleIssuers, audiences, GoogleKeysURL)
}

// NewApple returns a provider for Sign in with Apple that accepts tokens
// issued to any of audiences: the iOS app's bundle ID.
func NewApple(audiences []string) *Provider {
	return newProvider(Apple, appleIssuers, audiences, AppleKeysURL)
}

func newProvider(name string, issuers, audiences []string, keysURL string) *Provider {
	return &Provider{Name: name, issuers: issuers, audiences: audiences, url: keysURL,
		client: &http.Client{Timeout: 10 * time.Second}, now: time.Now}
}

// WithKeys points the provider at another key set, and clock, for tests.
func (p *Provider) WithKeys(keysURL string, now func() time.Time) *Provider {
	p.url, p.now = keysURL, now
	return p
}

// Verify checks a token and returns the identity it names.
func (p *Provider) Verify(ctx context.Context, token string) (Identity, error) {
	parts := strings.Split(token, ".")
	if len(parts) != 3 {
		return Identity{}, fmt.Errorf("%w: not a JWT", ErrInvalid)
	}
	var header struct {
		Alg string `json:"alg"`
		Kid string `json:"kid"`
	}
	if err := decodePart(parts[0], &header); err != nil {
		return Identity{}, err
	}
	if header.Alg != "RS256" {
		return Identity{}, fmt.Errorf("%w: algorithm %q", ErrInvalid, header.Alg)
	}
	sig, err := base64.RawURLEncoding.DecodeString(parts[2])
	if err != nil {
		return Identity{}, fmt.Errorf("%w: signature encoding", ErrInvalid)
	}
	key, err := p.key(ctx, header.Kid)
	if err != nil {
		return Identity{}, err
	}
	digest := sha256.Sum256([]byte(parts[0] + "." + parts[1]))
	if err := rsa.VerifyPKCS1v15(key, crypto.SHA256, digest[:], sig); err != nil {
		return Identity{}, fmt.Errorf("%w: bad signature", ErrInvalid)
	}
	var claims struct {
		Iss           string          `json:"iss"`
		Sub           string          `json:"sub"`
		Aud           audience        `json:"aud"`
		Exp           int64           `json:"exp"`
		Iat           int64           `json:"iat"`
		Email         string          `json:"email"`
		EmailVerified json.RawMessage `json:"email_verified"`
		Nonce         string          `json:"nonce"`
	}
	if err := decodePart(parts[1], &claims); err != nil {
		return Identity{}, err
	}
	now := p.now()
	switch {
	case !slices.Contains(p.issuers, claims.Iss):
		return Identity{}, fmt.Errorf("%w: issuer %q", ErrInvalid, claims.Iss)
	case !slices.ContainsFunc(claims.Aud, func(a string) bool { return slices.Contains(p.audiences, a) }):
		return Identity{}, fmt.Errorf("%w: audience %v", ErrInvalid, claims.Aud)
	case claims.Sub == "":
		return Identity{}, fmt.Errorf("%w: no subject", ErrInvalid)
	case now.After(time.Unix(claims.Exp, 0).Add(leeway)):
		return Identity{}, fmt.Errorf("%w: expired", ErrInvalid)
	case time.Unix(claims.Iat, 0).After(now.Add(leeway)):
		return Identity{}, fmt.Errorf("%w: issued in the future", ErrInvalid)
	}
	return Identity{
		Subject: claims.Sub, Email: strings.ToLower(strings.TrimSpace(claims.Email)),
		// Google says true, Apple says "true".
		EmailVerified: string(claims.EmailVerified) == "true" || string(claims.EmailVerified) == `"true"`,
		Nonce:         claims.Nonce,
	}, nil
}

// HashNonce returns the nonce the app hands the provider for a raw nonce
// it keeps: its SHA-256, in hex, as Sign in with Apple expects. The token
// then holds the hash, and the app sends the server the raw nonce.
func HashNonce(raw string) string {
	h := sha256.Sum256([]byte(raw))
	return hex.EncodeToString(h[:])
}

// audience reads an aud claim, a string or a list of them.
type audience []string

func (a *audience) UnmarshalJSON(b []byte) error {
	var one string
	if err := json.Unmarshal(b, &one); err == nil {
		*a = []string{one}
		return nil
	}
	var many []string
	if err := json.Unmarshal(b, &many); err != nil {
		return err
	}
	*a = many
	return nil
}

func decodePart(part string, v any) error {
	b, err := base64.RawURLEncoding.DecodeString(part)
	if err != nil {
		return fmt.Errorf("%w: encoding", ErrInvalid)
	}
	if err := json.Unmarshal(b, v); err != nil {
		return fmt.Errorf("%w: %v", ErrInvalid, err)
	}
	return nil
}

// key returns the public key with id: from the keys at hand while they are
// fresh, else from a new fetch, at most one a refetchGap. While the
// provider cannot be reached, keys at hand still serve.
func (p *Provider) key(ctx context.Context, id string) (*rsa.PublicKey, error) {
	p.mu.Lock()
	k, known := p.keys[id]
	now := p.now()
	if known && now.Sub(p.fetched) < keysLifetime {
		p.mu.Unlock()
		return k, nil
	}
	if !p.tried.IsZero() && now.Sub(p.tried) < refetchGap {
		p.mu.Unlock()
		if known {
			return k, nil
		}
		return nil, fmt.Errorf("%w: unknown key %q", ErrInvalid, id)
	}
	p.tried = now
	p.mu.Unlock()

	keys, err := p.fetch(ctx)
	if err != nil {
		if known {
			return k, nil
		}
		return nil, err
	}
	p.mu.Lock()
	p.keys, p.fetched = keys, now
	p.mu.Unlock()
	if k, ok := keys[id]; ok {
		return k, nil
	}
	return nil, fmt.Errorf("%w: unknown key %q", ErrInvalid, id)
}

func (p *Provider) fetch(ctx context.Context) (map[string]*rsa.PublicKey, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, p.url, nil)
	if err != nil {
		return nil, err
	}
	res, err := p.client.Do(req)
	if err != nil {
		return nil, fmt.Errorf("oidc: fetch %s keys: %w", p.Name, err)
	}
	defer res.Body.Close()
	if res.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("oidc: fetch %s keys: %s", p.Name, res.Status)
	}
	var set struct {
		Keys []struct {
			Kty string `json:"kty"`
			Kid string `json:"kid"`
			N   string `json:"n"`
			E   string `json:"e"`
		} `json:"keys"`
	}
	if err := json.NewDecoder(res.Body).Decode(&set); err != nil {
		return nil, fmt.Errorf("oidc: decode %s keys: %w", p.Name, err)
	}
	keys := make(map[string]*rsa.PublicKey, len(set.Keys))
	for _, k := range set.Keys {
		if k.Kty != "RSA" {
			continue
		}
		n, err1 := base64.RawURLEncoding.DecodeString(k.N)
		e, err2 := base64.RawURLEncoding.DecodeString(k.E)
		if err1 != nil || err2 != nil || len(e) > 4 {
			continue
		}
		keys[k.Kid] = &rsa.PublicKey{N: new(big.Int).SetBytes(n), E: int(new(big.Int).SetBytes(e).Int64())}
	}
	if len(keys) == 0 {
		return nil, fmt.Errorf("oidc: no usable %s keys", p.Name)
	}
	return keys, nil
}
