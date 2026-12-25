// Package storetest gives tests a fresh, migrated database.
package storetest

import (
	"context"
	"crypto/rand"
	"net/url"
	"os"
	"strings"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/berkanyldrim/noobducky/server/internal/store"
)

// EnvURL is a PostgreSQL server where tests may create and drop databases.
// Without it they are skipped.
const EnvURL = "ORDEK_TEST_DATABASE_URL"

func New(t *testing.T) *store.Store {
	t.Helper()
	s, _ := NewURL(t)
	return s
}

// NewURL also gives the database's address, for a test that needs plain SQL.
func NewURL(t *testing.T) (*store.Store, string) {
	t.Helper()
	base := os.Getenv(EnvURL)
	if base == "" {
		t.Skipf("%s is not set", EnvURL)
	}
	name := "ordek_test_" + strings.ToLower(rand.Text())
	Exec(t, base, "CREATE DATABASE "+name)
	t.Cleanup(func() { Exec(t, base, "DROP DATABASE "+name+" WITH (FORCE)") })
	u, err := url.Parse(base)
	if err != nil {
		t.Fatal(err)
	}
	u.Path = "/" + name
	s, err := store.Open(context.Background(), u.String())
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(s.Close)
	s.Fresh = 0
	return s, u.String()
}

func Exec(t *testing.T, url, sql string, args ...any) {
	t.Helper()
	ctx := context.Background()
	conn, err := pgx.Connect(ctx, url)
	if err != nil {
		t.Fatal(err)
	}
	defer conn.Close(ctx)
	if _, err := conn.Exec(ctx, sql, args...); err != nil {
		t.Fatal(err)
	}
}
