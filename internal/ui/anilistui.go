package ui

import (
	"context"
	"fmt"
	"strings"
	"time"

	tea "github.com/charmbracelet/bubbletea"

	"aniclitr/internal/anilist"
	"aniclitr/internal/mal"
)

type aniListMsg struct{}

func (a *App) waitAniList() tea.Cmd {
	if a.alsync == nil {
		return nil
	}
	ch := a.alsync.Updates
	return func() tea.Msg { <-ch; return aniListMsg{} }
}

func (a *App) onAniList() {
	if a.alsync == nil {
		return
	}
	st := a.alsync.Status()
	if st.Err != "" && st.Err != a.alErr {
		a.notify("AniList: "+st.Err, "err")
		a.addNotice(notice{key: "al:" + st.Err, kind: "err", text: "AniList eşitlemesi: " + st.Err,
			action: func(a *App) tea.Cmd { return a.push(newAniListScreen(a)) }})
	}
	if st.Err == "" && a.alErr != "" {
		a.notify("AniList eşitlemesi yeniden çalışıyor", "ok")
	}
	a.alErr = st.Err
}

// ---- AniList connect screen ----

type aniListScreen struct {
	in      input
	waiting bool
	err     string
}

type aniListLoginMsg struct{ err error }

func newAniListScreen(a *App) *aniListScreen {
	s := &aniListScreen{in: input{placeholder: "AniList Client ID veya erişim jetonu girin"}}
	s.in.Set(a.cfg.AniListClientID)
	return s
}

func (s *aniListScreen) crumb() string { return "AniList" }
func (s *aniListScreen) typing() bool  { return !s.waiting }

func (s *aniListScreen) hints() []hint {
	if s.waiting {
		return []hint{{"esc", "vazgeç"}}
	}
	return []hint{{"enter", "bağlan"}, {"ctrl+y", "developer sayfası"}, {"ctrl+s", "şimdi eşitle"}, {"ctrl+x", "bağlantıyı kes"}, {"esc", "geri"}}
}

func (s *aniListScreen) animating(a *App) bool {
	return s.waiting || (a.alsync != nil && a.alsync.Status().Busy)
}

func (s *aniListScreen) update(a *App, msg tea.Msg) tea.Cmd {
	switch m := msg.(type) {
	case aniListLoginMsg:
		s.waiting = false
		if m.err != nil {
			s.err = m.err.Error()
			a.notify("AniList girişi olmadı: "+s.err, "err")
			return nil
		}
		s.err = ""
		if a.alsync != nil {
			a.alsync.Start()
		}
		a.anchorOK = false
		a.celebrate(70)
		u := ""
		if a.al != nil {
			u = a.al.User()
		}
		a.notify("AniList bağlandı: "+u+" · listeniz eşitleniyor", "ok")
		return a.tick()
	case tea.KeyMsg:
		switch m.String() {
		case "esc":
			a.pop()
			return nil
		case "ctrl+y":
			_ = mal.OpenBrowser("https://anilist.co/settings/developer")
			return nil
		case "ctrl+s":
			if a.al != nil && a.al.Connected() && a.alsync != nil {
				a.alsync.SyncNow()
				a.notify("AniList eşitleniyor…", "ok")
				return a.tick()
			}
			return nil
		case "ctrl+x":
			if a.al != nil && a.al.Connected() {
				a.al.Disconnect()
				a.notify("AniList bağlantısı kesildi", "warn")
				return a.tick()
			}
			return nil
		case "enter":
			if s.waiting || a.al == nil {
				return nil
			}
			val := strings.TrimSpace(s.in.Value())
			if val == "" {
				s.err = "AniList Client ID veya erişim jetonu girin"
				return nil
			}
			s.waiting, s.err = true, ""
			al := a.al
			// Long strings (>24 chars) are pasted OAuth access tokens; short numeric IDs run browser OAuth.
			if len(val) > 24 {
				return tea.Batch(a.tick(), run(20*time.Second, func(ctx context.Context) tea.Msg {
					return aniListLoginMsg{err: al.LoginWithToken(ctx, val)}
				}))
			}
			a.cfg.AniListClientID = val
			_ = a.cfg.Save()
			return tea.Batch(a.tick(), run(3*time.Minute, func(ctx context.Context) tea.Msg {
				return aniListLoginMsg{err: al.Login(ctx, val)}
			}))
		}
		if !s.waiting {
			s.in.handle(m)
		}
	}
	return nil
}

func (s *aniListScreen) view(a *App, w, h int) string {
	cw := min(88, w-kitPad*2)
	out := pageHeadCol("AniList", "Kitaplık, puan, bölüm ilerlemesi ve özel listeleri iki yönlü eşitle", "", cw, w, h)
	iw := cw - 4

	var statusRows []string
	if a.al != nil && a.al.Connected() {
		var st anilist.SyncStatus
		if a.alsync != nil {
			st = a.alsync.Status()
		}
		val := fg(cOK).Bold(true).Render("● bağlı") + stMuted.Render("  ·  ") + stBold.Render(a.al.User())
		if st.Busy {
			val += "  " + stAccent.Render(spinner(a.frame/2)+" eşitleniyor…")
		}
		statusRows = append(statusRows, kvRow("Hesap", val, 16, iw))
		if !st.LastSync.IsZero() {
			statusRows = append(statusRows, kvRow("Son eşitleme", fmt.Sprintf("%d anime · %s", st.Count, agoLong(st.LastSync)), 16, iw))
		}
		statusRows = append(statusRows, "", keycap("ctrl+s")+" "+stSub.Render("şimdi eşitle")+"   "+keycap("ctrl+x")+" "+stMuted.Render("bağlantıyı kes"))
	} else {
		statusRows = append(statusRows, kvRow("Hesap", stMuted.Render("○ bağlı değil"), 16, iw))
	}
	for _, l := range panel("hesap durumu", statusRows, cw, len(statusRows)+2, a.al != nil && a.al.Connected(), cSky) {
		out = append(out, center(l, w))
	}

	steps := []string{
		stBold.Render("1") + stSub.Render("  anilist.co/settings/developer → ") + stBold.Render("Create New Client") + stMuted.Render("  (ctrl+y)"),
		stBold.Render("2") + stSub.Render("  Redirect URL:  ") + stAccent.Render(anilist.CallbackURL),
		stBold.Render("3") + stSub.Render("  Client ID veya erişim jetonunu aşağıya yapıştırıp ") + keycap("enter") + stSub.Render(" basın."),
	}
	out = append(out, "")
	for _, l := range panel("kurulum", steps, cw, len(steps)+2, !(a.al != nil && a.al.Connected()), cAccent) {
		out = append(out, center(l, w))
	}
	out = append(out, "")
	for _, l := range s.in.view(min(72, cw), !s.waiting, a.frame) {
		out = append(out, center(l, w))
	}
	if s.waiting {
		out = append(out, "", center(stAccent.Render(spinner(a.frame/2))+" "+stSub.Render("tarayıcıda AniList onayı bekleniyor…"), w))
	}
	if s.err != "" {
		out = append(out, "", center(stErr.Render("✗ "+truncate(s.err, cw-4)), w))
	}
	out = append(out, "", center(stMuted.Render("Not: AniList erişim jetonu yalnızca yerel anilist.json dosyasında saklanır, yedeklere eklenmez."), w))
	return strings.Join(block(out, w, h), "\n")
}
