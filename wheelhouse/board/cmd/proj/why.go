package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"strings"
	"time"
)

const explainMethod = "wheelhouse.sessions.explain"

// whyReport is what wheelhouse.sessions.explain answers. It holds ids, states, times, pids,
// process names, kinds, counts and reason codes, and no titles, folders, hosts or commands.
type whyReport struct {
	GeneratedAt int `json:"generated_at"`
	Limits      struct {
		Agents  int `json:"agents_per_workspace"`
		Earlier int `json:"earlier_sessions_per_project"`
	} `json:"limits"`
	Panel struct {
		Enabled   bool `json:"enabled"`
		Collapsed bool `json:"collapsed"`
	} `json:"agents_panel"`
	Windows int `json:"windows"`
	Unbound *struct {
		Total int `json:"total"`
		Ended int `json:"ended"`
	} `json:"unbound_records"`
	Workspaces []whyWorkspace `json:"workspaces"`
}

type whyWorkspace struct {
	ID         string `json:"workspace_id"`
	Window     string `json:"window_id"`
	Index      int    `json:"index"`
	Selected   bool   `json:"selected"`
	Project    string `json:"project"`
	LaneAnchor bool   `json:"lane_anchor"`
	OnHost     bool   `json:"on_host"`
	Tabs       int    `json:"tabs"`
	Totals     struct {
		Registry         int `json:"registry"`
		RegistryEnded    int `json:"registry_ended"`
		WithinLimit      int `json:"within_limit"`
		WithinLimitEnded int `json:"within_limit_ended"`
		Board            int `json:"board"`
		PanelLive        int `json:"panel_live"`
		Earlier          int `json:"earlier"`
		History          int `json:"history"`
		HistoryEnded     int `json:"history_ended"`
		TerminalAgents   int `json:"terminal_agents"`
		HarnessRows      int `json:"harness_rows"`
		SSHAgents        int `json:"ssh_agents"`
	} `json:"totals"`
	Sessions []whySession `json:"sessions"`
}

type whySession struct {
	ID           string   `json:"id"`
	Kind         string   `json:"kind"`
	Sources      []string `json:"sources"`
	State        string   `json:"state"`
	HistoryState string   `json:"history_state"`
	Rank         int      `json:"rank"`
	PID          int      `json:"pid"`
	PIDAlive     *bool    `json:"pid_alive"`
	Process      string   `json:"process"`
	LastActivity int      `json:"last_activity"`
	StartedAt    int      `json:"started_at"`
	EndedAt      int      `json:"ended_at"`
	OnHost       bool     `json:"on_host"`
	Role         string   `json:"role"`
	ShownAs      string   `json:"shown_as"`
	Board        bool     `json:"board"`
	BoardReason  string   `json:"board_reason"`
	Panel        string   `json:"panel"`
	PanelReason  string   `json:"panel_reason"`
}

// What each reason code means, in the order the sidebars apply them.
var whyReasons = []struct{ code, text string }{
	{"over_limit", "past the newest %d agent records of its workspace; ended records count too"},
	{"ended", "the session has ended"},
	{"ended_but_running", "marked ended, but its process still runs in its tab"},
	{"stale_process_gone", "taken out as stale: its process is gone"},
	{"stale_since_restore", "taken out as stale: no process, not heard from since the app started"},
	{"replaced_in_tab", "a newer session runs in the same tab"},
	{"lane_anchor", "the workspace holds a lane, which the board leaves out"},
	{"no_project", "the workspace's title names no project, so it has no Agents panel or history"},
	{"no_record", "no live record: a Claude Code or Codex process the app's records lack, or a session only the history knows"},
	{"not_scanned", "a harness agent the app's own scan has not listed: not a project, not in the active window, or not scanned yet"},
	{"reported_ended", "its harness reported ended (proj status ended), which hides it until the next report"},
	{"no_tab", "an SSH host reports it for a tab the workspace no longer has"},
	{"history_limit", "ended, and older than the %d earlier sessions the panel shows"},
	{"not_in_history", "ended, and never written to the project's session history"},
}

func cmdWhy(all []*Manifest, args []string) error {
	params := map[string]string{}
	raw, every := false, false
	for _, a := range args {
		switch a {
		case "--json":
			raw = true
		case "--all":
			every = true
		default:
			if strings.HasPrefix(a, "--") || params["project"] != "" {
				return fmt.Errorf("usage: proj why [<project>] [--all] [--json]")
			}
			m, err := findProject(all, a)
			if err != nil {
				return err
			}
			params["project"] = m.Slug
		}
	}
	if !appHas(explainMethod) {
		return errors.New("this app cannot explain its sessions yet; update Wheelhouse IDE and run proj why again")
	}
	body, _ := json.Marshal(params)
	out, err := cmux("rpc", explainMethod, string(body))
	if err != nil {
		return err
	}
	if raw {
		fmt.Println(out)
		return nil
	}
	var report whyReport
	if err := json.Unmarshal([]byte(out), &report); err != nil {
		return fmt.Errorf("unexpected answer from the app: %v", err)
	}
	fmt.Print(formatWhy(report, every))
	return nil
}

// quietWhy is an ended session that is gone from both views for no other reason than that.
func quietWhy(s whySession) bool {
	if s.BoardReason != "ended" {
		return false
	}
	switch s.PanelReason {
	case "", "history_limit", "not_in_history", "no_project":
		return true
	}
	return false
}

func formatWhy(r whyReport, every bool) string {
	var b strings.Builder
	now := time.Unix(int64(r.GeneratedAt), 0)
	fmt.Fprintf(&b, "Wheelhouse IDE session report, %s\n", now.UTC().Format("2006-01-02 15:04 UTC"))
	fmt.Fprintf(&b, "Limits: %d agent records per workspace (ended ones count), %d earlier sessions per project\n",
		r.Limits.Agents, r.Limits.Earlier)
	panel := "off"
	if r.Panel.Enabled {
		panel = "on, open"
		if r.Panel.Collapsed {
			panel = "on, collapsed"
		}
	}
	fmt.Fprintf(&b, "Agents panel: %s. Windows: %d.", panel, r.Windows)
	if r.Unbound != nil {
		fmt.Fprintf(&b, " Records of closed tabs: %d (%d ended).", r.Unbound.Total, r.Unbound.Ended)
	}
	b.WriteString("\n")

	tags := map[string]int{}
	for _, w := range r.Workspaces {
		if w.Project != "" {
			tags[w.Project]++
		}
	}
	used := map[string]bool{}
	for _, w := range r.Workspaces {
		if w.Project == "" && len(w.Sessions) == 0 && !every {
			continue
		}
		b.WriteString("\n")
		head := []string{"Workspace " + short(w.ID)}
		if w.Project != "" {
			head = append(head, "project "+w.Project)
		} else {
			head = append(head, "no project")
		}
		if w.Selected {
			head = append(head, "selected")
		}
		if w.LaneAnchor {
			head = append(head, "lane")
		}
		if w.OnHost {
			head = append(head, "on an SSH host")
		}
		if w.Window != "" {
			head = append(head, "window "+short(w.Window))
		}
		b.WriteString(strings.Join(head, ", ") + "\n")
		t := w.Totals
		fmt.Fprintf(&b, "  agent records: %d (%d ended); the sidebars get the newest %d, %d of them ended\n",
			t.Registry, t.RegistryEnded, t.WithinLimit, t.WithinLimitEnded)
		fmt.Fprintf(&b, "  shown: board %d, panel %d live and %d earlier\n", t.Board, t.PanelLive, t.Earlier)
		fmt.Fprintf(&b, "  history: %d sessions (%d ended); tabs %d; agent processes %d; SSH host agents %d\n",
			t.History, t.HistoryEnded, w.Tabs, t.TerminalAgents, t.SSHAgents)
		if t.HarnessRows > 0 {
			fmt.Fprintf(&b, "  harness agents added from the app's own scan: %d (after the limit, not counted in it)\n", t.HarnessRows)
		}
		if tags[w.Project] > 1 {
			fmt.Fprintf(&b, "  note: %d workspaces map to this project; they share one history\n", tags[w.Project])
		}

		var rows []whySession
		quiet := map[string]int{}
		for _, s := range w.Sessions {
			if !every && quietWhy(s) {
				reason := s.PanelReason
				if s.Panel == "earlier" {
					reason = "earlier"
				}
				quiet[reason]++
				continue
			}
			rows = append(rows, s)
		}
		if len(rows) > 0 {
			fmt.Fprintf(&b, "  %-9s %-8s %-12s %-18s %-6s %-22s %-20s %s\n",
				"SESSION", "KIND", "STATE", "PID", "SEEN", "BOARD", "PANEL", "FROM")
		}
		for _, s := range rows {
			fmt.Fprintf(&b, "  %-9s %-8s %-12s %-18s %-6s %-22s %-20s %s\n",
				short(s.ID), s.Kind, whyState(s), whyPID(s), whyAge(s, now), whyBoard(s), whyPanel(s),
				strings.Join(s.Sources, ","))
			used[s.BoardReason] = true
			used[s.PanelReason] = true
		}
		if len(quiet) > 0 {
			parts := []string{}
			for _, k := range []string{"earlier", "history_limit", "not_in_history", "no_project"} {
				if n := quiet[k]; n > 0 {
					label := map[string]string{
						"earlier": "in Earlier sessions", "history_limit": "past the earlier-sessions limit",
						"not_in_history": "not in the history", "no_project": "no project",
					}[k]
					parts = append(parts, fmt.Sprintf("%d %s", n, label))
				}
			}
			total := 0
			for _, n := range quiet {
				total += n
			}
			fmt.Fprintf(&b, "  ended and not listed: %d (%s)\n", total, strings.Join(parts, ", "))
		}
	}

	var legend []string
	for _, reason := range whyReasons {
		if !used[reason.code] {
			continue
		}
		text := reason.text
		switch reason.code {
		case "over_limit":
			text = fmt.Sprintf(text, r.Limits.Agents)
		case "history_limit":
			text = fmt.Sprintf(text, r.Limits.Earlier)
		}
		legend = append(legend, fmt.Sprintf("  %-20s %s", reason.code, text))
	}
	if len(legend) > 0 {
		b.WriteString("\nReasons:\n" + strings.Join(legend, "\n") + "\n")
	}
	return b.String()
}

func short(id string) string {
	switch {
	case strings.HasPrefix(id, "pid:"):
		return id
	case strings.HasPrefix(id, "remote:") && len(id) > 15:
		return "ssh:" + id[7:15]
	case strings.HasPrefix(id, "harness:") && len(id) > 16:
		return "harness:" + id[8:16] + id[strings.LastIndex(id, ":"):]
	case len(id) > 8:
		return id[:8]
	}
	return id
}

func whyState(s whySession) string {
	state := s.State
	switch {
	case state == "":
		state = s.HistoryState
	case s.HistoryState != "" && (s.State == "ended") != (s.HistoryState == "ended"):
		state += "/" + s.HistoryState
	}
	if state == "" {
		return "-"
	}
	return state
}

func whyPID(s whySession) string {
	if s.PID == 0 {
		return "-"
	}
	p := fmt.Sprint(s.PID)
	if s.PIDAlive != nil {
		if *s.PIDAlive {
			p += " up"
		} else {
			p += " gone"
		}
	}
	if s.Process != "" {
		p += " " + s.Process
	}
	return p
}

func whyAge(s whySession, now time.Time) string {
	at := s.LastActivity
	if at == 0 {
		at = s.StartedAt
	}
	if at == 0 {
		return "-"
	}
	d := now.Sub(time.Unix(int64(at), 0))
	switch {
	case d < time.Minute:
		return fmt.Sprintf("%ds", int(d.Seconds()))
	case d < time.Hour:
		return fmt.Sprintf("%dm", int(d.Minutes()))
	case d < 48*time.Hour:
		return fmt.Sprintf("%dh", int(d.Hours()))
	}
	return fmt.Sprintf("%dd", int(d.Hours()/24))
}

func whyBoard(s whySession) string {
	if s.Board {
		if s.ShownAs != "" {
			return "as " + short(s.ShownAs)
		}
		return "shown"
	}
	if s.BoardReason == "over_limit" && s.Rank > 0 {
		return fmt.Sprintf("over_limit (#%d)", s.Rank)
	}
	return s.BoardReason
}

func whyPanel(s whySession) string {
	switch s.Panel {
	case "live":
		if s.ShownAs != "" {
			return "as " + short(s.ShownAs)
		}
		return "shown"
	case "project_agent":
		return "project agent"
	case "earlier":
		return "earlier"
	}
	return s.PanelReason
}
