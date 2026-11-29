package mobileapi

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"aniclitr/internal/anilist"
	"aniclitr/internal/source"
)

type fakeProv struct {
	id       string
	results  []source.Anime
	variants []source.Variant
	streams  map[string]*source.Stream
}

func (f *fakeProv) Info() source.Info { return source.Info{ID: f.id, Name: f.id} }
func (f *fakeProv) Search(ctx context.Context, q string) ([]source.Anime, error) {
	return f.results, nil
}
func (f *fakeProv) Details(ctx context.Context, a source.Anime) (source.Anime, error) { return a, nil }
func (f *fakeProv) Episodes(ctx context.Context, a source.Anime, season int) ([]source.Episode, error) {
	return []source.Episode{{ID: "e1", Season: season, Number: 1}}, nil
}
func (f *fakeProv) Variants(ctx context.Context, a source.Anime, ep source.Episode) ([]source.Variant, error) {
	return f.variants, nil
}
func (f *fakeProv) Resolve(ctx context.Context, v source.Variant) (*source.Stream, error) {
	if st, ok := f.streams[v.URL]; ok {
		return st, nil
	}
	return nil, errors.New("ölü")
}

func TestFindOnMatchesByMalAndSkipsMisses(t *testing.T) {
	hit := &fakeProv{id: "a", results: []source.Anime{{Source: "a", ID: "9", Title: "Başka Bir Şey"}, {Source: "a", ID: "1", Title: "Sousou no Frieren", MalID: 52991}}}
	miss := &fakeProv{id: "b", results: []source.Anime{{Source: "b", ID: "2", Title: "Tamamen Alakasız Dizi"}}}
	an := source.Anime{Source: "anilist", ID: "154587", Title: "Sousou no Frieren", MalID: 52991, Kind: "TV"}
	got := FindOn(context.Background(), []source.Provider{hit, miss}, an)
	if len(got) != 1 || got[0].Source != "a" || got[0].ID != "1" {
		t.Fatalf("FindOn = %+v", got)
	}
}

func TestPickPrefersTurkishAndSkipsWebPages(t *testing.T) {
	p := &fakeProv{id: "a", streams: map[string]*source.Stream{
		"en":   {Qualities: []source.Quality{{URL: "https://x/en.m3u8", Height: 1080}}},
		"tr":   {Referer: "https://site/", Qualities: []source.Quality{{URL: "https://host/page", Page: true}, {URL: "https://x/tr.m3u8", Label: "720p", Height: 720}}},
		"page": {Qualities: []source.Quality{{URL: "https://drive/page", Page: true}}},
	}}
	vs := []source.Variant{{URL: "en", Lang: "en", Kind: "hls"}, {URL: "page", Lang: "tr", Kind: "hls"}, {URL: "tr", Lang: "tr", Fansub: "TR Fansub"}}
	pl, err := Pick(context.Background(), p, vs, "")
	if err != nil {
		t.Fatal(err)
	}
	if pl.URL != "https://x/tr.m3u8" || pl.Headers["Referer"] != "https://site/" || pl.Fansub != "TR Fansub" {
		t.Fatalf("Pick = %+v", pl)
	}
	if _, err := Pick(context.Background(), p, []source.Variant{{URL: "dead"}}, ""); err == nil {
		t.Fatal("dead variants should fail")
	}
}

func TestHandlerNeedsTokenAndServesCatalog(t *testing.T) {
	s := &Server{
		Token:     "gizli",
		Providers: func() []source.Provider { return nil },
		Catalog: func(ctx context.Context, q string) ([]anilist.Media, error) {
			m := anilist.Media{ID: 1, IDMal: 2, Title: anilist.Titles{Romaji: "Holo " + q}}
			adult := anilist.Media{ID: 3, IsAdult: true}
			return []anilist.Media{m, adult}, nil
		},
	}
	h := s.Handler()
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequest("GET", "/api/search?q=test", nil))
	if rec.Code != http.StatusUnauthorized {
		t.Fatalf("no token: %d", rec.Code)
	}
	req := httptest.NewRequest("GET", "/api/search?q=test", nil)
	req.Header.Set("X-Token", "gizli")
	rec = httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	var cs []Card
	if err := json.Unmarshal(rec.Body.Bytes(), &cs); err != nil || len(cs) != 1 || cs[0].Anime.Title != "Holo test" || cs[0].Anime.MalID != 2 {
		t.Fatalf("search: %d %s", rec.Code, rec.Body.String())
	}
	req = httptest.NewRequest("POST", "/api/open", strings.NewReader(`{"Source":"yok","ID":"1"}`))
	req.Header.Set("X-Token", "gizli")
	rec = httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	if rec.Code != http.StatusBadGateway || !strings.Contains(rec.Body.String(), "kaynak yok") {
		t.Fatalf("unknown source: %d %s", rec.Code, rec.Body.String())
	}
}
