package main

import (
	"encoding/json"
	"path/filepath"
	"strings"
	"testing"
)

func TestRulesComeFromConfigAndProjectFilesForTheApp(t *testing.T) {
	cfg := testConfig(t)
	t.Setenv("WHEELHOUSE_HOME", cfg.home)
	writeFile(t, filepath.Join(cfg.home, "config.yaml"),
		"on:\n  - when: waiting\n    after: 60s\n    run: say waiting\n")
	writeFile(t, filepath.Join(cfg.home, "projects", "refunds.yaml"),
		"name: Refunds\non:\n  - when: finished\n    run: |\n      echo one\n      echo two\n"+
			"  - when: ended\n    after: 90\n    run: echo ended\n")
	loaded, err := loadConfig()
	if err != nil {
		t.Fatal(err)
	}
	all, err := loadAll(filepath.Join(cfg.home, "projects"))
	if err != nil {
		t.Fatal(err)
	}
	list := collectRules(loaded, all)
	want := []appRule{
		{Project: "", Source: "config.yaml", Index: 1, When: "waiting", After: 60, Run: "say waiting"},
		{Project: "refunds", Source: "projects/refunds.yaml", Index: 1, When: "finished", Run: "echo one\necho two\n"},
		{Project: "refunds", Source: "projects/refunds.yaml", Index: 2, When: "ended", After: 90, Run: "echo ended"},
	}
	if len(list.Errors) != 0 || len(list.Rules) != len(want) {
		t.Fatalf("got %+v", list)
	}
	for i := range want {
		if list.Rules[i] != want[i] {
			t.Errorf("rule %d: got %+v, want %+v", i, list.Rules[i], want[i])
		}
	}
	raw, err := json.Marshal(list)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(string(raw), `"project":"","source":"config.yaml","index":1,"when":"waiting","after":60,"run":"say waiting"`) {
		t.Errorf("unexpected JSON for the app: %s", raw)
	}
}

func TestNoRulesIsAnEmptyListNotNull(t *testing.T) {
	raw, err := json.Marshal(collectRules(testConfig(t), nil))
	if err != nil {
		t.Fatal(err)
	}
	if string(raw) != `{"rules":[],"errors":[]}` {
		t.Errorf("got %s", raw)
	}
}

func TestBadRulesAreLeftOutAndNamed(t *testing.T) {
	cfg := testConfig(t)
	cfg.rules = []EventRule{
		{When: "waiting", Run: "ok"},
		{When: "done", Run: "x"},
		{When: "finished"},
		{When: "ended", After: "soon", Run: "x"},
		{When: "ended", After: "-5s", Run: "x"},
		{Run: "x"},
	}
	m := &Manifest{Slug: "refunds", File: "/p/refunds.yaml", Name: "Refunds", Lane: "dev", Location: locLocal,
		On: []EventRule{{When: "waiting", After: "2m", Run: "y"}, {When: "Waiting", Run: "y"}}}
	list := collectRules(cfg, []*Manifest{m})
	if len(list.Rules) != 2 || list.Rules[1].After != 120 {
		t.Fatalf("kept %+v", list.Rules)
	}
	wants := []string{
		`config.yaml: on: rule 2: when "done" is not one of waiting | finished | ended`,
		`config.yaml: on: rule 3: run is required`,
		`config.yaml: on: rule 4: after "soon" is not a duration such as 30s or 5m`,
		`config.yaml: on: rule 5: after "-5s" is negative`,
		`config.yaml: on: rule 6: when is required (waiting | finished | ended)`,
		`projects/refunds.yaml: on: rule 2: when "Waiting" is not one of waiting | finished | ended`,
	}
	if strings.Join(list.Errors, "\n") != strings.Join(wants, "\n") {
		t.Errorf("errors:\n%s\nwant:\n%s", strings.Join(list.Errors, "\n"), strings.Join(wants, "\n"))
	}

	issues := validate([]*Manifest{m}, cfg.linkKinds)
	if len(issues) != 1 || issues[0].Warn || !strings.Contains(issues[0].String(), "refunds: on: rule 2:") {
		t.Errorf("proj check: %v", issues)
	}
}

func TestAMistypedRuleKeyIsAnError(t *testing.T) {
	cfg := testConfig(t)
	path := filepath.Join(cfg.home, "projects", "refunds.yaml")
	writeFile(t, path, "name: Refunds\non:\n  - when: waiting\n    command: say hi\n")
	if _, err := loadManifest(path); err == nil || !strings.Contains(err.Error(), "command") {
		t.Errorf("got %v", err)
	}
}
