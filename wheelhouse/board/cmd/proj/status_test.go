package main

import (
	"bytes"
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

// fakeCLI writes a cmux CLI that records its arguments in a file and then runs `then`.
func fakeCLI(t *testing.T, then string) (cli, log string) {
	t.Helper()
	dir := t.TempDir()
	log = filepath.Join(dir, "args")
	cli = filepath.Join(dir, "cmux")
	script := "#!/bin/sh\nprintf '%s\\n' \"$@\" > " + log + "\n" + then + "\n"
	if err := os.WriteFile(cli, []byte(script), 0o755); err != nil {
		t.Fatal(err)
	}
	return cli, log
}

func env(values map[string]string) func(string) string {
	return func(key string) string { return values[key] }
}

func TestStatusCallsTheAppForTheCallingTerminal(t *testing.T) {
	cli, log := fakeCLI(t, "exit 0")
	var stderr bytes.Buffer
	code := cmdStatus([]string{"needs_input", "approval"},
		env(map[string]string{"CMUX_SURFACE_ID": "S-1", "CMUX_BUNDLED_CLI_PATH": cli}), &stderr)
	if code != 0 || stderr.Len() != 0 {
		t.Fatalf("got %d %q", code, stderr.String())
	}
	data, err := os.ReadFile(log)
	if err != nil {
		t.Fatal(err)
	}
	args := strings.Split(strings.TrimSpace(string(data)), "\n")
	if len(args) != 3 || args[0] != "rpc" || args[1] != statusMethod {
		t.Fatalf("args %q", args)
	}
	var params map[string]string
	if err := json.Unmarshal([]byte(args[2]), &params); err != nil {
		t.Fatal(err)
	}
	want := map[string]string{"state": "needs_input", "waiting_on": "approval", "surface_id": "S-1"}
	if len(params) != len(want) {
		t.Fatalf("params %v", params)
	}
	for k, v := range want {
		if params[k] != v {
			t.Fatalf("params %v", params)
		}
	}
}

func TestStatusOutsideTheAppDoesNothing(t *testing.T) {
	cli, log := fakeCLI(t, "exit 0")
	var stderr bytes.Buffer
	if code := cmdStatus([]string{"working"}, env(map[string]string{"CMUX_BUNDLED_CLI_PATH": cli}), &stderr); code != 0 {
		t.Fatalf("got %d", code)
	}
	if _, err := os.Stat(log); err == nil || stderr.Len() != 0 {
		t.Fatalf("the app was called or something was printed: %q", stderr.String())
	}
}

func TestStatusIgnoresAFailingOrSlowApp(t *testing.T) {
	failing, _ := fakeCLI(t, "echo 'method not found' >&2; exit 1")
	var stderr bytes.Buffer
	e := map[string]string{"CMUX_SURFACE_ID": "S-1", "CMUX_BUNDLED_CLI_PATH": failing}
	if code := cmdStatus([]string{"idle"}, env(e), &stderr); code != 0 || stderr.Len() != 0 {
		t.Fatalf("got %d %q", code, stderr.String())
	}
	withoutInstalledApp(t)
	missing := map[string]string{"CMUX_SURFACE_ID": "S-1", "CMUX_BUNDLED_CLI_PATH": "/nonexistent/cmux"}
	if code := cmdStatus([]string{"idle"}, env(missing), &stderr); code != 0 || stderr.Len() != 0 {
		t.Fatalf("got %d %q", code, stderr.String())
	}
	slow, _ := fakeCLI(t, "exec sleep 5")
	defer func(d time.Duration) { statusTimeout = d }(statusTimeout)
	statusTimeout = 200 * time.Millisecond
	start := time.Now()
	e["CMUX_BUNDLED_CLI_PATH"] = slow
	if code := cmdStatus([]string{"working"}, env(e), &stderr); code != 0 {
		t.Fatalf("got %d", code)
	}
	if took := time.Since(start); took > 2*time.Second {
		t.Fatalf("waited %v on a slow app", took)
	}
}

func TestStatusRefusesAMalformedLine(t *testing.T) {
	for _, args := range [][]string{{}, {"busy"}, {"working", "approval"}, {"needs_input", "money"}, {"idle", "a", "b"}} {
		var stderr bytes.Buffer
		if code := cmdStatus(args, env(map[string]string{"CMUX_SURFACE_ID": "S-1"}), &stderr); code != 1 ||
			!strings.Contains(stderr.String(), "usage: proj status") {
			t.Errorf("%q: got %d %q", args, code, stderr.String())
		}
	}
}
