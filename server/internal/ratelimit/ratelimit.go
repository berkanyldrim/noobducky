// Package ratelimit limits how often one address may do something, so
// that guessing passwords, making accounts by the thousand or flooding the
// server costs an attacker time. Limits are kept in memory, one process's
// worth: they reset when the server restarts, which is fine for what they
// are for.
package ratelimit

import (
	"net"
	"net/http"
	"strings"
	"sync"
	"time"
)

// Rule says how often something may be done: a burst of Burst at once, and
// then one more every Every.
type Rule struct {
	Every time.Duration
	Burst int
}

// Limiter keeps a Rule for each key, such as an address.
type Limiter struct {
	rule Rule
	// Now returns the time; tests replace it.
	Now func() time.Time

	mu        sync.Mutex
	buckets   map[string]*bucket
	lastSweep time.Time
}

type bucket struct {
	tokens float64
	at     time.Time
}

// maxKeys bounds the memory a flood of different addresses can take.
const maxKeys = 200_000

// New returns a Limiter for the rule.
func New(rule Rule) *Limiter {
	if rule.Every <= 0 || rule.Burst < 1 {
		panic("ratelimit: a rule needs a positive interval and burst")
	}
	return &Limiter{rule: rule, Now: time.Now, buckets: map[string]*bucket{}}
}

// refill returns the bucket of key brought up to now.
func (l *Limiter) refill(key string, now time.Time) *bucket {
	b := l.buckets[key]
	if b == nil {
		if len(l.buckets) >= maxKeys {
			l.evict(now)
		}
		b = &bucket{tokens: float64(l.rule.Burst), at: now}
		l.buckets[key] = b
		return b
	}
	b.tokens = min(float64(l.rule.Burst), b.tokens+float64(now.Sub(b.at))/float64(l.rule.Every))
	b.at = now
	return b
}

// sweep forgets keys that are back to a full bucket, once a minute.
func (l *Limiter) sweep(now time.Time) {
	if now.Sub(l.lastSweep) < time.Minute {
		return
	}
	l.forgetFull(now)
}

// evict makes room for a key when the limiter holds maxKeys: it forgets the
// full buckets, and if that is not enough a tenth of the others, at random,
// so that a flood of new keys never wipes the limits of those it is about.
func (l *Limiter) evict(now time.Time) {
	l.forgetFull(now)
	for key := range l.buckets {
		if len(l.buckets) < maxKeys*9/10 {
			break
		}
		delete(l.buckets, key)
	}
}

func (l *Limiter) forgetFull(now time.Time) {
	l.lastSweep = now
	for key, b := range l.buckets {
		if b.tokens+float64(now.Sub(b.at))/float64(l.rule.Every) >= float64(l.rule.Burst) {
			delete(l.buckets, key)
		}
	}
}

// Allow takes one use of key's allowance. It reports whether there was one;
// if not, retryAfter is how long until there is.
func (l *Limiter) Allow(key string) (ok bool, retryAfter time.Duration) {
	l.mu.Lock()
	defer l.mu.Unlock()
	now := l.Now()
	l.sweep(now)
	b := l.refill(key, now)
	if b.tokens >= 1 {
		b.tokens--
		return true, 0
	}
	return false, time.Duration((1 - b.tokens) * float64(l.rule.Every))
}

// Key is the key of an address in a Limiter: an IPv4 address itself, and
// an IPv6 address by its /64, the network a single subscriber is given,
// so that an attacker cannot take a fresh key for every address of theirs.
func Key(ip string) string {
	addr := net.ParseIP(ip)
	if addr == nil || addr.To4() != nil {
		return ip
	}
	return addr.Mask(net.CIDRMask(64, 128)).String() + "/64"
}

// ClientIP is the address a request comes from. Behind the proxy that
// terminates HTTPS (a loopback or private peer address), it is the last
// address the proxy put in X-Forwarded-For; otherwise the peer's own, which
// nobody can forge.
func ClientIP(r *http.Request) string {
	host, _, err := net.SplitHostPort(r.RemoteAddr)
	if err != nil {
		host = r.RemoteAddr
	}
	peer := net.ParseIP(host)
	if peer != nil && (peer.IsLoopback() || peer.IsPrivate()) {
		if forwarded := r.Header.Get("X-Forwarded-For"); forwarded != "" {
			parts := strings.Split(forwarded, ",")
			if ip := strings.TrimSpace(parts[len(parts)-1]); net.ParseIP(ip) != nil {
				return ip
			}
		}
	}
	return host
}
