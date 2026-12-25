package cosmetics

import (
	"os"
	"testing"
)

func TestCatalog(t *testing.T) {
	raw, err := os.ReadFile("../../../config/cosmetics.json")
	if err != nil {
		t.Fatal(err)
	}
	c, err := Parse(raw)
	if err != nil {
		t.Fatal(err)
	}
	got, err := c.Dress(Loadout{"hat": "straw"}, nil)
	if err != nil || got["hat"] != "straw" || got["chicken"] != c.Default["chicken"] || c.Default["hat"] == "straw" {
		t.Fatalf("%v %v", got, err)
	}
	for _, bad := range []Loadout{{"hat": "crown"}, {"neck": "straw"}, {"cape": "none"}} {
		if _, err := c.Dress(bad, []Ref{{"hat", "crown"}}); err == nil {
			t.Errorf("%v was allowed", bad)
		}
	}
	if got["theme"] == "" || got["versus"] == "" {
		t.Errorf("no theme or VS background: %v", got)
	}
	if _, err := c.Dress(Loadout{"versus": "aurora"}, nil); err == nil {
		t.Error("took a VS background that is for sale")
	}
	if _, err := c.Dress(Loadout{"versus": "aurora", "theme": "night"}, []Ref{{"versus", "aurora"}}); err != nil {
		t.Error(err)
	}
	if it, err := c.ForSale(Ref{"color", "pink"}); err != nil || it.Currency != Crumbs || it.Price <= 0 {
		t.Error(it, err)
	}
	for _, ref := range []Ref{{"hat", "straw"}, {"hat", "nope"}} {
		if _, err := c.ForSale(ref); err == nil {
			t.Error(ref, "is for sale")
		}
	}
	c.Items = append(c.Items, Item{Ref: Ref{"hat", "crown"}})
	if _, err := c.Dress(Loadout{"hat": "crown"}, nil); err == nil {
		t.Error("wore an item without owning it")
	}
	if _, err := c.Dress(Loadout{"hat": "crown"}, []Ref{{"hat", "crown"}}); err != nil {
		t.Error(err)
	}
}
