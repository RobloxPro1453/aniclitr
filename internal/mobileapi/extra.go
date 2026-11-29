package mobileapi

import (
	"context"
	"net/http"
	"strconv"
	"sync"
	"time"

	"aniclitr/internal/anilist"
)

var relationTR = map[string]string{
	"PREQUEL": "Önceki", "SEQUEL": "Devamı", "PARENT": "Ana hikâye", "SIDE_STORY": "Yan hikâye",
	"SPIN_OFF": "Yan seri", "ALTERNATIVE": "Alternatif", "SUMMARY": "Özet", "CHARACTER": "Karakter",
	"ADAPTATION": "Uyarlama", "SOURCE": "Kaynak eser", "COMPILATION": "Derleme", "CONTAINS": "İçerir", "OTHER": "Diğer",
}

// Relation is a title connected to the one on screen.
type Relation struct {
	Relation string `json:"relation"`
	Card     Card   `json:"card"`
}

func (s *Server) routesExtra(mux *http.ServeMux) {
	mux.HandleFunc("GET /api/extra", s.extra)
}

// extra gathers what the detail page shows beyond episodes: characters and
// voice actors, related titles, recommendations and the trailer.
func (s *Server) extra(w http.ResponseWriter, r *http.Request) {
	q := r.URL.Query()
	id, _ := strconv.Atoi(q.Get("id"))
	mal, _ := strconv.Atoi(q.Get("mal"))
	title := q.Get("title")
	ctx, cancel := context.WithTimeout(r.Context(), 20*time.Second)
	defer cancel()
	var (
		wg      sync.WaitGroup
		chars   []anilist.Character
		rels    []Relation
		recs    []Card
		trailer string
	)
	wg.Add(3)
	go func() {
		defer wg.Done()
		if mal > 0 || title != "" {
			chars, _ = anilist.Characters(ctx, mal, title)
		}
	}()
	go func() {
		defer wg.Done()
		var m anilist.Media
		var edges []anilist.RelationEdge
		var err error
		switch {
		case id > 0:
			m, edges, err = anilist.ByIDWithRelations(ctx, id)
		case mal > 0:
			m, edges, err = anilist.ByMalWithRelations(ctx, mal)
		default:
			return
		}
		if err != nil {
			return
		}
		trailer = m.TrailerURL()
		for _, e := range edges {
			if e.Media.ID == 0 || e.Media.IsAdult {
				continue
			}
			c := cards([]anilist.Media{e.Media})
			if len(c) == 0 {
				continue
			}
			name := relationTR[e.RelationType]
			if name == "" {
				name = e.RelationType
			}
			rels = append(rels, Relation{Relation: name, Card: c[0]})
		}
	}()
	go func() {
		defer wg.Done()
		if mal > 0 {
			if _, rs, err := anilist.ByMal(ctx, mal); err == nil {
				recs = cards(rs)
			}
		}
	}()
	wg.Wait()
	if len(chars) > 24 {
		chars = chars[:24]
	}
	reply(w, map[string]any{
		"characters":      nonNilSlice(chars),
		"relations":       nonNilSlice(rels),
		"recommendations": nonNilSlice(recs),
		"trailer":         trailer,
	}, nil)
}
