// Command api runs the game server.
//
//	ORDEK_DATABASE_URL  PostgreSQL (required); its schema is updated at the start
//	ORDEK_ADDR          listen address, default :8080
//	ORDEK_COSMETICS     catalog file, default ../config/cosmetics.json
//
// Without these the server runs, but lacks what they are for:
//
//	ORDEK_SMTP_ADDR     mail server, host:port, for sign-up and new passwords
//	ORDEK_SMTP_FROM     sender, "Noob Ducky <no-reply@example.com>"
//	ORDEK_SMTP_USER, ORDEK_SMTP_PASSWORD
//	ORDEK_REPORTS_TO    address that is told when a player reports a chat
//	ORDEK_GOOGLE_CLIENT_IDS, ORDEK_APPLE_CLIENT_IDS
//	                    apps whose sign-ins are taken, comma-separated
//	ORDEK_ANDROID_CERTS SHA-256 fingerprints of the Android signing keys,
//	                    comma-separated: invite links then open the app
//	ORDEK_APPLE_APP_ID  TEAMID.bundle.id, the same for the iPhone
package main

import (
	"cmp"
	"context"
	"errors"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"strings"
	"syscall"
	"time"

	"github.com/berkanyldrim/noobducky/server/internal/api"
	"github.com/berkanyldrim/noobducky/server/internal/cosmetics"
	"github.com/berkanyldrim/noobducky/server/internal/mail"
	"github.com/berkanyldrim/noobducky/server/internal/match"
	"github.com/berkanyldrim/noobducky/server/internal/oidc"
	"github.com/berkanyldrim/noobducky/server/internal/store"
)

func main() {
	if err := run(); err != nil {
		slog.Error("server stopped", "err", err)
		os.Exit(1)
	}
}

func list(env string) []string {
	return strings.FieldsFunc(os.Getenv(env), func(c rune) bool { return c == ',' || c == ' ' })
}

func config() api.Config {
	c := api.Config{Reports: os.Getenv("ORDEK_REPORTS_TO"), Providers: map[string]api.Verifier{}, Links: api.Links(list("ORDEK_ANDROID_CERTS"), os.Getenv("ORDEK_APPLE_APP_ID"))}
	if addr := os.Getenv("ORDEK_SMTP_ADDR"); addr != "" {
		c.Mail = mail.SMTP{Addr: addr, From: cmp.Or(os.Getenv("ORDEK_SMTP_FROM"), "Noob Ducky <no-reply@localhost>"),
			User: os.Getenv("ORDEK_SMTP_USER"), Password: os.Getenv("ORDEK_SMTP_PASSWORD")}
	} else {
		slog.Warn("no ORDEK_SMTP_ADDR: nobody can sign up by e-mail or reset a password")
	}
	if ids := list("ORDEK_GOOGLE_CLIENT_IDS"); len(ids) > 0 {
		c.Providers[oidc.Google] = oidc.NewGoogle(ids)
	}
	if ids := list("ORDEK_APPLE_CLIENT_IDS"); len(ids) > 0 {
		c.Providers[oidc.Apple] = oidc.NewApple(ids)
	}
	return c
}

func run() error {
	raw, err := os.ReadFile(cmp.Or(os.Getenv("ORDEK_COSMETICS"), "../config/cosmetics.json"))
	if err != nil {
		return err
	}
	looks, err := cosmetics.Parse(raw)
	if err != nil {
		return err
	}
	url := os.Getenv("ORDEK_DATABASE_URL")
	if url == "" {
		return errors.New("ORDEK_DATABASE_URL is not set")
	}
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	players, err := store.Open(ctx, url)
	if err != nil {
		return err
	}
	defer players.Close()
	players.Earn = looks.Earn
	botLook, err := looks.Dress(cosmetics.Loadout{"color": "brown", "hat": "straw", "neck": "scarf_red"}, nil)
	if err != nil {
		return err
	}
	srv := &http.Server{
		Addr:              cmp.Or(os.Getenv("ORDEK_ADDR"), ":8080"),
		Handler:           api.New(match.NewHub(players.Record, botLook), looks, players, config()),
		ReadHeaderTimeout: 5 * time.Second,
		IdleTimeout:       2 * time.Minute,
	}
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
