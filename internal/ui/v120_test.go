package ui

import (
	"testing"

	tea "github.com/charmbracelet/bubbletea"

	"aniclitr/internal/anilist"
	"aniclitr/internal/source"
)

func TestSearchTitleRelevanceRanking(t *testing.T) {
	r := newResults("another")
	r.order = []string{"animecix"}
	r.byProv = map[string][]source.Anime{
		"animecix": {
			{Source: "animecix", ID: "1", Title: "Yandere Dark Elf: She Chased Me All the Way From Another World!"},
			{Source: "animecix", ID: "2", Title: "Re:ZERO -Starting Life in Another World-"},
			{Source: "animecix", ID: "3", Title: "Another"},
			{Source: "animecix", ID: "4", Title: "Another: The Other - Inga"},
		},
	}
	r.rebuild()
	if len(r.items) != 4 {
		t.Fatalf("expected 4 items, got %d", len(r.items))
	}
	if r.items[0].main.Title != "Another" {
		t.Fatalf("exact match 'Another' should be ranked #1, got %q", r.items[0].main.Title)
	}
	if r.items[1].main.Title != "Another: The Other - Inga" {
		t.Fatalf("prefix match should be ranked #2, got %q", r.items[1].main.Title)
	}
}

func TestDiscoverMoodCycle(t *testing.T) {
	a := showcaseApp(t, 120, 36)
	d := newDiscover()
	d.tab = tRecs
	d.menu = false
	if d.moodIdx != -1 {
		t.Fatalf("expected default personal recs (-1), got %d", d.moodIdx)
	}
	d.key(a, tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune{'m'}})
	if d.moodIdx != 0 {
		t.Fatalf("pressing m should switch to first mood preset (0), got %d", d.moodIdx)
	}
	for i := 0; i < len(anilist.MoodPresets); i++ {
		d.key(a, tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune{'m'}})
	}
	if d.moodIdx != -1 {
		t.Fatalf("cycling all moods should wrap back to personal recs (-1), got %d", d.moodIdx)
	}
}
