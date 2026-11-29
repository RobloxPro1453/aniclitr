// Package core is what gomobile binds for the Android app: one call starts
// the Go engine (sources, matcher, extractors) as a loopback JSON API.
package core

import (
	"encoding/json"
	"os"
	"sync"

	"aniclitr/internal/mobileapi"
	"aniclitr/internal/plugin"
	_ "aniclitr/internal/source/anihub"
	_ "aniclitr/internal/source/animecix"
	_ "aniclitr/internal/source/animedepo"
	_ "aniclitr/internal/source/animetr"
	_ "aniclitr/internal/source/animim"
	_ "aniclitr/internal/source/hianime"
	_ "aniclitr/internal/source/sonanime"
)

var (
	once    sync.Once
	started string
	failed  error
)

// Start runs the engine with its data under dataDir (the app's private
// files folder), saving downloads in dlDir, and returns
// {"port":N,"token":"…"} as JSON; version is the installed app's version
// (for update checks). Calling it again returns the same server.
func Start(dataDir, dlDir, version string) (string, error) {
	once.Do(func() {
		if version != "" {
			mobileapi.Version = version
		}
		if dataDir != "" {
			_ = os.Setenv("ANICLITR_HOME", dataDir)
		}
		_, _ = plugin.LoadAll()
		s := mobileapi.New(dlDir)
		port, err := s.Listen()
		if err != nil {
			failed = err
			return
		}
		b, _ := json.Marshal(map[string]any{"port": port, "token": s.Token})
		started = string(b)
	})
	return started, failed
}
