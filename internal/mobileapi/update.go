package mobileapi

import (
	"context"
	"net/http"
	"os"
	"path/filepath"
	"sync"
	"time"

	"aniclitr/internal/config"
	"aniclitr/internal/update"
)

// Version is the installed app's version (set by mobile/core from Android).
var Version = "0.0.0"

type updater struct {
	mu      sync.Mutex
	checked time.Time
	rel     *update.Release
	err     string
	state   string // "", "indiriliyor", "hazir", "hata"
	done    int64
	total   int64
	path    string
}

var upd updater

func (s *Server) routesUpdate(mux *http.ServeMux) {
	mux.HandleFunc("GET /api/update", func(w http.ResponseWriter, r *http.Request) {
		force := r.URL.Query().Get("force") != ""
		upd.mu.Lock()
		stale := upd.rel == nil || force || time.Since(upd.checked) > 30*time.Minute
		upd.mu.Unlock()
		if stale {
			ctx, cancel := context.WithTimeout(r.Context(), 15*time.Second)
			rel, err := update.Latest(ctx)
			cancel()
			upd.mu.Lock()
			upd.checked = time.Now()
			if err != nil {
				upd.err = err.Error()
			} else {
				upd.rel, upd.err = &rel, ""
			}
			upd.mu.Unlock()
		}
		reply(w, upd.view(), nil)
	})
	mux.HandleFunc("POST /api/update/download", func(w http.ResponseWriter, r *http.Request) {
		upd.mu.Lock()
		if upd.rel == nil || !upd.rel.HasAPK() || upd.state == "indiriliyor" {
			upd.mu.Unlock()
			reply(w, upd.view(), nil)
			return
		}
		rel := *upd.rel
		upd.state, upd.done, upd.total, upd.err = "indiriliyor", 0, rel.APKSize, ""
		upd.path = filepath.Join(config.Dir(), "guncelleme-"+rel.Version+".apk")
		dst := upd.path
		upd.mu.Unlock()
		go func() {
			ctx, cancel := context.WithTimeout(context.Background(), 30*time.Minute)
			defer cancel()
			err := update.DownloadAPK(ctx, rel, dst, func(d, t int64) {
				upd.mu.Lock()
				upd.done, upd.total = d, t
				upd.mu.Unlock()
			})
			upd.mu.Lock()
			if err != nil {
				upd.state, upd.err = "hata", err.Error()
			} else {
				upd.state = "hazir"
			}
			upd.mu.Unlock()
		}()
		reply(w, upd.view(), nil)
	})
	mux.HandleFunc("GET /api/update/status", func(w http.ResponseWriter, r *http.Request) { reply(w, upd.view(), nil) })
	// old update files are removed once the new version runs
	go func() {
		matches, _ := filepath.Glob(filepath.Join(config.Dir(), "guncelleme-*.apk*"))
		for _, m := range matches {
			_ = os.Remove(m)
		}
	}()
}

func (u *updater) view() map[string]any {
	u.mu.Lock()
	defer u.mu.Unlock()
	out := map[string]any{"current": Version, "state": u.state, "done": u.done, "total": u.total, "error": u.err}
	if u.rel != nil {
		out["latest"] = u.rel.Version
		out["notes"] = u.rel.Notes
		out["url"] = u.rel.URL
		out["size"] = u.rel.APKSize
		out["newer"] = u.rel.HasAPK() && update.Newer(u.rel.Version, Version)
	}
	if u.state == "hazir" {
		out["path"] = u.path
	}
	return out
}
