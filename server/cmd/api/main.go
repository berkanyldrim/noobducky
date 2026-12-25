// Command api runs the game server.
//
//	ORDEK_SECRET     signs guest tokens (required, 16 characters or more)
//	ORDEK_ADDR       listen address, default :8080
//	ORDEK_COSMETICS  catalog file, default ../config/cosmetics.json
package main

import (
	"cmp"
	"context"
	"errors"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"github.com/berkanyldrim/noobducky/server/internal/api"
	"github.com/berkanyldrim/noobducky/server/internal/cosmetics"
	"github.com/berkanyldrim/noobducky/server/internal/match"
)

func main() {
	if err := run(); err != nil {
		slog.Error("server stopped", "err", err)
		os.Exit(1)
	}
}

func run() error {
	secret := os.Getenv("ORDEK_SECRET")
	if len(secret) < 16 {
		return errors.New("ORDEK_SECRET must have 16 characters or more")
	}
	raw, err := os.ReadFile(cmp.Or(os.Getenv("ORDEK_COSMETICS"), "../config/cosmetics.json"))
	if err != nil {
		return err
	}
	looks, err := cosmetics.Parse(raw)
	if err != nil {
		return err
	}
	srv := &http.Server{
		Addr:              cmp.Or(os.Getenv("ORDEK_ADDR"), ":8080"),
		Handler:           api.New(match.NewHub(), looks, []byte(secret)),
		ReadHeaderTimeout: 5 * time.Second,
		IdleTimeout:       2 * time.Minute,
	}
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	go func() {
		<-ctx.Done()
		srv.Close() // open streams never finish by themselves, so don't wait for them
	}()
	slog.Info("listening", "addr", srv.Addr)
	if err := srv.ListenAndServe(); !errors.Is(err, http.ErrServerClosed) {
		return err
	}
	return nil
}
