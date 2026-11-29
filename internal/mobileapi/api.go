// Package mobileapi is the phone app's door into the Go core: a small JSON
// API on a loopback port. The Flutter UI never touches a source site itself;
// it asks this server, which uses the same providers, matcher and extractors
// as the terminal app.
package mobileapi

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"errors"
	"net"
	"net/http"
	"strconv"
	"strings"
	"sync"
	"time"

	"aniclitr/internal/anilist"
	"aniclitr/internal/download"
	"aniclitr/internal/match"
	"aniclitr/internal/source"
)

// Card is a catalog title as the phone shows it.
type Card struct {
	Anime  source.Anime `json:"anime"`
	Banner string       `json:"banner,omitempty"`
	Color  string       `json:"color,omitempty"`
	Score  int          `json:"score,omitempty"`
	Status string       `json:"status,omitempty"`
	Studio string       `json:"studio,omitempty"`
	Season string       `json:"season,omitempty"`
	NextEp int          `json:"nextEp,omitempty"`
	NextAt int64        `json:"nextAt,omitempty"`
}

// Play is everything the player needs for one episode.
type Play struct {
	URL       string            `json:"url"`
	Headers   map[string]string `json:"headers,omitempty"`
	Quality   string            `json:"quality,omitempty"`
	Fansub    string            `json:"fansub,omitempty"`
	Subtitles []source.Subtitle `json:"subtitles,omitempty"`
	Intro     source.SkipRange  `json:"intro"`
	Outro     source.SkipRange  `json:"outro"`
}

// Server holds the API's dependencies; tests swap them for fakes.
type Server struct {
	Token     string
	Providers func() []source.Provider
	Catalog   func(ctx context.Context, q string) ([]anilist.Media, error)
	Trending  func(ctx context.Context) ([]anilist.Media, error)
	st        *state // library, history, downloads, settings (nil in tests)
}

// New returns a server wired to the real providers, AniList and the stores
// under config.Dir(); downloads are saved in dlDir.
func New(dlDir string) *Server {
	s := newBare()
	s.st = OpenState(dlDir)
	return s
}

func newBare() *Server {
	b := make([]byte, 16)
	_, _ = rand.Read(b)
	return &Server{
		Token:     hex.EncodeToString(b),
		Providers: liveProviders,
		Catalog:   anilist.SearchCatalog,
		Trending: func(ctx context.Context) ([]anilist.Media, error) {
			s, y := anilist.SeasonOf(time.Now())
			return anilist.Season(ctx, s, y)
		},
	}
}

func liveProviders() []source.Provider {
	var out []source.Provider
	for _, p := range source.All() {
		if !p.Info().Legacy {
			out = append(out, p)
		}
	}
	return out
}

// Listen serves on a random loopback port and returns it.
func (s *Server) Listen() (int, error) {
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		return 0, err
	}
	go func() { _ = http.Serve(ln, s.Handler()) }()
	return ln.Addr().(*net.TCPAddr).Port, nil
}

// Handler is the API's routes; every call needs the X-Token header so other
// apps on the phone cannot use the port.
func (s *Server) Handler() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /api/ping", func(w http.ResponseWriter, r *http.Request) { reply(w, map[string]bool{"ok": true}, nil) })
	mux.HandleFunc("GET /api/trending", s.trending)
	mux.HandleFunc("GET /api/search", s.search)
	mux.HandleFunc("POST /api/sources", s.sources)
	mux.HandleFunc("POST /api/open", s.open)
	mux.HandleFunc("POST /api/episodes", s.episodes)
	mux.HandleFunc("POST /api/play", s.play)
	if s.st != nil {
		s.routesState(mux)
		s.routesUpdate(mux)
	}
	s.routesVariants(mux)
	s.routesExtra(mux)
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if s.Token != "" && r.Header.Get("X-Token") != s.Token {
			http.Error(w, "yetkisiz", http.StatusUnauthorized)
			return
		}
		mux.ServeHTTP(w, r)
	})
}

func reply(w http.ResponseWriter, v any, err error) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	if err != nil {
		w.WriteHeader(http.StatusBadGateway)
		_ = json.NewEncoder(w).Encode(map[string]string{"error": err.Error()})
		return
	}
	_ = json.NewEncoder(w).Encode(v)
}

func decode(r *http.Request, v any) error {
	defer r.Body.Close()
	if err := json.NewDecoder(http.MaxBytesReader(nil, r.Body, 1<<20)).Decode(v); err != nil {
		return errors.New("geçersiz istek")
	}
	return nil
}

func cards(ms []anilist.Media) []Card {
	out := make([]Card, 0, len(ms))
	for _, m := range ms {
		if m.IsAdult {
			continue
		}
		c := Card{Anime: catalogAnime(m), Banner: m.Banner, Color: m.Cover.Color, Score: m.Score, Status: m.Status, Studio: m.Studio()}
		if m.Season != "" && m.SeasonYear > 0 {
			c.Season = anilist.SeasonTR(m.Season) + " " + strconv.Itoa(m.SeasonYear)
		}
		if m.Next != nil {
			c.NextEp, c.NextAt = m.Next.Episode, m.Next.AiringAt
		}
		out = append(out, c)
	}
	return out
}

// catalogAnime mirrors the terminal UI's AniList → source.Anime mapping.
func catalogAnime(m anilist.Media) source.Anime {
	title := m.Name()
	alt := ""
	if m.Title.English != "" && !strings.EqualFold(m.Title.English, title) {
		alt = m.Title.English
	}
	return source.Anime{
		Source:      "anilist",
		ID:          strconv.Itoa(m.ID),
		MalID:       m.IDMal,
		Title:       title,
		AltTitle:    alt,
		Titles:      m.AllTitles(),
		Poster:      m.Poster(),
		Year:        m.SeasonYear,
		Kind:        anilist.FormatTR(m.Format),
		EpCount:     m.Episodes,
		Genres:      m.Genres,
		Description: anilist.CleanDescription(m.Description),
	}
}

func (s *Server) trending(w http.ResponseWriter, r *http.Request) {
	ctx, cancel := context.WithTimeout(r.Context(), 20*time.Second)
	defer cancel()
	ms, err := s.Trending(ctx)
	reply(w, cards(ms), err)
}

func (s *Server) search(w http.ResponseWriter, r *http.Request) {
	q := strings.TrimSpace(r.URL.Query().Get("q"))
	if q == "" {
		reply(w, []Card{}, nil)
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 20*time.Second)
	defer cancel()
	ms, err := s.Catalog(ctx, q)
	reply(w, cards(ms), err)
}

// sources finds a catalog title on every live provider, in parallel, the
// same way the terminal app does: MAL id first, then titles, then score.
func (s *Server) sources(w http.ResponseWriter, r *http.Request) {
	var an source.Anime
	if err := decode(r, &an); err != nil {
		reply(w, nil, err)
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 25*time.Second)
	defer cancel()
	reply(w, FindOn(ctx, s.Providers(), an), nil)
}

// FindOn returns an's match on each provider (provider order kept).
func FindOn(ctx context.Context, provs []source.Provider, an source.Anime) []source.Anime {
	queries := match.BuildQueries(an.AllTitles())
	if len(queries) == 0 {
		queries = []string{an.Title}
	}
	want := map[string]bool{}
	for _, k := range match.TitleKeys(an) {
		want[k] = true
	}
	target := match.Want{Titles: an.AllTitles(), Year: an.Year, Kind: an.Kind, Eps: an.EpCount, MalID: an.MalID}
	found := make([]source.Anime, len(provs))
	var wg sync.WaitGroup
	for i, p := range provs {
		wg.Add(1)
		go func() {
			defer wg.Done()
			pctx, pcancel := context.WithTimeout(ctx, 10*time.Second)
			defer pcancel()
			var best source.Anime
			bestScore := 0.0
			for _, q := range queries {
				if strings.TrimSpace(q) == "" || pctx.Err() != nil {
					continue
				}
				res, err := p.Search(pctx, q)
				if err != nil {
					continue
				}
				for _, c := range res {
					if an.MalID != 0 && c.MalID == an.MalID {
						found[i] = c
						return
					}
					if an.Kind != "" && c.Kind != "" && an.IsMovie() != c.IsMovie() {
						continue
					}
					if match.SameAnime(an, c) {
						found[i] = c
						return
					}
					for _, k := range match.TitleKeys(c) {
						if want[k] {
							found[i] = c
							return
						}
					}
					if sc := match.Score(c.AllTitles(), 0, c.Year, c.Kind, target); sc >= match.MinScore && sc > bestScore {
						best, bestScore = c, sc
					}
				}
			}
			found[i] = best
		}()
	}
	wg.Wait()
	out := []source.Anime{}
	for _, f := range found {
		if f.ID != "" {
			out = append(out, f)
		}
	}
	return out
}

func provider(id string) (source.Provider, error) {
	if p := source.Get(id); p != nil {
		return p, nil
	}
	return nil, errors.New("kaynak yok: " + id)
}

// open fills a source title's details and returns its first season's episodes.
func (s *Server) open(w http.ResponseWriter, r *http.Request) {
	var an source.Anime
	if err := decode(r, &an); err != nil {
		reply(w, nil, err)
		return
	}
	p, err := provider(an.Source)
	if err != nil {
		reply(w, nil, err)
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 25*time.Second)
	defer cancel()
	if d, err := p.Details(ctx, an); err == nil {
		an = d
	}
	season := 1
	if len(an.Seasons) > 0 {
		season = an.Seasons[0].Number
	}
	eps, err := p.Episodes(ctx, an, season)
	reply(w, map[string]any{"anime": an, "season": season, "episodes": nonNil(eps)}, err)
}

func nonNil(eps []source.Episode) []source.Episode {
	if eps == nil {
		return []source.Episode{}
	}
	return eps
}

func (s *Server) episodes(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Anime  source.Anime `json:"anime"`
		Season int          `json:"season"`
	}
	if err := decode(r, &req); err != nil {
		reply(w, nil, err)
		return
	}
	p, err := provider(req.Anime.Source)
	if err != nil {
		reply(w, nil, err)
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 25*time.Second)
	defer cancel()
	eps, err := p.Episodes(ctx, req.Anime, req.Season)
	reply(w, nonNil(eps), err)
}

// play tries the episode's variants, Turkish subtitles first, until one
// resolves to a stream a phone player can open directly.
func (s *Server) play(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Anime   source.Anime   `json:"anime"`
		Episode source.Episode `json:"episode"`
		Fansub  string         `json:"fansub"`
	}
	if err := decode(r, &req); err != nil {
		reply(w, nil, err)
		return
	}
	p, err := provider(req.Anime.Source)
	if err != nil {
		reply(w, nil, err)
		return
	}
	if req.Fansub == "" && s.st != nil {
		if e, ok := s.st.hist.Get(req.Anime.Key()); ok {
			req.Fansub = e.Fansub
		}
	}
	ctx, cancel := context.WithTimeout(r.Context(), 45*time.Second)
	defer cancel()
	vs, err := p.Variants(ctx, req.Anime, req.Episode)
	if err != nil {
		reply(w, nil, err)
		return
	}
	pl, err := Pick(ctx, p, vs, req.Fansub)
	reply(w, pl, err)
}

// OrderVariants puts Turkish subtitled first (shared with downloads).
func OrderVariants(vs []source.Variant) []source.Variant { return download.PhoneOrder(vs) }

// Pick resolves variants in order and returns the first directly playable one.
func Pick(ctx context.Context, p source.Provider, vs []source.Variant, fansub string) (*Play, error) {
	if len(vs) == 0 {
		return nil, errors.New("bu bölüm için kaynak bulunamadı")
	}
	var last error
	for _, v := range preferFansub(OrderVariants(vs), fansub) {
		if ctx.Err() != nil {
			break
		}
		vctx, cancel := context.WithTimeout(ctx, 15*time.Second)
		st, err := p.Resolve(vctx, v)
		cancel()
		if err != nil || st == nil {
			last = err
			continue
		}
		if pl := FromStream(st, v.Fansub); pl != nil {
			return pl, nil
		}
	}
	if last == nil {
		last = errors.New("oynatılabilir bağlantı bulunamadı")
	}
	return nil, last
}

// FromStream picks the best quality a phone can open (no host web pages,
// nothing marked broken) and carries the headers the host requires.
func FromStream(st *source.Stream, fansub string) *Play {
	st.SortQualities()
	for _, q := range st.Qualities {
		if q.Page || q.Broken || q.URL == "" {
			continue
		}
		h := map[string]string{}
		if st.Referer != "" {
			h["Referer"] = st.Referer
		}
		if st.UserAgent != "" {
			h["User-Agent"] = st.UserAgent
		}
		return &Play{URL: q.URL, Headers: h, Quality: q.Label, Fansub: fansub, Subtitles: st.Subtitles, Intro: st.Intro, Outro: st.Outro}
	}
	return nil
}
