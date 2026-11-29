//go:build notorrent

package download

import (
	"context"
	"errors"
)

// The phone build (-tags notorrent) leaves BitTorrent out: its library pulls
// in cgo and linkname'd packages that do not build for Android, and the app
// has no torrent screen.

// TorrentRequest mirrors the desktop type so callers still compile.
type TorrentRequest struct {
	Title      string
	TorrentURL string
	Magnet     string
	FilePath   string
	Group      string
	Resolution string
	Size       int64
	LibTitles  []string
}

var errNoTorrent = errors.New("bu derlemede torrent yok")

// AddTorrent is not available in this build.
func (m *Manager) AddTorrent(req TorrentRequest) (Job, bool) { return Job{}, false }

func (m *Manager) doTorrent(ctx context.Context, j *Job, req *TorrentRequest) error { return errNoTorrent }
