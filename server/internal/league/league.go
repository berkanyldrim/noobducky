// Package league holds the rules of the ranked ladder. It does no I/O.
package league

// ID names a league; clients translate it.
type ID string

// Leagues from the lowest to the highest.
var Leagues = []ID{"bronze", "silver", "gold", "platinum", "diamond"}

const (
	Goal     = 100 // points that lift a player to the next league
	win      = 25
	loss     = 20
	fallback = 90 // points a player lands on when dropping a league
)

// Standing is a player's place on the ladder. League indexes Leagues.
type Standing struct {
	League int
	Points int
}

// After is the standing one ranked match later. Extra points carry over a
// promotion. A loss stops at 0 first; only a loss at 0 drops a league.
func (s Standing) After(won bool) Standing {
	top := s.League == len(Leagues)-1
	switch {
	case won:
		s.Points += win
		if s.Points >= Goal && !top {
			return Standing{s.League + 1, s.Points - Goal}
		}
	case s.Points > 0:
		s.Points = max(0, s.Points-loss)
	case s.League > 0:
		return Standing{s.League - 1, fallback}
	}
	return s
}

// Rank is a standing as clients see it.
type Rank struct {
	League ID  `json:"league"`
	Points int `json:"points"`
	Goal   int `json:"goal,omitempty"` // none in the highest league
}

func (s Standing) Rank() Rank {
	r := Rank{League: Leagues[s.League], Points: s.Points}
	if s.League < len(Leagues)-1 {
		r.Goal = Goal
	}
	return r
}
