package update

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"io"
	"os"
	"strings"
)

// APKName is the Android app's release asset.
const APKName = "aniclitr-android.apk"

// HasAPK reports whether the release carries the Android app.
func (r Release) HasAPK() bool { return r.apk != "" }

// DownloadAPK saves the release APK to dst, checked against its .sha256 file
// when the release has one; progress(done, total) is called as it arrives.
func DownloadAPK(ctx context.Context, r Release, dst string, progress func(done, total int64)) error {
	if !r.HasAPK() {
		return errors.New("bu sürümde Android uygulaması yok")
	}
	want := ""
	if r.apkSum != "" {
		var b strings.Builder
		if err := fetch(ctx, r.apkSum, &b); err != nil {
			return err
		}
		if f := strings.Fields(b.String()); len(f) > 0 {
			want = f[0]
		}
	}
	tmp := dst + ".part"
	f, err := os.Create(tmp)
	if err != nil {
		return err
	}
	h := sha256.New()
	w := &countWriter{w: io.MultiWriter(f, h), total: r.APKSize, progress: progress}
	err = fetch(ctx, r.apk, w)
	if cerr := f.Close(); err == nil {
		err = cerr
	}
	if err != nil {
		os.Remove(tmp)
		return err
	}
	if want != "" && !strings.EqualFold(hex.EncodeToString(h.Sum(nil)), want) {
		os.Remove(tmp)
		return errors.New("indirilen uygulamanın SHA-256 özeti tutmuyor; kurulmadı")
	}
	return os.Rename(tmp, dst)
}

type countWriter struct {
	w        io.Writer
	done     int64
	total    int64
	progress func(done, total int64)
}

func (c *countWriter) Write(p []byte) (int, error) {
	n, err := c.w.Write(p)
	c.done += int64(n)
	if c.progress != nil {
		c.progress(c.done, c.total)
	}
	return n, err
}
