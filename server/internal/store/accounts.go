package store

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"errors"
	"fmt"
	"math/big"
	"regexp"
	"slices"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"

	"github.com/berkanyldrim/noobducky/server/internal/auth"
	"github.com/berkanyldrim/noobducky/server/internal/oidc"
	"github.com/berkanyldrim/noobducky/server/internal/words"
)

var (
	ErrCode     = errors.New("store: wrong or expired code")
	ErrUsername = errors.New("store: username is not allowed")
	ErrTaken    = errors.New("store: username is taken")
	ErrSignUp   = errors.New("store: a new account needs a username")
)

// Purpose is what an e-mailed code is for.
type Purpose string

const (
	SignUp Purpose = "signup"
	Reset  Purpose = "reset"
)

// With eight digits, a guesser gets 25 tries a day against an address.
const (
	CodeLife     = 30 * time.Minute
	codeTries    = 5
	codeCooldown = time.Minute
	codeSends    = 5                   // a day
	sessionLife  = 60 * 24 * time.Hour // without use
)

// NewPlayer is what a player chooses when signing up.
type NewPlayer struct {
	Username string // the chicken's name, one of a kind
	Name     string // of the profile
}

var (
	usernameRule = regexp.MustCompile(`^[A-Za-z0-9_çğıöşüÇĞİÖŞÜ]{3,16}$`)
	unmark       = strings.NewReplacer("ç", "c", "Ç", "c", "ğ", "g", "Ğ", "g", "ı", "i", "İ", "i", "ö", "o", "Ö", "o", "ş", "s", "Ş", "s", "ü", "u", "Ü", "u")
	reserved     = []string{"bot", "admin", "destek", "noobducky", "noob_ducky"}
)

// usernameKey is equal for names that look alike, so nobody can pass for
// another. It is empty for a name that is not allowed.
func usernameKey(name string) string {
	key := strings.ToLower(unmark.Replace(name))
	if !usernameRule.MatchString(name) || slices.Contains(reserved, key) {
		return ""
	}
	return key
}

func (n NewPlayer) Valid() bool { return usernameKey(n.Username) != "" && !words.Rude(n.Username) }

func hashCode(email string, p Purpose, code string) []byte {
	sum := sha256.Sum256([]byte(string(p) + ":" + email + ":" + code))
	return sum[:]
}

// IssueCode makes a code for an address, to be sent to it. It is empty when
// one went out a moment ago, or enough of them today.
func (s *Store) IssueCode(ctx context.Context, email string, p Purpose) (string, error) {
	if _, err := s.db.Exec(ctx, `DELETE FROM email_codes WHERE first_sent < now() - interval '1 day' AND sent_at < now() - $1::interval`, CodeLife); err != nil {
		return "", err
	}
	n, err := rand.Int(rand.Reader, big.NewInt(100_000_000))
	if err != nil {
		return "", err
	}
	code := fmt.Sprintf("%08d", n)
	tag, err := s.db.Exec(ctx, `
		INSERT INTO email_codes AS c (email, purpose, code_hash) VALUES ($1, $2, $3)
		ON CONFLICT (email, purpose) DO UPDATE SET code_hash = $3, sent_at = now(), tries = 0,
			sends = CASE WHEN c.first_sent < now() - interval '1 day' THEN 1 ELSE c.sends + 1 END,
			first_sent = CASE WHEN c.first_sent < now() - interval '1 day' THEN now() ELSE c.first_sent END
		WHERE c.sent_at < now() - $4::interval AND (c.sends < $5 OR c.first_sent < now() - interval '1 day')`,
		email, p, hashCode(email, p, code), codeCooldown, codeSends)
	if err != nil || tag.RowsAffected() == 0 {
		return "", err
	}
	return code, nil
}

// useCode runs then in a transaction that spends the code. A wrong code
// counts as a try; a right one is kept if then fails.
func (s *Store) useCode(ctx context.Context, email string, p Purpose, code string, then func(pgx.Tx) error) error {
	wrong := false
	err := pgx.BeginFunc(ctx, s.db, func(tx pgx.Tx) error {
		var want []byte
		err := tx.QueryRow(ctx, `
			UPDATE email_codes SET tries = tries + 1
			WHERE email = $1 AND purpose = $2 AND tries < $3 AND sent_at > now() - $4::interval
			RETURNING code_hash`, email, p, codeTries, CodeLife).Scan(&want)
		if errors.Is(err, pgx.ErrNoRows) || err == nil && subtle.ConstantTimeCompare(want, hashCode(email, p, code)) != 1 {
			wrong = true
			return nil // commits the try
		}
		if err != nil {
			return err
		}
		// Spent, but the row stays: it holds the day's count of sends.
		if _, err := tx.Exec(ctx, `UPDATE email_codes SET tries = $3 WHERE email = $1 AND purpose = $2`, email, p, codeTries); err != nil {
			return err
		}
		return then(tx)
	})
	if err == nil && wrong {
		return ErrCode
	}
	return err
}

// Register opens an account for the address the code was sent to.
func (s *Store) Register(ctx context.Context, email, code, password string, n NewPlayer) (token string, err error) {
	hash, err := auth.HashPassword(password) // slow, so not while holding the database
	if err != nil {
		return "", err
	}
	err = s.useCode(ctx, email, SignUp, code, func(tx pgx.Tx) error {
		id, err := create(ctx, tx, n, &email, &hash)
		if conflict(err) == "email_taken" {
			return ErrCode // opened with Google or Apple since the code was sent
		}
		if err == nil {
			token, err = openSession(ctx, tx, id)
		}
		return err
	})
	return token, err
}

// ResetPassword sets a new password with a code, and signs every device out.
func (s *Store) ResetPassword(ctx context.Context, email, code, password string) (token string, err error) {
	hash, err := auth.HashPassword(password) // slow, so not while holding the database
	if err != nil {
		return "", err
	}
	err = s.useCode(ctx, email, Reset, code, func(tx pgx.Tx) error {
		var id string
		err := tx.QueryRow(ctx, `UPDATE players SET password_hash = $2 WHERE email = $1 RETURNING id`, email, hash).Scan(&id)
		if errors.Is(err, pgx.ErrNoRows) {
			return ErrCode
		}
		if err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `DELETE FROM sessions WHERE player_id = $1`, id); err != nil {
			return err
		}
		token, err = openSession(ctx, tx, id)
		return err
	})
	return token, err
}

// Account finds an account by address. The hash is empty when it has no password.
func (s *Store) Account(ctx context.Context, email string) (id, name, hash string, err error) {
	err = s.db.QueryRow(ctx, `SELECT id, name, coalesce(password_hash, '') FROM players WHERE email = $1`, email).Scan(&id, &name, &hash)
	if errors.Is(err, pgx.ErrNoRows) {
		err = ErrNoPlayer
	}
	return id, name, hash, err
}

// SignIn opens a session for a checked Google or Apple account: the player it
// belongs to, else the one with its address, else a new one.
func (s *Store) SignIn(ctx context.Context, provider string, who oidc.Identity, n NewPlayer) (token string, err error) {
	for range 2 { // the same new account signing in twice at once: the loser finds the winner's
		err = pgx.BeginFunc(ctx, s.db, func(tx pgx.Tx) error {
			id, err := owner(ctx, tx, provider, who, n)
			if err == nil {
				token, err = openSession(ctx, tx, id)
			}
			return err
		})
		if conflict(err) == "" {
			break
		}
	}
	return token, err
}

func owner(ctx context.Context, tx pgx.Tx, provider string, who oidc.Identity, n NewPlayer) (id string, err error) {
	err = tx.QueryRow(ctx, `SELECT player_id FROM identities WHERE provider = $1 AND subject = $2`, provider, who.Subject).Scan(&id)
	if !errors.Is(err, pgx.ErrNoRows) {
		return id, err
	}
	var email *string // only an address the provider vouches for: it opens the account that has it
	if who.EmailVerified && who.Email != "" {
		email = &who.Email
	}
	err = tx.QueryRow(ctx, `SELECT id FROM players WHERE email = $1`, email).Scan(&id)
	if errors.Is(err, pgx.ErrNoRows) {
		if n.Username == "" {
			return "", ErrSignUp
		}
		id, err = create(ctx, tx, n, email, nil)
	}
	if err != nil {
		return "", err
	}
	_, err = tx.Exec(ctx, `INSERT INTO identities (provider, subject, player_id) VALUES ($1, $2, $3)`, provider, who.Subject, id)
	return id, err
}

func create(ctx context.Context, tx pgx.Tx, n NewPlayer, email, hash *string) (string, error) {
	key := usernameKey(n.Username)
	if !n.Valid() {
		return "", ErrUsername
	}
	id := rand.Text()
	_, err := tx.Exec(ctx, `INSERT INTO players (id, username, username_key, name, email, password_hash) VALUES ($1, $2, $3, $4, $5, $6)`,
		id, n.Username, key, n.Name, email, hash)
	if conflict(err) == "username_taken" {
		return "", ErrTaken
	}
	return id, err
}

// conflict names the unique constraint that err broke, if any.
func conflict(err error) string {
	var pg *pgconn.PgError
	if errors.As(err, &pg) && pg.Code == "23505" {
		return pg.ConstraintName
	}
	return ""
}

/* ---- sessions ---- */

// OpenSession signs a device in. Only the token's hash is kept, so a leaked
// database opens no account.
func (s *Store) OpenSession(ctx context.Context, player string) (token string, err error) {
	err = pgx.BeginFunc(ctx, s.db, func(tx pgx.Tx) error {
		token, err = openSession(ctx, tx, player)
		return err
	})
	return token, err
}

func openSession(ctx context.Context, tx pgx.Tx, player string) (string, error) {
	if _, err := tx.Exec(ctx, `DELETE FROM sessions WHERE player_id = $1 AND used_at < now() - $2::interval`, player, sessionLife); err != nil {
		return "", err
	}
	token, hash, err := auth.NewToken()
	if err != nil {
		return "", err
	}
	_, err = tx.Exec(ctx, `INSERT INTO sessions (token_hash, player_id) VALUES ($1, $2)`, hash, player)
	return token, err
}

// Session returns whose token it is, or ErrNoPlayer.
func (s *Store) Session(ctx context.Context, token string) (player string, err error) {
	var stale bool
	hash := auth.HashToken(token)
	err = s.db.QueryRow(ctx, `
		SELECT player_id, used_at < now() - interval '1 day' FROM sessions
		WHERE token_hash = $1 AND used_at > now() - $2::interval`, hash, sessionLife).Scan(&player, &stale)
	if errors.Is(err, pgx.ErrNoRows) {
		return "", ErrNoPlayer
	}
	if err == nil && stale {
		_, err = s.db.Exec(ctx, `UPDATE sessions SET used_at = now() WHERE token_hash = $1`, hash)
	}
	return player, err
}

func (s *Store) CloseSession(ctx context.Context, token string) error {
	_, err := s.db.Exec(ctx, `DELETE FROM sessions WHERE token_hash = $1`, auth.HashToken(token))
	return err
}
