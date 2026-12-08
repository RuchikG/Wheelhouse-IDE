package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"syscall"
	"time"
)

// proj run starts a command in a split beside the caller's terminal, without taking the user's
// focus, and proj wait waits on a terminal until its text matches a pattern or, for a terminal
// proj run started, until the command ends. Both read the terminal through the app's
// read-screen. The end of a command is known from the files its wrapper script writes: its
// process id when it starts and its exit status when it ends, so it rests on the process and
// not on what the screen shows.
const (
	waitTimeoutDefault = 60 * time.Second
	waitPoll           = 500 * time.Millisecond
	tailDefault        = 20
	// How much of a terminal is read on each poll, scrollback included.
	readLines = 2000

	// Exit codes of proj run and proj wait besides 0 (matched) and the command's own status.
	exitTimedOut = 124
	exitNoMore   = 125
)

// exitStatus ends proj with a code and no message of its own.
type exitStatus int

func (e exitStatus) Error() string { return "exit status " + strconv.Itoa(int(e)) }

var errTerminalGone = errors.New("the terminal is gone")

// runRoot holds one folder per proj run, and a link to it named after the terminal's id.
func runRoot() string { return filepath.Join(os.TempDir(), "wheelhouse-run") }

// runDir is the folder of one proj run: the command (cmd), the script the terminal runs (run),
// and what that script writes: pid when it starts, status when the command ends.
type runDir string

type runProgress struct {
	started, ended bool
	// The command's exit status; -1 when it ended without one (killed, or its terminal closed).
	status int
}

var processAlive = func(pid int) bool {
	err := syscall.Kill(pid, 0)
	return err == nil || errors.Is(err, syscall.EPERM)
}

func (d runDir) status() (int, bool) {
	raw, err := os.ReadFile(filepath.Join(string(d), "status"))
	if err != nil {
		return 0, false
	}
	code, err := strconv.Atoi(strings.TrimSpace(string(raw)))
	return code, err == nil
}

func (d runDir) progress() runProgress {
	if code, ok := d.status(); ok {
		return runProgress{started: true, ended: true, status: code}
	}
	raw, err := os.ReadFile(filepath.Join(string(d), "pid"))
	if err != nil {
		return runProgress{}
	}
	pid, err := strconv.Atoi(strings.TrimSpace(string(raw)))
	if err != nil || processAlive(pid) {
		return runProgress{started: true}
	}
	// The status is written just before the script exits.
	if code, ok := d.status(); ok {
		return runProgress{started: true, ended: true, status: code}
	}
	return runProgress{started: true, ended: true, status: -1}
}

// header is the line the script prints before the command's output; wait matches only below it,
// so the command line itself never counts as output.
func (d runDir) header() string {
	raw, err := os.ReadFile(filepath.Join(string(d), "cmd"))
	if err != nil {
		return ""
	}
	return runHeader(string(raw))
}

func runHeader(command string) string { return "$ " + strings.Join(strings.Fields(command), " ") }

// typedLine is what proj run types into the new terminal. The leading space keeps it out of the
// shell's history where the shell ignores lines that start with one.
func (d runDir) typedLine() string { return " /bin/sh " + shellQuote(filepath.Join(string(d), "run")) }

// runScript runs the command from dir under /bin/sh, whatever the user's shell is. The trap
// keeps the script alive through a Ctrl-C so the command's status is still written; the
// command itself gets the signal as usual.
func runScript(d runDir, dir, command string) string {
	at := func(name string) string { return shellQuote(filepath.Join(string(d), name)) }
	return "printf '%s\\n' " + shellQuote(runHeader(command)) + "\n" +
		"echo $$ >" + at("pid") + "\n" +
		"trap : INT\n" +
		"cd " + shellQuote(dir) + " && /bin/sh " + at("cmd") + "\n" +
		"echo $? >" + at("status.part") + " && mv " + at("status.part") + " " + at("status") + "\n"
}

// runKeep is how long a run folder stays after its command ended.
const runKeep = 24 * time.Hour

// cleanRuns removes the run folders under root that are older than runKeep and whose script is
// not running, and the terminal links left pointing at nothing. It is best effort: what cannot
// be read or removed stays.
func cleanRuns(root string, now time.Time) {
	entries, err := os.ReadDir(root)
	if err != nil {
		return
	}
	for _, e := range entries {
		if !e.IsDir() || !strings.HasPrefix(e.Name(), "run-") {
			continue
		}
		info, err := e.Info()
		if err != nil || now.Sub(info.ModTime()) < runKeep {
			continue
		}
		d := runDir(filepath.Join(root, e.Name()))
		if !d.mayBeRunning() {
			_ = os.RemoveAll(string(d))
		}
	}
	for _, e := range entries {
		if e.Type()&os.ModeSymlink == 0 {
			continue
		}
		link := filepath.Join(root, e.Name())
		if _, err := os.Stat(link); errors.Is(err, os.ErrNotExist) {
			_ = os.Remove(link)
		}
	}
}

// mayBeRunning is false only when the run's script never started or its process is gone.
func (d runDir) mayBeRunning() bool {
	raw, err := os.ReadFile(filepath.Join(string(d), "pid"))
	if errors.Is(err, os.ErrNotExist) {
		return false
	}
	if err != nil {
		return true
	}
	pid, err := strconv.Atoi(strings.TrimSpace(string(raw)))
	return err != nil || processAlive(pid)
}

func newRun(dir, command string) (runDir, error) {
	root := runRoot()
	if err := os.MkdirAll(root, 0o700); err != nil {
		return "", err
	}
	path, err := os.MkdirTemp(root, "run-")
	if err != nil {
		return "", err
	}
	d := runDir(path)
	if err := os.WriteFile(filepath.Join(path, "cmd"), []byte(command+"\n"), 0o600); err != nil {
		return "", err
	}
	return d, os.WriteFile(filepath.Join(path, "run"), []byte(runScript(d, dir, command)), 0o600)
}

// runOf is the proj run that started the terminal with this id, if one did.
func runOf(surfaceID string) (runDir, bool) {
	if surfaceID == "" {
		return "", false
	}
	path, err := filepath.EvalSymlinks(filepath.Join(runRoot(), surfaceID))
	if err != nil {
		return "", false
	}
	return runDir(path), true
}

// commandLine is the shell command proj run is given: one argument is a command line as it
// stands, several are the words of one command.
func commandLine(args []string) string {
	if len(args) == 1 {
		return args[0]
	}
	safe := regexp.MustCompile(`^[A-Za-z0-9_@%+=:,./-]+$`)
	words := make([]string, len(args))
	for i, a := range args {
		if safe.MatchString(a) {
			words[i] = a
		} else {
			words[i] = shellQuote(a)
		}
	}
	return strings.Join(words, " ")
}

// lenient matches text as a terminal shows it: a long line may be wrapped anywhere and runs of
// blanks may change.
func lenient(text string) *regexp.Regexp {
	var parts []string
	for _, field := range strings.Fields(text) {
		var runes []string
		for _, r := range field {
			runes = append(runes, regexp.QuoteMeta(string(r)))
		}
		parts = append(parts, strings.Join(runes, `\n?`))
	}
	return regexp.MustCompile(strings.Join(parts, `\s+`))
}

type waitOutcome int

const (
	matched waitOutcome = iota
	ended
	timedOut
	gone
)

type waitResult struct {
	outcome waitOutcome
	// The command's exit status when it ended; -1 when it ended without one.
	status  int
	text    string
	elapsed time.Duration
}

// waiter polls a terminal until its text matches `until`, or, with `exit`, until the command
// that proj run started in it ends. Without `exit`, a run that ends first stops the wait too.
type waiter struct {
	read func() (string, error)
	// progress is nil for a terminal proj run did not start.
	progress func() runProgress
	// header and typed are the run's first line of output and the line typed to start it.
	header, typed string
	until         *regexp.Regexp
	exit          bool
	timeout, poll time.Duration
	now           func() time.Time
	sleep         func(time.Duration)
}

// output is the part of the terminal's text that the command wrote, and whether it can be
// matched yet.
func (w *waiter) output(text string, p runProgress) (string, bool) {
	if w.progress == nil {
		return text, true
	}
	if w.header != "" {
		if loc := lastMatch(lenient(w.header), text); loc != nil {
			rest := text[loc[1]:]
			if i := strings.IndexByte(rest, '\n'); i >= 0 {
				return rest[i+1:], true
			}
			return "", true
		}
	}
	if !p.started {
		return "", false
	}
	// The header was cleared or scrolled away: everything but the line that started the run.
	return lenient(strings.TrimSpace(w.typed)).ReplaceAllString(text, ""), true
}

func lastMatch(re *regexp.Regexp, text string) []int {
	all := re.FindAllStringIndex(text, -1)
	if len(all) == 0 {
		return nil
	}
	return all[len(all)-1]
}

func (w *waiter) wait() (waitResult, error) {
	start := w.now()
	deadline := start.Add(w.timeout)
	endSeen := false
	last := ""
	for {
		var p runProgress
		if w.progress != nil {
			p = w.progress()
		}
		text, err := w.read()
		elapsed := w.now().Sub(start)
		if errors.Is(err, errTerminalGone) {
			if p.ended {
				return waitResult{outcome: ended, status: p.status, text: last, elapsed: elapsed}, nil
			}
			return waitResult{outcome: gone, text: last, elapsed: elapsed}, nil
		}
		if err != nil {
			return waitResult{}, err
		}
		out, ready := w.output(text, p)
		if ready {
			last = out
		}
		if ready && w.until != nil && w.until.MatchString(out) {
			return waitResult{outcome: matched, text: out, elapsed: elapsed}, nil
		}
		switch {
		case p.ended && endSeen:
			return waitResult{outcome: ended, status: p.status, text: last, elapsed: elapsed}, nil
		case p.ended:
			// What the command wrote just before it ended can reach the screen a moment later.
			endSeen = true
		case !w.now().Before(deadline):
			return waitResult{outcome: timedOut, text: last, elapsed: elapsed}, nil
		}
		w.sleep(w.poll)
	}
}

// report prints the last lines of the output and what happened, and returns the exit code.
func (w *waiter) report(r waitResult, terminal string, tail int) int {
	if lines := tailLines(r.text, tail); len(lines) > 0 {
		fmt.Println(strings.Join(lines, "\n"))
	}
	took := r.elapsed.Round(time.Second).String()
	var code int
	var what string
	switch r.outcome {
	case matched:
		what = "the output matched after " + took
	case ended:
		code = exitNoMore
		switch {
		case r.status < 0:
			what = "the command ended without an exit status"
		case w.exit:
			code = r.status
			what = fmt.Sprintf("the command exited with %d after %s", r.status, took)
		default:
			what = fmt.Sprintf("the command exited with %d before the output matched", r.status)
		}
	case timedOut:
		code = exitTimedOut
		what = fmt.Sprintf("timed out after %s; %s is still open", took, terminal)
	case gone:
		code = exitNoMore
		what = terminal + " was closed"
	}
	fmt.Fprintln(os.Stderr, "proj:", what)
	return code
}

func tailLines(text string, n int) []string {
	lines := strings.Split(text, "\n")
	for i := range lines {
		lines[i] = strings.TrimRight(lines[i], " \t\r")
	}
	for len(lines) > 0 && lines[len(lines)-1] == "" {
		lines = lines[:len(lines)-1]
	}
	if n <= 0 {
		return nil
	}
	if len(lines) > n {
		lines = lines[len(lines)-n:]
	}
	return lines
}

// readTerminal reads a terminal's recent text through the app, and its id.
func readTerminal(terminal string) (text, id string, err error) {
	out, err := cmux("read-screen", "--surface", terminal, "--scrollback", "--lines", strconv.Itoa(readLines),
		"--json", "--id-format", "both")
	if err != nil {
		if strings.Contains(err.Error(), "not_found") {
			return "", "", errTerminalGone
		}
		return "", "", err
	}
	var screen struct {
		Text      string `json:"text"`
		SurfaceID string `json:"surface_id"`
	}
	if err := json.Unmarshal([]byte(out), &screen); err != nil {
		return "", "", fmt.Errorf("read-screen: unexpected output: %s", out)
	}
	return screen.Text, screen.SurfaceID, nil
}

type waitFlags struct {
	until   *regexp.Regexp
	exit    bool
	timeout time.Duration
	tail    int
}

// parse takes one of the flags run and wait share at args[i] and returns how many arguments it
// used, 0 when args[i] is not one of them.
func (f *waitFlags) parse(args []string, i int) (int, error) {
	value := func() (string, error) {
		if i+1 == len(args) {
			return "", fmt.Errorf("%s needs a value", args[i])
		}
		return args[i+1], nil
	}
	switch args[i] {
	case "--exit":
		f.exit = true
		return 1, nil
	case "--until":
		v, err := value()
		if err != nil {
			return 0, err
		}
		if f.until, err = regexp.Compile(v); err != nil {
			return 0, fmt.Errorf("--until: %v", err)
		}
		return 2, nil
	case "--timeout":
		v, err := value()
		if err != nil {
			return 0, err
		}
		if f.timeout, err = parseTimeout(v); err != nil {
			return 0, err
		}
		return 2, nil
	case "--tail":
		v, err := value()
		if err != nil {
			return 0, err
		}
		if f.tail, err = strconv.Atoi(v); err != nil || f.tail < 0 {
			return 0, errors.New("--tail takes a number of lines")
		}
		return 2, nil
	}
	return 0, nil
}

func parseTimeout(v string) (time.Duration, error) {
	if s, err := strconv.Atoi(v); err == nil && s > 0 {
		return time.Duration(s) * time.Second, nil
	}
	if d, err := time.ParseDuration(v); err == nil && d > 0 {
		return d, nil
	}
	return 0, fmt.Errorf("--timeout takes seconds or a duration such as 10m, not %q", v)
}

func (f *waitFlags) waiter(terminal string) *waiter {
	return &waiter{
		read: func() (string, error) {
			text, _, err := readTerminal(terminal)
			return text, err
		},
		until:   f.until,
		exit:    f.exit,
		timeout: f.timeout,
		poll:    waitPoll,
		now:     time.Now,
		sleep:   time.Sleep,
	}
}

func (w *waiter) follow(d runDir) {
	w.progress = d.progress
	w.header = d.header()
	w.typed = d.typedLine()
}

// cmdRun starts a command in a new split beside the caller's terminal, without focus, and prints
// the new terminal's id; with --until or --exit it then waits on it like proj wait.
func cmdRun(args []string) error {
	const usage = "usage: proj run [--until <regex> | --exit] [--timeout <seconds>] [--tail <lines>] [--down] -- <command>"
	f := waitFlags{timeout: waitTimeoutDefault, tail: tailDefault}
	direction := "right"
	var command []string
	for i := 0; i < len(args); i++ {
		if args[i] == "--" {
			command = args[i+1:]
			break
		}
		if args[i] == "--down" {
			direction = "down"
			continue
		}
		n, err := f.parse(args, i)
		if err != nil {
			return fmt.Errorf("%v\n%s", err, usage)
		}
		if n == 0 {
			if strings.HasPrefix(args[i], "--") {
				return errors.New(usage)
			}
			command = args[i:]
			break
		}
		i += n - 1
	}
	if len(command) == 0 || (f.exit && f.until != nil) {
		return errors.New(usage)
	}
	caller := os.Getenv("CMUX_SURFACE_ID")
	if caller == "" {
		return errors.New("proj run works in a terminal of Wheelhouse IDE: it opens a split beside it")
	}
	dir, err := os.Getwd()
	if err != nil {
		return err
	}
	cleanRuns(runRoot(), time.Now())
	d, err := newRun(dir, commandLine(command))
	if err != nil {
		return err
	}
	var split struct {
		SurfaceID  string `json:"surface_id"`
		SurfaceRef string `json:"surface_ref"`
	}
	if err := cmuxJSON(&split, "new-split", direction, "--surface", caller, "--focus", "false",
		"--command", d.typedLine(), "--id-format", "both"); err != nil {
		return err
	}
	if split.SurfaceID == "" {
		return errors.New("the app did not open the split here")
	}
	if err := os.Symlink(string(d), filepath.Join(runRoot(), split.SurfaceID)); err != nil {
		return err
	}
	terminal := split.SurfaceRef
	if terminal == "" {
		terminal = split.SurfaceID
	}
	fmt.Println(terminal)
	if !f.exit && f.until == nil {
		return nil
	}
	w := f.waiter(terminal)
	w.follow(d)
	r, err := w.wait()
	if err != nil {
		return err
	}
	if code := w.report(r, terminal, f.tail); code != 0 {
		return exitStatus(code)
	}
	return nil
}

// cmdWait waits on a terminal: until its text matches --until, or, for a terminal proj run
// started, until its command ends (--exit).
func cmdWait(args []string) error {
	const usage = "usage: proj wait <terminal> (--until <regex> | --exit) [--timeout <seconds>] [--tail <lines>]"
	f := waitFlags{timeout: waitTimeoutDefault, tail: tailDefault}
	terminal := ""
	for i := 0; i < len(args); i++ {
		n, err := f.parse(args, i)
		if err != nil {
			return fmt.Errorf("%v\n%s", err, usage)
		}
		if n == 0 {
			if strings.HasPrefix(args[i], "--") || terminal != "" {
				return errors.New(usage)
			}
			terminal = args[i]
			continue
		}
		i += n - 1
	}
	if terminal == "" || f.exit == (f.until != nil) {
		return errors.New(usage)
	}
	_, id, err := readTerminal(terminal)
	if errors.Is(err, errTerminalGone) {
		return fmt.Errorf("no terminal %s here", terminal)
	}
	if err != nil {
		return err
	}
	w := f.waiter(terminal)
	if d, ok := runOf(id); ok {
		w.follow(d)
	} else if f.exit {
		return fmt.Errorf("%s was not started with proj run, so its end cannot be told: wait with --until", terminal)
	}
	r, err := w.wait()
	if err != nil {
		return err
	}
	if code := w.report(r, terminal, f.tail); code != 0 {
		return exitStatus(code)
	}
	return nil
}
