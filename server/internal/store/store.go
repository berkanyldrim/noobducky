// Package store keeps the players in PostgreSQL.
package store

import (
	"context"
	"crypto/rand"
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

type Store struct {
	db     *pgxpool.Pool
	ladder ladder
	Earn   cosmetics.Earn // what matches pay
	Fresh  time.Duration  // how old the others' scores may be in a player's place
}

type Player struct {
	ID       string
	Username string // the chicken's name
	Name     string // the profile's
	Loadout  cosmetics.Loadout
	Owned    []cosmetics.Ref // beyond the starter items
	league.Standing
	Played int
	Won    int
	Place  int // among everybody, from 1; equals share it
	Crumbs int
	Pearls int
	Muted  bool
	Avoid  []string // ids of the players they blocked, and who blocked them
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
	return &Store{db: db, Fresh: 10 * time.Second}, nil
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

func (s *Store) Player(ctx context.Context, id string) (Player, error) {
	p := Player{ID: id}
	err := s.db.QueryRow(ctx, `
		SELECT username, name, loadout, league, points, played, won, crumbs, pearls, muted,
		       ARRAY(SELECT blocked_id FROM blocks WHERE player_id = p.id UNION SELECT player_id FROM blocks WHERE blocked_id = p.id),
		       (SELECT coalesce(jsonb_agg(jsonb_build_object('slot', slot, 'id', item_id) ORDER BY acquired_at), '[]')
		        FROM player_items WHERE player_id = p.id)
		FROM players p WHERE id = $1`, id).
		Scan(&p.Username, &p.Name, &p.Loadout, &p.League, &p.Points, &p.Played, &p.Won, &p.Crumbs, &p.Pearls, &p.Muted, &p.Avoid, &p.Owned)
	if errors.Is(err, pgx.ErrNoRows) {
		return p, ErrNoPlayer
	}
	if err == nil {
		p.Place, err = s.place(ctx, p)
	}
	return p, err
}

// Top lists the best n players who have played, best first.
func (s *Store) Top(ctx context.Context, n int) ([]Player, error) {
	rows, _ := s.db.Query(ctx, `
		SELECT id, username, name, loadout, league, points, played, won, rank() OVER (ORDER BY league DESC, points DESC, won DESC)
		FROM players WHERE played > 0
		ORDER BY league DESC, points DESC, won DESC, created_at LIMIT $1`, n)
	return pgx.CollectRows(rows, func(row pgx.CollectableRow) (p Player, err error) {
		err = row.Scan(&p.ID, &p.Username, &p.Name, &p.Loadout, &p.League, &p.Points, &p.Played, &p.Won, &p.Place)
		return p, err
	})
}

func (s *Store) Edit(ctx context.Context, id, name string, look cosmetics.Loadout) error {
	_, err := s.db.Exec(ctx, `UPDATE players SET name = $2, loadout = $3 WHERE id = $1`, id, name, look)
	return err
}

// Record saves a finished match and pays for it; it is the hub's match.Record.
// A ranked match moves both on the ladder. One against a bot only pays.
func (s *Store) Record(m match.Mode, winner, loser string, forfeit bool) (out [2]match.Outcome, err error) {
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	game := rand.Text()
	err = pgx.BeginFunc(ctx, s.db, func(tx pgx.Tx) error {
		// One order for everybody, so that two matches ending at once cannot deadlock.
		if _, err := tx.Exec(ctx, `SELECT 1 FROM players WHERE id IN ($1, $2) ORDER BY id FOR UPDATE`, winner, loser); err != nil {
			return err
		}
		for i, id := range [2]string{winner, loser} {
			if id == "" { // a bot
				continue
			}
			won, pays := i == 0, s.Earn.Win
			if !won {
				pays = s.Earn.Loss
			}
			if winner != "" && loser != "" {
				var st league.Standing
				if err := tx.QueryRow(ctx, `SELECT league, points FROM players WHERE id = $1`, id).Scan(&st.League, &st.Points); err != nil {
					return err
				}
				if m == match.Ranked {
					st = st.After(won)
				}
				out[i].Rank = st.Rank()
				if _, err := tx.Exec(ctx, `
					UPDATE players SET league = $2, points = $3, played = played + 1, won = won + $4::bool::int
					WHERE id = $1`, id, st.League, st.Points, won); err != nil {
					return err
				}
			}
			if !won && forfeit {
				continue
			}
			var err error
			if out[i].Earned, err = s.earn(ctx, tx, id, game, pays); err != nil {
				return err
			}
		}
		return nil
	})
	return out, err
}
