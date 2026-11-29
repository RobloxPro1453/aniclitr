package update

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"testing"
)

func TestDownloadAPKVerifiesChecksum(t *testing.T) {
	apk := []byte("PK\x03\x04 fake apk body for the test")
	sum := sha256.Sum256(apk)
	good := hex.EncodeToString(sum[:])
	sumBody := good
	var srv *httptest.Server
	srv = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/repos/x/y/releases/latest":
			fmt.Fprintf(w, `{"tag_name":"v9.9.9","assets":[{"name":"%s","browser_download_url":"%s/a","size":%d},{"name":"%s.sha256","browser_download_url":"%s/s"}]}`,
				APKName, srv.URL, len(apk), APKName, srv.URL)
		case "/a":
			w.Write(apk)
		case "/s":
			fmt.Fprintf(w, "%s  %s\n", sumBody, APKName)
		default:
			http.NotFound(w, r)
		}
	}))
	defer srv.Close()
	oldAPI, oldRepo := API, Repo
	API, Repo = srv.URL, "x/y"
	defer func() { API, Repo = oldAPI, oldRepo }()

	r, err := Latest(context.Background())
	if err != nil || !r.HasAPK() || r.Version != "9.9.9" || r.APKSize != int64(len(apk)) {
		t.Fatalf("latest: %+v %v", r, err)
	}
	dst := filepath.Join(t.TempDir(), "u.apk")
	var last int64
	if err := DownloadAPK(context.Background(), r, dst, func(d, _ int64) { last = d }); err != nil {
		t.Fatal(err)
	}
	if b, _ := os.ReadFile(dst); string(b) != string(apk) || last != int64(len(apk)) {
		t.Fatalf("content or progress wrong: %d", last)
	}
	sumBody = "00" + good[2:]
	if err := DownloadAPK(context.Background(), r, dst+"2", nil); err == nil {
		t.Fatal("a wrong checksum must be refused")
	}
	if _, err := os.Stat(dst + "2"); !os.IsNotExist(err) {
		t.Fatal("a refused download must not be left behind")
	}
}
