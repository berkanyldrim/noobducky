package match

import (
	"errors"
	"slices"
	"unicode/utf8"

	"github.com/berkanyldrim/noobducky/server/internal/words"
)

const (
	maxText = 80 // characters
	maxTalk = 30 // lines kept
)

var (
	ErrText  = errors.New("nothing to say, or too much")
	ErrQuiet = errors.New("no chat in this match")
)

// Emotes are the pictures a player can send; the app has one for each.
var Emotes = []string{"hi", "laugh", "love", "wow", "cool", "sleepy", "cry", "angry"}

// Line is something a player said: text or an emote. Lines live in the room
// only: never in the database, unless the rival reports them, and not in logs.
type Line struct {
	N     int    `json:"n"` // from 1
	Seat  int    `json:"seat"`
	Text  string `json:"text,omitempty"`
	Emote string `json:"emote,omitempty"`
}

func (p Player) avoids(q Player) bool {
	return slices.Contains(p.Avoid, q.ID) || slices.Contains(q.Avoid, p.ID)
}

// suits reports whether a stranger may be put into this room with p.
func (r *Room) suits(p Player) bool {
	r.mu.Lock()
	defer r.mu.Unlock()
	return r.players[0].ID != p.ID && !r.players[0].avoids(p)
}

// chat reports whether text may be sent: between two people, during the match.
func (r *Room) chat() bool {
	return len(r.players) == 2 && r.phase != Finished && !r.quiet &&
		!slices.ContainsFunc(r.players, func(p Player) bool { return p.Bot != "" || p.Muted })
}

// Say sends a text or an emote to the rival. It leaves the match itself, its
// Seq and its clock alone.
func (r *Room) Say(playerID, text, emote string) error {
	r.mu.Lock()
	defer r.mu.Unlock()
	seat := r.seat(playerID)
	switch {
	case seat < 0:
		return ErrNotHere
	case len(r.players) < 2 || r.phase == Finished:
		return ErrStale
	case r.quiet || emote == "" && !r.chat():
		return ErrQuiet
	case emote != "":
		if text != "" || !slices.Contains(Emotes, emote) {
			return ErrText
		}
	default:
		if utf8.RuneCountInString(text) > maxText {
			return ErrText
		}
		if text = words.Clean(text); text == "" {
			return ErrText
		}
	}
	r.said++
	r.talk = append(r.talk, Line{r.said, seat, text, emote})
	if len(r.talk) > maxTalk {
		r.talk = slices.Delete(r.talk, 0, 1)
	}
	r.publish()
	return nil
}

// Rival is the person playing against playerID.
func (r *Room) Rival(playerID string) (Player, error) {
	r.mu.Lock()
	defer r.mu.Unlock()
	return r.rival(r.seat(playerID))
}

func (r *Room) rival(seat int) (Player, error) {
	if seat < 0 || len(r.players) < 2 || r.players[1-seat].Bot != "" {
		return Player{}, ErrNotHere
	}
	return r.players[1-seat], nil
}

// Hush ends all talk in the match, for a player who blocked the other. What
// was said can still be reported.
func (r *Room) Hush() {
	r.mu.Lock()
	defer r.mu.Unlock()
	r.quiet = true
	r.publish()
}

// Report gives the players, the seat of the one who reports, and what was
// written so far. It works once for each player, and only when the rival wrote
// something. After the match there is still a moment, until the room closes.
func (r *Room) Report(playerID string) (players []Player, seat int, talk []Line, err error) {
	r.mu.Lock()
	defer r.mu.Unlock()
	seat = r.seat(playerID)
	if _, err := r.rival(seat); err != nil {
		return nil, seat, nil, err
	}
	talk = slices.DeleteFunc(slices.Clone(r.talk), func(l Line) bool { return l.Text == "" })
	if r.told[seat] || !slices.ContainsFunc(talk, func(l Line) bool { return l.Seat != seat }) {
		return nil, seat, nil, ErrStale
	}
	r.told[seat] = true
	return slices.Clone(r.players), seat, talk, nil
}
