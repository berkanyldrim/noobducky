package api

import (
	_ "embed"
	"encoding/json"
	"html/template"
	"net/http"
	"regexp"
)

const appID = "com.berkanyldrim.noobducky"

//go:embed invite.html
var invitePage string

var (
	invites  = template.Must(template.New("invite").Parse(invitePage))
	roomCode = regexp.MustCompile(`^[A-Z2-9]{6}$`)
)

// invite is the page behind an invite link. A phone that has the game opens
// the game instead; elsewhere the page shows the code and a button for it.
func (s *server) invite(w http.ResponseWriter, r *http.Request) {
	code := r.PathValue("code")
	if !roomCode.MatchString(code) {
		http.NotFound(w, r)
		return
	}
	h := w.Header()
	h.Set("Content-Type", "text/html; charset=utf-8")
	h.Set("Content-Security-Policy", "default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; frame-ancestors 'none'")
	h.Set("X-Content-Type-Options", "nosniff")
	h.Set("Referrer-Policy", "no-referrer")
	invites.Execute(w, struct {
		Code string
		Open template.URL // a checked code in the app's own scheme
	}{code, template.URL("noobducky://j/" + code)})
}

// Links makes the files with which Android and the iPhone check that invite
// links belong to the app.
func Links(androidCerts []string, appleAppID string) map[string]string {
	type m = map[string]any
	files := map[string]string{}
	add := func(name string, v any) {
		b, _ := json.Marshal(v)
		files[name] = string(b)
	}
	if len(androidCerts) > 0 {
		add("assetlinks.json", []m{{"relation": []string{"delegate_permission/common.handle_all_urls"},
			"target": m{"namespace": "android_app", "package_name": appID, "sha256_cert_fingerprints": androidCerts}}})
	}
	if appleAppID != "" {
		add("apple-app-site-association", m{"applinks": m{"details": []m{{"appIDs": []string{appleAppID}, "components": []m{{"/": "/j/*"}}}}}})
	}
	return files
}

func (s *server) link(w http.ResponseWriter, r *http.Request) {
	file := s.Links[r.PathValue("file")]
	if file == "" {
		http.NotFound(w, r)
		return
	}
	w.Header().Set("Content-Type", "application/json")
	w.Write([]byte(file))
}
