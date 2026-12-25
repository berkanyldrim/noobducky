package store

import (
	"context"
	"errors"

	"github.com/jackc/pgx/v5"
)

var ErrMismatch = errors.New("store: that is not the chicken's name")

// Said is one line of a reported chat.
type Said struct {
	By   string `json:"by"` // username
	Text string `json:"text"`
}

// Block keeps two players apart: no match finds them both, and they cannot
// chat when they meet in a friend's room.
func (s *Store) Block(ctx context.Context, id, other string) error {
	_, err := s.db.Exec(ctx, `INSERT INTO blocks (player_id, blocked_id) VALUES ($1, $2) ON CONFLICT DO NOTHING`, id, other)
	return err
}

func (s *Store) Unblock(ctx context.Context, id, username string) error {
	_, err := s.db.Exec(ctx, `DELETE FROM blocks WHERE player_id = $1 AND blocked_id = (SELECT id FROM players WHERE username_key = $2)`, id, usernameKey(username))
	return err
}

// Blocked lists the usernames a player has blocked, the newest first.
func (s *Store) Blocked(ctx context.Context, id string) ([]string, error) {
	rows, _ := s.db.Query(ctx, `
		SELECT p.username FROM blocks b JOIN players p ON p.id = b.blocked_id
		WHERE b.player_id = $1 ORDER BY b.created_at DESC`, id)
	return pgx.CollectRows(rows, pgx.RowTo[string])
}

// Report keeps the chat for the operator to judge, for 90 days.
func (s *Store) Report(ctx context.Context, id, other string, talk []Said) (report int64, err error) {
	if _, err := s.db.Exec(ctx, `DELETE FROM reports WHERE created_at < now() - interval '90 days'`); err != nil {
		return 0, err
	}
	err = s.db.QueryRow(ctx, `INSERT INTO reports (reporter_id, reported_id, talk) VALUES ($1, $2, $3) RETURNING id`, id, other, talk).Scan(&report)
	return report, err
}

// Delete removes an account and everything that belongs to it. The username
// must be typed again, so that no slip deletes one. email is empty without one.
func (s *Store) Delete(ctx context.Context, id, username string) (email string, err error) {
	err = pgx.BeginFunc(ctx, s.db, func(tx pgx.Tx) error {
		err := tx.QueryRow(ctx, `DELETE FROM players WHERE id = $1 AND username_key = $2 RETURNING coalesce(email, '')`, id, usernameKey(username)).Scan(&email)
		if errors.Is(err, pgx.ErrNoRows) {
			return ErrMismatch
		}
		if err == nil {
			_, err = tx.Exec(ctx, `DELETE FROM email_codes WHERE email = $1`, email)
		}
		return err
	})
	return email, err
}
