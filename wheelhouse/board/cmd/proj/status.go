package main

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"os/exec"
	"slices"
	"time"
)

// statusMethod is Wheelhouse IDE's socket method that takes the state of the agent in a terminal.
const statusMethod = "wheelhouse.agent.status"

var (
	agentStates    = []string{"working", "idle", "needs_input", "ended"}
	waitingReasons = []string{"approval", "question", "plan"}
	// statusTimeout bounds the whole call, so a hook never waits on a busy app for long.
	statusTimeout = 2 * time.Second
)

const statusUsage = "usage: proj status <working|idle|needs_input|ended> [approval|question|plan]"

// cmdStatus tells Wheelhouse IDE what the agent in the calling terminal is doing, for a
// harness's own hooks. It is meant to never get in the harness's way: outside a terminal of
// the app, or when the app does not take the report in time, it does nothing and returns 0.
// Only a malformed command line is an error, so that a typo shows when the hook is set up.
func cmdStatus(args []string, getenv func(string) string, stderr io.Writer) int {
	if len(args) < 1 || len(args) > 2 || !slices.Contains(agentStates, args[0]) {
		fmt.Fprintln(stderr, statusUsage)
		return 1
	}
	params := map[string]string{"state": args[0]}
	if len(args) == 2 {
		if args[0] != "needs_input" || !slices.Contains(waitingReasons, args[1]) {
			fmt.Fprintln(stderr, statusUsage)
			return 1
		}
		params["waiting_on"] = args[1]
	}
	surface := getenv("CMUX_SURFACE_ID")
	if surface == "" {
		return 0
	}
	params["surface_id"] = surface
	cli := getenv("CMUX_BUNDLED_CLI_PATH")
	if cli == "" {
		cli = cmuxBin()
	}
	body, _ := json.Marshal(params)
	ctx, cancel := context.WithTimeout(context.Background(), statusTimeout)
	defer cancel()
	cmd := exec.CommandContext(ctx, cli, "rpc", statusMethod, string(body))
	cmd.Env = append(os.Environ(), "CMUX_QUIET=1")
	cmd.Stdin, cmd.Stdout, cmd.Stderr = nil, nil, nil
	_ = cmd.Run()
	return 0
}
