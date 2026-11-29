package download

import (
	"bufio"
	"bytes"
	"context"
	"crypto/aes"
	"crypto/cipher"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"

	"aniclitr/internal/netx"
	"aniclitr/internal/source"
)

// PhoneMode is set by the Android app: there is no yt-dlp, aria2c or ffmpeg,
// so HLS is fetched by the built-in segment downloader, host web pages are
// never picked, and Turkish subtitled variants are tried first.
var PhoneMode bool

// PhoneOrder puts Turkish subtitled variants first, then other subtitled,
// then dubs; playlists before embeds inside each group.
func PhoneOrder(vs []source.Variant) []source.Variant {
	rank := func(v source.Variant) int {
		r := 0
		if v.Lang != "tr" {
			r += 4
		}
		if v.Dub {
			r += 2
		}
		if v.Kind != "hls" {
			r++
		}
		return r
	}
	out := append([]source.Variant(nil), vs...)
	sort.SliceStable(out, func(i, j int) bool { return rank(out[i]) < rank(out[j]) })
	return out
}

// phoneQuality is pickQuality without host pages; ok=false if only pages.
func phoneQuality(st *source.Stream, pref string) (source.Quality, bool) {
	var direct []source.Quality
	for _, q := range st.Qualities {
		if !q.Page && !q.Broken && q.URL != "" {
			direct = append(direct, q)
		}
	}
	if len(direct) == 0 {
		return source.Quality{}, false
	}
	return pickQuality(&source.Stream{Qualities: direct}, pref), true
}

var (
	reAttr    = regexp.MustCompile(`([A-Z0-9-]+)=("[^"]*"|[^,]*)`)
	errNoHLS  = errors.New("oynatma listesi boş")
	errSplitA = errors.New("bu akışta ses ayrı parça; telefonda indirilemiyor, başka kaynak deneyin")
)

func attrs(line string) map[string]string {
	out := map[string]string{}
	if i := strings.Index(line, ":"); i >= 0 {
		line = line[i+1:]
	}
	for _, m := range reAttr.FindAllStringSubmatch(line, -1) {
		out[m[1]] = strings.Trim(m[2], `"`)
	}
	return out
}

type hlsKey struct {
	uri string
	iv  []byte // nil: derived from the media sequence number
}

type hlsSeg struct {
	uri string
	key *hlsKey
	seq int64
}

type hlsMedia struct {
	init string // EXT-X-MAP: fragmented MP4 init section
	segs []hlsSeg
}

func resolveRef(base *url.URL, ref string) string {
	u, err := base.Parse(strings.TrimSpace(ref))
	if err != nil {
		return ref
	}
	return u.String()
}

// pickVariant chooses the master playlist's best rendition at or under
// maxHeight (0 = best) whose audio is muxed into the video.
func pickVariant(base *url.URL, body string, maxHeight int) (string, error) {
	audioURI := map[string]bool{} // audio groups that live in their own playlist
	type variant struct {
		uri    string
		bw     int
		height int
		audio  string
	}
	var vs []variant
	sc := bufio.NewScanner(strings.NewReader(body))
	sc.Buffer(make([]byte, 1<<20), 1<<20)
	var pending *variant
	for sc.Scan() {
		line := strings.TrimSpace(sc.Text())
		switch {
		case strings.HasPrefix(line, "#EXT-X-MEDIA:"):
			a := attrs(line)
			if a["TYPE"] == "AUDIO" && a["URI"] != "" {
				audioURI[a["GROUP-ID"]] = true
			}
		case strings.HasPrefix(line, "#EXT-X-STREAM-INF:"):
			a := attrs(line)
			v := variant{audio: a["AUDIO"]}
			v.bw, _ = strconv.Atoi(a["BANDWIDTH"])
			if r := a["RESOLUTION"]; r != "" {
				if i := strings.Index(r, "x"); i > 0 {
					v.height, _ = strconv.Atoi(r[i+1:])
				}
			}
			pending = &v
		case line != "" && !strings.HasPrefix(line, "#") && pending != nil:
			pending.uri = resolveRef(base, line)
			vs = append(vs, *pending)
			pending = nil
		}
	}
	var ok []variant
	split := false
	for _, v := range vs {
		if v.audio != "" && audioURI[v.audio] {
			split = true
			continue
		}
		ok = append(ok, v)
	}
	if len(ok) == 0 {
		if split {
			return "", errSplitA
		}
		return "", errNoHLS
	}
	sort.SliceStable(ok, func(i, j int) bool {
		if ok[i].height != ok[j].height {
			return ok[i].height > ok[j].height
		}
		return ok[i].bw > ok[j].bw
	})
	if maxHeight > 0 {
		for _, v := range ok {
			if v.height > 0 && v.height <= maxHeight {
				return v.uri, nil
			}
		}
	}
	return ok[0].uri, nil
}

func parseMedia(base *url.URL, body string) (hlsMedia, error) {
	var out hlsMedia
	var key *hlsKey
	var seq int64
	sc := bufio.NewScanner(strings.NewReader(body))
	sc.Buffer(make([]byte, 1<<20), 1<<20)
	for sc.Scan() {
		line := strings.TrimSpace(sc.Text())
		switch {
		case strings.HasPrefix(line, "#EXT-X-MEDIA-SEQUENCE:"):
			seq, _ = strconv.ParseInt(strings.TrimPrefix(line, "#EXT-X-MEDIA-SEQUENCE:"), 10, 64)
		case strings.HasPrefix(line, "#EXT-X-KEY:"):
			a := attrs(line)
			switch a["METHOD"] {
			case "NONE", "":
				key = nil
			case "AES-128":
				k := &hlsKey{uri: resolveRef(base, a["URI"])}
				if iv := a["IV"]; iv != "" {
					b, err := hex.DecodeString(strings.TrimPrefix(strings.TrimPrefix(iv, "0x"), "0X"))
					if err != nil || len(b) != 16 {
						return out, errors.New("geçersiz şifre vektörü")
					}
					k.iv = b
				}
				key = k
			default:
				return out, fmt.Errorf("desteklenmeyen şifreleme: %s", a["METHOD"])
			}
		case strings.HasPrefix(line, "#EXT-X-MAP:"):
			out.init = resolveRef(base, attrs(line)["URI"])
		case strings.HasPrefix(line, "#EXT-X-BYTERANGE"):
			return out, errors.New("bölümlü (byterange) akış telefonda indirilemiyor")
		case line != "" && !strings.HasPrefix(line, "#"):
			out.segs = append(out.segs, hlsSeg{uri: resolveRef(base, line), key: key, seq: seq})
			seq++
		}
	}
	if len(out.segs) == 0 {
		return out, errNoHLS
	}
	return out, nil
}

type hlsFetcher struct {
	client *http.Client
	ref    string
	ua     string
	mu     sync.Mutex
	keys   map[string][]byte
}

func (f *hlsFetcher) get(ctx context.Context, u string) ([]byte, error) {
	var last error
	for try := 0; try < 4; try++ {
		if try > 0 {
			select {
			case <-ctx.Done():
				return nil, ctx.Err()
			case <-time.After(time.Duration(try) * 700 * time.Millisecond):
			}
		}
		req, err := http.NewRequestWithContext(ctx, http.MethodGet, u, nil)
		if err != nil {
			return nil, err
		}
		req.Header.Set("User-Agent", f.ua)
		if f.ref != "" {
			req.Header.Set("Referer", f.ref)
		}
		resp, err := f.client.Do(req)
		if err != nil {
			last = err
			continue
		}
		b, err := io.ReadAll(resp.Body)
		resp.Body.Close()
		if resp.StatusCode != http.StatusOK {
			last = fmt.Errorf("HTTP %d", resp.StatusCode)
			if resp.StatusCode == http.StatusNotFound || resp.StatusCode == http.StatusForbidden {
				return nil, last
			}
			continue
		}
		if err != nil {
			last = err
			continue
		}
		return b, nil
	}
	return nil, last
}

func (f *hlsFetcher) key(ctx context.Context, uri string) ([]byte, error) {
	f.mu.Lock()
	k, ok := f.keys[uri]
	f.mu.Unlock()
	if ok {
		return k, nil
	}
	k, err := f.get(ctx, uri)
	if err != nil {
		return nil, fmt.Errorf("şifre anahtarı alınamadı: %w", err)
	}
	if len(k) != 16 {
		return nil, errors.New("geçersiz şifre anahtarı")
	}
	f.mu.Lock()
	f.keys[uri] = k
	f.mu.Unlock()
	return k, nil
}

func decryptSeg(data, key, iv []byte) ([]byte, error) {
	if len(data)%aes.BlockSize != 0 {
		return nil, errors.New("şifreli parça bozuk")
	}
	b, err := aes.NewCipher(key)
	if err != nil {
		return nil, err
	}
	out := make([]byte, len(data))
	cipher.NewCBCDecrypter(b, iv).CryptBlocks(out, data)
	if n := len(out); n > 0 {
		pad := int(out[n-1])
		if pad > 0 && pad <= aes.BlockSize && pad <= n && bytes.Equal(out[n-pad:], bytes.Repeat([]byte{byte(pad)}, pad)) {
			out = out[:n-pad]
		}
	}
	return out, nil
}

func seqIV(seq int64) []byte {
	iv := make([]byte, 16)
	for i := 0; i < 8; i++ {
		iv[15-i] = byte(seq >> (8 * i))
	}
	return iv
}

// hlsWorkers is how many segments download at once.
const hlsWorkers = 6

// nativeHLS downloads an HLS stream without yt-dlp: best muxed rendition at
// or under the wanted quality, segments in parallel (kept in a .parca folder
// so a retry resumes), AES-128 decrypted, joined in order. It returns the
// written path: .ts for MPEG-TS segments, .mp4 for fragmented MP4.
func (m *Manager) nativeHLS(ctx context.Context, j *Job, st *source.Stream, q source.Quality, path string) (string, error) {
	ref, ua := headers(st)
	m.set(func() { j.Tool = "dahili HLS" })
	f := &hlsFetcher{client: &http.Client{Jar: netx.Client.Jar, Timeout: 90 * time.Second}, ref: ref, ua: ua, keys: map[string][]byte{}}
	u := q.URL
	base, err := url.Parse(u)
	if err != nil {
		return "", err
	}
	body, err := f.get(ctx, u)
	if err != nil {
		return "", fmt.Errorf("oynatma listesi alınamadı: %w", err)
	}
	if bytes.Contains(body, []byte("#EXT-X-STREAM-INF")) {
		want, _ := strconv.Atoi(strings.TrimSuffix(strings.ToLower(j.prefQual), "p"))
		if u, err = pickVariant(base, string(body), want); err != nil {
			return "", err
		}
		if base, err = url.Parse(u); err != nil {
			return "", err
		}
		if body, err = f.get(ctx, u); err != nil {
			return "", fmt.Errorf("oynatma listesi alınamadı: %w", err)
		}
	}
	media, err := parseMedia(base, string(body))
	if err != nil {
		return "", err
	}
	out := strings.TrimSuffix(path, filepath.Ext(path)) + ".ts"
	if media.init != "" {
		out = strings.TrimSuffix(path, filepath.Ext(path)) + ".mp4"
	}
	m.set(func() { j.Path = out })
	parts := out + ".parca"
	if err := os.MkdirAll(parts, 0o755); err != nil {
		return "", err
	}
	segFile := func(i int) string { return filepath.Join(parts, fmt.Sprintf("%06d", i)) }

	n := len(media.segs)
	var (
		pmu       sync.Mutex
		doneSegs  int
		doneBytes int64
		last      = time.Now()
		lastBytes int64
	)
	report := func(add int64) {
		pmu.Lock()
		doneSegs++
		doneBytes += add
		el := time.Since(last)
		if el < 500*time.Millisecond && doneSegs < n {
			pmu.Unlock()
			return
		}
		sp := float64(doneBytes-lastBytes) / el.Seconds()
		last, lastBytes = time.Now(), doneBytes
		total := doneBytes * int64(n) / int64(doneSegs)
		d := doneBytes
		eta := time.Duration(0)
		if sp > 0 && total > d {
			eta = time.Duration(float64(total-d)/sp) * time.Second
		}
		pmu.Unlock()
		m.set(func() { j.Done, j.Total, j.Speed, j.ETA = d, total, sp, eta })
		m.changed(false)
	}

	ctx, cancel := context.WithCancel(ctx)
	defer cancel()
	idx := make(chan int)
	errc := make(chan error, 1)
	var wg sync.WaitGroup
	for w := 0; w < hlsWorkers; w++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			for i := range idx {
				if fi, err := os.Stat(segFile(i)); err == nil && fi.Size() > 0 {
					report(fi.Size()) // already fetched by an earlier attempt
					continue
				}
				s := media.segs[i]
				data, err := f.get(ctx, s.uri)
				if err == nil && s.key != nil {
					var k []byte
					if k, err = f.key(ctx, s.key.uri); err == nil {
						iv := s.key.iv
						if iv == nil {
							iv = seqIV(s.seq)
						}
						data, err = decryptSeg(data, k, iv)
					}
				}
				if err == nil {
					tmp := segFile(i) + ".tmp"
					if err = os.WriteFile(tmp, data, 0o644); err == nil {
						err = os.Rename(tmp, segFile(i))
					}
				}
				if err != nil {
					select {
					case errc <- fmt.Errorf("parça %d/%d: %w", i+1, n, err):
					default:
					}
					cancel()
					return
				}
				report(int64(len(data)))
			}
		}()
	}
feed:
	for i := 0; i < n; i++ {
		select {
		case idx <- i:
		case <-ctx.Done():
			break feed
		}
	}
	close(idx)
	wg.Wait()
	select {
	case err := <-errc:
		return "", err
	default:
	}
	if err := ctx.Err(); err != nil {
		return "", err
	}

	// join: init section (fMP4) first, then every segment in order
	tmp := out + ".part"
	w, err := os.Create(tmp)
	if err != nil {
		return "", err
	}
	if media.init != "" {
		b, err := f.get(ctx, media.init)
		if err == nil {
			_, err = w.Write(b)
		}
		if err != nil {
			w.Close()
			return "", fmt.Errorf("başlangıç parçası: %w", err)
		}
	}
	for i := 0; i < n; i++ {
		r, err := os.Open(segFile(i))
		if err == nil {
			_, err = io.Copy(w, r)
			r.Close()
		}
		if err != nil {
			w.Close()
			return "", err
		}
	}
	if err := w.Close(); err != nil {
		return "", err
	}
	if err := os.Rename(tmp, out); err != nil {
		return "", err
	}
	_ = os.RemoveAll(parts)
	return out, nil
}

// isPlaylist peeks at the first bytes: some hosts serve HLS from URLs that
// do not say ".m3u8".
func isPlaylist(ctx context.Context, st *source.Stream, q source.Quality) bool {
	ref, ua := headers(st)
	ctx, cancel := context.WithTimeout(ctx, 15*time.Second)
	defer cancel()
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, q.URL, nil)
	if err != nil {
		return false
	}
	req.Header.Set("User-Agent", ua)
	req.Header.Set("Range", "bytes=0-15")
	if ref != "" {
		req.Header.Set("Referer", ref)
	}
	resp, err := (&http.Client{Jar: netx.Client.Jar}).Do(req)
	if err != nil {
		return false
	}
	defer resp.Body.Close()
	b := make([]byte, 16)
	n, _ := io.ReadFull(resp.Body, b)
	b = bytes.TrimPrefix(b[:n], []byte{0xEF, 0xBB, 0xBF})
	return bytes.HasPrefix(bytes.TrimLeft(b, " \r\n\t"), []byte("#EXTM3U"))
}
