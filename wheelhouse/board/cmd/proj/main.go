package main

import (
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"text/tabwriter"
	"time"
)

const usage = `proj - project workspaces on cmux

  proj init                  create the lanes, install the board and show it as the sidebar;
                             the first time, also add an example project
  proj new <name> [--dir <folder>] [--lane <lane>] [--summary <text>] [--agent <command>] [--no-open]
                             add a project and open it; with no arguments, show the app's form
  proj example               add the example project, or open it when it is there
  proj sync                  write the projects' links into the installed board again
  proj ls                    list projects with their lane, workspace and checkouts
  proj open <project> [--focus]
                             create the project's worktrees and workspace (no-op when already open)
  proj folder <project>      open the project's folder as an editor tab in its workspace (Wheelhouse IDE);
                             the folder on its host for a remote project
  proj adopt <project> [workspace]
                             turn an existing workspace (default: the current one) into the project's workspace
  proj lane <project> <lane> move a project to a lane (manifest and board)
  proj lane pull             copy lane moves made on the board back into the manifests
  proj rm <project>          take a closed project off the board; its file, its session
                             history and its memory move to <home>/archive
  proj brief <project>       write the project's brief for its agents, create its memory file when
                             there is none, and print where both are; a project on an SSH host
                             keeps both there (~/.wheelhouse), and Wheelhouse IDE passes
                             --remote-home <dir> [--since <unix seconds>] to brief it
  proj harness               show the harness agents are started on from the Agents panel
  proj harness set [<project>] <harness>
                             set it for every project, or for one project
  proj harness clear [<project>]
                             remove that setting
  proj status <state> [<waiting on>]
                             from a harness's hook: tell Wheelhouse IDE what the agent in this
                             terminal is doing (working, idle, needs_input with approval, question
                             or plan, ended); outside the app it does nothing
  proj link [<project>]      show a project's links, one per link kind
  proj link [<project>] <kind> <url>
                             set a project's link of that kind (the chip on its card)
  proj link rm [<project>] <kind>
                             remove it; without <project>, the current workspace's project is meant
  proj wt                    show every project checkout per repo, with conflicts
  proj wt rm <project>       remove a project's worktrees (branches stay; refuses when dirty)
  proj rules [--json]        list the event rules (on: in config.yaml and the project files)
                             and the ones left out because they are wrong
  proj check                 validate the manifests and the event rules
  proj name-tab <name>       name the tab this runs in; the name stays when the program in the tab
                             sets its own title
  proj run [--until <regex> | --exit] [--timeout <seconds>] [--tail <lines>] [--down] -- <command>
                             run a command in a new split beside this terminal without taking focus
                             and print its terminal; with --until, wait until its output matches,
                             with --exit, until it ends, then print the last lines of its output
  proj wait <terminal> (--until <regex> | --exit) [--timeout <seconds>] [--tail <lines>]
                             wait on a terminal the same way; --exit only for one proj run started.
                             Both exit 0 on a match, 124 on timeout, 125 when there is nothing left
                             to wait for (closed, or ended before a match), else with the command's status
  proj why [<project>] [--all] [--json]
                             say why each agent session is or is not on the board and in the Agents
                             panel (Wheelhouse IDE); safe to paste: no titles, names, folders or hosts

Settings live in <home>/config.yaml (all optional); a WHEELHOUSE_* variable overrides the file:
  WHEELHOUSE_HOME              directory holding projects/ and config.yaml (default: ~/.config/wheelhouse)
  worktrees                    where worktrees go (default: <home>/worktrees)        WHEELHOUSE_WORKTREES
  browser_profile              cmux browser profile for project tabs                 WHEELHOUSE_BROWSER_PROFILE
  agent_dir                    where agents start (default: the workspace directory) WHEELHOUSE_AGENT_DIR
  remote_host                  ssh destination for remote projects without a host    WHEELHOUSE_REMOTE_HOST
  remote_agent_dir             where agents start on the remote host                 WHEELHOUSE_REMOTE_AGENT_DIR
  harness                      the harness agents are started on from the Agents panel
  link_kinds                   the links a project can carry: a list of {title, icon}
  on                           event rules for every project: a list of {when, after, run}
  CMUX_BIN                     cmux CLI to drive (default: this terminal's app, else cmux on PATH, else the installed app's)
`

func main() {
	if len(os.Args) < 2 || os.Args[1] == "-h" || os.Args[1] == "--help" || os.Args[1] == "help" {
		fmt.Print(usage)
		return
	}
	if os.Args[1] == "status" {
		os.Exit(cmdStatus(os.Args[2:], os.Getenv, os.Stderr))
	}
	if err := run(os.Args[1], os.Args[2:]); err != nil {
		var code exitStatus
		if errors.As(err, &code) {
			os.Exit(int(code))
		}
		fmt.Fprintln(os.Stderr, "proj:", err)
		os.Exit(1)
	}
}

func run(cmd string, args []string) error {
	switch cmd {
	case "name-tab":
		return cmdNameTab(args)
	case "run":
		return cmdRun(args)
	case "wait":
		return cmdWait(args)
	}
	firstRun := false
	if cmd == "init" || cmd == "new" || cmd == "example" {
		var err error
		if firstRun, err = ensureHome(); err != nil {
			return err
		}
	}
	cfg, err := loadConfig()
	if err != nil {
		return err
	}
	all, err := loadAll(filepath.Join(cfg.home, "projects"))
	if err != nil {
		return err
	}
	switch cmd {
	case "init":
		return cmdInit(cfg, all, firstRun)
	case "new":
		return cmdNew(cfg, all, args)
	case "example":
		return cmdExample(cfg, all)
	case "sync":
		return cmdSync(cfg, all)
	case "ls":
		return cmdLs(cfg, all)
	case "check":
		return cmdCheck(cfg, all)
	case "open":
		return cmdOpen(cfg, all, args)
	case "folder":
		return cmdFolder(cfg, all, args)
	case "adopt":
		return cmdAdopt(cfg, all, args)
	case "lane":
		return cmdLane(all, args)
	case "rm":
		return cmdRemove(cfg, all, args)
	case "brief":
		return cmdBrief(cfg, all, args)
	case "harness":
		return cmdHarness(cfg, all, args)
	case "link":
		return cmdLink(cfg, all, args)
	case "wt":
		return cmdWt(cfg, all, args)
	case "why":
		return cmdWhy(all, args)
	case "rules":
		return cmdRules(cfg, all, args)
	}
	return fmt.Errorf("unknown command %q\n\n%s", cmd, usage)
}

func cmdInit(cfg *config, all []*Manifest, firstRun bool) error {
	if _, err := ensureLanes(); err != nil {
		return err
	}
	fmt.Println("lanes ready:", laneLabels())
	if err := ensureProfile(cfg.profile); err != nil {
		return err
	}
	dst, err := installBoard(cfg, all)
	if err != nil {
		return err
	}
	fmt.Println("board installed:", dst)
	if _, err := cmux("sidebar", "select", boardName); err != nil {
		fmt.Printf("warn  the board is not showing yet (%v); pick %s from the sidebar button's right-click menu\n", err, boardName)
	} else {
		fmt.Println("board showing as the sidebar")
	}
	if firstRun && len(all) == 0 {
		if err := cmdExample(cfg, all); err != nil {
			return err
		}
	}
	if appHas(newProjectMethod) {
		fmt.Println("add a project with the + at the top of the board, or: proj new <name> --dir <folder>")
	} else {
		fmt.Println("add a project with: proj new <name> --dir <folder>")
	}
	return nil
}

func cmdSync(cfg *config, all []*Manifest) error {
	if err := ensureProfile(cfg.profile); err != nil {
		return err
	}
	dst, err := installBoard(cfg, all)
	if err != nil {
		return err
	}
	fmt.Println("board written:", dst)
	return nil
}

func laneLabels() string {
	labels := make([]string, len(lanes))
	for i, l := range lanes {
		labels[i] = l.Label
	}
	return strings.Join(labels, " → ")
}

func ensureProfile(name string) error {
	if name == "" {
		return nil
	}
	out, err := cmux("browser", "profiles", "list")
	if err != nil {
		return err
	}
	for line := range strings.SplitSeq(out, "\n") {
		if fields := strings.Split(line, "\t"); fields[0] == name {
			return nil
		}
	}
	if _, err := cmux("browser", "profiles", "add", name); err != nil {
		return err
	}
	fmt.Printf("browser profile %q created; sign in once in a project tab, or copy your sign-ins from a browser: cmux browser import --to-profile %q\n", name, name)
	return nil
}

func cmdCheck(cfg *config, all []*Manifest) error {
	issues := append(ruleIssues("config.yaml", cfg.rules), validate(all, cfg.linkKinds)...)
	for _, i := range issues {
		fmt.Println(i)
	}
	if countErrors(issues) > 0 {
		return fmt.Errorf("%d manifest error(s)", countErrors(issues))
	}
	fmt.Printf("%d project(s) ok\n", len(all))
	return nil
}

func countErrors(issues []issue) int {
	n := 0
	for _, i := range issues {
		if !i.Warn {
			n++
		}
	}
	return n
}

func cmdLs(cfg *config, all []*Manifest) error {
	b, err := loadBoard()
	if err != nil {
		return err
	}
	tw := tabwriter.NewWriter(os.Stdout, 0, 0, 2, ' ', 0)
	fmt.Fprintln(tw, "PROJECT\tLANE\tWHERE\tWORKSPACE\tCHECKOUTS")
	for _, m := range all {
		lane, wsRef := m.Lane, "-"
		if ws := b.workspaceFor(m); ws != nil {
			wsRef = ws.Ref
			if live := b.liveLane(ws.Ref); live != "" && live != m.Lane {
				lane = fmt.Sprintf("%s (manifest: %s)", live, m.Lane)
			}
		}
		var repos []string
		for _, r := range m.Repos {
			label := filepath.Base(r.Path)
			if r.Branch != "" {
				label += "@" + r.Branch
			}
			if m.Location == locLocal {
				label += " [" + inspectRepo(cfg.worktrees, m.Slug, r).State + "]"
			}
			repos = append(repos, label)
		}
		fmt.Fprintf(tw, "%s\t%s\t%s\t%s\t%s\n", m.Slug, lane, m.Location, wsRef, strings.Join(repos, ", "))
	}
	return tw.Flush()
}

func cmdOpen(cfg *config, all []*Manifest, args []string) error {
	var slug string
	focus := false
	for _, a := range args {
		switch {
		case a == "--focus":
			focus = true
		case slug == "":
			slug = a
		default:
			return fmt.Errorf("unexpected argument %q", a)
		}
	}
	if slug == "" {
		return errors.New("usage: proj open <project> [--focus]")
	}
	m, err := findManifest(all, slug)
	if err != nil {
		return err
	}
	blocked := false
	for _, i := range validate(all, cfg.linkKinds) {
		if i.Slug == m.Slug {
			fmt.Println(i)
			blocked = blocked || !i.Warn
		}
	}
	if blocked {
		return errors.New("fix the manifest first")
	}

	refreshBoard(cfg, all)
	b, err := loadBoard()
	if err != nil {
		return err
	}
	if ws := b.workspaceFor(m); ws != nil {
		fmt.Printf("%s is already open (%s)\n", m.Name, ws.Ref)
		if focus {
			_, err = cmux("workspace", "select", ws.Ref)
		}
		return err
	}

	groups, err := ensureLanes()
	if err != nil {
		return err
	}
	if err := ensureProfile(cfg.profile); err != nil {
		return err
	}

	cwd := expandHome(m.Dir)
	var checkouts []string
	if m.Location == locRemote {
		cwd = m.Dir
		if cwd == "" && len(m.Repos) > 0 {
			cwd = m.Repos[0].Path
		}
	} else {
		for _, r := range m.Repos {
			dir, note, err := ensureCheckout(cfg.worktrees, m.Slug, r)
			if err != nil {
				return fmt.Errorf("repo %s: %w", r.Path, err)
			}
			fmt.Printf("checkout  %s", dir)
			if note != "" {
				fmt.Printf("  (%s)", note)
			}
			fmt.Println()
			checkouts = append(checkouts, dir)
			if cwd == "" {
				cwd = dir
			}
		}
		if cwd == "" {
			cwd, _ = os.UserHomeDir()
		}
	}

	var wsRef string
	if m.Location == locRemote {
		wsRef, err = openRemoteWorkspace(cfg, m, cwd, groups[m.Lane])
	} else {
		wsRef, err = openLocalWorkspace(cfg, m, cwd, checkouts, groups[m.Lane])
	}
	if err != nil {
		return err
	}
	fmt.Printf("workspace %s  %s  [%s]\n", wsRef, m.Name, m.Lane)
	if focus {
		_, err = cmux("workspace", "select", wsRef)
	}
	return err
}

// cmdAdopt puts a workspace that already exists on the board. It keeps the workspace's
// terminals as they are and only adds the project's name, summary and lane.
func cmdAdopt(cfg *config, all []*Manifest, args []string) error {
	if len(args) < 1 || len(args) > 2 {
		return errors.New("usage: proj adopt <project> [workspace]")
	}
	m, err := findManifest(all, args[0])
	if err != nil {
		return err
	}
	target := os.Getenv("CMUX_WORKSPACE_ID")
	if len(args) == 2 {
		target = args[1]
	}
	if target == "" {
		return errors.New("not inside a cmux workspace; pass the workspace ref")
	}
	b, err := loadBoard()
	if err != nil {
		return err
	}
	if ws := b.workspaceFor(m); ws != nil {
		return fmt.Errorf("%s already has a workspace (%s)", m.Name, ws.Ref)
	}
	groups, err := ensureLanes()
	if err != nil {
		return err
	}
	if _, err := cmux("rename-workspace", "--workspace", target, m.Name); err != nil {
		return err
	}
	if m.Summary != "" {
		if _, err := cmux("workspace-action", "--workspace", target, "--action", "set-description", "--description", m.Summary); err != nil {
			return err
		}
	}
	if _, err := cmux("workspace-group", "add", "--group", groups[m.Lane].Ref, "--workspace", target); err != nil {
		return err
	}
	fmt.Printf("adopted   %s  [%s]\n", m.Name, m.Lane)
	refreshBoard(cfg, all)
	return ensureProfile(cfg.profile)
}

// agentDir is where an agent starts: its own dir, else the configured shared directory, else
// the workspace directory.
func agentDir(cfg *config, a Agent, cwd string) string {
	if a.Dir != "" {
		return expandHome(a.Dir)
	}
	if cfg.agentDir != "" {
		return cfg.agentDir
	}
	return cwd
}

func agentCommand(cfg *config, a Agent, cwd string) string {
	dir := agentDir(cfg, a, cwd)
	if dir == cwd {
		return a.Command
	}
	return "cd " + shellQuote(dir) + " && " + a.Command
}

func shellQuote(s string) string {
	return "'" + strings.ReplaceAll(s, "'", `'\''`) + "'"
}

func openLocalWorkspace(cfg *config, m *Manifest, cwd string, checkouts []string, lane group) (string, error) {
	args := []string{
		"new-workspace", "--name", m.Name, "--cwd", cwd, "--focus", "false",
		"--group", lane.Ref, "--group-placement", "end",
		"--env", "IDE_PROJECT=" + m.Slug, "--env", "IDE_PROJECT_MANIFEST=" + m.File,
		"--env", "IDE_PROJECT_CHECKOUTS=" + strings.Join(checkouts, ":"),
	}
	if m.Summary != "" {
		args = append(args, "--description", m.Summary)
	}
	if len(m.Agents) > 0 && m.Agents[0].Command != "" {
		args = append(args, "--command", agentCommand(cfg, m.Agents[0], cwd))
	}
	out, err := cmux(args...)
	if err != nil {
		return "", err
	}
	fields := strings.Fields(out)
	if len(fields) == 0 || !strings.HasPrefix(fields[len(fields)-1], "workspace:") {
		return "", fmt.Errorf("cmux new-workspace: unexpected output: %s", out)
	}
	wsRef := fields[len(fields)-1]

	if len(m.Agents) > 0 && m.Agents[0].Name != "" {
		if _, err := cmux("rename-tab", "--workspace", wsRef, m.Agents[0].Name); err != nil {
			return "", err
		}
	}
	if len(m.Agents) > 1 {
		pane, err := firstPane(wsRef)
		if err != nil {
			return "", err
		}
		for _, a := range m.Agents[1:] {
			surfaceArgs := []string{"new-surface", "--type", "terminal", "--workspace", wsRef, "--pane", pane, "--working-directory", agentDir(cfg, a, cwd), "--focus", "false"}
			if a.Command != "" {
				surfaceArgs = append(surfaceArgs, "--command", a.Command)
			}
			var c created
			if err := cmuxJSON(&c, surfaceArgs...); err != nil {
				return "", err
			}
			if a.Name != "" {
				if _, err := cmux("rename-tab", "--workspace", wsRef, "--surface", c.SurfaceRef, a.Name); err != nil {
					return "", err
				}
			}
		}
	}
	return wsRef, nil
}

func openRemoteWorkspace(cfg *config, m *Manifest, cwd string, lane group) (string, error) {
	host := m.Host
	if host == "" {
		host = cfg.remoteHost
	}
	if host == "" {
		return "", errors.New("remote project without a host: set host in the manifest or remote_host in config.yaml")
	}
	args := []string{"ssh", host, "--name", m.Name, "--no-focus"}
	command, agent := remoteStartup(cfg, m, cwd)
	if command != "" {
		args = append(args, "--command", command)
	}
	if _, err := cmux(args...); err != nil {
		return "", err
	}
	if len(m.Agents) > 1 {
		fmt.Println("warn  only the first agent is started on a remote host; add the others by hand for now")
	}

	var ws *workspace
	for attempt := 0; attempt < 20 && ws == nil; attempt++ {
		b, err := loadBoard()
		if err != nil {
			return "", err
		}
		if ws = b.workspaceFor(m); ws == nil {
			time.Sleep(250 * time.Millisecond)
		}
	}
	if ws == nil {
		return "", fmt.Errorf("cmux ssh %s did not produce a workspace named %q", host, m.Name)
	}
	if agent != "" {
		if name := m.Agents[0].Name; name != "" {
			if _, err := cmux("rename-tab", "--workspace", ws.Ref, name); err != nil {
				return "", err
			}
		}
		if _, err := cmux("send", "--workspace", ws.Ref, agent+"\n"); err != nil {
			return "", err
		}
	}
	if m.Summary != "" {
		if _, err := cmux("workspace-action", "--workspace", ws.Ref, "--action", "set-description", "--description", m.Summary); err != nil {
			return "", err
		}
	}
	if _, err := cmux("workspace-group", "add", "--group", lane.Ref, "--workspace", ws.Ref); err != nil {
		return "", err
	}
	return ws.Ref, nil
}

// remoteStartup returns the remote terminal's command and the agent to type into it. The
// command ends in a login shell because the terminal closes when its command exits.
func remoteStartup(cfg *config, m *Manifest, cwd string) (command, agent string) {
	dir := cwd
	if len(m.Agents) > 0 && m.Agents[0].Command != "" {
		agent = m.Agents[0].Command
		if d := m.Agents[0].Dir; d != "" {
			dir = d
		} else if cfg.remoteAgentDir != "" {
			dir = cfg.remoteAgentDir
		}
	}
	if dir == "" {
		return "", agent
	}
	// Unquoted so the remote shell expands a leading ~.
	return "cd " + dir + ` && exec "${SHELL:-/bin/sh}" -l`, agent
}

func cmdLane(all []*Manifest, args []string) error {
	if len(args) == 1 && args[0] == "pull" {
		return pullLanes(all)
	}
	if len(args) != 2 {
		return fmt.Errorf("usage: proj lane <project> <%s>  |  proj lane pull", laneKeys())
	}
	m, err := findManifest(all, args[0])
	if err != nil {
		return err
	}
	lane, ok := laneByKey(args[1])
	if !ok {
		return fmt.Errorf("lane %q is not one of: %s", args[1], laneKeys())
	}
	if err := setManifestLane(m, lane.Key); err != nil {
		return err
	}
	b, err := loadBoard()
	if err != nil {
		return err
	}
	ws := b.workspaceFor(m)
	if ws == nil {
		fmt.Printf("%s → %s (manifest only; the project is not open)\n", m.Slug, lane.Label)
		return nil
	}
	groups, err := ensureLanes()
	if err != nil {
		return err
	}
	if _, err := cmux("workspace-group", "add", "--group", groups[lane.Key].Ref, "--workspace", ws.Ref); err != nil {
		return err
	}
	fmt.Printf("%s → %s\n", m.Slug, lane.Label)
	return nil
}

func pullLanes(all []*Manifest) error {
	b, err := loadBoard()
	if err != nil {
		return err
	}
	changed := 0
	for _, m := range all {
		ws := b.workspaceFor(m)
		if ws == nil {
			continue
		}
		live := b.liveLane(ws.Ref)
		if live == "" || live == m.Lane {
			continue
		}
		from := m.Lane
		if err := setManifestLane(m, live); err != nil {
			return err
		}
		fmt.Printf("%s: %s → %s\n", m.Slug, from, live)
		changed++
	}
	if changed == 0 {
		fmt.Println("manifests already match the board")
	}
	return nil
}

func cmdWt(cfg *config, all []*Manifest, args []string) error {
	if len(args) == 2 && args[0] == "rm" {
		m, err := findManifest(all, args[1])
		if err != nil {
			return err
		}
		if m.Location != locLocal {
			return errors.New("remote worktrees are not managed yet")
		}
		for _, r := range m.Repos {
			if !r.wantsWorktree() {
				continue
			}
			if err := removeWorktree(cfg.worktrees, m.Slug, r); err != nil {
				return fmt.Errorf("repo %s: %w", r.Path, err)
			}
			fmt.Println("removed", worktreeDir(cfg.worktrees, m.Slug, r))
		}
		// Only succeeds once the project directory is empty.
		_ = os.Remove(filepath.Join(cfg.worktrees, m.Slug))
		return nil
	}
	if len(args) > 0 && args[0] != "ls" {
		return errors.New("usage: proj wt [ls]  |  proj wt rm <project>")
	}

	type row struct{ repo, project, branch, state, dir string }
	var rows []row
	for _, m := range all {
		if m.Location != locLocal {
			continue
		}
		for _, r := range m.Repos {
			st := inspectRepo(cfg.worktrees, m.Slug, r)
			state := st.State
			if st.Detail != "" {
				state += ": " + st.Detail
			}
			if st.Dirty > 0 {
				state += fmt.Sprintf(" (%d changed)", st.Dirty)
			}
			branch := r.Branch
			if branch == "" {
				branch = "-"
			}
			rows = append(rows, row{filepath.Base(r.Path), m.Slug, branch, state, st.Dir})
		}
	}
	sort.SliceStable(rows, func(i, j int) bool { return rows[i].repo < rows[j].repo })
	tw := tabwriter.NewWriter(os.Stdout, 0, 0, 2, ' ', 0)
	fmt.Fprintln(tw, "REPO\tPROJECT\tBRANCH\tSTATE\tDIR")
	for _, r := range rows {
		fmt.Fprintf(tw, "%s\t%s\t%s\t%s\t%s\n", r.repo, r.project, r.branch, r.state, r.dir)
	}
	if err := tw.Flush(); err != nil {
		return err
	}
	for _, i := range validate(all, cfg.linkKinds) {
		if strings.HasPrefix(i.Msg, "repo ") {
			fmt.Println(i)
		}
	}
	return nil
}
