# Project board

A kanban board of projects in the left sidebar, replacing the flat workspace list.

```
Projects
DESIGN            1
  ● Checkout redesign
    Tech design in review
DEV               2
  ● Search indexing        2 waiting on you
    feat/reindex* · #482 · 3 agents
  ● Billing export         remote
    feat/export · 60%
REVIEW & TEST     —
RELEASE           1
  ● Mobile login
    Rollout 50% → 100% Wednesday
DONE              —
```

How it maps onto cmux:

| Board | cmux |
| --- | --- |
| Project (a card) | A workspace: its directory, terminals, agents and browser tabs |
| Lane | A workspace group. Moving a card moves the workspace between groups |
| Card details | The workspace's description, git branch and pull request, agents and their status, unread notifications, progress |
| The board itself | A [custom sidebar](../../docs/custom-sidebars.md) script |

Design:

- **Five lanes:** Design, Dev, Review & Test, Release, Done. A project moves left to right over
  its life; lanes are set by hand.
- **A card shows what needs you.** Status dot, one-line summary, branch (with a dirty marker) and
  pull request, how many agents are running and how many are waiting on you, unread count, a
  badge for projects on a remote host, and a progress bar. In Wheelhouse IDE a waiting card says
  what the most pressing wait is for: **needs approval**, then **has a question**, then **plan to
  review**, then **finished**. A card whose agent finished its turn while you were elsewhere says
  **finished** and is tinted green until you look at that agent's tab. Agents on SSH hosts show
  their state only.
- **Waiting-on-you first.** Within a lane, projects with an agent waiting for input sort to the
  top, then projects with unread notifications or an agent that finished unseen.
- **Click to jump.** Clicking a card selects the project's workspace, and goes straight to the
  agent that is waiting if there is one (the most pressing one), or else to one that finished
  unseen. Right-click moves the card to another lane or marks it read. In Wheelhouse IDE the same menu has **Open Folder**, which opens the project's folder
  as an editor tab in its workspace: its `dir`, or one tab per repository when it names none.
  For a remote project that is the folder on its host.
- **Drag to move.** Drag a card to another lane, or to another place in its own; the name of the
  lane it would land in is tinted while you drag, and Escape gives up. The lane is saved in the
  project file. Cards that wait on you stay first in their lane wherever they are dropped.
- **Agents view.** The switch at the top of the board turns it into a list of every agent in
  every project, grouped Needs you, Working and Idle, with the longest wait first. A row shows
  the agent's tab name, its project, its task (the last prompt typed in its tab), how many
  sub-agents it is running and for how long it has been in that state; a click goes to that
  agent. A waiting agent says what it waits for, as on the cards, and one that finished unseen
  says **finished** and leads Idle. The reminder Claude Code gives about a minute after a turn
  does not make a finished agent wait: it stays in Idle. The switch carries the number of
  agents waiting on you.
- **Agents panel.** While a project is selected, a panel on the right lists its agents with
  their state, task, sub-agents and folder, and under them the project's earlier sessions. A
  waiting agent says what it waits for (needs approval, has a question, plan to review, or just
  waiting), and one that finished a turn you have not looked at says finished, is tinted green
  and comes right after the waiting ones. It shows nothing else: the bar with the right sidebar's other modes is left out while it is up,
  and those stay reachable by their shortcuts. The button at its top, or hiding the right
  sidebar (View > Toggle Right Sidebar), collapses it to an **Agents** button at the right end
  of the title bar, whose dot is orange while an agent of the project waits on you and blue
  while one works; the button opens the panel again. The panel goes away when you select a
  workspace that is not a project and never replaces another right sidebar that is open. This
  part needs Wheelhouse IDE; `defaults write <bundle id> wheelhouse.agentsPanel.enabled -bool
  false` turns it off.
- **Session history.** Wheelhouse IDE keeps a record of every agent session started in a
  project's terminals: the harness, the session's id, its first prompt, the folder, when it
  started and when it ended. Sub-agents are not separate records, and a session that is resumed
  stays the same record. Every window's terminals count, whichever window is in front; a
  project open in two windows has the sessions of both. The records are in `<home>/sessions/<project>.json`, next to the
  project files, at most 500 ended sessions per project. In the panel an earlier session shows
  its harness, first prompt, start time and length. **Resume** opens a new tab in the project
  and types the harness's resume command there; the link button copies
  `wheelhouse://session/<project>/<session>`, which opens the project and resumes that session
  from anywhere on the Mac (`open wheelhouse://…`), or goes to its tab while it still runs.
  Sessions on SSH hosts are recorded the same way, with the host's name. The app asks the
  host every ten seconds which sessions run in the project's terminals there, with a small
  Python program it sends over `ssh`; **Resume** then opens a new terminal on the host that
  runs the resume command in the session's folder, through your login shell there; when the
  agent exits the tab keeps a shell. This needs `python3` and `/proc` on
  the host, so a Linux host. On any other host a session is listed with the host's name and
  without Resume, because all the app then knows is that an agent runs there.

  Which sessions are recorded depends on what the app can tell apart in a terminal. Claude Code
  and Codex are built in, as is every agent cmux itself recognises. Any other harness is
  described in `<home>/harnesses.json`, a list in which an entry with the id of a built-in one
  replaces it:

  ```json
  [
    {"id": "mycli", "name": "My CLI", "process": ["mycli"],
     "sessionFiles": "~/.mycli/sessions", "resume": "mycli resume {id}", "start": "mycli {prompt}"},
    {"id": "kit", "name": "Kit", "launcher": ["kit"], "wraps": "claude",
     "resume": "kit claude --resume {id}", "start": "kit claude {prompt}"}
  ]
  ```

  `process` names the agent's program. Its session id comes from `pidFile`, a JSON file with
  `{pid}` in its path and the id under `sessionId` (Claude Code:
  `~/.claude/sessions/{pid}.json`), or from `sessionFiles`, a folder where the agent writes one
  JSON-lines file per session, named with the id last and naming the agent's folder as `cwd`
  in its first line (Codex: `~/.codex/sessions`). `transcript` is where the first prompt is
  read when there is no session file. An entry with `launcher` and `wraps` is a tool that
  starts another harness: a session started through it carries its name and is resumed with
  its command. `start` is what the Agents panel runs to start a session (see Project agent
  below). Only the name a process was called by and its first argument are looked at,
  and nothing of a command line is stored. The same list is used on SSH hosts, where the
  paths are the host's.

  Claude Code and Codex report what they are doing through hooks the app installs. An agent on
  any other harness in the list is shown on the board and in the Agents panel as soon as the
  app finds its process in one of the project's terminals on this Mac, and leaves the list
  when the process ends. Without hooks the app cannot tell what it is doing, so it shows as
  idle, never as waiting on you. A harness that can run a command on its own events (hooks, a
  notify command) can say more with `proj status`, which every terminal of the app has on its
  path:

  ```sh
  proj status working 2>/dev/null || true                # a turn starts
  proj status needs_input approval 2>/dev/null || true   # or question, plan
  proj status idle 2>/dev/null || true                   # the turn is over
  ```

  The state holds until the next one or until the agent's process ends, except that `working`
  falls back to idle after 30 minutes without another report, because a turn that is
  interrupted often reports nothing. `proj status ended` takes the agent off the list while
  its process keeps running. Outside a terminal of the app the command does nothing, and it
  gives up after two seconds, so it never holds the harness up. It calls the socket method
  `wheelhouse.agent.status` with `state`, `waiting_on` and the terminal's `surface_id`. A
  reported reason shows as it does for Claude Code, and an agent reported `idle` after
  `working` or `needs_input` says finished until you look at its tab.
- **If a session is missing.** Run `proj why` in a terminal of the app while the session is
  missing from the board or the Agents panel, and paste what it prints into the chat or issue.
  It lists every agent session each workspace knows of, from the app's agent records, the
  project's session history, the agents running in its tabs and those on SSH hosts, and says
  for each whether the board and the panel show it and, when not, why: `over_limit` (the
  sidebars are given the newest 24 agent records of a workspace, ended ones included; agents
  of other harnesses that the app's own scan adds come after that and do not count),
  `ended`, `ended_but_running`, `stale_process_gone`, `stale_since_restore`, `replaced_in_tab`,
  `lane_anchor`, `no_project` (the workspace's title names no project), `no_record`,
  `not_scanned` (an agent of another harness that the scan has not listed),
  `reported_ended` (its harness reported `ended`), `no_tab`, `history_limit` (past the 30
  earlier sessions the panel shows) or `not_in_history`. It holds ids, states, times, process
  ids and names and counts; projects appear as a tag such as `p-1a2b3c4d`, and no prompt,
  title, folder, host or command line is in it. `proj why <project>` keeps to one project,
  `--all` lists the ended sessions it otherwise only counts, and `--json` prints the socket
  method's answer (`wheelhouse.sessions.explain`).
- **Project agent.** Each project has an agent of its own at the top of the Agents panel. It is
  an ordinary session of your harness, started in the project's folder in a new tab named
  "Project agent", so it loads the folder's `CLAUDE.md` or `AGENTS.md` and your skills as any
  session there does. What makes it the project's agent is its first message, which points it
  at two files:

  - **The brief,** `<home>/briefs/<project>.md`, which `proj brief <project>` writes again
    before every start: the lane, the summary, the folder, the links, the repositories, the
    sessions the memory has not taken in yet (with their transcript files where the app knows
    them), the `proj` commands it can run, and the rules. The rules say to read and summarise
    freely and to ask before anything that changes the project or leaves the machine. Asking
    is enforced by your harness's own approval prompts, not by Wheelhouse IDE.
  - **The memory,** `<home>/memory/<project>.md`: where the project stands, what was decided,
    how work is done here, what is open. The project agent is the only one that writes it. It
    brings it up to date when it starts and when you press **Update**; **Open** shows the file
    as a tab, and you can edit it yourself.

  **New agent**, next to the Agents heading, starts another agent whose first message has it
  read the brief and the memory and then wait for your task. Once it has the task, an agent on
  this Mac names its tab after it with `proj name-tab`, and the panel shows it by that name.
  An agent you start by typing its command in a terminal is not given either file.

  The brief of a project on this Mac also teaches its agents to use the terminal beside them:
  `proj run` starts a dev server or a test run in a new split next to the agent without taking
  your focus, and it or `proj wait` waits until the output matches a pattern or the command
  ends, then prints the last lines (exit 0 on a match, 124 on timeout, 125 when the terminal
  closed or the command ended first, else the command's own status). The brief also names
  `cmux read-screen`, `cmux send` and `cmux close-surface` for those splits, and tells agents
  to use only the terminals they started and to leave other agents' alone unless you ask. The
  end of a command is known only for one `proj run` started, from the status its wrapper
  script records; any other terminal can be waited on for a pattern only.

  The harness is yours to pick: the menu after "Agents start on" lists every harness with a
  `start` command, sets one for this project (`harness` in the project file) or for every
  project (`harness` in `config.yaml`); `proj harness` does the same from a terminal. Claude
  Code and Codex have a start command built in. For another harness, add `"start"` to its
  entry in `<home>/harnesses.json`, with `{prompt}` where the first message goes as one quoted
  argument, such as `"start": "kit claude -m <model> {prompt}"`. A launcher that asks which
  model to use needs the model in that command, or it stops at its question first.

  While the project agent runs, its card on the board carries a wheel that goes to it, and the
  card's menu has **Project Agent**. In a folder a harness has not seen before, its own
  question whether to trust the folder comes first. A project taken off the board takes its
  memory along to the archive.

  **On an SSH host** the agents run on the host, each in a new terminal there, and the
  harness's `start` command has to work on the host. The memory lives on the host only, in
  `~/.wheelhouse/memory/<project>.md`, and this Mac keeps no copy: the brief is copied to
  `~/.wheelhouse/briefs/<project>.md` there before every start, **Open** shows the host's file
  in the editor, and the panel learns when it was written from the host, which it asks every
  few seconds (this needs `python3` there, as the agent list does). The project agent is
  started with `WHEELHOUSE_ROLE=project` in its environment, which is how the host tells it
  apart. On a host the brief lists only the transcripts that are there, and `proj` is not
  available to the agents, so they ask you to move the card or set a link. Taking such a
  project off the board leaves its memory on the host. Some harnesses ask before reading files
  outside the project's folder, so the brief and the memory may each bring a question the
  first time.
- **Event rules.** Wheelhouse IDE can run a command of yours when an agent in a project starts
  waiting on you, finishes, or ends: to ping your phone, play a sound or move a card. Rules go
  under `on:` in `config.yaml`, for every project, and in a project file, for that project in
  addition to those:

  ```yaml
  on:
    - when: waiting      # waiting | finished | ended
      after: 60s         # optional: only if it is still so after this long
      run: "command line"
  ```

  `waiting` is an agent that starts waiting on you: a question, an approval, a plan.
  `finished` is one that goes from working, or from waiting on you, to idle; `ended` is one
  whose session ends, or that leaves the list. A moment of idle between two steps is not
  finished: the agent has to stay idle 5 seconds (waiting: 2 seconds), or `after` when that is
  longer. The reminder Claude Code gives about a minute after a finished turn is not a wait:
  it fires no `waiting` rule and does not stop a `finished` one. Each rule runs once each time an agent gets there, and never
  for the state an agent is already in when the app starts or when you change the rules. The files are read again when they change, within a few
  seconds; `proj rules` lists the rules and `proj check` names a wrong one.

  The command runs on this Mac, through your login shell, also for an agent on an SSH host
  (as far as the host reports its agents' state; see [Agent hooks on SSH hosts](fork.md#agent-hooks-on-ssh-hosts)).
  Agents of a harness that reports its own state with `proj status` count too. The command is
  stopped after 30 seconds. `proj` and `cmux` in it drive this app, as they do in its terminals.
  It is given:

  | Variable | Value |
  | --- | --- |
  | `WHEELHOUSE_EVENT` | `waiting`, `finished` or `ended` |
  | `WHEELHOUSE_PROJECT` | the project file's name without `.yaml` |
  | `WHEELHOUSE_AGENT_KIND` | the harness, such as `claude` or `codex` |
  | `WHEELHOUSE_SESSION_ID` | the agent's session id |
  | `WHEELHOUSE_SURFACE_ID` | the agent's terminal (`CMUX_SURFACE_ID` there), empty when unknown |
  | `WHEELHOUSE_WAITING_ON` | `approval`, `question` or `plan`, empty when unknown |

  Nothing of what the agent was asked is passed. A macOS notification, and a post to a webhook
  of your chat tool:

  ```yaml
  on:
    - when: waiting
      run: osascript -e "display notification \"An agent waits in $WHEELHOUSE_PROJECT\" with title \"Wheelhouse\""
    - when: finished
      after: 2m
      run: >-
        curl -fsS -X POST -H 'Content-Type: application/json'
        -d "{\"text\": \"$WHEELHOUSE_AGENT_KIND finished in $WHEELHOUSE_PROJECT\"}"
        https://chat.example.com/hooks/REPLACE-ME
  ```

  Each run, and each failure with what the command printed on its error output, is a line in
  `<home>/rules.log`; so is a rule left out because it is wrong. These commands run as you and
  come only from your own config files. The same changes are on cmux's event stream as
  `agent.state.changed` (`cmux events --name agent.state.changed`), with the workspace,
  terminal, session, harness, old and new state and the project.
- **Links are chips on the card,** not tabs that stay open. A project carries one link of each
  kind from a short fixed list (by default a PRD, a tech solution, a tech design, a tracker and a
  pipeline; the list is a setting), and each shows as a named chip on its card. Clicking a chip
  opens the page as a browser tab in the project's workspace, or shows the tab if it is already
  open; an open link's chip is tinted. Close the tab when you are done, from the tab or from the
  chip's right-click menu, and the chip stays for next time.
- **Links are added where you are.** Right-click a card, pick the kind under Links and paste the
  address into the field that appears on the card; a chip's own menu changes or removes its
  link. From a terminal or an agent, `proj link <kind> <url>` does the same for the project of
  the workspace it runs in, and a Claude Code skill tells the agent so.
- **Beyond links, the board only reads state and jumps.** Work happens in the project's workspace:
  in its terminals and agents, in the real web tools opened as browser tabs, and in the editor.
  Nothing is re-implemented on the board.
- **Workspaces that are not projects** are listed under "Not on the board" and can be added to a
  lane from there.
- **Nothing to set up.** The first launch creates the lanes, shows the board and adds an example
  project with a folder of its own, so there is a card to click before you have made one.
- **Projects are added from the board.** The + at the top opens a short form: a name and a
  folder, and optionally the lane, a summary and a command for the first terminal. A project
  whose workspace was closed stays listed under Closed and opens again with a click; Remove
  from board in its menu takes it off for good and keeps its file in an archive folder.
- **From the keyboard.** In Wheelhouse IDE the command palette (⌘⇧P) has the board's
  actions. **New Project…** opens the form. **Go to Project…** narrows the list to one **Go to
  Project:** entry per project, named after it and showing its lane or Closed; choosing one
  selects its workspace, opening the project first when it is closed. While a project is
  selected there are also **New Agent on** its harness, **Start Project Agent on** its harness
  (**Go to Project Agent** while it runs), **Update Project Memory**, **Open Project Memory**,
  **Move Project to Lane:** for each other lane, and **Show** or **Hide Agents Panel**. Typing
  "project", "agent", "lane", "memory" or "board" finds them, and each does what the same
  button on the board or in the Agents panel does. None comes with a shortcut. To give one
  a shortcut, use its twin in the File menu: New Project…, and under File > Project: Project
  Agent, New Agent in Project, Update Project Memory, Open Project Memory, Move Project to Lane
  and Show or Hide Agents Panel. In System Settings > Keyboard > Keyboard Shortcuts > App
  Shortcuts, add a shortcut for Wheelhouse IDE with the item's exact title. Going to one
  project has no menu item; ⌘⇧P and part of its name get there.
- **A project is one small file:** name, lane, summary, repositories with their branch, links
  for the card, and agents to start. The form writes it; edit it by hand for the rest. Opening
  a project creates its workspace in the right lane, starts the agents, and gives it its own git
  worktree per repository, so two projects on the same repository never share a checkout.
- **Readable in light and dark.** The board has a palette for each appearance and follows the
  app's theme.
- **Remote projects** are ordinary cmux SSH workspaces; the card carries a badge.

The board is built on cmux's own extension points (custom sidebars, workspace groups and the
CLI), so it also works with stock cmux. Wheelhouse IDE adds these around it: the first launch
runs the set-up, the New Project form, sidebar colours given per appearance, the Agents panel,
and agents on SSH hosts in the data a sidebar reads. The sidebar scripts and `proj`, the small
CLI behind the board, are in
[`wheelhouse/board`](../board/README.md).
