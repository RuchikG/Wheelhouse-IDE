package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"text/tabwriter"
	"time"
)

// EventRule runs a command when an agent of a project reaches a state (`on:` in config.yaml
// and in a project file). Wheelhouse IDE runs the commands; proj only reads and checks them.
type EventRule struct {
	When  string `yaml:"when"`
	After string `yaml:"after"`
	Run   string `yaml:"run"`
}

var ruleEvents = []string{"waiting", "finished", "ended"}

// delay is how long the agent must stay in the state before the command runs: a Go duration
// ("90s", "2m") or a number of seconds.
func (r EventRule) delay() (time.Duration, error) {
	text := strings.TrimSpace(r.After)
	if text == "" {
		return 0, nil
	}
	if seconds, err := strconv.ParseFloat(text, 64); err == nil {
		if seconds < 0 {
			return 0, fmt.Errorf("after %q is negative", r.After)
		}
		return time.Duration(seconds * float64(time.Second)), nil
	}
	d, err := time.ParseDuration(text)
	if err != nil {
		return 0, fmt.Errorf("after %q is not a duration such as 30s or 5m", r.After)
	}
	if d < 0 {
		return 0, fmt.Errorf("after %q is negative", r.After)
	}
	return d, nil
}

func (r EventRule) problem() string {
	known := false
	for _, e := range ruleEvents {
		known = known || r.When == e
	}
	switch {
	case r.When == "":
		return "when is required (" + strings.Join(ruleEvents, " | ") + ")"
	case !known:
		return fmt.Sprintf("when %q is not one of %s", r.When, strings.Join(ruleEvents, " | "))
	case strings.TrimSpace(r.Run) == "":
		return "run is required"
	}
	if _, err := r.delay(); err != nil {
		return err.Error()
	}
	return ""
}

func ruleIssues(slug string, rules []EventRule) []issue {
	var out []issue
	for i, r := range rules {
		if p := r.problem(); p != "" {
			out = append(out, issue{slug, fmt.Sprintf("on: rule %d: %s", i+1, p), false})
		}
	}
	return out
}

// appRule is one rule as Wheelhouse IDE reads it from `proj rules --json`.
type appRule struct {
	// Project is the project file's name without .yaml; empty for a rule of every project.
	Project string `json:"project"`
	// Source and Index say where the rule is written, for the app's log.
	Source string `json:"source"`
	Index  int    `json:"index"`
	When   string `json:"when"`
	// After is in seconds.
	After float64 `json:"after"`
	Run   string  `json:"run"`
}

type rulesList struct {
	Rules  []appRule `json:"rules"`
	Errors []string  `json:"errors"`
}

// collectRules returns every valid rule, those of config.yaml first, and a line for each one
// that is not.
func collectRules(cfg *config, all []*Manifest) rulesList {
	out := rulesList{Rules: []appRule{}, Errors: []string{}}
	add := func(project, source string, rules []EventRule) {
		for i, r := range rules {
			if p := r.problem(); p != "" {
				out.Errors = append(out.Errors, fmt.Sprintf("%s: on: rule %d: %s", source, i+1, p))
				continue
			}
			d, _ := r.delay()
			out.Rules = append(out.Rules, appRule{
				Project: project, Source: source, Index: i + 1,
				When: r.When, After: d.Seconds(), Run: r.Run,
			})
		}
	}
	add("", "config.yaml", cfg.rules)
	for _, m := range all {
		add(m.Slug, filepath.Join("projects", filepath.Base(m.File)), m.On)
	}
	return out
}

func cmdRules(cfg *config, all []*Manifest, args []string) error {
	list := collectRules(cfg, all)
	switch {
	case len(args) == 1 && args[0] == "--json":
		return json.NewEncoder(os.Stdout).Encode(list)
	case len(args) > 0:
		return errors.New("usage: proj rules [--json]")
	}
	if len(list.Rules) == 0 && len(list.Errors) == 0 {
		fmt.Println("no rules; add `on:` to config.yaml or a project file")
		return nil
	}
	tw := tabwriter.NewWriter(os.Stdout, 0, 0, 2, ' ', 0)
	fmt.Fprintln(tw, "PROJECT\tWHEN\tAFTER\tRUN")
	for _, r := range list.Rules {
		project := r.Project
		if project == "" {
			project = "(every project)"
		}
		after := "-"
		if r.After > 0 {
			after = (time.Duration(r.After * float64(time.Second))).String()
		}
		fmt.Fprintf(tw, "%s\t%s\t%s\t%s\n", project, r.When, after, strings.ReplaceAll(r.Run, "\n", "; "))
	}
	tw.Flush()
	for _, e := range list.Errors {
		fmt.Println("error", e)
	}
	if len(list.Errors) > 0 {
		return fmt.Errorf("%d rule(s) left out", len(list.Errors))
	}
	return nil
}
