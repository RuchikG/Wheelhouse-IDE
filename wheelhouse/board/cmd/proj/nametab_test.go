package main

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// fakeCmux stands in for the cmux CLI and returns the file its arguments are written to.
func fakeCmux(t *testing.T) string {
	t.Helper()
	dir := t.TempDir()
	out := filepath.Join(dir, "args")
	bin := filepath.Join(dir, "cmux")
	writeFile(t, bin, "#!/bin/sh\nfor a in \"$@\"; do printf '%s\\n' \"$a\"; done > "+out+"\n")
	if err := os.Chmod(bin, 0o755); err != nil {
		t.Fatal(err)
	}
	t.Setenv("CMUX_BIN", bin)
	return out
}

func TestNameTabNamesTheCallersOwnTab(t *testing.T) {
	out := fakeCmux(t)
	t.Setenv("CMUX_SURFACE_ID", "11111111-1111-1111-1111-111111111111")
	t.Setenv("CMUX_WORKSPACE_ID", "22222222-2222-2222-2222-222222222222")
	t.Setenv("CMUX_TAB_ID", "22222222-2222-2222-2222-222222222222")
	if err := cmdNameTab([]string{" Fix the", "refund  export "}); err != nil {
		t.Fatal(err)
	}
	got, err := os.ReadFile(out)
	if err != nil {
		t.Fatal(err)
	}
	want := strings.Join([]string{
		"rename-tab",
		"--surface", "11111111-1111-1111-1111-111111111111",
		"--workspace", "22222222-2222-2222-2222-222222222222",
		"--title", "Fix the refund export",
	}, "\n") + "\n"
	if string(got) != want {
		t.Errorf("cmux was run with\n%s\nwant\n%s", got, want)
	}
}

func TestNameTabOutsideAnAppTerminalNamesNothing(t *testing.T) {
	out := fakeCmux(t)
	t.Setenv("CMUX_SURFACE_ID", "")
	if err := cmdNameTab([]string{"Fix the refund export"}); err == nil {
		t.Error("want an error without CMUX_SURFACE_ID")
	}
	t.Setenv("CMUX_SURFACE_ID", "11111111-1111-1111-1111-111111111111")
	if err := cmdNameTab([]string{"  "}); err == nil {
		t.Error("want an error without a name")
	}
	if _, err := os.Stat(out); !os.IsNotExist(err) {
		t.Errorf("cmux was run: %v", err)
	}
}
