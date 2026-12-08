package main

import (
	"errors"
	"os"
	"strings"
)

// cmdNameTab names the tab of the terminal it runs in, which the agents of a project do once
// they have a task. The name holds when the program in the tab sets the terminal's title.
//
// The tab is the caller's own CMUX_SURFACE_ID: without one, cmux would name the focused tab.
// CMUX_TAB_ID is not used, as it holds the workspace's id.
func cmdNameTab(args []string) error {
	name := strings.Join(strings.Fields(strings.Join(args, " ")), " ")
	if name == "" {
		return errors.New("usage: proj name-tab <name>")
	}
	surface := os.Getenv("CMUX_SURFACE_ID")
	if surface == "" {
		return errors.New("not in a terminal of the app: CMUX_SURFACE_ID is not set")
	}
	cmdArgs := []string{"rename-tab", "--surface", surface}
	if ws := os.Getenv("CMUX_WORKSPACE_ID"); ws != "" {
		cmdArgs = append(cmdArgs, "--workspace", ws)
	}
	_, err := cmux(append(cmdArgs, "--title", name)...)
	return err
}
