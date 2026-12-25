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
	if err != nil || got["hat"] != "straw" || got["duck"] != c.Default["duck"] || c.Default["hat"] == "straw" {
		t.Fatalf("%v %v", got, err)
	}
	for _, bad := range []Loadout{{"hat": "crown"}, {"neck": "straw"}, {"cape": "none"}} {
		if _, err := c.Dress(bad, []Ref{{"hat", "crown"}}); err == nil {
			t.Errorf("%v was allowed", bad)
		}
	}
	c.Items = append(c.Items, item{Ref{"hat", "crown"}, false})
	if _, err := c.Dress(Loadout{"hat": "crown"}, nil); err == nil {
		t.Error("wore an item without owning it")
	}
	if _, err := c.Dress(Loadout{"hat": "crown"}, []Ref{{"hat", "crown"}}); err != nil {
		t.Error(err)
	}
}
