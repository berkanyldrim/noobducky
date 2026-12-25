package ratelimit

import (
	"fmt"
	"net/http"
	"testing"
	"time"
)

func TestLimiter(t *testing.T) {
	now := time.Date(2026, 10, 20, 12, 0, 0, 0, time.UTC)
	l := New(Rule{Every: 10 * time.Second, Burst: 3})
	l.Now = func() time.Time { return now }

	for i := range 3 {
		if ok, _ := l.Allow("a"); !ok {
			t.Fatalf("use %d of the burst refused", i+1)
		}
	}
	ok, wait := l.Allow("a")
	if ok || wait != 10*time.Second {
		t.Fatalf("fourth use: ok = %v, wait = %v; want refused, 10s", ok, wait)
	}
	// Another address has its own allowance.
	if ok, _ := l.Allow("b"); !ok {
		t.Error("b refused for a's sake")
	}

	// One use comes back every 10 seconds.
	now = now.Add(10 * time.Second)
	if ok, _ := l.Allow("a"); !ok {
		t.Error("no use after 10s")
	}
	if ok, _ := l.Allow("a"); ok {
		t.Error("two uses after 10s")
	}
	// A long wait gives the burst back, no more.
	now = now.Add(time.Hour)
	for range 3 {
		if ok, _ := l.Allow("a"); !ok {
			t.Fatal("burst not back after an hour")
		}
	}
	if ok, _ := l.Allow("a"); ok {
		t.Error("more than the burst after an hour")
	}

	// Idle keys are forgotten.
	now = now.Add(time.Hour)
	l.Allow("c")
	if len(l.buckets) != 1 {
		t.Errorf("%d keys kept, want only c's", len(l.buckets))
	}
}

func TestClientIP(t *testing.T) {
	for _, tt := range []struct {
		name, remote, forwarded, want string
	}{
		{"direct", "203.0.113.9:5000", "", "203.0.113.9"},
		{"forged by a direct client", "203.0.113.9:5000", "1.2.3.4", "203.0.113.9"},
		{"behind the proxy", "172.18.0.5:44000", "198.51.100.7", "198.51.100.7"},
		{"the proxy's entry wins over the client's own", "172.18.0.5:44000", "6.6.6.6, 198.51.100.7", "198.51.100.7"},
		{"proxy without the header", "172.18.0.5:44000", "", "172.18.0.5"},
		{"garbage header", "127.0.0.1:1", "not an address", "127.0.0.1"},
	} {
		r := &http.Request{RemoteAddr: tt.remote, Header: http.Header{}}
		if tt.forwarded != "" {
			r.Header.Set("X-Forwarded-For", tt.forwarded)
		}
		if got := ClientIP(r); got != tt.want {
			t.Errorf("%s: ClientIP = %q, want %q", tt.name, got, tt.want)
		}
	}
}

func TestKey(t *testing.T) {
	for ip, want := range map[string]string{
		"198.51.100.7":         "198.51.100.7",
		"2001:db8:1:2:3:4:5:6": "2001:db8:1:2::/64",
		"2001:db8:1:2:ffff::1": "2001:db8:1:2::/64",
		"::ffff:198.51.100.7":  "::ffff:198.51.100.7",
		"not an address":       "not an address",
	} {
		if got := Key(ip); got != want {
			t.Errorf("Key(%q) = %q, want %q", ip, got, want)
		}
	}
}

func TestEvictKeepsSomeLimits(t *testing.T) {
	l := New(Rule{Every: time.Hour, Burst: 1})
	l.Allow("guesser")
	// A flood of new keys fills the limiter: it makes room without
	// forgetting everyone at once.
	for i := range maxKeys + 10 {
		l.Allow(fmt.Sprint("flood", i))
	}
	if n := len(l.buckets); n > maxKeys || n < maxKeys*8/10 {
		t.Fatalf("%d keys after the flood", n)
	}
}
