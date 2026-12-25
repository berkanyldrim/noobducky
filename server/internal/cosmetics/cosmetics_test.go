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
	got, err := c.Dress(Loadout{"hat": "straw"})
	if err != nil || got["hat"] != "straw" || got["duck"] != c.Default["duck"] || c.Default["hat"] == "straw" {
		t.Fatalf("%v %v", got, err)
	}
	for _, bad := range []Loadout{{"hat": "crown"}, {"neck": "straw"}, {"cape": "none"}} {
		if _, err := c.Dress(bad); err == nil {
			t.Errorf("%v was allowed", bad)
		}
	}
}
