// Package store keeps the players in PostgreSQL.
package store

import (
	"context"
	"embed"
	"errors"
	"fmt"
	"io/fs"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/jackc/pgx/v5/stdlib"
	"github.com/pressly/goose/v3"

	"github.com/berkanyldrim/noobducky/server/internal/cosmetics"
	"github.com/berkanyldrim/noobducky/server/internal/league"
	"github.com/berkanyldrim/noobducky/server/internal/match"
)

var ErrNoPlayer = errors.New("store: no such player")

//go:embed migrations/*.sql
var migrations embed.FS

type Store struct{ db *pgxpool.Pool }

type Player struct {
	ID      string
	Name    string
	Loadout cosmetics.Loadout
	Owned   []cosmetics.Ref // beyond the starter items
	league.Standing
	Played int
	Won    int
}

// Open connects and brings the schema up to date.
func Open(ctx context.Context, url string) (*Store, error) {
	db, err := pgxpool.New(ctx, url)
	if err != nil {
		return nil, fmt.Errorf("store: %w", err)
	}
	if err := migrate(ctx, db); err != nil {
		db.Close()
		return nil, fmt.Errorf("store: migrations: %w", err)
	}
	return &Store{db}, nil
}

func (s *Store) Close() { s.db.Close() }

func migrate(ctx context.Context, db *pgxpool.Pool) error {
	conn := stdlib.OpenDBFromPool(db)
	defer conn.Close()
	dir, err := fs.Sub(migrations, "migrations")
	if err != nil {
		return err
	}
	p, err := goose.NewProvider(goose.DialectPostgres, conn, dir)
	if err != nil {
		return err
	}
	_, err = p.Up(ctx)
	return err
}

func (s *Store) Create(ctx context.Context, id, name string) error {
	_, err := s.db.Exec(ctx, `INSERT INTO players (id, name) VALUES ($1, $2)`, id, name)
	return err
}

func (s *Store) Player(ctx context.Context, id string) (Player, error) {
	p := Player{ID: id}
	err := s.db.QueryRow(ctx, `
		SELECT name, loadout, league, points, played, won,
		       (SELECT coalesce(jsonb_agg(jsonb_build_object('slot', slot, 'id', item_id) ORDER BY acquired_at), '[]')
		        FROM player_items WHERE player_id = p.id)
		FROM players p WHERE id = $1`, id).
		Scan(&p.Name, &p.Loadout, &p.League, &p.Points, &p.Played, &p.Won, &p.Owned)
	if errors.Is(err, pgx.ErrNoRows) {
		return p, ErrNoPlayer
	}
	return p, err
}

func (s *Store) Edit(ctx context.Context, id, name string, look cosmetics.Loadout) error {
	_, err := s.db.Exec(ctx, `UPDATE players SET name = $2, loadout = $3 WHERE id = $1`, id, name, look)
	return err
}

// Record saves a match between two people; it is the hub's match.Record. A
// ranked match moves both on the ladder.
func (s *Store) Record(m match.Mode, winner, loser string) (now [2]league.Rank, err error) {
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	err = pgx.BeginFunc(ctx, s.db, func(tx pgx.Tx) error {
		// One order for everybody, so that two matches ending at once cannot deadlock.
		if _, err := tx.Exec(ctx, `SELECT 1 FROM players WHERE id IN ($1, $2) ORDER BY id FOR UPDATE`, winner, loser); err != nil {
			return err
		}
		for i, id := range [2]string{winner, loser} {
			var st league.Standing
			won := i == 0
			if err := tx.QueryRow(ctx, `SELECT league, points FROM players WHERE id = $1`, id).Scan(&st.League, &st.Points); err != nil {
				return err
			}
			if m == match.Ranked {
				st = st.After(won)
			}
			now[i] = st.Rank()
			if _, err := tx.Exec(ctx, `
				UPDATE players SET league = $2, points = $3, played = played + 1, won = won + $4::bool::int
				WHERE id = $1`, id, st.League, st.Points, won); err != nil {
				return err
			}
		}
		return nil
	})
	return now, err
}
