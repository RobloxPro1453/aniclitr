package mobileapi

import (
	"encoding/json"
	"os"
	"net/http/httptest"
	"strings"
	"testing"

	"aniclitr/internal/source"
)

func stateServer(t *testing.T) *Server {
	t.Helper()
	t.Setenv("ANICLITR_HOME", t.TempDir())
	s := newBare()
	s.Token = "t"
	s.st = OpenState(t.TempDir())
	return s
}

func call(t *testing.T, s *Server, method, path string, body any, out any) int {
	t.Helper()
	var rd *strings.Reader
	if body != nil {
		b, _ := json.Marshal(body)
		rd = strings.NewReader(string(b))
	} else {
		rd = strings.NewReader("")
	}
	req := httptest.NewRequest(method, path, rd)
	req.Header.Set("X-Token", "t")
	rec := httptest.NewRecorder()
	s.Handler().ServeHTTP(rec, req)
	if out != nil {
		if err := json.Unmarshal(rec.Body.Bytes(), out); err != nil {
			t.Fatalf("%s %s: %v (%s)", method, path, err, rec.Body.String())
		}
	}
	return rec.Code
}

func TestLibraryProgressAndSettings(t *testing.T) {
	s := stateServer(t)
	catalog := source.Anime{Source: "anilist", ID: "154587", Title: "Frieren", EpCount: 2, Poster: "p"}
	src := source.Anime{Source: "animecix", ID: "9", Title: "Frieren", Poster: "p"}

	planned := "planlanan"
	if code := call(t, s, "POST", "/api/library/set", map[string]any{"anime": catalog, "status": planned}, nil); code != 200 {
		t.Fatalf("set: %d", code)
	}
	// finishing episode 1 moves the title to "watching" and keeps the position
	call(t, s, "POST", "/api/progress", map[string]any{"anime": src, "catalog": catalog,
		"episode": source.Episode{Season: 1, Number: 1}, "position": 1380, "duration": 1440, "watched": 30}, nil)
	call(t, s, "POST", "/api/progress", map[string]any{"anime": src, "catalog": catalog,
		"episode": source.Episode{Season: 1, Number: 2}, "position": 300, "duration": 1440}, nil)

	var lib struct {
		Continue []Continue
		Items    []struct {
			Status  string `json:"status"`
			Watched int    `json:"watched"`
		}
		Stats struct{ Today float64 }
	}
	call(t, s, "GET", "/api/library", nil, &lib)
	if len(lib.Continue) != 1 || lib.Continue[0].Episode != 2 || lib.Continue[0].Position != 300 || lib.Continue[0].Watched != 1 {
		t.Fatalf("continue: %+v", lib.Continue)
	}
	if len(lib.Items) != 1 || lib.Items[0].Status != "izliyor" || lib.Items[0].Watched != 1 {
		t.Fatalf("items: %+v", lib.Items)
	}
	if lib.Stats.Today < 30 {
		t.Fatalf("watch time today: %v", lib.Stats.Today)
	}

	var st struct {
		Item    *struct{ Status string } `json:"item"`
		History map[string]struct {
			Watched  map[string]bool
			Progress map[string]int
		} `json:"history"`
	}
	call(t, s, "POST", "/api/state", map[string]any{"catalog": catalog.Key(), "sources": []string{src.Key()}}, &st)
	h := st.History[src.Key()]
	if st.Item == nil || !h.Watched["1:1"] || h.Progress["1:2"] != 20 {
		t.Fatalf("state: %+v %+v", st.Item, h)
	}

	var set Settings
	call(t, s, "GET", "/api/settings", nil, &set)
	if !set.AutoNext || set.DLQuality != "720p" {
		t.Fatalf("defaults: %+v", set)
	}
	set.DLQuality, set.SubScale = "480p", 9
	call(t, s, "POST", "/api/settings", set, &set)
	if set.DLQuality != "480p" || set.SubScale != 1 {
		t.Fatalf("saved: %+v", set)
	}
	// a fresh server reads the saved settings back
	again := newBare()
	again.Token = "t"
	again.st = OpenState(t.TempDir())
	var back Settings
	call(t, again, "GET", "/api/settings", nil, &back)
	if back.DLQuality != "480p" {
		t.Fatalf("not persisted: %+v", back)
	}

	call(t, s, "POST", "/api/library/forget", src, nil)
	call(t, s, "GET", "/api/library", nil, &lib)
	if len(lib.Continue) != 0 {
		t.Fatalf("forget: %+v", lib.Continue)
	}
}

func TestDownloadsEndpointsStartEmpty(t *testing.T) {
	s := stateServer(t)
	var d struct {
		Jobs  []JobView
		Total int64
	}
	if code := call(t, s, "GET", "/api/downloads", nil, &d); code != 200 || len(d.Jobs) != 0 {
		t.Fatalf("downloads: %d %+v", code, d)
	}
	if code := call(t, s, "POST", "/api/download", map[string]any{"anime": source.Anime{Source: "x"}}, nil); code == 200 {
		t.Fatal("no episodes must be refused")
	}
	var loc struct {
		Done  map[string]Local
		Queue map[string]JobView
	}
	call(t, s, "POST", "/api/local", source.Anime{Source: "animecix", ID: "1"}, &loc)
	if len(loc.Done) != 0 || len(loc.Queue) != 0 {
		t.Fatalf("local: %+v", loc)
	}
}

func TestSubsForFindsSiblings(t *testing.T) {
	dir := t.TempDir()
	base := dir + "/S01E02 [Fansub] [720p]"
	for _, n := range []string{".ts", ".vtt", ".English.srt", ".ts.parca"} {
		writeFile(t, base+n)
	}
	writeFile(t, dir+"/S01E03 [Fansub] [720p].vtt")
	got := subsFor(base + ".ts")
	if len(got) != 2 {
		t.Fatalf("subs: %v", got)
	}
}

func writeFile(t *testing.T, p string) {
	t.Helper()
	if err := os.WriteFile(p, []byte("x"), 0o644); err != nil {
		t.Fatal(err)
	}
}
