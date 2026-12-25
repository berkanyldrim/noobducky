// Package cosmetics reads the catalog of what a chicken can wear. Items only
// change looks: nothing here may affect the rules.
package cosmetics

import (
	"encoding/json"
	"errors"
	"fmt"
	"maps"
	"slices"
)

var (
	ErrLoadout    = errors.New("cosmetics: item not available")
	ErrNotForSale = errors.New("cosmetics: item is not for sale")
)

// Currencies: crumbs are earned by playing, pearls are sold for real money.
const (
	Crumbs = "crumbs"
	Pearls = "pearls"
)

// Loadout is one item id per slot.
type Loadout map[string]string

// Ref names an item.
type Ref struct {
	Slot string `json:"slot"`
	ID   string `json:"id"`
}

type Item struct {
	Ref
	Starter  bool   `json:"starter"` // everyone owns it; the others have a price
	Price    int    `json:"price"`
	Currency string `json:"currency"`
}

// Earn is what a match brings in crumbs. Who gives up gets nothing.
type Earn struct {
	Win  int `json:"win"`
	Loss int `json:"loss"`
	Day  int `json:"day"` // the most in 24 hours
}

type Catalog struct {
	Slots   []string `json:"slots"`
	Default Loadout  `json:"default"`
	Items   []Item   `json:"items"`
	Earn    Earn     `json:"earn"`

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
		if it.Starter != (it.Price == 0) || !it.Starter && (it.Price < 0 || it.Currency != Crumbs && it.Currency != Pearls) {
			return nil, fmt.Errorf("cosmetics: bad price of %v", it.Ref)
		}
	}
	for _, s := range c.Slots {
		if c.Default[s] == "" {
			return nil, fmt.Errorf("cosmetics: slot %q has no default", s)
		}
	}
	if e := c.Earn; e.Loss < 0 || e.Win < e.Loss || e.Day < e.Win {
		return nil, fmt.Errorf("cosmetics: bad earnings %+v", e)
	}
	if _, err := c.Dress(c.Default, nil); err != nil {
		return nil, fmt.Errorf("cosmetics: default loadout: %w", err)
	}
	return c, nil
}

func (c *Catalog) find(ref Ref) (Item, bool) {
	i := slices.IndexFunc(c.Items, func(it Item) bool { return it.Ref == ref })
	if i < 0 {
		return Item{}, false
	}
	return c.Items[i], true
}

// ForSale finds an item that has a price.
func (c *Catalog) ForSale(ref Ref) (Item, error) {
	it, ok := c.find(ref)
	if !ok || it.Starter {
		return it, ErrNotForSale
	}
	return it, nil
}

// Dress checks a player's choice and fills the slots it leaves out. Only
// starter items and those in owned can be worn.
func (c *Catalog) Dress(want Loadout, owned []Ref) (Loadout, error) {
	out := maps.Clone(c.Default)
	for slot, id := range want {
		ref := Ref{slot, id}
		it, ok := c.find(ref)
		if !ok || !it.Starter && !slices.Contains(owned, ref) {
			return nil, fmt.Errorf("%w: %.40q in %.40q", ErrLoadout, id, slot)
		}
		out[slot] = id
	}
	return out, nil
}
