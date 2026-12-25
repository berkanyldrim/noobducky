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

// Ref names an item.
type Ref struct {
	Slot string `json:"slot"`
	ID   string `json:"id"`
}

type item struct {
	Ref
	Starter bool `json:"starter"` // everyone owns it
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
	seen := map[Ref]bool{}
	for _, it := range c.Items {
		if it.ID == "" || !slices.Contains(c.Slots, it.Slot) || seen[it.Ref] {
			return nil, fmt.Errorf("cosmetics: bad or repeated item %v", it.Ref)
		}
		seen[it.Ref] = true
	}
	for _, s := range c.Slots {
		if c.Default[s] == "" {
			return nil, fmt.Errorf("cosmetics: slot %q has no default", s)
		}
	}
	if _, err := c.Dress(c.Default, nil); err != nil {
		return nil, fmt.Errorf("cosmetics: default loadout: %w", err)
	}
	return c, nil
}

// Dress checks a player's choice and fills the slots it leaves out. Only
// starter items and those in owned can be worn.
func (c *Catalog) Dress(want Loadout, owned []Ref) (Loadout, error) {
	out := maps.Clone(c.Default)
	for slot, id := range want {
		ref := Ref{slot, id}
		if !slices.Contains(c.Items, item{ref, true}) && !(slices.Contains(c.Items, item{ref, false}) && slices.Contains(owned, ref)) {
			return nil, fmt.Errorf("%w: %.40q in %.40q", ErrLoadout, id, slot)
		}
		out[slot] = id
	}
	return out, nil
}
