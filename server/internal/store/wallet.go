package store

import (
	"context"
	"errors"

	"github.com/jackc/pgx/v5"

	"github.com/berkanyldrim/noobducky/server/internal/cosmetics"
)

var ErrPoor = errors.New("store: not enough money")

// pay changes a balance and writes it down. The caller holds the player's row.
func pay(ctx context.Context, tx pgx.Tx, id, currency string, amount int, reason, source string) error {
	tag, err := tx.Exec(ctx, `
		UPDATE players SET crumbs = crumbs + CASE $2::text WHEN 'crumbs' THEN $3::int ELSE 0 END,
		                   pearls = pearls + CASE $2::text WHEN 'pearls' THEN $3::int ELSE 0 END
		WHERE id = $1 AND CASE $2::text WHEN 'crumbs' THEN crumbs ELSE pearls END + $3::int >= 0`, id, currency, amount)
	if err != nil {
		return err
	}
	if tag.RowsAffected() == 0 {
		return ErrPoor
	}
	_, err = tx.Exec(ctx, `INSERT INTO wallet_entries (player_id, currency, amount, reason, source) VALUES ($1, $2, $3, $4, $5)`,
		id, currency, amount, reason, source)
	return err
}

// earn pays a player for a match, up to the most a day may bring. It returns
// what was paid.
func (s *Store) earn(ctx context.Context, tx pgx.Tx, id, game string, amount int) (int, error) {
	var today int
	if err := tx.QueryRow(ctx, `
		SELECT coalesce(sum(amount), 0) FROM wallet_entries
		WHERE player_id = $1 AND created_at > now() - interval '1 day' AND reason = 'match'`, id).Scan(&today); err != nil {
		return 0, err
	}
	amount = min(amount, s.Earn.Day-today)
	if amount <= 0 {
		return 0, nil
	}
	return amount, pay(ctx, tx, id, cosmetics.Crumbs, amount, "match", game)
}

// Buy sells an item. Buying one again changes nothing and costs nothing, so a
// phone that missed the answer can ask again.
func (s *Store) Buy(ctx context.Context, id string, it cosmetics.Item) error {
	return pgx.BeginFunc(ctx, s.db, func(tx pgx.Tx) error {
		if _, err := tx.Exec(ctx, `SELECT 1 FROM players WHERE id = $1 FOR UPDATE`, id); err != nil {
			return err
		}
		tag, err := tx.Exec(ctx, `INSERT INTO player_items (player_id, slot, item_id) VALUES ($1, $2, $3) ON CONFLICT DO NOTHING`, id, it.Slot, it.ID)
		if err != nil || tag.RowsAffected() == 0 {
			return err
		}
		return pay(ctx, tx, id, it.Currency, -it.Price, "buy", it.Slot+"/"+it.ID)
	})
}
