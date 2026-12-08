// project-agents: the selected project's own agent and its memory, the project's other agents
// with what each is doing and its sub-agents, and under them the project's earlier sessions,
// each with a way back into it.
// Wheelhouse IDE shows it in the right sidebar while a project is selected; collapsed, it
// leaves an Agents button in the title bar.

const IN_WHEELHOUSE = typeof wheelhouse === "object";
const tone = (light, dark) => (IN_WHEELHOUSE ? light + "|" + dark : dark);

const NEEDS = tone("#B25000", "#FF9F0A");
const NEEDS_FILL = tone("#FF9F0A", "#FF9F0A");
const NEEDS_CARD = tone("#FF9F0A2e", "#FF9F0A1f");
const NEEDS_CARD_HOVER = tone("#FF9F0A47", "#FF9F0A33");
const WORKING = tone("#0A6CDB", "#0A84FF");
const IDLE = tone("#248A3D", "#34C759");
const FINISHED_CARD = tone("#34C7592e", "#34C7591f");
const FINISHED_CARD_HOVER = tone("#34C75947", "#34C75933");
const QUIET = tone("#3c3c4366", "#7f7f7f66");
const CARD = tone("#0000000f", "#7f7f7f14");
const CARD_HOVER = tone("#0000001a", "#7f7f7f33");

const STATE = {
  needs_input: { color: NEEDS_FILL, text: "waiting", rank: 0 },
  working: { color: WORKING, text: "working", rank: 2 },
  idle: { color: IDLE, text: "idle", rank: 3 },
};

// Wheelhouse IDE says what a waiting agent waits for, and which agents finished a turn you have
// not looked at since, also once their idle reminder has made them wait; cmux and agents on SSH
// hosts give neither.
const WAITING_ON = { approval: "needs approval", question: "has a question", plan: "plan to review" };
const waiting = (a) => a?.status === "needs_input";
const finished = (a) => a?.status === "idle" && a.unseen === true;
const stateText = (a) =>
  waiting(a)
    ? WAITING_ON[a.waitingOn] ?? (a.unseen === true ? "finished" : STATE.needs_input.text)
    : finished(a) ? "finished" : STATE[a?.status]?.text ?? "";
const rank = (a) => (finished(a) ? 1 : STATE[a.status].rank);
const stateColor = (a) => (waiting(a) ? NEEDS : finished(a) ? IDLE : "tertiary");
const cardFill = (a) => (waiting(a) ? NEEDS_CARD : finished(a) ? FINISHED_CARD : CARD);
const cardHover = (a) => (waiting(a) ? NEEDS_CARD_HOVER : finished(a) ? FINISHED_CARD_HOVER : CARD_HOVER);

const project = computed(() => (data.workspaces() ?? []).find((w) => w.selected));

// The project's own agent, the harness agents are started on and the project's memory come
// from Wheelhouse IDE; cmux gives none.
const own = computed(() => project()?.projectAgent);
const CAN_START = IN_WHEELHOUSE && typeof wheelhouse.agent === "function";
const ownPanel = () => own()?.running?.panelId;

// Waiting agents lead, then those that finished unseen, then working, then idle; within a state
// the order does not change.
// The project agent has its own place above them.
const agents = computed(() => {
  const w = project();
  return (w?.agents ?? [])
    .filter((a) => STATE[a.status] && !(CAN_START && a.panelId && a.panelId === ownPanel()))
    .map((a) => ({ key: a.id, w, a }))
    .sort((x, y) => rank(x.a) - rank(y.a) || (x.key < y.key ? -1 : 1));
});

// An agent goes by the name of its tab, which `proj` sets from the project file or the agent
// itself after its task, and its task is its session's title or else the last prompt typed in
// that tab.
const agentTab = (e) => (e.w.tabs ?? []).find((t) => t.id === e.a.panelId);
const agentName = (e) => agentTab(e)?.title || e.a.name || e.a.kind || "agent";
// An agent started from this panel was first told to read the project's brief, and the project
// agent is told so again when its memory is to be updated; those messages are not its task.
const briefed = (text) =>
  /^((Project|New) agent for .+: read |Read .+ again and bring the project memory up to date)/.test(text ?? "");
const task = (text) => (briefed(text) ? "" : text ?? "");
// An agent names its tab after its task, which can then be the very words of its prompt.
const same = (a, b) => (a ?? "").trim().toLowerCase() === (b ?? "").trim().toLowerCase();
function agentTask(e) {
  const text =
    task(e.a.title) || task(agentTab(e)?.latestPrompt) || (briefed(e.a.title) ? "Has read the project's brief and memory" : "");
  return same(text, agentName(e)) ? "" : text;
}

function elapsed(since) {
  const now = data.clock()?.epoch ?? 0;
  if (!since || !now) return "";
  const s = Math.max(0, Math.floor(now - since));
  if (s < 60) return s + "s";
  const m = Math.floor(s / 60);
  if (m < 60) return m + "m";
  const h = Math.floor(m / 60);
  return h < 24 ? h + "h" : Math.floor(h / 24) + "d";
}

function jump(e) {
  cmux("workspace.select", { workspace_id: e.w.id });
  if (e.a.surfaceId) cmux("surface.focus", { surface_id: e.a.surfaceId, workspace_id: e.w.id });
}

// Earlier sessions come from Wheelhouse IDE, the latest first; cmux itself lists none.
const sessions = computed(() => project()?.sessions ?? []);
const CAN_OPEN_SESSIONS = IN_WHEELHOUSE && typeof wheelhouse.session === "function";

const DAYS = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
const MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
const two = (n) => (n < 10 ? "0" + n : String(n));
const dayNumber = (d) => Math.floor((d.getTime() - d.getTimezoneOffset() * 60000) / 86400000);

// "Today 14:05", "Yesterday 17:31", "Mon 5 Oct 15:48".
function startedAt(epoch) {
  if (!epoch) return "";
  const d = new Date(epoch * 1000);
  const time = two(d.getHours()) + ":" + two(d.getMinutes());
  const now = data.clock()?.epoch;
  const ago = now ? dayNumber(new Date(now * 1000)) - dayNumber(d) : -1;
  if (ago === 0) return "Today " + time;
  if (ago === 1) return "Yesterday " + time;
  return DAYS[d.getDay()] + " " + d.getDate() + " " + MONTHS[d.getMonth()] + " " + time;
}

function lasted(s) {
  if (!s.startedEpoch || !s.endedEpoch) return "";
  const m = Math.floor(Math.max(0, s.endedEpoch - s.startedEpoch) / 60);
  if (m < 1) return "under a minute";
  if (m < 60) return m + " min";
  return Math.floor(m / 60) + " h" + (m % 60 ? " " + (m % 60) + " min" : "");
}

const sessionTitle = (s) =>
  task(s.title) || (briefed(s.title) ? "Started with the project's brief and memory" : "No prompt recorded");

const sessionMeta = (s) =>
  [s.role === "project" ? "project agent" : "", startedAt(s.startedEpoch), lasted(s), s.host || "this Mac"]
    .filter(Boolean).join(" · ");

const setCollapsed = (collapsed) => {
  if (IN_WHEELHOUSE && typeof wheelhouse.agentsPanel === "function") wheelhouse.agentsPanel({ collapsed });
};

// A row that is there only while it has something to show.
const when = (shown, id, row) =>
  ForEach({ items: () => (shown() ? [{ id }] : []), key: (r) => r.id }, row);

const line = (text) => HStack({ spacing: 0 }, [text, Spacer({ minLength: 0 })]);

function childRow(c) {
  return HStack({ spacing: 6 }, [
    Circle({ size: 5 }).fill(() => (c()?.running ? WORKING : QUIET)),
    Text(() => c()?.label || "sub-agent").font(11)
      .color(() => (c()?.running ? "primary" : "secondary")).lineLimit(1).truncation("tail"),
    Spacer({ minLength: 0 }),
    Text(() => (c()?.running ? elapsed(c()?.startedEpoch) : "done"))
      .font(10).monospaced().color("tertiary").layoutPriority(2),
  ]).paddingLeading(13);
}

function agentCard(e) {
  const state = () => STATE[e().a.status] ?? STATE.idle;
  return VStack({ spacing: 4 }, [
    HStack({ spacing: 7 }, [
      Circle({ size: 7 }).fill(() => state().color),
      Text(() => agentName(e())).font(12).weight("semibold").lineLimit(1).truncation("tail"),
      Spacer({ minLength: 0 }),
      Text(() => (stateText(e().a) + " " + elapsed(e().a.sinceEpoch ?? e().a.lastActivityAt)).trim())
        .font(10).monospaced().color(() => stateColor(e().a)).layoutPriority(2),
    ]),
    line(Text(() => (e().a.name || e().a.kind || "Agent") + " · " + (e().w.remote?.target || "this Mac"))
      .font(10).color("secondary").lineLimit(1).truncation("tail")),
    when(() => Boolean(agentTask(e())), "task", () =>
      line(Text(() => agentTask(e())).font(11).lineLimit(2).truncation("tail"))),
    ForEach({ items: () => e().a.children ?? [], key: (c) => c.id }, (c) => childRow(c)),
    when(() => Boolean(e().a.directory), "directory", () =>
      line(Text(() => e().a.directory ?? "").font(10).monospaced().color("tertiary")
        .lineLimit(1).truncation("middle"))),
  ])
    .paddingHorizontal(10).paddingVertical(8)
    .cornerRadius(8)
    .background(() => cardFill(e().a))
    .hoverBackground(() => cardHover(e().a))
    .frame({ maxWidth: "infinity" })
    .help("Go to this agent")
    .onTap(() => jump(e()));
}

function iconButton(icon, help, action) {
  return Image(icon).font(12).color("secondary")
    .paddingHorizontal(5).paddingVertical(4)
    .cornerRadius(6)
    .hoverBackground(CARD_HOVER)
    .help(help)
    .onTap(action);
}

function sessionRow(s) {
  const resumable = () => CAN_OPEN_SESSIONS && Boolean(s()?.canResume);
  return VStack({ spacing: 4 }, [
    HStack({ spacing: 6 }, [
      Text(() => s()?.name || s()?.kind || "Agent").font(10).weight("semibold").color("secondary")
        .lineLimit(1)
        .paddingHorizontal(5).paddingVertical(1)
        .background(CARD_HOVER).cornerRadius(4),
      Spacer({ minLength: 0 }),
      when(resumable, "resume", () =>
        Text("Resume").font(11).weight("semibold").color(WORKING).lineLimit(1)
          .paddingHorizontal(8).paddingVertical(3)
          .cornerRadius(6)
          .background(CARD)
          .hoverBackground(CARD_HOVER)
          .help("Open this session again in a new tab")
          .onTap(() => wheelhouse.session(s()))),
      when(() => CAN_OPEN_SESSIONS, "link", () =>
        iconButton("link", "Copy this session's link", () => wheelhouse.session(s(), { copyLink: true }))),
    ]),
    line(Text(() => sessionTitle(s() ?? {})).font(11)
      .color(() => (s()?.title ? "primary" : "tertiary")).lineLimit(2).truncation("tail")),
    line(Text(() => sessionMeta(s() ?? {})).font(10).color("tertiary").lineLimit(1).truncation("tail")),
  ])
    .paddingHorizontal(10).paddingVertical(7)
    .cornerRadius(8)
    .background(CARD)
    .frame({ maxWidth: "infinity" });
}

function textButton(label, help, action) {
  return Text(label).font(11).weight("semibold").color(WORKING).lineLimit(1)
    .paddingHorizontal(8).paddingVertical(3)
    .cornerRadius(6)
    .background(CARD)
    .hoverBackground(CARD_HOVER)
    .help(help)
    .onTap(action);
}

const harnessName = () => own()?.harness?.name ?? "no harness";
const setHarness = (args, failed) => wheelhouse.proj(["harness", ...args], { failed });

// The harness agents are started on: a project's own, or the one for every project.
function harnessMenu() {
  return Menu(harnessName, [
    ForEach({ items: () => own()?.harnesses ?? [], key: (h) => h.id }, (h) =>
      Button(() => (h()?.id === own()?.harness?.id ? "✓ " : "") + (h()?.name ?? ""), () =>
        setHarness(["set", own().project, h().id], "The project's harness was not changed."))),
    Divider(),
    Button(() => "Use " + harnessName() + " for every project", () => {
      if (own()?.harness) setHarness(["set", own().harness.id], "The harness was not changed.");
    }),
    when(() => Boolean(own()?.hasOwnHarness), "clear", () =>
      Button("Use the one for every project here", () =>
        setHarness(["clear", own().project], "The project's harness was not changed."))),
  ]).fixedSize("horizontal");
}

// The live agent in the project agent's tab, when cmux can tell what it is doing.
const ownAgent = () => (project()?.agents ?? []).find((a) => a.panelId && a.panelId === ownPanel() && STATE[a.status]);

const ownTab = () => (project()?.tabs ?? []).find((t) => t.id === ownPanel());

function ownRunning() {
  const state = () => STATE[ownAgent()?.status];
  return VStack({ spacing: 4 }, [
    HStack({ spacing: 7 }, [
      Circle({ size: 7 }).fill(() => state()?.color ?? WORKING),
      Text(() => own()?.running?.name ?? "Agent").font(12).weight("semibold").lineLimit(1).truncation("tail"),
      Spacer({ minLength: 0 }),
      Text(() => (state() ? (stateText(ownAgent()) + " " + elapsed(ownAgent().sinceEpoch ?? ownAgent().lastActivityAt)).trim() : "running"))
        .font(10).monospaced().color(() => stateColor(ownAgent())).layoutPriority(2),
    ]),
    line(Text(() => task(ownAgent()?.title) || task(ownTab()?.latestPrompt) || "Keeps this project's memory").font(11)
      .lineLimit(2).truncation("tail")),
  ])
    .paddingHorizontal(10).paddingVertical(8)
    .cornerRadius(8)
    .background(() => cardFill(ownAgent()))
    .hoverBackground(() => cardHover(ownAgent()))
    .frame({ maxWidth: "infinity" })
    .help("Go to the project agent")
    .onTap(() => wheelhouse.session(own().running));
}

function ownStopped() {
  const last = () => own()?.last;
  return VStack({ spacing: 6 }, [
    line(Text(() => (last()
      ? "Last session: " + startedAt(last().startedEpoch)
      : "Knows this project's links, repositories, lane, earlier sessions and memory, and asks before it changes anything."))
      .font(11).color("secondary").lineLimit(3).truncation("tail")),
    HStack({ spacing: 6 }, [
      when(() => Boolean(own()?.canStart), "start", () =>
        textButton(() => "Start with " + harnessName(), "Start the project agent in a new tab", () =>
          wheelhouse.agent(project(), { role: "project" }))),
      when(() => CAN_OPEN_SESSIONS && Boolean(last()?.canResume), "resume", () =>
        textButton("Resume last", "Open the project agent's last session again", () => wheelhouse.session(last()))),
      Spacer({ minLength: 0 }),
    ]),
  ])
    .paddingHorizontal(10).paddingVertical(8)
    .cornerRadius(8)
    .background(CARD)
    .frame({ maxWidth: "infinity" });
}

function memoryRow() {
  return HStack({ spacing: 6 }, [
    VStack({ spacing: 2 }, [
      line(Text("Project memory").font(12).weight("semibold").lineLimit(1)),
      line(Text(() => (own()?.memoryEpoch ? "Written " + startedAt(own().memoryEpoch) : "No notes yet"))
        .font(10).color("tertiary").lineLimit(1).truncation("tail")),
    ]),
    when(() => Boolean(own()?.canStart), "update", () =>
      textButton("Update", "Have the project agent bring the memory up to date", () =>
        wheelhouse.agent(project(), { role: "project", update: true }))),
    textButton("Open", "Open the memory as a tab", () => wheelhouse.memory(project())),
  ])
    .paddingHorizontal(10).paddingVertical(7)
    .cornerRadius(8)
    .background(CARD)
    .frame({ maxWidth: "infinity" });
}

function projectAgent() {
  return [
    when(() => Boolean(own()), "head", () =>
      HStack({ spacing: 6 }, [
        Image("steeringwheel").font(12).color("secondary"),
        Text("Project agent").font(14).weight("semibold").lineLimit(1),
        Spacer(),
      ]).paddingHorizontal(4)),
    when(() => Boolean(own()?.canStart) && (own()?.harnesses ?? []).length > 0, "harness", () =>
      HStack({ spacing: 6 }, [
        Text("Agents start on").font(11).color("secondary").lineLimit(1),
        Spacer({ minLength: 0 }),
        harnessMenu(),
      ]).paddingHorizontal(4)),
    when(() => Boolean(own()?.running), "running", () => ownRunning()),
    when(() => Boolean(own()) && !own().running && !own().unavailable, "stopped", () => ownStopped()),
    when(() => Boolean(own()?.unavailable), "unavailable", () =>
      line(Text(() => own()?.unavailable ?? "").font(11).color("tertiary").lineLimit(3)).paddingHorizontal(4)),
    when(() => Boolean(own()), "memory", () => memoryRow()),
  ];
}

function earlierSessions() {
  return [
    HStack({ spacing: 6 }, [
      Text("Earlier sessions").font(14).weight("semibold"),
      Text(() => (sessions().length ? String(sessions().length) : "")).font(12).color("secondary"),
      Spacer(),
    ]).paddingHorizontal(4).paddingTop(10),
    ForEach({ items: sessions, key: (s) => s.id }, (s) => sessionRow(s)),
    when(() => sessions().length === 0, "none", () =>
      line(Text("Sessions that end in this project are listed here.").font(11).color("tertiary"))
        .paddingHorizontal(4)),
  ];
}

function panel() {
  return VStack({ spacing: 8 }, [
    HStack({ spacing: 6 }, [
      Text(() => project()?.title ?? "").font(11).color("secondary").lineLimit(1).truncation("tail"),
      Spacer({ minLength: 0 }),
      ...(IN_WHEELHOUSE ? [iconButton("sidebar.right", "Collapse to the Agents button", () => setCollapsed(true))] : []),
    ]).paddingHorizontal(4),
    ...(CAN_START ? projectAgent() : []),
    HStack({ spacing: 6 }, [
      Text("Agents").font(14).weight("semibold"),
      Text(() => (agents().length ? String(agents().length) : "")).font(12).color("secondary"),
      Spacer(),
      ...(CAN_START
        ? [when(() => Boolean(own()?.canStart), "new", () =>
            textButton("New agent", "Start an agent that reads the project's brief and memory, then waits for a task", () =>
              wheelhouse.agent(project(), { role: "agent" })))]
        : []),
    ]).paddingHorizontal(4).paddingTop(CAN_START ? 10 : 0),
    ForEach({ items: agents, key: (e) => e.key }, (e) => agentCard(e)),
    when(() => agents().length === 0, "none", () =>
      line(Text("No agent is running in this project.").font(11).color("tertiary")).paddingHorizontal(4)),
    ...(IN_WHEELHOUSE ? earlierSessions() : []),
    Spacer(),
  ]).paddingHorizontal(8).paddingVertical(8);
}

sidebar(() => panel(), { surface: "glass" })
