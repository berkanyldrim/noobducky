package league

import "testing"

func TestAfter(t *testing.T) {
	top := len(Leagues) - 1
	for _, c := range []struct {
		from Standing
		won  bool
		want Standing
	}{
		{Standing{1, 40}, true, Standing{1, 65}},
		{Standing{1, 75}, true, Standing{2, 0}},
		{Standing{1, 90}, true, Standing{2, 15}},
		{Standing{2, 5}, false, Standing{2, 0}},  // stops at 0 first
		{Standing{2, 0}, false, Standing{1, 90}}, // then drops
		{Standing{0, 0}, false, Standing{0, 0}},
		{Standing{top, 90}, true, Standing{top, 115}},
	} {
		if got := c.from.After(c.won); got != c.want {
			t.Errorf("%v won=%v: %v, want %v", c.from, c.won, got, c.want)
		}
	}
}
