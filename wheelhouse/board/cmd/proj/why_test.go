package main

import (
	"encoding/json"
	"strings"
	"testing"
)

const whySample = `{
  "generated_at": 1700003600,
  "limits": {"agents_per_workspace": 24, "earlier_sessions_per_project": 30, "ended_sessions_kept_per_project": 500},
  "agents_panel": {"enabled": true, "collapsed": false},
  "windows": 1,
  "unbound_records": {"total": 5, "ended": 5},
  "workspaces": [
    {
      "workspace_id": "1E62403C-0041-4EE2-8087-B67F6F6F0B64", "window_id": "CF73E0E1-D43E-4421-B6B3-C48F593896B4",
      "index": 0, "selected": true, "project": "p-0badc0de", "lane_anchor": false, "on_host": false, "tabs": 3,
      "totals": {"registry": 26, "registry_ended": 25, "within_limit": 24, "within_limit_ended": 24, "board": 0,
        "panel_live": 0, "earlier": 2, "history": 4, "history_ended": 2, "terminal_agents": 1, "harness_rows": 1, "ssh_agents": 0},
      "sessions": [
        {"id": "e0aaaaaa-1111", "kind": "claude", "sources": ["registry", "history"], "state": "ended",
         "history_state": "ended", "rank": 1, "board": false, "board_reason": "ended", "panel": "earlier",
         "last_activity": 1700003000},
        {"id": "e1bbbbbb-2222", "kind": "claude", "sources": ["registry"], "state": "ended", "rank": 2,
         "board": false, "board_reason": "ended", "panel_reason": "not_in_history", "last_activity": 1700002000},
        {"id": "f00dfeed-3333", "kind": "claude", "sources": ["registry", "terminal", "history"], "state": "idle",
         "history_state": "running", "rank": 26, "pid": 4312, "pid_alive": true, "process": "claude",
         "board": false, "board_reason": "over_limit", "panel_reason": "over_limit", "last_activity": 1699996400},
        {"id": "pid:777", "kind": "custom", "sources": ["terminal"], "pid": 777, "pid_alive": true, "process": "node",
         "board": false, "board_reason": "not_scanned", "panel_reason": "not_scanned"},
        {"id": "harness:ABCDEF01-0041-4EE2-8087-B67F6F6F0B64:778", "kind": "custom", "sources": ["harness", "terminal"],
         "state": "idle", "pid": 778, "pid_alive": true, "process": "node", "board": true, "panel": "live"}
      ]
    },
    {
      "workspace_id": "2E62403C-0041-4EE2-8087-B67F6F6F0B64", "index": 1, "selected": false, "lane_anchor": false,
      "on_host": false, "tabs": 1, "totals": {}, "sessions": []
    }
  ]
}`

func TestFormatWhy(t *testing.T) {
	var r whyReport
	if err := json.Unmarshal([]byte(whySample), &r); err != nil {
		t.Fatal(err)
	}
	out := formatWhy(r, false)
	for _, want := range []string{
		"2023-11-14 23:13 UTC",
		"Limits: 24 agent records per workspace (ended ones count), 30 earlier sessions per project",
		"Records of closed tabs: 5 (5 ended).",
		"Workspace 1E62403C, project p-0badc0de, selected, window CF73E0E1",
		"agent records: 26 (25 ended); the sidebars get the newest 24, 24 of them ended",
		"f00dfeed  claude   idle   ",
		"4312 up claude",
		"over_limit (#26)",
		"pid:777",
		"ended and not listed: 2 (1 in Earlier sessions, 1 not in the history)",
		"over_limit           past the newest 24 agent records of its workspace; ended records count too",
		"not_scanned          a harness agent the app's own scan has not listed: not a project, or not scanned yet",
		"harness:ABCDEF01:778",
		"harness agents added from the app's own scan: 1 (after the limit, not counted in it)",
	} {
		if !strings.Contains(out, want) {
			t.Errorf("missing %q in:\n%s", want, out)
		}
	}
	if strings.Contains(out, "active window") {
		t.Errorf("every window is scanned, so no reason names the active one:\n%s", out)
	}
	if strings.Contains(out, "2E62403C") {
		t.Errorf("an empty workspace without a project is listed:\n%s", out)
	}
	if strings.Contains(out, "e0aaaaaa  ") {
		t.Errorf("a plain ended session is listed:\n%s", out)
	}

	all := formatWhy(r, true)
	for _, want := range []string{"e0aaaaaa", "e1bbbbbb", "2E62403C", "not_in_history"} {
		if !strings.Contains(all, want) {
			t.Errorf("--all: missing %q in:\n%s", want, all)
		}
	}
}

func TestQuietWhy(t *testing.T) {
	cases := []struct {
		s    whySession
		want bool
	}{
		{whySession{BoardReason: "ended", Panel: "earlier"}, true},
		{whySession{BoardReason: "ended", PanelReason: "history_limit"}, true},
		{whySession{BoardReason: "ended", PanelReason: "ended"}, false},
		{whySession{BoardReason: "ended_but_running", PanelReason: "ended_but_running"}, false},
		{whySession{BoardReason: "over_limit", PanelReason: "over_limit"}, false},
		{whySession{Board: true, Panel: "live"}, false},
	}
	for _, c := range cases {
		if got := quietWhy(c.s); got != c.want {
			t.Errorf("quietWhy(%+v) = %v, want %v", c.s, got, c.want)
		}
	}
}
