<p align="center">
  <img src="wheelhouse/brand/icon/wheelhouse-ide-dark.svg" width="128" alt="Wheelhouse IDE icon">
</p>

<h1 align="center">Wheelhouse IDE</h1>

<p align="center">
  One window for every project you have in flight:<br>
  a board of projects, and for each one a workspace with its terminals, AI coding agents, browser tabs and code.
</p>

Wheelhouse IDE is a macOS app built on [cmux](https://github.com/manaflow-ai/cmux), the
Ghostty-based terminal for AI coding agents. It keeps everything cmux does and adds a project
board, a code editor with language servers, and editing on remote hosts.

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

## Features

- **Project board.** A kanban board in the sidebar: one card per project, in lanes from Design to
  Done. A card shows its branch and pull request, how many agents are running and how many are
  waiting on you and for what, and links to the project's documents. The selected project's card has a blue
  outline. Click a card to jump into its workspace; drag it to another lane as the work moves on.
  The links open in the app's browser, and one button copies your sign-ins from Chrome so that
  they open signed in.
- **Many agents per project.** The board's Agents view lists every agent across your projects
  by what it is doing, with the ones waiting on you first. While a project is selected, an
  Agents panel on the right shows each of its agents with its task and sub-agents; it collapses
  to an Agents button in the title bar. Agents on SSH hosts are listed with the local ones.
  Claude Code and Codex say what they are doing as they come; an agent on any other harness
  is listed while it runs, and a one-line hook (`proj status`) tells when it works or waits.
- **Session history per project.** Every agent session started in a project is kept after it
  ends: which harness ran it, what it was asked first, when and for how long. The Agents panel
  lists them under the running agents; Resume opens a session again in a new tab with the
  harness's own resume command, and each has a `wheelhouse://` link to paste elsewhere. Claude
  Code and Codex are recognised as they come; any other harness takes a few lines of JSON.
  Sessions on Linux SSH hosts are kept and resumed the same way, in a terminal on the host.
  When a session does not show, `proj why` says why, in text that is safe to paste into an issue.
- **A project agent, and a memory per project.** Each project has an agent of its own, started
  from the Agents panel on the harness you use. It is given a brief of the project (lane, links,
  repositories, earlier sessions) and keeps a short memory of what was decided and learned.
  **New agent** starts any other agent with that brief and memory, so it is ready for a task
  without being told the background again. Both are ordinary sessions of your harness in the
  project's folder: they follow its `CLAUDE.md` or `AGENTS.md` and use your skills. The brief
  also shows them how to run a dev server or tests in a split beside them without taking your
  focus, and wait until it prints a line or ends (`proj run`, `proj wait`). For a project on an
  SSH host they run on the host, and its memory is kept there.
- **From the keyboard.** The command palette (⌘⇧P) goes to any project, creates one, starts
  agents, updates or opens the project memory, moves the project to another lane and shows or
  hides the Agents panel. The same actions under File > Project can be given shortcuts in
  System Settings.
- **Event rules.** Run a command of yours when an agent in a project starts waiting on you,
  finishes or ends, for example to ping your phone or play a sound, with `on:` in the project
  file or in `config.yaml` for every project. The same changes are on the `cmux events` stream
  as `agent.state.changed`.
- **Code editor.** Text files open in [Monaco](https://microsoft.github.io/monaco-editor/), the
  editor from VS Code: syntax highlighting for about 80 languages, multiple cursors, find and
  replace, folding and a minimap.
- **Folder tabs.** Open a folder as one tab with a file tree, a strip of open files, find a file
  by name, search inside files, and create, rename and delete from the tree.
- **Language servers.** Completion, hover, go to definition, references, rename and diagnostics.
  Go works out of the box with `gopls`; any other LSP server can be added with one setting.
- **Remote hosts.** Open a folder or a single file on another machine over SSH. Files are edited
  and saved there, and the language server runs there. For this the host needs only `python3`.
  A remote project's card opens its folder on the host.
- **Agent notifications from SSH hosts.** A small Claude Code hook tells you when an agent on a
  remote machine needs input or has finished.
- **Updates itself.** When a newer version is out, the app says so at the foot of the sidebar
  and installs it with one click; see [Install](#install).
- **Everything in cmux.** Workspaces, splits, notifications, the in-app browser and the `cmux`
  command work as they do upstream, and the
  [cmux documentation](https://cmux.com/docs/getting-started) applies.

## Install

1. Download `Wheelhouse-IDE-<version>-macos-universal.zip` from the
   [latest release](https://github.com/RuchikG/Wheelhouse-IDE/releases/latest) and unzip it.
2. Move `Wheelhouse IDE.app` to your Applications folder and open it.
3. macOS blocks it the first time, because the build is not signed with an Apple Developer ID.
   Open System Settings → Privacy & Security, find the message about Wheelhouse IDE and click
   "Open Anyway".

It needs macOS 14 or later and runs on Apple silicon and Intel. The app has its own settings and
runs next to an installed cmux without touching it.

**Updating.** From version 0.1.4 the app updates itself. When a newer version is out, an
"Update Available" button appears at the foot of the sidebar; click it, then Install and
Relaunch, and the app downloads the version, installs it and opens again, without another trip
to System Settings. The button there looks for a new version when you click it, and the app
looks by itself once an hour. To get from 0.1.3 or earlier to a version that does this, download
the latest release once more and replace the app.

<p align="center">
  <img src="wheelhouse/docs/images/update-available.png" width="520" alt="The foot of the sidebar with an Update Available button, and above it the version, its size and date with an Install and Relaunch button">
</p>

To build it yourself, see [Building from source](wheelhouse/docs/building.md).

## Getting started

Open the app. The first launch sets up the board by itself: the lanes, the board as the left
sidebar, and an **Example Project** to look around in.

<p align="center">
  <img src="wheelhouse/docs/images/first-launch.png" width="720" alt="Wheelhouse IDE after the first launch: the board with its five lanes and the Example Project card, the project's terminal, and the Agents panel on the right">
</p>

1. **Look around.** Click the Example Project card to jump into its workspace. The chips on the
   card open its links as browser tabs. Drag the card to another lane as the work moves on.
2. **Add your project.** Click the **+** at the top of the board, give the project a name and
   pick its folder. It opens in its own workspace, in the lane you chose.

   <p align="center">
     <img src="wheelhouse/docs/images/new-project.png" width="460" alt="The New Project form: name, folder, lane, summary and an optional command to start with">
   </p>

   A project whose workspace you close stays on the board under **Closed**: click it to open it
   again, or right-click it and choose **Remove from board** when it is finished.

   <p align="center">
     <img src="wheelhouse/docs/images/remove-from-board.png" width="420" alt="The board with a project under Closed and its menu: Open, and Remove from board">
   </p>

3. **Open its code.** Click the curly-braces button at the top right of a pane and choose
   "Open Folder…". The folder opens as a tab with its file tree. ⌘P finds a file by name and
   ⇧⌘F searches inside the files.

   <p align="center">
     <img src="wheelhouse/docs/images/project-open.png" width="720" alt="The new project on the board in the Design lane, with its folder open as a tab next to its terminal and the Agents panel on the right">
   </p>

4. **Stay signed in.** Link tabs have their own cookies. Click the key button at the top of the
   board to copy your sign-ins from Chrome or another browser, so the pages behind a sign-in
   open as they do there. macOS asks once for access to the browser's key in your keychain.
5. **Run several agents.** Start an agent in each tab you need. **Agents** at the top of the
   board lists every agent in every project by what it is doing, the ones waiting on you first;
   click one to go to it.

   <p align="center">
     <img src="wheelhouse/docs/images/agents-view.png" width="620" alt="The board's Agents view: two agents under Needs you, one under Working and one under Idle, each with its project and task">
   </p>

   While a project is selected, the Agents panel is open on the right with each agent's state
   and task. Its button collapses it to an Agents button in the title bar, which opens it
   again. Under the agents it lists the project's
   earlier sessions: **Resume** opens one again in a new tab, and the link button copies a
   `wheelhouse://` link to it.

   At the top of the panel is the project's own agent. Pick your harness under **Agents start
   on** once, then **Start with …**: it reads the project's brief, brings the project's memory up to date and
   tells you where the project stands. **New agent** starts another agent that has read both
   and waits for your task.

   <p align="center">
     <img src="wheelhouse/docs/images/agents-panel.png" width="320" alt="The Agents panel on the right of a project: the project agent with the harness agents start on, the project memory with Update and Open, one agent under a New agent button, and three earlier sessions, each with its harness, first prompt, a Resume button and a link button">
   </p>

That is all a local project needs. More in [Project board](wheelhouse/board/README.md) and
[Code editor](wheelhouse/docs/editor.md).

### Working on a remote host

Run `cmux ssh <host>` in the app to open a workspace on that machine (this installs cmux's
remote daemon there), then choose "Open Folder…": it asks for a path on the host. If the
connection fails, see [Folders on a remote host](wheelhouse/docs/editor.md#folders-on-a-remote-host).

cmux can also show whether the agents in a `cmux ssh` workspace are working or waiting for you.
That needs its hooks in the host's Claude Code and Codex settings, so Wheelhouse IDE leaves it
off until you ask:

```sh
defaults write com.cmuxterm.app.staging.wheelhouse wheelhouse.remoteAgentHooks.enabled -bool true
```

Read [what it changes on the host](wheelhouse/docs/fork.md#agent-hooks-on-ssh-hosts) first.

The `cmux` command works in the app's terminals as it does in cmux.

## Documentation

| Topic | |
| --- | --- |
| [Code editor](wheelhouse/docs/editor.md) | Editing, folder tabs, remote folders, language servers, known limits |
| [Project board](wheelhouse/docs/board.md) | How the board works and how it maps onto cmux |
| [Board set-up and the `proj` command](wheelhouse/board/README.md) | Lanes, project files, links, worktrees, settings |
| [Notifications from SSH hosts](wheelhouse/remote-notify/README.md) | Installing the hook on a remote machine |
| [Building from source](wheelhouse/docs/building.md) | Requirements, build tags, the command line |
| [How the fork differs from cmux](wheelhouse/docs/fork.md) | Privacy, naming, where the code is, merging upstream |

## Roadmap

What we plan to work on next, roughly in this order within each area.

**Later**

- Following a project's agents from a phone.

Ideas and bug reports are welcome in the
[issue tracker](https://github.com/RuchikG/Wheelhouse-IDE/issues).

## Relationship to cmux

Wheelhouse IDE is an independent fork. It is not affiliated with or supported by Manaflow, the
company behind cmux.

- The build turns off cmux's analytics, crash reports and feature-flag requests, so none of
  them reach cmux.
- Sign-in, cloud machines and phone pairing are Manaflow services and are switched off.
- cmux's Computer Use, which lets agents click and type in other apps, is off until you turn
  it on.
- Its changes are kept small and separate so that upstream cmux can be merged regularly.

Details are in [How the fork differs from cmux](wheelhouse/docs/fork.md).

## License

Wheelhouse IDE is licensed like cmux: GPL-3.0-or-later for the app, CLI and packages, with the
server directories listed in [LICENSE](LICENSE) under the Business Source License 1.1. cmux is
copyright Manaflow, Inc. and its contributors; see
[THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md) for bundled dependencies. Monaco Editor is
MIT-licensed, copyright Microsoft Corporation.
