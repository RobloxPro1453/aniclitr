package mobileapi

import (
	"encoding/json"
	"errors"
	"net/http"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"sync"
	"time"

	"aniclitr/internal/config"
	"aniclitr/internal/download"
	"aniclitr/internal/source"
	"aniclitr/internal/store"
)

// Settings are the phone app's own preferences (mobile.json).
type Settings struct {
	AutoNext  bool    `json:"autoNext"`
	SkipIntro bool    `json:"skipIntro"` // skip known openings without asking
	DLQuality string  `json:"dlQuality"` // "best", "1080p", "720p", "480p"
	SubScale  float64 `json:"subScale"`
	Resume    bool    `json:"resume"`
}

func defaultSettings() Settings {
	return Settings{AutoNext: true, DLQuality: "720p", SubScale: 1, Resume: true}
}

type state struct {
	mu   sync.Mutex
	lib  *store.Library
	hist *store.History
	dl   *download.Manager
	set  Settings
	path string
}

// OpenState loads the library, history, downloads and settings from
// config.Dir() (ANICLITR_HOME on the phone); downloads go to dlDir.
func OpenState(dlDir string) *state {
	download.PhoneMode = true
	s := &state{lib: store.OpenLibrary(), hist: store.Open(), set: defaultSettings(), path: filepath.Join(config.Dir(), "mobile.json")}
	if dlDir == "" {
		dlDir = filepath.Join(config.Dir(), "İndirilenler")
	}
	_ = os.MkdirAll(dlDir, 0o755)
	s.dl = download.OpenLazy(dlDir)
	go s.dl.ScanDisk()
	if b, err := os.ReadFile(s.path); err == nil {
		_ = json.Unmarshal(b, &s.set)
	}
	if s.set.SubScale <= 0 {
		s.set.SubScale = 1
	}
	return s
}

func (s *Server) routesState(mux *http.ServeMux) {
	mux.HandleFunc("GET /api/library", s.library)
	mux.HandleFunc("POST /api/library/set", s.librarySet)
	mux.HandleFunc("POST /api/library/forget", s.forget)
	mux.HandleFunc("POST /api/state", s.animeState)
	mux.HandleFunc("POST /api/progress", s.progress)
	mux.HandleFunc("GET /api/settings", func(w http.ResponseWriter, r *http.Request) {
		s.st.mu.Lock()
		defer s.st.mu.Unlock()
		reply(w, s.st.set, nil)
	})
	mux.HandleFunc("POST /api/settings", s.saveSettings)
	mux.HandleFunc("POST /api/download", s.download)
	mux.HandleFunc("GET /api/downloads", s.downloads)
	mux.HandleFunc("POST /api/downloads/action", s.downloadAction)
	mux.HandleFunc("POST /api/local", s.local)
}

// Continue is one "keep watching" card.
type Continue struct {
	Anime    source.Anime `json:"anime"`
	Season   int          `json:"season"`
	Episode  int          `json:"episode"`
	EpTitle  string       `json:"epTitle,omitempty"`
	Position float64      `json:"position"`
	Duration float64      `json:"duration"`
	Percent  int          `json:"percent"`
	Watched  int          `json:"watched"`
	Updated  time.Time    `json:"updated"`
}

func (s *Server) library(w http.ResponseWriter, r *http.Request) {
	var cont []Continue
	for _, e := range s.st.hist.Recent() {
		if len(cont) >= 20 {
			break
		}
		if e.Episode == 0 && e.Position == 0 {
			continue
		}
		watched := 0
		for _, v := range e.Watched {
			if v {
				watched++
			}
		}
		cont = append(cont, Continue{Anime: e.Anime(), Season: e.Season, Episode: e.Episode, EpTitle: e.EpTitle,
			Position: e.Position, Duration: e.Duration, Percent: e.Percent(), Watched: watched, Updated: e.UpdatedAt})
	}
	items := s.st.lib.All()
	sort.SliceStable(items, func(i, j int) bool { return items[i].UpdatedAt.After(items[j].UpdatedAt) })
	eps, secs := s.st.hist.Totals()
	reply(w, map[string]any{
		"continue": nonNilSlice(cont),
		"items":    nonNilSlice(items),
		"stats":    map[string]any{"episodes": eps, "seconds": secs, "streak": s.st.hist.Streak(), "today": s.st.hist.Day(time.Now())},
	}, nil)
}

func nonNilSlice[T any](v []T) []T {
	if v == nil {
		return []T{}
	}
	return v
}

func (s *Server) librarySet(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Anime  source.Anime `json:"anime"`
		Status *string      `json:"status"`
		Fav    *bool        `json:"fav"`
		Remove bool         `json:"remove"`
	}
	if err := decode(r, &req); err != nil {
		reply(w, nil, err)
		return
	}
	if req.Anime.Source == "" || req.Anime.ID == "" {
		reply(w, nil, errors.New("anime eksik"))
		return
	}
	if req.Remove {
		s.st.lib.Remove(req.Anime.Key())
		reply(w, map[string]any{"item": nil}, nil)
		return
	}
	it := s.st.lib.Set(req.Anime, func(it *store.Item) {
		if req.Status != nil {
			it.Status = *req.Status
			if *req.Status == store.Completed && it.FinishedAt.IsZero() {
				it.FinishedAt = time.Now()
			}
		}
		if req.Fav != nil {
			it.Fav = *req.Fav
		}
		if it.Status == "" {
			it.Status = store.Planned
		}
	})
	reply(w, map[string]any{"item": it}, nil)
}

// forget removes an anime from "keep watching".
func (s *Server) forget(w http.ResponseWriter, r *http.Request) {
	var an source.Anime
	if err := decode(r, &an); err != nil {
		reply(w, nil, err)
		return
	}
	s.st.hist.Remove(an.Key())
	reply(w, map[string]bool{"ok": true}, nil)
}

// animeState is what the detail page needs to draw marks: the library item
// (catalog key) and the watch history (source keys).
func (s *Server) animeState(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Catalog string   `json:"catalog"`
		Sources []string `json:"sources"`
	}
	if err := decode(r, &req); err != nil {
		reply(w, nil, err)
		return
	}
	out := map[string]any{}
	if it, ok := s.st.lib.Get(req.Catalog); ok {
		out["item"] = it
	}
	hist := map[string]store.Entry{}
	for _, k := range req.Sources {
		if e, ok := s.st.hist.Get(k); ok {
			hist[k] = e
		}
	}
	out["history"] = hist
	reply(w, out, nil)
}

func (s *Server) progress(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Anime    source.Anime   `json:"anime"`
		Catalog  *source.Anime  `json:"catalog"`
		Episode  source.Episode `json:"episode"`
		Position float64        `json:"position"`
		Duration float64        `json:"duration"`
		Watched  float64        `json:"watched"` // seconds watched since the last report
		Fansub   string         `json:"fansub"`
	}
	if err := decode(r, &req); err != nil {
		reply(w, nil, err)
		return
	}
	pct := 0
	if req.Duration > 0 {
		pct = int(req.Position * 100 / req.Duration)
	}
	done := pct >= 90
	key := store.EpKey(req.Episode.Season, req.Episode.Number)
	s.st.hist.Update(req.Anime, func(e *store.Entry) {
		e.Season, e.Episode, e.EpTitle = req.Episode.Season, req.Episode.Number, req.Episode.Title
		e.Position, e.Duration = req.Position, req.Duration
		if req.Fansub != "" {
			e.Fansub = req.Fansub
		}
		if done {
			e.Watched[key] = true
			delete(e.Progress, key)
		} else if pct > 0 {
			e.Progress[key] = pct
		}
	})
	if req.Watched > 0 && req.Watched < 600 {
		s.st.hist.AddActivity(req.Watched)
	}
	// the library follows: an episode finished means you are watching it
	if done && req.Catalog != nil && req.Catalog.ID != "" {
		if it, ok := s.st.lib.Get(req.Catalog.Key()); ok {
			s.st.lib.Mutate(it.Key(), func(it *store.Item) {
				if req.Episode.Number > it.Watched {
					it.Watched = req.Episode.Number
				}
				if it.Status == store.Planned || it.Status == "" {
					it.Status = store.Watching
				}
				if it.EpCount > 0 && it.Watched >= it.EpCount && it.Status == store.Watching {
					it.Status, it.FinishedAt = store.Completed, time.Now()
				}
			})
		}
	}
	reply(w, map[string]bool{"ok": true}, nil)
}

func (s *Server) saveSettings(w http.ResponseWriter, r *http.Request) {
	var set Settings
	if err := decode(r, &set); err != nil {
		reply(w, nil, err)
		return
	}
	if set.SubScale <= 0 || set.SubScale > 3 {
		set.SubScale = 1
	}
	b, _ := json.MarshalIndent(set, "", " ")
	s.st.mu.Lock()
	s.st.set = set
	err := config.WriteAtomic(s.st.path, b)
	s.st.mu.Unlock()
	reply(w, set, err)
}

// ---- downloads ----

func (s *Server) download(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Anime    source.Anime     `json:"anime"`
		Episodes []source.Episode `json:"episodes"`
	}
	if err := decode(r, &req); err != nil {
		reply(w, nil, err)
		return
	}
	if req.Anime.Source == "" || len(req.Episodes) == 0 {
		reply(w, nil, errors.New("indirilecek bölüm yok"))
		return
	}
	s.st.mu.Lock()
	q := s.st.set.DLQuality
	s.st.mu.Unlock()
	added := 0
	for _, ep := range req.Episodes {
		if _, ok := s.st.dl.Add(download.Request{Anime: req.Anime, Ep: ep, PrefQual: q}); ok {
			added++
		}
	}
	reply(w, map[string]int{"added": added}, nil)
}

// JobView is a download as the phone shows it.
type JobView struct {
	download.Job
	SpeedBps float64  `json:"speed"`
	ETASec   int      `json:"eta"`
	Frac     float64  `json:"frac"`
	Subs     []string `json:"subs,omitempty"`
}

var subExts = map[string]bool{".vtt": true, ".srt": true, ".ass": true, ".ssa": true}

// subsFor lists subtitle files saved next to a video ("S01E02 [x] [720p]*").
func subsFor(path string) []string {
	if path == "" {
		return nil
	}
	base := strings.TrimSuffix(path, filepath.Ext(path))
	matches, _ := filepath.Glob(globEscape(base) + "*")
	var out []string
	for _, m := range matches {
		if subExts[strings.ToLower(filepath.Ext(m))] {
			out = append(out, m)
		}
	}
	sort.Strings(out)
	return out
}

func globEscape(s string) string {
	r := strings.NewReplacer("[", "[[]", "*", "[*]", "?", "[?]")
	return r.Replace(s)
}

func (s *Server) downloads(w http.ResponseWriter, r *http.Request) {
	jobs := s.st.dl.Jobs()
	views := make([]JobView, 0, len(jobs))
	var used int64
	for _, j := range jobs {
		v := JobView{Job: j, SpeedBps: j.Speed, ETASec: int(j.ETA.Seconds()), Frac: j.Frac()}
		if j.State == download.Done {
			if fi, err := os.Stat(j.Path); err == nil {
				used += fi.Size()
				v.Subs = subsFor(j.Path)
			} else {
				continue // the file is gone
			}
		}
		views = append(views, v)
	}
	free, total, _ := download.DiskSpace(s.st.dl.Dir())
	reply(w, map[string]any{"jobs": views, "free": free, "total": total, "used": used, "active": s.st.dl.Active()}, nil)
}

func (s *Server) downloadAction(w http.ResponseWriter, r *http.Request) {
	var req struct {
		ID     int    `json:"id"`
		Action string `json:"action"`
		Key    string `json:"key"`
	}
	if err := decode(r, &req); err != nil {
		reply(w, nil, err)
		return
	}
	switch req.Action {
	case "cancel":
		s.st.dl.Cancel(req.ID)
	case "retry":
		s.st.dl.Retry(req.ID)
	case "remove":
		s.st.dl.Remove(req.ID, true)
	case "removeAnime":
		for _, j := range s.st.dl.Jobs() {
			if j.Key() == req.Key {
				s.st.dl.Remove(j.ID, true)
			}
		}
	default:
		reply(w, nil, errors.New("bilinmeyen işlem"))
		return
	}
	reply(w, map[string]bool{"ok": true}, nil)
}

// Local is a downloaded episode ready to play offline.
type Local struct {
	Path string   `json:"path"`
	Subs []string `json:"subs,omitempty"`
	ID   int      `json:"id"`
}

// local maps "season:episode" → the downloaded file for an anime, plus the
// state of episodes still in the queue.
func (s *Server) local(w http.ResponseWriter, r *http.Request) {
	var an source.Anime
	if err := decode(r, &an); err != nil {
		reply(w, nil, err)
		return
	}
	done := map[string]Local{}
	queue := map[string]JobView{}
	for _, j := range s.st.dl.Jobs() {
		if j.Key() != an.Key() {
			continue
		}
		k := store.EpKey(j.Season, j.Episode)
		switch j.State {
		case download.Done:
			if _, err := os.Stat(j.Path); err == nil {
				done[k] = Local{Path: j.Path, Subs: subsFor(j.Path), ID: j.ID}
			}
		case download.Canceled:
		default:
			queue[k] = JobView{Job: j, SpeedBps: j.Speed, Frac: j.Frac()}
		}
	}
	reply(w, map[string]any{"done": done, "queue": queue}, nil)
}
