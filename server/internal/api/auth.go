package api

import (
	"context"
	"crypto/subtle"
	"errors"
	"log/slog"
	"net/http"
	netmail "net/mail"
	"strconv"
	"strings"
	"sync"
	"time"
	"unicode"
	"unicode/utf8"

	"github.com/berkanyldrim/noobducky/server/internal/auth"
	"github.com/berkanyldrim/noobducky/server/internal/mail"
	"github.com/berkanyldrim/noobducky/server/internal/oidc"
	"github.com/berkanyldrim/noobducky/server/internal/ratelimit"
	"github.com/berkanyldrim/noobducky/server/internal/store"
)

// Verifier checks the identity tokens of Google or Apple (oidc.Provider).
type Verifier interface {
	Verify(ctx context.Context, token string) (oidc.Identity, error)
}

/* ---- limits ---- */

// limits hold back scripts. Phones on one mobile network share an address, so
// they are generous for people.
type limits struct {
	any, send, enter *ratelimit.Limiter // by address
	guess            *ratelimit.Limiter // passwords for one account, from anywhere
	talk             *ratelimit.Limiter // chat and emotes of one player
}

func newLimits() limits {
	return limits{
		any:   ratelimit.New(ratelimit.Rule{Every: 20 * time.Millisecond, Burst: 200}),
		send:  ratelimit.New(ratelimit.Rule{Every: 30 * time.Second, Burst: 10}),
		enter: ratelimit.New(ratelimit.Rule{Every: 6 * time.Second, Burst: 10}),
		guess: ratelimit.New(ratelimit.Rule{Every: time.Minute, Burst: 10}),
		talk:  ratelimit.New(ratelimit.Rule{Every: 1500 * time.Millisecond, Burst: 4}),
	}
}

func slow(l *ratelimit.Limiter, next http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if allow(w, l, ratelimit.Key(ratelimit.ClientIP(r))) {
			next(w, r)
		}
	}
}

func allow(w http.ResponseWriter, l *ratelimit.Limiter, key string) bool {
	ok, wait := l.Allow(key)
	if !ok {
		w.Header().Set("Retry-After", strconv.Itoa(int(wait.Seconds())+1))
		reply(w, 429, failure{Error: "too_many"})
	}
	return ok
}

/* ---- what players type ---- */

// cleanEmail gives the one form an address is kept in, or "".
func cleanEmail(s string) string {
	s = strings.ToLower(strings.TrimSpace(s))
	a, err := netmail.ParseAddress(s)
	_, domain, _ := strings.Cut(s, "@")
	if err != nil || a.Address != s || len(s) > 254 || !strings.Contains(domain, ".") || strings.ContainsFunc(s, func(c rune) bool {
		return c > unicode.MaxASCII || c <= ' ' || strings.ContainsRune(`"<>(),;:\[]`, c)
	}) {
		return ""
	}
	return s
}

func goodPassword(p string) bool {
	return utf8.ValidString(p) && utf8.RuneCountInString(p) >= 8 && len(p) <= 256
}

// digits drops the spaces of a pasted code.
func digits(code string) string { return strings.Join(strings.Fields(code), "") }

/* ---- calls ---- */

func signedIn(w http.ResponseWriter, token string, err error) {
	if err != nil {
		fail(w, err, nil)
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	reply(w, 200, map[string]string{"token": token})
}

func bearer(r *http.Request) string {
	token, _ := strings.CutPrefix(r.Header.Get("Authorization"), "Bearer ")
	return token
}

// post sends a mail after the answer, so that neither its time nor its
// failure tells whether the address has an account.
func (s *server) post(m mail.Mail) {
	go func() {
		if err := s.Mail.Send(context.Background(), m); err != nil {
			slog.Error("mail not sent", "subject", m.Subject, "err", err)
		}
	}()
}

// code e-mails a code. The answer is the same whoever asks: only the mail
// itself says whether the address has an account.
func (s *server) code(w http.ResponseWriter, r *http.Request) {
	var q struct {
		Email   string        `json:"email"`
		Purpose store.Purpose `json:"purpose"`
	}
	if !read(w, r, &q) {
		return
	}
	email := cleanEmail(q.Email)
	switch {
	case s.Mail == nil:
		reply(w, 503, failure{Error: "no_mail"})
		return
	case email == "":
		reply(w, 422, failure{Error: "bad_email"})
		return
	case q.Purpose != store.SignUp && q.Purpose != store.Reset:
		reply(w, 422, failure{Error: "bad_request"})
		return
	}
	_, name, _, err := s.players.Account(r.Context(), email)
	known := err == nil
	if err != nil && !errors.Is(err, store.ErrNoPlayer) {
		fail(w, err, nil)
		return
	}
	code, err := s.players.IssueCode(r.Context(), email, q.Purpose)
	if err != nil {
		fail(w, err, nil)
		return
	}
	switch {
	case code == "": // one went out a moment ago
	case known && q.Purpose == store.Reset:
		s.post(mail.Reset(email, name, code, store.CodeLife))
	case known:
		s.post(mail.Known(email, name))
	case q.Purpose == store.SignUp:
		s.post(mail.SignUp(email, code, store.CodeLife))
	}
	w.WriteHeader(http.StatusNoContent)
}

func (s *server) register(w http.ResponseWriter, r *http.Request) {
	var q struct {
		Email, Code, Password, Username, Name string
	}
	if !read(w, r, &q) {
		return
	}
	name, ok := cleanName(q.Name)
	n := store.NewPlayer{Username: strings.TrimSpace(q.Username), Name: name}
	switch {
	case !n.Valid():
		reply(w, 422, failure{Error: "bad_username"})
	case !ok:
		reply(w, 422, failure{Error: "bad_name"})
	case !goodPassword(q.Password):
		reply(w, 422, failure{Error: "bad_password"})
	default:
		token, err := s.players.Register(r.Context(), cleanEmail(q.Email), digits(q.Code), q.Password, n)
		signedIn(w, token, err)
	}
}

func (s *server) reset(w http.ResponseWriter, r *http.Request) {
	var q struct{ Email, Code, Password string }
	if !read(w, r, &q) {
		return
	}
	if !goodPassword(q.Password) {
		reply(w, 422, failure{Error: "bad_password"})
		return
	}
	email := cleanEmail(q.Email)
	token, err := s.players.ResetPassword(r.Context(), email, digits(q.Code), q.Password)
	if err == nil && s.Mail != nil {
		if _, name, _, err := s.players.Account(r.Context(), email); err == nil {
			s.post(mail.PasswordChanged(email, name))
		}
	}
	signedIn(w, token, err)
}

// nobody is checked when there is no such account, so that it takes as long.
var nobody = sync.OnceValues(func() (string, error) { return auth.HashPassword("nobody") })

func (s *server) login(w http.ResponseWriter, r *http.Request) {
	var q struct{ Email, Password string }
	if !read(w, r, &q) {
		return
	}
	email := cleanEmail(q.Email)
	if email == "" || len(q.Password) > 256 {
		reply(w, 401, failure{Error: "bad_login"})
		return
	}
	if !allow(w, s.guess, email) {
		return
	}
	id, _, hash, err := s.players.Account(r.Context(), email)
	if err != nil && !errors.Is(err, store.ErrNoPlayer) {
		fail(w, err, nil)
		return
	}
	real := hash != "" // else unknown, or it signs in with Google or Apple
	if !real {
		if hash, err = nobody(); err != nil {
			fail(w, err, nil)
			return
		}
	}
	ok, err := auth.VerifyPassword(hash, q.Password)
	if err != nil {
		fail(w, err, nil)
		return
	}
	if !ok || !real {
		reply(w, 401, failure{Error: "bad_login"})
		return
	}
	token, err := s.players.OpenSession(r.Context(), id)
	signedIn(w, token, err)
}

// signIn takes the identity token that Google or Apple gave the app, and the
// nonce whose hash the app had them put in it: without the nonce, a token
// that leaked is worth nothing. A new player also sends names.
func (s *server) signIn(w http.ResponseWriter, r *http.Request) {
	var q struct {
		IDToken  string `json:"id_token"`
		Nonce    string `json:"nonce"`
		Username string `json:"username"`
		Name     string `json:"name"`
	}
	if !read(w, r, &q) {
		return
	}
	v := s.Providers[r.PathValue("provider")]
	if v == nil {
		reply(w, 404, failure{Error: "no_provider"})
		return
	}
	who, err := v.Verify(r.Context(), q.IDToken)
	if err == nil && (q.Nonce == "" || subtle.ConstantTimeCompare([]byte(who.Nonce), []byte(oidc.HashNonce(q.Nonce))) != 1) {
		err = oidc.ErrInvalid
	}
	if err != nil {
		fail(w, err, nil)
		return
	}
	n := store.NewPlayer{Username: strings.TrimSpace(q.Username)}
	if n.Username != "" {
		var ok bool
		if n.Name, ok = cleanName(q.Name); !ok {
			reply(w, 422, failure{Error: "bad_name"})
			return
		}
	}
	token, err := s.players.SignIn(r.Context(), r.PathValue("provider"), who, n)
	signedIn(w, token, err)
}

func (s *server) logout(w http.ResponseWriter, r *http.Request) {
	if err := s.players.CloseSession(r.Context(), bearer(r)); err != nil {
		fail(w, err, nil)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}
