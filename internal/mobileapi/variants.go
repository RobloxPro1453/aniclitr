package mobileapi

import (
	"context"
	"errors"
	"net/http"
	"strings"
	"time"

	"aniclitr/internal/source"
)

// VariantView is one fansub/host choice for an episode.
type VariantView struct {
	Variant source.Variant `json:"variant"`
	Fansub  string         `json:"fansub"`
	Host    string         `json:"host"`
	Lang    string         `json:"lang"`
	Dub     bool           `json:"dub"`
}

// QualityView is one playable rendition of a resolved variant.
type QualityView struct {
	Label  string `json:"label"`
	Height int    `json:"height"`
	Codec  string `json:"codec,omitempty"`
}

func (s *Server) routesVariants(mux *http.ServeMux) {
	mux.HandleFunc("POST /api/variants", s.variants)
	mux.HandleFunc("POST /api/resolve", s.resolve)
}

func (s *Server) variants(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Anime   source.Anime   `json:"anime"`
		Episode source.Episode `json:"episode"`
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
	ctx, cancel := context.WithTimeout(r.Context(), 30*time.Second)
	defer cancel()
	vs, err := p.Variants(ctx, req.Anime, req.Episode)
	if err != nil {
		reply(w, nil, err)
		return
	}
	out := make([]VariantView, 0, len(vs))
	for _, v := range OrderVariants(vs) {
		out = append(out, VariantView{Variant: v, Fansub: strings.TrimSpace(v.Fansub), Host: v.Host, Lang: v.Lang, Dub: v.Dub})
	}
	reply(w, out, nil)
}

// resolve opens one chosen variant and returns its directly playable
// qualities; with "quality" set it returns the Play for that rendition.
func (s *Server) resolve(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Anime   source.Anime   `json:"anime"`
		Variant source.Variant `json:"variant"`
		Quality string         `json:"quality"`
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
	st, err := p.Resolve(ctx, req.Variant)
	if err != nil || st == nil {
		if err == nil {
			err = errors.New("bu sunucu açılmadı")
		}
		reply(w, nil, err)
		return
	}
	st.SortQualities()
	var direct []source.Quality
	for _, q := range st.Qualities {
		if !q.Page && !q.Broken && q.URL != "" {
			direct = append(direct, q)
		}
	}
	if len(direct) == 0 {
		reply(w, nil, errors.New("bu sunucu telefonda oynatılamıyor (yalnız web sayfası)"))
		return
	}
	qs := make([]QualityView, 0, len(direct))
	for _, q := range direct {
		qs = append(qs, QualityView{Label: q.Label, Height: q.Height, Codec: q.Codec})
	}
	pick := direct[0]
	for _, q := range direct {
		if req.Quality != "" && q.Label == req.Quality {
			pick = q
			break
		}
	}
	one := *st
	one.Qualities = []source.Quality{pick}
	pl := FromStream(&one, req.Variant.Fansub)
	reply(w, map[string]any{"qualities": qs, "play": pl}, nil)
}

// preferFansub moves the variants of the fansub you last chose to the front.
func preferFansub(vs []source.Variant, fansub string) []source.Variant {
	f := strings.ToLower(strings.TrimSpace(fansub))
	if f == "" {
		return vs
	}
	var first, rest []source.Variant
	for _, v := range vs {
		if strings.EqualFold(strings.TrimSpace(v.Fansub), f) {
			first = append(first, v)
		} else {
			rest = append(rest, v)
		}
	}
	return append(first, rest...)
}
