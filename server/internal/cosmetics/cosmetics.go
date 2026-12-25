// Package cosmetics reads the catalog of what a duck can wear. Items only
// change looks: nothing here may affect the rules.
package cosmetics

import (
	"encoding/json"
	"errors"
	"fmt"
	"maps"
	"slices"
)

var ErrLoadout = errors.New("cosmetics: item not available")

// Loadout is one item id per slot.
type Loadout map[string]string

type item struct {
	ID      string `json:"id"`
	Slot    string `json:"slot"`
	Starter bool   `json:"starter"` // everyone owns it
}

type Catalog struct {
	Slots   []string `json:"slots"`
	Default Loadout  `json:"default"`
	Items   []item   `json:"items"`

	Raw json.RawMessage `json:"-"` // served to clients as is
}

func Parse(raw []byte) (*Catalog, error) {
	c := &Catalog{Raw: raw}
	if err := json.Unmarshal(raw, c); err != nil {
		return nil, fmt.Errorf("cosmetics: %w", err)
	}
	seen := map[[2]string]bool{}
	for _, it := range c.Items {
		k := [2]string{it.Slot, it.ID}
		if it.ID == "" || !slices.Contains(c.Slots, it.Slot) || seen[k] {
			return nil, fmt.Errorf("cosmetics: bad or repeated item %v", k)
		}
		seen[k] = true
	}
	for _, s := range c.Slots {
		if c.Default[s] == "" {
			return nil, fmt.Errorf("cosmetics: slot %q has no default", s)
		}
	}
	if _, err := c.Dress(c.Default); err != nil {
		return nil, fmt.Errorf("cosmetics: default loadout: %w", err)
	}
	return c, nil
}

// Dress checks a player's choice and fills the slots it leaves out.
// shortcut: only starter items can be worn, check ownership once the store exists.
func (c *Catalog) Dress(want Loadout) (Loadout, error) {
	out := maps.Clone(c.Default)
	for slot, id := range want {
		if !slices.Contains(c.Items, item{ID: id, Slot: slot, Starter: true}) {
			return nil, fmt.Errorf("%w: %.40q in %.40q", ErrLoadout, id, slot)
		}
		out[slot] = id
	}
	return out, nil
}
