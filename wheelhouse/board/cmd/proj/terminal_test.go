package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strings"
	"syscall"
	"testing"
	"time"
)

// TestMain lets the test binary stand in for the app's CLI: with PROJ_FAKE_CMUX set it answers
// new-split by running the typed line in the background, its output going to a file that
// read-screen then returns, as a terminal would show it.
func TestMain(m *testing.M) {
	if dir := os.Getenv("PROJ_FAKE_CMUX"); dir != "" {
		os.Exit(fakeApp(dir, os.Args[1:]))
	}
	os.Exit(m.Run())
}

func fakeApp(dir string, args []string) int {
	log, _ := os.OpenFile(filepath.Join(dir, "calls"), os.O_APPEND|os.O_CREATE|os.O_WRONLY, 0o600)
	fmt.Fprintln(log, strings.Join(args, " "))
	log.Close()
	screen := filepath.Join(dir, "screen")
	switch args[0] {
	case "new-split":
		typed := ""
		for i, a := range args {
			if a == "--command" {
				typed = args[i+1]
			}
		}
		out, _ := os.OpenFile(screen, os.O_APPEND|os.O_CREATE|os.O_WRONLY, 0o600)
		fmt.Fprintf(out, "~/work %%%s\n", typed)
		cmd := exec.Command("/bin/sh", "-c", typed)
		cmd.Stdout, cmd.Stderr = out, out
		if cmd.Start() != nil {
			return 1
		}
		fmt.Println(`{"surface_id":"SPLIT-ID","surface_ref":"surface:9","pane_ref":"pane:4"}`)
	case "read-screen":
		ids := map[string]string{"surface:9": "SPLIT-ID", "SPLIT-ID": "SPLIT-ID", "surface:7": "OTHER-ID"}
		id, ok := ids[args[2]]
		if !ok {
			fmt.Fprintln(os.Stderr, "Error: not_found: Surface not found for the given surface_id")
			return 1
		}
		text := "a shell of its own\n"
		if id == "SPLIT-ID" {
			raw, _ := os.ReadFile(screen)
			text = string(raw) + "\n\n\n"
		}
		out, _ := json.Marshal(map[string]string{"text": text, "surface_id": id})
		fmt.Println(string(out))
	default:
		fmt.Fprintln(os.Stderr, "Error: unexpected command")
		return 1
	}
	return 0
}

func useFakeCmux(t *testing.T) string {
	t.Helper()
	dir := t.TempDir()
	t.Setenv("PROJ_FAKE_CMUX", dir)
	t.Setenv("CMUX_BIN", os.Args[0])
	t.Setenv("CMUX_SURFACE_ID", "AGENT-ID")
	t.Setenv("TMPDIR", t.TempDir())
	return dir
}

func captureStdout(t *testing.T, f func() error) (string, error) {
	t.Helper()
	r, w, err := os.Pipe()
	if err != nil {
		t.Fatal(err)
	}
	saved := os.Stdout
	os.Stdout = w
	runErr := f()
	os.Stdout = saved
	w.Close()
	out, _ := io.ReadAll(r)
	return string(out), runErr
}

// fakeClock advances only when the waiter sleeps.
type fakeClock struct{ at time.Time }

func (c *fakeClock) now() time.Time        { return c.at }
func (c *fakeClock) sleep(d time.Duration) { c.at = c.at.Add(d) }
func newFakeClock() *fakeClock             { return &fakeClock{at: time.Unix(1_800_000_000, 0)} }
func screens(frames ...string) func() (string, error) {
	i := 0
	return func() (string, error) {
		frame := frames[min(i, len(frames)-1)]
		i++
		if frame == "<gone>" {
			return "", errTerminalGone
		}
		return frame, nil
	}
}

func testWaiter(read func() (string, error), until string) (*waiter, *fakeClock) {
	clock := newFakeClock()
	w := &waiter{read: read, timeout: 10 * time.Second, poll: time.Second, now: clock.now, sleep: clock.sleep}
	if until != "" {
		w.until = regexp.MustCompile(until)
	}
	return w, clock
}

func TestWaitReturnsWhenThePatternAppears(t *testing.T) {
	w, _ := testWaiter(screens("$ npm run dev\n", "$ npm run dev\nbuilding\n", "$ npm run dev\nbuilding\nLocal: http://localhost:5173\n"), `Local:\s+http`)
	r, err := w.wait()
	if err != nil || r.outcome != matched || r.elapsed != 2*time.Second {
		t.Fatalf("got %+v, %v", r, err)
	}
	if code := w.report(r, "surface:9", 1); code != 0 {
		t.Errorf("exit code %d for a match", code)
	}
}

func TestWaitTimesOutWhenThePatternNeverAppears(t *testing.T) {
	w, _ := testWaiter(screens("building\n"), `ready`)
	r, err := w.wait()
	if err != nil || r.outcome != timedOut || r.elapsed != 10*time.Second || r.text != "building\n" {
		t.Fatalf("got %+v, %v", r, err)
	}
	if code := w.report(r, "surface:9", 5); code != exitTimedOut {
		t.Errorf("exit code %d for a timeout", code)
	}
}

func TestWaitStopsWhenTheTerminalCloses(t *testing.T) {
	w, _ := testWaiter(screens("building\n", "<gone>"), `ready`)
	r, err := w.wait()
	if err != nil || r.outcome != gone || r.text != "building\n" {
		t.Fatalf("got %+v, %v", r, err)
	}
	if code := w.report(r, "surface:9", 5); code != exitNoMore {
		t.Errorf("exit code %d for a closed terminal", code)
	}
}

func TestWaitStopsOnAnErrorFromTheApp(t *testing.T) {
	w, _ := testWaiter(func() (string, error) { return "", errors.New("socket not found") }, `ready`)
	if _, err := w.wait(); err == nil {
		t.Fatal("an unreachable app was taken for an answer")
	}
}

// runFrames plays a run: the screen and the run's progress, frame by frame.
func runWaiter(until string, exit bool, frames []string, progress []runProgress) (*waiter, *fakeClock) {
	w, clock := testWaiter(screens(frames...), until)
	w.exit = exit
	w.header = runHeader("go test ./...")
	w.typed = runDir("/tmp/wheelhouse-run/run-1").typedLine()
	i := 0
	w.progress = func() runProgress {
		p := progress[min(i, len(progress)-1)]
		i++
		return p
	}
	return w, clock
}

func TestWaitForExitGivesTheCommandsStatusAndItsLastOutput(t *testing.T) {
	running := runProgress{started: true}
	done := runProgress{started: true, ended: true, status: 3}
	frames := []string{
		"% /bin/sh '/tmp/wheelhouse-run/run-1/run'\n$ go test ./...\nok  pkg/a\n",
		"% /bin/sh '/tmp/wheelhouse-run/run-1/run'\n$ go test ./...\nok  pkg/a\n",
		"% /bin/sh '/tmp/wheelhouse-run/run-1/run'\n$ go test ./...\nok  pkg/a\nFAIL pkg/b\n%\n\n",
	}
	w, _ := runWaiter("", true, frames, []runProgress{running, done})
	r, err := w.wait()
	if err != nil || r.outcome != ended || r.status != 3 {
		t.Fatalf("got %+v, %v", r, err)
	}
	if r.text != "ok  pkg/a\nFAIL pkg/b\n%\n\n" {
		t.Errorf("the output written just before the end was missed: %q", r.text)
	}
	if got := tailLines(r.text, 2); strings.Join(got, "|") != "FAIL pkg/b|%" {
		t.Errorf("tail: %q", got)
	}
	if code := w.report(r, "surface:9", 0); code != 3 {
		t.Errorf("exit code %d, want the command's 3", code)
	}
}

func TestWaitForAPatternStopsWhenTheCommandEndsFirst(t *testing.T) {
	done := runProgress{started: true, ended: true, status: 0}
	w, _ := runWaiter("listening", false, []string{"$ go test ./...\nbuilt\n"}, []runProgress{done})
	r, err := w.wait()
	if err != nil || r.outcome != ended {
		t.Fatalf("got %+v, %v", r, err)
	}
	if code := w.report(r, "surface:9", 0); code != exitNoMore {
		t.Errorf("exit code %d for a command that ended before a match", code)
	}
	w, _ = runWaiter("", true, []string{"$ go test ./...\n"}, []runProgress{{started: true, ended: true, status: -1}})
	r, _ = w.wait()
	if code := w.report(r, "surface:9", 0); code != exitNoMore {
		t.Errorf("exit code %d for a command that ended without a status", code)
	}
}

func TestWaitMatchesOnlyWhatTheCommandWrote(t *testing.T) {
	notStarted := runProgress{}
	running := runProgress{started: true}
	frames := []string{
		// The prompt and the typed line, before the run has started: nothing to match yet.
		"go ~/work %\n% /bin/sh '/tmp/wheelhouse-run/run-1/run'\n",
		// The header names the command, which holds the pattern.
		"go ~/work %\n% /bin/sh '/tmp/wheelhouse-run/run-1/run'\n$ go test ./...\n",
		"go ~/work %\n% /bin/sh '/tmp/wheelhouse-run/run-1/run'\n$ go test ./...\n--- go: done\n",
	}
	w, _ := runWaiter(`go`, false, frames, []runProgress{notStarted, running})
	r, err := w.wait()
	if err != nil || r.outcome != matched || r.elapsed != 2*time.Second || r.text != "--- go: done\n" {
		t.Fatalf("got %+v, %v", r, err)
	}
}

func TestWaitFindsAWrappedHeaderAndManagesWithoutOne(t *testing.T) {
	w, _ := runWaiter(`test`, false, nil, nil)
	running := runProgress{started: true}
	if out, ok := w.output("$ go te\nst ./...\nall tests passed\n", running); !ok || out != "all tests passed\n" {
		t.Errorf("a wrapped header: %q, %v", out, ok)
	}
	if out, ok := w.output("% /bin/sh '/tmp/wheelhouse-run/run-1/\nrun'\ncleared\n", running); !ok || strings.Contains(out, "wheelhouse") {
		t.Errorf("without the header the typed line stays: %q, %v", out, ok)
	}
	if _, ok := w.output("% /bin/sh '/tmp/wheelhouse-run/run-1/run'\n", runProgress{}); ok {
		t.Error("the screen counted before the run started")
	}
}

func TestRunProgressComesFromTheFilesTheScriptWrites(t *testing.T) {
	d := runDir(t.TempDir())
	alive := true
	saved := processAlive
	processAlive = func(int) bool { return alive }
	t.Cleanup(func() { processAlive = saved })

	if p := d.progress(); p.started {
		t.Errorf("no pid yet: %+v", p)
	}
	writeFile(t, filepath.Join(string(d), "pid"), "4242\n")
	if p := d.progress(); !p.started || p.ended {
		t.Errorf("a live process: %+v", p)
	}
	alive = false
	if p := d.progress(); !p.ended || p.status != -1 {
		t.Errorf("a process gone without a status: %+v", p)
	}
	writeFile(t, filepath.Join(string(d), "status"), "7\n")
	if p := d.progress(); !p.ended || p.status != 7 {
		t.Errorf("a status: %+v", p)
	}
}

func TestRunCleansUpOldRunsThatEnded(t *testing.T) {
	root := t.TempDir()
	now := time.Now()
	saved := processAlive
	processAlive = func(pid int) bool { return pid == 2 }
	t.Cleanup(func() { processAlive = saved })

	run := func(name, pid string, age time.Duration) string {
		dir := filepath.Join(root, name)
		writeFile(t, filepath.Join(dir, "cmd"), "true\n")
		if pid != "" {
			writeFile(t, filepath.Join(dir, "pid"), pid+"\n")
		}
		if err := os.Symlink(dir, filepath.Join(root, name+"-ID")); err != nil {
			t.Fatal(err)
		}
		at := now.Add(-age)
		if err := os.Chtimes(dir, at, at); err != nil {
			t.Fatal(err)
		}
		return dir
	}
	run("run-old-dead", "1", 25*time.Hour)
	run("run-old-never-started", "", 25*time.Hour)
	run("run-old-alive", "2", 25*time.Hour)
	run("run-recent-dead", "1", time.Hour)
	if err := os.Symlink(filepath.Join(root, "run-gone"), filepath.Join(root, "GONE-ID")); err != nil {
		t.Fatal(err)
	}

	cleanRuns(root, now)
	for name, kept := range map[string]bool{
		"run-old-dead": false, "run-old-never-started": false, "run-old-alive": true, "run-recent-dead": true,
	} {
		for _, entry := range []string{name, name + "-ID"} {
			_, err := os.Lstat(filepath.Join(root, entry))
			if kept && err != nil {
				t.Errorf("%s was removed", entry)
			}
			if !kept && !errors.Is(err, os.ErrNotExist) {
				t.Errorf("%s was kept", entry)
			}
		}
	}
	if _, err := os.Lstat(filepath.Join(root, "GONE-ID")); !errors.Is(err, os.ErrNotExist) {
		t.Error("a link to a removed run was kept")
	}

	cleanRuns(filepath.Join(root, "missing"), now)
}

func TestTheRunScriptRecordsTheCommandsStatus(t *testing.T) {
	t.Setenv("TMPDIR", t.TempDir())
	work := t.TempDir()
	for _, tc := range []struct {
		command string
		status  int
	}{
		{"pwd; exit 3", 3},
		{"kill -INT $$", 130},
		{"true", 0},
	} {
		d, err := newRun(work, tc.command)
		if err != nil {
			t.Fatal(err)
		}
		out, err := exec.Command("/bin/sh", "-c", d.typedLine()).CombinedOutput()
		if err != nil {
			t.Fatalf("%s: %v\n%s", tc.command, err, out)
		}
		if !strings.HasPrefix(string(out), runHeader(tc.command)+"\n") {
			t.Errorf("%s: no header first:\n%s", tc.command, out)
		}
		if p := d.progress(); !p.ended || p.status != tc.status {
			t.Errorf("%s: %+v, want status %d", tc.command, p, tc.status)
		}
		if tc.command == "pwd; exit 3" {
			if !strings.Contains(string(out), work) {
				t.Errorf("the command did not run in %s:\n%s", work, out)
			}
		}
	}
}

func TestTheRunScriptOutlivesACtrlC(t *testing.T) {
	t.Setenv("TMPDIR", t.TempDir())
	d, err := newRun(t.TempDir(), "sleep 20")
	if err != nil {
		t.Fatal(err)
	}
	cmd := exec.Command("/bin/sh", "-c", d.typedLine())
	cmd.SysProcAttr = &syscall.SysProcAttr{Setpgid: true}
	if err := cmd.Start(); err != nil {
		t.Fatal(err)
	}
	for i := 0; !d.progress().started && i < 100; i++ {
		time.Sleep(20 * time.Millisecond)
	}
	time.Sleep(100 * time.Millisecond)
	// A Ctrl-C reaches the terminal's whole foreground process group.
	if err := syscall.Kill(-cmd.Process.Pid, syscall.SIGINT); err != nil {
		t.Fatal(err)
	}
	_ = cmd.Wait()
	if p := d.progress(); !p.ended || p.status != 130 {
		t.Errorf("after a Ctrl-C: %+v, want status 130", p)
	}
}

func TestCommandLineQuotesTheWordsOfOneCommand(t *testing.T) {
	if got := commandLine([]string{"npm run dev && echo ok"}); got != "npm run dev && echo ok" {
		t.Errorf("one argument: %q", got)
	}
	if got := commandLine([]string{"go", "test", "./...", "-run", "TestA|TestB"}); got != "go test ./... -run 'TestA|TestB'" {
		t.Errorf("several: %q", got)
	}
}

func TestRunOpensASplitWithoutFocusAndWaitsForItsEnd(t *testing.T) {
	fake := useFakeCmux(t)
	out, err := captureStdout(t, func() error {
		return cmdRun([]string{"--exit", "--timeout", "20", "--tail", "3", "--", "echo one; echo two; exit 4"})
	})
	if code, ok := err.(exitStatus); !ok || code != 4 {
		t.Fatalf("want exit status 4, got %v\n%s", err, out)
	}
	if out != "surface:9\none\ntwo\n" {
		t.Errorf("stdout:\n%s", out)
	}
	calls := readFile(t, filepath.Join(fake, "calls"))
	if !strings.Contains(calls, "new-split right --surface AGENT-ID --focus false --command  /bin/sh ") {
		t.Errorf("the split was not made beside the caller without focus:\n%s", calls)
	}
	if strings.Contains(calls, "focus true") || strings.Contains(calls, "focus-") {
		t.Errorf("focus was moved:\n%s", calls)
	}
}

func TestWaitOnATerminalRunStartedEarlier(t *testing.T) {
	useFakeCmux(t)
	out, err := captureStdout(t, func() error {
		return cmdRun([]string{"--down", "sh", "-c", "sleep 0.3; echo listening on 3000; sleep 1"})
	})
	if err != nil || out != "surface:9\n" {
		t.Fatalf("run without a wait: %v\n%s", err, out)
	}
	out, err = captureStdout(t, func() error {
		return cmdWait([]string{"surface:9", "--until", `listening on \d+`, "--timeout", "20"})
	})
	if err != nil || !strings.Contains(out, "listening on 3000") {
		t.Fatalf("wait --until: %v\n%s", err, out)
	}
	out, err = captureStdout(t, func() error { return cmdWait([]string{"surface:9", "--exit", "--timeout", "20"}) })
	if err != nil {
		t.Fatalf("wait --exit: %v\n%s", err, out)
	}
}

func TestWaitRefusesWhatItCannotTell(t *testing.T) {
	useFakeCmux(t)
	if err := cmdWait([]string{"surface:7", "--exit"}); err == nil || !strings.Contains(err.Error(), "--until") {
		t.Errorf("--exit on a terminal proj run did not start: %v", err)
	}
	if err := cmdWait([]string{"surface:1", "--until", "x"}); err == nil || !strings.Contains(err.Error(), "no terminal") {
		t.Errorf("a terminal that is not there: %v", err)
	}
	for _, args := range [][]string{{"surface:9"}, {"surface:9", "--exit", "--until", "x"}, {"surface:9", "--until", "("}} {
		if err := cmdWait(args); err == nil {
			t.Errorf("accepted %q", args)
		}
	}
	if err := cmdRun([]string{"--exit", "--until", "x", "--", "true"}); err == nil {
		t.Error("run took --exit and --until together")
	}
	t.Setenv("CMUX_SURFACE_ID", "")
	if err := cmdRun([]string{"--", "true"}); err == nil || !strings.Contains(err.Error(), "terminal of Wheelhouse IDE") {
		t.Errorf("run outside the app: %v", err)
	}
}
