package store

import (
	"context"
	"slices"
	"sort"
	"sync"
	"time"

	"github.com/jackc/pgx/v5"
)

// ladder answers how many players stand above a score. Counting them in the
// database for every call took seconds with 200,000 players and 2,000 at once.
type ladder struct {
	mu    sync.Mutex
	at    time.Time
	steps []step // best first
}

// step is a score that some players share.
type step struct{ league, points, won, count, above int }

func (a step) compare(b step) int { // the better one first
	return slices.Compare([]int{b.league, b.points, b.won}, []int{a.league, a.points, a.won})
}

// place is where p stands in the world. The others' scores are up to s.Fresh old.
func (s *Store) place(ctx context.Context, p Player) (int, error) {
	l := &s.ladder
	l.mu.Lock()
	defer l.mu.Unlock()
	if time.Since(l.at) >= s.Fresh {
		rows, _ := s.db.Query(ctx, `SELECT league, points, won, count(*) FROM players GROUP BY league, points, won`)
		steps, err := pgx.CollectRows(rows, func(row pgx.CollectableRow) (t step, err error) {
			err = row.Scan(&t.league, &t.points, &t.won, &t.count)
			return t, err
		})
		if err != nil {
			return 0, err
		}
		slices.SortFunc(steps, step.compare)
		above := 0
		for i := range steps {
			steps[i].above = above
			above += steps[i].count
		}
		l.steps, l.at = steps, time.Now()
	}
	me := step{league: p.League, points: p.Points, won: p.Won}
	i := sort.Search(len(l.steps), func(i int) bool { return l.steps[i].compare(me) >= 0 })
	if i == len(l.steps) { // below everybody
		if i == 0 {
			return 1, nil
		}
		return l.steps[i-1].above + l.steps[i-1].count + 1, nil
	}
	return l.steps[i].above + 1, nil
}
