package download

import (
	"bytes"
	"crypto/aes"
	"crypto/cipher"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"strings"
	"testing"
	"time"

	"aniclitr/internal/source"
)

func encryptSeg(t *testing.T, plain, key, iv []byte) []byte {
	b, err := aes.NewCipher(key)
	if err != nil {
		t.Fatal(err)
	}
	pad := aes.BlockSize - len(plain)%aes.BlockSize
	p := append(append([]byte(nil), plain...), bytes.Repeat([]byte{byte(pad)}, pad)...)
	out := make([]byte, len(p))
	cipher.NewCBCEncrypter(b, iv).CryptBlocks(out, p)
	return out
}

// A master with a 1080p and a 480p rendition; 480p is AES-128 encrypted with
// sequence-number IVs. Phone mode must fetch 480p (wanted quality), decrypt
// every segment and join them in order into a .ts file.
func TestPhoneHLSDownloadDecryptsAndJoins(t *testing.T) {
	t.Setenv("ANICLITR_HOME", t.TempDir())
	PhoneMode = true
	defer func() { PhoneMode = false }()
	key := []byte("0123456789abcdef")
	const n = 9
	segs := make([][]byte, n)
	var want []byte
	for i := range segs {
		segs[i] = bytes.Repeat([]byte(fmt.Sprintf("parca-%02d|", i)), 3000+i*17)
		want = append(want, segs[i]...)
	}
	var sawReferer bool
	mux := http.NewServeMux()
	mux.HandleFunc("/master.m3u8", func(w http.ResponseWriter, r *http.Request) {
		fmt.Fprint(w, "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=5000000,RESOLUTION=1920x1080\nhi/index.m3u8\n#EXT-X-STREAM-INF:BANDWIDTH=900000,RESOLUTION=854x480\nlo/index.m3u8\n")
	})
	mux.HandleFunc("/lo/index.m3u8", func(w http.ResponseWriter, r *http.Request) {
		sawReferer = r.Header.Get("Referer") == "https://site/"
		var b strings.Builder
		b.WriteString("#EXTM3U\n#EXT-X-MEDIA-SEQUENCE:40\n#EXT-X-KEY:METHOD=AES-128,URI=\"/key.bin\"\n")
		for i := 0; i < n; i++ {
			fmt.Fprintf(&b, "#EXTINF:4.0,\nseg%d.ts\n", i)
		}
		b.WriteString("#EXT-X-ENDLIST\n")
		fmt.Fprint(w, b.String())
	})
	mux.HandleFunc("/hi/index.m3u8", func(w http.ResponseWriter, r *http.Request) {
		t.Error("1080p must not be fetched when 480p is wanted")
		http.NotFound(w, r)
	})
	mux.HandleFunc("/key.bin", func(w http.ResponseWriter, r *http.Request) { w.Write(key) })
	for i := 0; i < n; i++ {
		i := i
		mux.HandleFunc(fmt.Sprintf("/lo/seg%d.ts", i), func(w http.ResponseWriter, r *http.Request) {
			w.Write(encryptSeg(t, segs[i], key, seqIV(int64(40+i))))
		})
	}
	srv := httptest.NewServer(mux)
	defer srv.Close()

	m := Open(t.TempDir())
	st := &source.Stream{Referer: "https://site/", Qualities: []source.Quality{{Label: "auto", URL: srv.URL + "/master.m3u8"}}}
	q := st.Qualities[0]
	j, _ := m.Add(Request{Anime: source.Anime{Source: "t", ID: "1", Title: "Deneme"}, Ep: source.Episode{Season: 1, Number: 2}, PrefQual: "480p", Stream: st, Quality: &q})
	deadline := time.Now().Add(15 * time.Second)
	for time.Now().Before(deadline) {
		if x, ok := m.Local(j.Key(), 1, 2); ok {
			if !strings.HasSuffix(x.Path, ".ts") {
				t.Fatalf("MPEG-TS segments should be saved as .ts: %s", x.Path)
			}
			b, _ := os.ReadFile(x.Path)
			if !bytes.Equal(b, want) {
				t.Fatalf("content mismatch: got %d bytes want %d", len(b), len(want))
			}
			if _, err := os.Stat(x.Path + ".parca"); !os.IsNotExist(err) {
				t.Fatal("segment folder should be removed")
			}
			if !sawReferer {
				t.Fatal("the host's Referer must be sent")
			}
			return
		}
		for _, x := range m.Jobs() {
			if x.State == Failed {
				t.Fatalf("failed: %s", x.Err)
			}
		}
		time.Sleep(50 * time.Millisecond)
	}
	t.Fatalf("not finished: %+v", m.Jobs())
}

func TestPickVariantRefusesSplitAudio(t *testing.T) {
	base, _ := url.Parse("https://h/m.m3u8")
	split := "#EXTM3U\n#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID=\"a\",URI=\"audio.m3u8\"\n#EXT-X-STREAM-INF:BANDWIDTH=1,RESOLUTION=1280x720,AUDIO=\"a\"\nv.m3u8\n"
	if _, err := pickVariant(base, split, 0); err != errSplitA {
		t.Fatalf("split audio: %v", err)
	}
	mixed := split + "#EXT-X-STREAM-INF:BANDWIDTH=2,RESOLUTION=640x360\nmuxed.m3u8\n"
	if u, err := pickVariant(base, mixed, 0); err != nil || u != "https://h/muxed.m3u8" {
		t.Fatalf("muxed fallback: %q %v", u, err)
	}
}

func TestPhoneQualitySkipsPages(t *testing.T) {
	st := &source.Stream{Qualities: []source.Quality{{URL: "p", Page: true, Height: 1080}, {URL: "d", Height: 720}}}
	if q, ok := phoneQuality(st, "best"); !ok || q.URL != "d" {
		t.Fatalf("got %+v %v", q, ok)
	}
	if _, ok := phoneQuality(&source.Stream{Qualities: []source.Quality{{URL: "p", Page: true}}}, ""); ok {
		t.Fatal("pages only must fail")
	}
}
