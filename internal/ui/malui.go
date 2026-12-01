package ui

import (
	"context"
	"fmt"
	"strings"
	"time"

	tea "github.com/charmbracelet/bubbletea"

	"aniclitr/internal/mal"
	"aniclitr/internal/match"
	"aniclitr/internal/source"
	"aniclitr/internal/store"
)

// malMsg: the MAL syncer's status changed.
type malMsg struct{}

func (a *App) waitMal() tea.Cmd {
	if a.msync == nil {
		return nil
	}
	ch := a.msync.Updates
	return func() tea.Msg { <-ch; return malMsg{} }
}

// onMal reports sync errors (each one once) and recovery.
func (a *App) onMal() {
	if a.msync == nil {
		return
	}
	st := a.msync.Status()
	if st.Err != "" && st.Err != a.malErr {
		a.notify("MAL: "+st.Err, "err")
		a.addNotice(notice{key: "mal:" + st.Err, kind: "err", text: "MAL eşitlemesi: " + st.Err,
			action: func(a *App) tea.Cmd { return a.push(newMalScreen(a)) }})
	}
	if st.Err == "" && a.malErr != "" {
		a.notify("MAL eşitlemesi yeniden çalışıyor", "ok")
	}
	a.malErr = st.Err
}

// malLine is the small status shown in the library header.
func (a *App) malLine() string {
	if a.mal == nil || !a.mal.Connected() {
		return stFaint.Render("○ ") + stMuted.Render("MAL · m")
	}
	if a.msync == nil {
		return stOK.Render("● ") + stSub.Render("MAL "+a.mal.User())
	}
	st := a.msync.Status()
	switch {
	case st.Busy:
		return stAccent.Render(spinner(a.frame/2)+" ") + stMuted.Render("MAL eşitleniyor…")
	case st.Err != "":
		return stErr.Render("● ") + stMuted.Render("MAL hata · m")
	case !st.LastSync.IsZero():
		return stOK.Render("● ") + stSub.Render("MAL "+a.mal.User()) + stMuted.Render(" · "+agoLong(st.LastSync))
	}
	return stOK.Render("● ") + stSub.Render("MAL "+a.mal.User())
}

// bumpWatched records progress for MAL: the highest episode of the first
// season (later seasons are separate MAL entries — see TODO).
func bumpWatched(a *App, an source.Anime, ep source.Episode) {
	if a.recordWatched(an, ep) {
		return // the season chain filed it under the right MAL entry
	}
	if len(an.Seasons) > 1 && ep.Season != an.Seasons[0].Number {
		return
	}
	a.libSet(an, func(x *store.Item) {
		if ep.Number > x.Watched {
			x.Watched = ep.Number
		}
	})
}

// ---- opening something known only by MAL id (MAL list, AniList) ----

type malOpenMsg struct {
	an    source.Anime
	alts  []source.Anime
	query string
	err   error
}

// openByMal finds a title on the sources (matching the MAL id) and opens it.
// If mappings.json already knows the provider key for malID, it opens directly
// without searching the network again.
func (a *App) openByMal(malID int, titles []string, poster string) tea.Cmd {
	var provs []source.Provider
	for _, p := range source.All() {
		if a.cfg.Enabled(p.Info().ID, p.Info().Legacy) {
			provs = append(provs, p)
		}
	}
	if malID > 0 {
		if cached := match.Default().ByMal(malID); len(cached) > 0 {
			var found []source.Anime
			for _, p := range provs {
				if hit, ok := cached[p.Info().ID]; ok {
					found = append(found, source.Anime{
						Source: hit.Source,
						ID:     hit.AnimeID,
						Title:  firstNonEmpty(hit.Entry.Title, firstNonEmpty(titles...)),
						Poster: poster,
						MalID:  malID,
					})
				}
			}
			if len(found) > 0 {
				return func() tea.Msg {
					return malOpenMsg{an: found[0], alts: found[1:]}
				}
			}
		}
	}

	a.notify("kaynaklarda aranıyor: "+firstNonEmpty(titles...), "")
	return tea.Batch(a.tick(), run(45*time.Second, func(ctx context.Context) tea.Msg {
		var found, fallback []source.Anime
		want := match.Want{
			Titles: titles,
			Season: source.ParseSeasonNumber(firstNonEmpty(titles...)),
			MalID:  malID,
		}
		for _, p := range provs {
		titles:
			for ti, t := range titles {
				if ti > 2 || strings.TrimSpace(t) == "" {
					break
				}
				res, err := p.Search(ctx, t)
				if err != nil || len(res) == 0 {
					continue
				}
				var scored []match.Scored
				for i, r := range res {
					sc := match.ScoreCandidate(match.Candidate{
						Titles: r.AllTitles(),
						Year:   r.Year,
						Kind:   r.Kind,
						Eps:    r.EpCount,
						MalID:  r.MalID,
						Poster: r.Poster,
					}, want)
					scored = append(scored, match.Scored{Index: i, Score: sc, Eps: r.EpCount, Year: r.Year})
				}
				if winIdx, ok, amb := match.Pick(scored); ok && !amb && len(fallback) == 0 {
					w := res[winIdx]
					fallback = append(fallback, w)
					if malID > 0 {
						match.Default().SetAuto(w.Key(), malID, 0, w.Title, scored[winIdx].Score)
					}
				} else if len(fallback) == 0 && fold(res[0].Title) == fold(t) {
					fallback = append(fallback, res[0])
				}
				for i, r := range res {
					if i >= 4 {
						break
					}
					if malID != 0 && r.MalID == malID {
						match.Default().SetAuto(r.Key(), malID, 0, r.Title, 1.0)
						found = append(found, r)
						break titles
					}
					if d, err := p.Details(ctx, r); err == nil && malID != 0 && d.MalID == malID {
						match.Default().SetAuto(d.Key(), malID, 0, d.Title, 1.0)
						found = append(found, d)
						break titles
					}
				}
			}
		}
		if len(found) == 0 {
			found = fallback
		}
		if len(found) == 0 {
			return malOpenMsg{query: firstNonEmpty(titles...), err: source.ErrNotFound}
		}
		an := found[0]
		if an.Poster == "" {
			an.Poster = poster
		}
		if malID != 0 {
			an.MalID = malID
			match.Default().SetAuto(an.Key(), malID, 0, an.Title, 1.0)
		}
		return malOpenMsg{an: an, alts: found[1:]}
	}))
}

func (a *App) onMalOpen(m malOpenMsg) tea.Cmd {
	if m.err != nil {
		a.notify("kaynaklarda bulunamadı — aramaya düşüyorum", "warn")
		r := newResults(m.query)
		return tea.Batch(a.push(r), r.start(a))
	}
	sc := newAnime(m.an, m.alts, 0, 0)
	return tea.Batch(a.push(sc), sc.start(a))
}

func fold(s string) string {
	var b strings.Builder
	for _, r := range foldRunes(s) {
		if (r >= 'a' && r <= 'z') || (r >= '0' && r <= '9') {
			b.WriteRune(r)
		}
	}
	return b.String()
}

// ---- MAL connect screen ----

type malScreen struct {
	in      input
	waiting bool
	err     string
}

type malLoginMsg struct{ err error }

func newMalScreen(a *App) *malScreen {
	s := &malScreen{in: input{placeholder: "MAL Client ID girin"}}
	s.in.Set(a.cfg.MalClientID)
	return s
}

func (s *malScreen) crumb() string { return "MyAnimeList" }
func (s *malScreen) typing() bool  { return !s.waiting }

func (s *malScreen) hints() []hint {
	if s.waiting {
		return []hint{{"esc", "vazgeç"}}
	}
	return []hint{{"enter", "bağlan"}, {"ctrl+y", "apiconfig sayfası"}, {"ctrl+s", "şimdi eşitle"}, {"ctrl+x", "bağlantıyı kes"}, {"esc", "geri"}}
}

func (s *malScreen) animating(a *App) bool {
	return s.waiting || (a.msync != nil && a.msync.Status().Busy)
}

func (s *malScreen) update(a *App, msg tea.Msg) tea.Cmd {
	switch m := msg.(type) {
	case malLoginMsg:
		s.waiting = false
		if m.err != nil {
			s.err = m.err.Error()
			a.notify("MAL girişi başarısız: "+s.err, "err")
			return nil
		}
		s.err = ""
		if a.msync != nil {
			a.msync.Start()
		}
		a.anchorOK = false
		a.celebrate(70)
		a.notify("MyAnimeList bağlandı: "+a.mal.User()+" · listeniz eşitleniyor", "ok")
		return a.tick()
	case tea.KeyMsg:
		switch m.String() {
		case "esc":
			a.pop()
			return nil
		case "ctrl+y":
			_ = mal.OpenBrowser("https://myanimelist.net/apiconfig")
			return nil
		case "ctrl+s":
			if a.mal.Connected() {
				a.msync.SyncNow()
				a.notify("MAL eşitleniyor…", "")
			}
			return a.tick()
		case "ctrl+x":
			a.mal.Logout()
			a.notify("MAL bağlantısı kesildi (kitaplık yerelde duruyor)", "ok")
			return nil
		case "enter":
			if s.waiting {
				return nil
			}
			id := strings.TrimSpace(s.in.Value())
			if len(id) < 16 {
				s.err = "Client ID çok kısa görünüyor (32 karakterlik bir kod)"
				return nil
			}
			a.cfg.MalClientID = id
			_ = a.cfg.Save()
			a.mal.ClientID = id
			s.waiting, s.err = true, ""
			c := a.mal
			return tea.Batch(a.tick(), guard("mal giriş", func() tea.Msg {
				ctx, cancel := context.WithTimeout(context.Background(), 4*time.Minute)
				defer cancel()
				return malLoginMsg{err: c.Login(ctx)}
			}))
		}
		if !s.waiting {
			s.in.handle(m)
		}
	}
	return nil
}

func (s *malScreen) view(a *App, w, h int) string {
	cw := min(88, w-kitPad*2)
	out := pageHeadCol("MyAnimeList", "Kitaplığın MyAnimeList ile iki yönlü eşitlenmesi", "", cw, w, h)
	st := a.msync.Status()
	if a.mal.Connected() {
		statusVal := fg(cOK).Bold(true).Render("● bağlı") + stMuted.Render("  ·  ") + stBold.Render(a.mal.User())
		if st.Busy {
			statusVal += "  " + stAccent.Render(spinner(a.frame/2)+" eşitleniyor")
		}
		rows := []string{kvRow("Hesap", statusVal, 16, cw-4)}
		if !st.LastSync.IsZero() {
			rows = append(rows, kvRow("Son eşitleme", fmt.Sprintf("%s (↓%d ↑%d)", agoLong(st.LastSync), st.Pulled, st.Pushed), 16, cw-4))
		}
		if st.Err != "" {
			rows = append(rows, kvRow("Son hata", stErr.Render(truncate(st.Err, cw-22)), 16, cw-4))
		}
		rows = append(rows, "",
			stMuted.Render("Kitaplığın MAL listenin aynası: durum, puan, izlenen bölüm ve listeler iki yönlü eşitlenir."),
			"",
			keycap("ctrl+s")+" "+stSub.Render("şimdi eşitle")+"   "+keycap("ctrl+x")+" "+stMuted.Render("bağlantıyı kes"),
		)
		for _, l := range panel("hesap durumu", rows, cw, len(rows)+2, true, cOK) {
			out = append(out, center(l, w))
		}
		return strings.Join(block(out, w, h), "\n")
	}
	steps := []string{
		stBold.Render("1") + stSub.Render("  myanimelist.net/apiconfig → ") + stBold.Render("Create ID") + stMuted.Render("   (ctrl+y ile açın)"),
		stBold.Render("2") + stSub.Render("  App Type: ") + stBold.Render("other") + stSub.Render("   ·   App Redirect URL:"),
		"   " + stAccent.Render(mal.RedirectURL),
		stBold.Render("3") + stSub.Render("  Gerekli alanları doldurup kaydedin ve ") + stBold.Render("Client ID") + stSub.Render(" değerini kopyalayın"),
		stBold.Render("4") + stSub.Render("  Aşağıya yapıştırıp enter tuşuna basın, tarayıcıda ") + stBold.Render("Allow") + stSub.Render(" ile onaylayın"),
	}
	for _, l := range panel("bağlanmak için", steps, cw, len(steps)+2, true, cAccent) {
		out = append(out, center(l, w))
	}
	out = append(out, "")
	for _, l := range s.in.view(min(72, cw), !s.waiting, a.frame) {
		out = append(out, center(l, w))
	}
	switch {
	case s.waiting:
		out = append(out, "", center(stAccent.Render(spinner(a.frame/2))+stSub.Render(" tarayıcıda OAuth onayı bekleniyor…"), w))
	case s.err != "":
		out = append(out, "", center(stErr.Render("✗ "+truncate(s.err, cw)), w))
	}
	return strings.Join(block(out, w, h), "\n")
}

// openItem opens a library item: on its source, or (MAL-only items) by
// finding it on the sources first.
func (a *App) openItem(it store.Item) tea.Cmd {
	if it.FromMal() {
		return a.openByMal(it.MalID, []string{it.Title}, it.Poster)
	}
	sc := newAnime(it.Anime(), nil, 0, 0)
	return tea.Batch(a.push(sc), sc.start(a))
}
