package main

import (
	"os"
	"path/filepath"
	"testing"
)

// withoutInstalledApp keeps a test from reaching the app installed on the machine.
func withoutInstalledApp(t *testing.T) {
	t.Helper()
	saved := cmuxAppBin
	cmuxAppBin = "/nonexistent/cmux.app/cmux"
	t.Cleanup(func() { cmuxAppBin = saved })
}

func TestFindCmuxPrefersTheAppOfTheTerminal(t *testing.T) {
	withoutInstalledApp(t)

	exe := func(dir string, mode os.FileMode) string {
		path := filepath.Join(dir, "cmux")
		writeFile(t, path, "#!/bin/sh\n")
		if err := os.Chmod(path, mode); err != nil {
			t.Fatal(err)
		}
		return path
	}
	bundled := exe(t.TempDir(), 0o755)
	other := exe(t.TempDir(), 0o755)
	notExecutable := exe(t.TempDir(), 0o644)
	path := "relative:" + filepath.Dir(other)

	cases := []struct {
		name string
		env  map[string]string
		want string
	}{
		{"the bundled CLI before cmux on PATH",
			map[string]string{"CMUX_BUNDLED_CLI_PATH": bundled, "PATH": path}, bundled},
		{"CMUX_BIN before the bundled CLI",
			map[string]string{"CMUX_BIN": "/opt/mine/cmux", "CMUX_BUNDLED_CLI_PATH": bundled, "PATH": path}, "/opt/mine/cmux"},
		{"a bundled CLI that is not there",
			map[string]string{"CMUX_BUNDLED_CLI_PATH": "/nonexistent/cmux", "PATH": path}, other},
		{"a bundled CLI that is not executable",
			map[string]string{"CMUX_BUNDLED_CLI_PATH": notExecutable, "PATH": path}, other},
		{"a bundled CLI that is a folder",
			map[string]string{"CMUX_BUNDLED_CLI_PATH": t.TempDir(), "PATH": path}, other},
		{"no cmux on PATH", map[string]string{"PATH": filepath.Dir(notExecutable)}, cmuxAppBin},
	}
	for _, c := range cases {
		if got := findCmux(env(c.env)); got != c.want {
			t.Errorf("%s: got %s, want %s", c.name, got, c.want)
		}
	}
}
