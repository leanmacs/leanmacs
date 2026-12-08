# Agent sessions and usage: a calmer conversation, a real session list, a usage tracker and slash commands

Status: **proposal**, 2026-12-01. Nothing below is built. It builds on
what rdm:roadmap/acp-agents and rdm:roadmap/agent-chat-interface built
([agent-hosting.md](agent-hosting.md)) and on the rich-text display
([text-and-display.md](text-and-display.md)). It answers one open question
of agent-hosting.md, "Usage and cost: where it comes from and where it is
shown", and touches rdm:task/global-attention-system and
rdm:roadmap/agents-for-packages without taking over their scope.

Four parts, each its own roadmap when it is planned:

1. **Spacing in the conversation**: vertical rhythm and a readable line
   length, so a long reply reads like a document and not a log.
2. **Launching and moving between sessions**: a launcher that asks the
   questions `agent-start` skips today, and an agents list that is a
   dashboard rather than a row of text per session.
3. **A usage tracker**: one interface over the usage and limits of every
   provider (Anthropic, OpenAI, Google and others), for both API billing
   and subscription plans, fed by per-provider packages.
4. **Slash-command completion**: the commands and skills the agent
   advertises, completed at the start of a prompt in the input region.

## Where things stand

**The conversation buffer** (`packages/acp/Acp/Conversation/View.lean`,
the default `ConversationView`) is the header's four rows
(`<agent> in <root>`, `title:`, `mode:`, `usage:`), then each item's rows
back to back: a prompt as `> ` and its rendered Markdown, a message as its
rendered Markdown, a tool call as `[-] kind: title (status) path` with its
content indented, `-- turn <n>: <stop reason>`, `-- <note>`, and the input
region after `-- prompt: `. The headless fixture
(`packages/acp/tests/headless/conversation/expected`) shows it: no row
separates a prompt from its reply, or one turn from the next.

What the display can do about spacing today:

- **A face's line height** (a multiple of the font's own, or a length) is
  honoured everywhere. Nothing in the agent faces sets one.
- **Vertical padding** exists, but layout reads it only from `mode-line`
  and `echo-area` (text-and-display.md, "A face has no padding and no
  margin").
- **A view's padding** (`across`, and the gutter column) is a fixed inset;
  prose wraps at the window's width, however wide.
- **An empty row** is the only way to put space between blocks: a whole
  line tall, and a row the cursor stops on.
- **A background** is painted only behind glyphs; a fill of a whole row or
  block would need a fill per view (the gutter section says the same).

**Sessions** are started by `agent-start [root]`: the registered default
agent (`Acp.defaultAgent`, `claude-code`) in the focused buffer's
workspace, or a root the text names, with no first prompt, no choice of
agent and no name. **The agents list** (`agent-list`,
`Acp/Table/List.lean`) is one project's sessions not archived, under the
header `agents · <project>` and its counts of waiting, working and idle
sessions, grouped under `Waiting`, `Finished, unread`, `Working` and
`Idle`, each group a fold. Each row is the cells of
`ConversationView.listed` (id, name, agent, workspace, age and what it
wants) aligned in columns at stops, ordered by id within its group, with
one key, localleader `o`, to visit (agent-launcher-and-list phase 3).
Nothing in it is filtered, and there is no key to reach a session of
another project, rename one, stop one or put an old one away from the
list.

**Usage** reaches the editor only as ACP's `usage_update`
(`AgentsApi.Usage`: tokens used of the context window, and a cost when the
adapter sends one), shown on the header's `usage:` row of the one
conversation it belongs to. Nothing sums it, nothing knows about a plan's
limits, and nothing outside an open conversation shows it.

## Part 1: spacing in the conversation

**Goal.** A conversation reads as a sequence of turns with clear breaks,
prose at a comfortable line length and line height, and dense machinery
(tool calls, markers) visually quieter than what the agent says.

### What changes, and who owns it

Two small, general display features in the core, then the view uses them.
Neither is agent-specific: the rendered-markdown view, the help buffers
and the version-control status buffer can use both.

**1. Space between blocks, as a rich-text part (core).** A new part of
`Editor.RichText`, beside `spans`, `stops`, `links`, `folds` and
`indents`:

```lean
/-- Extra vertical space around a buffer row, in points: drawn by layout,
never text, so no motion, search or yank sees it. -/
structure RowSpace where
  /-- The byte offset of the row's start, in the description's own text. -/
  row : Nat
  above : Length := 0
  below : Length := 0
```

Layout adds `above` before the row's first visual line and `below` after
its last, exactly as it now sizes a status row from a face's vertical
padding: in points, multiplied by the scale in the one place layout
multiplies, and moved through the edit log with the row like any other
part. The cursor never rests in the space, a click in it lands on the
nearer row, and a fold that hides a row hides its space.

Why a part and not empty rows: an empty row is a line tall (too much
between items of a turn, too little between turns), the cursor stops on
it, `}` and `{` treat it as a paragraph break, and the reader's map of
rows has to count it. Why a part and not a face attribute: space belongs
to a block boundary, not to a run of text, and a face spans bytes, not
rows. Why not `margin` on faces: the decision record says a face has no
padding and no margin, and this keeps it so.

*Tests.* Rust (`editor-layout`): a row with space above starts that many
pixels lower at scale 1 and twice that at scale 2; the spot and move
queries agree with the frame; a folded row's space is gone. Lean: the
rich-text append and scope rules move a `RowSpace` with its text, as they
move a fold.

**2. A readable measure (core).** A per-buffer maximum text width in
points (`Buffer.measure : Option Length`), honoured by layout as extra
right padding when the window is wider: text wraps at
`min (width - padding) measure`, and the spare width goes to the right
(or is split, if `measure.center` is set). One value, one place in
layout; the queries already take a padding, so the frame and the
queries cannot disagree, as with the gutter. Code blocks and tool output
wrap at the same measure: a wider window is not a reason to make prose
unreadable, and a table wider than the measure keeps today's behaviour.

*Tests.* Rust: at a window wider than the measure the text wraps at the
measure, the spot query and the frame agree, and a narrower window is
unchanged. Lean: the buffer field round-trips the scene's words.

**3. The default view uses them (acp).** With the parts above, the
default `ConversationView` changes like this; every value is a field of
the view or a face, so config overrides it as it overrides a field today.

| Element | Today | Proposed |
|---|---|---|
| Between turns | nothing | `turnGap` above a prompt, default 1.25 lines of the prose face |
| Between items of a turn | nothing | `itemGap`, default 0.5 lines |
| Prose | `text.prose`, the font's line height | a new `agent.prose` face over prompts and messages, line height 1.4, over `text.prose` |
| Line length | the window's width | `measure`, default 46 em of the prose face (about 80 characters of prose) |
| A prompt | `> ` and its text | its text in `agent.prompt` (weight 600, the `fg-dim` colour family), no `> `; the turn gap marks where it starts. A left rule waits for block fills, below |
| A turn's end | `-- turn 1: end_turn` | nothing for `end_turn`; the reason only when it is not (`max_tokens`, `refusal`, `cancelled`) in `agent.turn-marker` |
| The header | four rows | one row (`claude-code · /work/lean · Ask`) and the title as a heading; usage moves to the status line (Part 3) |
| Runs of tool calls | one summary row each, back to back | unchanged rows, with `itemGap` only before the first and after the last of a run, so a run reads as one block |
| Notes | `-- <text>` | unchanged text, `agent.note` face (dim, smaller size) |

Removing `> ` and the turn markers changes the text, so the turn keys
must keep finding turns from the items, not from the text; they do, since
the chat is a REPL buffer, whose turn keys read its layout's input rows
(`Repl.Render.Layout.turnStarts`, docs/design/repl.md, "Turn movement"),
and the tests pin it.

**4. Later: block fills (core).** A tinted background behind a whole
prompt, or a rule down its left edge, needs a fill per view behind a row
range, which the renderer does not have (frame fills are drawn before
views). Worth doing for prompts and for code blocks in every rendered
buffer, but it is a renderer change with its own costs and is not needed
for the rest of this part.

**Done looks like.** WHEN I read a long conversation in a wide window
THEN turns are separated by space, prose wraps at about 80 characters with
a taller line height, tool calls sit as compact blocks, and no row of the
buffer exists only to make space.

## Part 2: launching and moving between sessions

**Goal.** Starting a session asks what it needs in one place, and getting
to the session that wants you, in any project, takes one key.

### Launching

`agent-new` opens a transient (`transient-api`, as the version-control
porcelain's) with the answers it will use, each defaulted from the last
launch in this project. As built (agent-launcher-and-list phase 1;
agent-hosting.md, "The launcher, as built"):

```
New agent session
 Session
  a  Agent       claude-code          (the agents registered at AgentsApi.Agent)
  w  Where       example@main         (the workspaces of this project the editor holds)
  n  Name        derived from the title
 Start
  RET  start and write the first prompt     s  start with no prompt
```

- **RET** starts the session and puts the cursor at the start of the
  conversation's input region, so the first prompt is written in the
  conversation buffer like every other (agent-chat-interface phase 7), not
  in the minibuffer. No prompt is sent.
- **s** starts the session with no prompt and shows nothing: the focused
  buffer and its cursor stay where they were.
- **Where** lists only existing workspaces: those of the current buffer's
  project that the editor holds and that can run commands, each by its
  label. A worktree with no workspace open is not offered.
- **Defaults** come from the project's latest session, the record with
  the largest id in its agent table, while its agent and its workspace
  are still offered; otherwise `claude-code` (or the first agent) and the
  current buffer's own workspace. The name opens unset. The real menu's
  remembered values (`transient-menu`, per project and across a restart)
  beat these, and they are the same last launch's values, the name
  included: answering the name row empty unsets it.
- **A name** given is the session's name in the conversation's header and
  in the agents list, kept in the agent table's record as its user's name,
  which a title never overwrites. A name left empty is derived from the
  title, as before.
- **The start API is built** (rdm:roadmap/agents-for-packages phase 2),
  and the launcher is a front end to it: its suffixes ask for the session
  with `AgentsApi.start`, whose request gained an optional prompt, a name
  and whether the conversation is shown (`visit`), so a package's dispatch
  and the launcher start sessions the same way.
- **Later rows.** The model, effort and mode rows are
  rdm:roadmap/agent-model-control phase 4's, added as a group of their
  own without changing these. A new worktree, with its branch row, is
  later work (the roadmap's non-goals): it would go through the
  version-control interface's `addWorktree`, and the session's workspace
  would be that worktree (agent-hosting.md, "Sessions and workspaces").
- `agent-start` stays as it is, for scripts and bindings.

### The agents list

The list becomes a dashboard. Its rows stay the view's `listed` field, so
config restyles them, but the field returns columns, aligned by stops,
and the list groups them by attention:

```
agents · editor-project                 2 waiting · 1 working · 4 idle   today $3.10 · Max 5h 62%

Waiting
  12  Fix the flaky headless check    claude-code  flake-root   2m   ? Edit lean/Editor/Loop.lean
   9  Spacing in the conversation     claude-code  main        14m   ? Run mise run gate
Finished, unread
  15  Usage tracker spike             codex        usage-spike 31m   Done. The endpoint returns…
Working
  14  Agent launcher transient        claude-code  launcher     now  3 in flight (Bash, Read, Read)
Idle
   7  Review the remote-clients doc   claude-code  main          2d
```

- **Columns**: id, name, agent, workspace (its branch or the worktree's
  last path segment, not the absolute root), time since last activity, and
  what it wants: the pending permission's title when waiting, the last
  message's first line when finished, the work in flight when working.
  The record gains `lastActivity` (the job clock's time of the last batch,
  which the stall watchdog already stamps as `heardAt`) and
  `lastLine` (the first line of the last message, cut at 80 characters).
  It still holds no transcript. Built in the record (agent-launcher-and-list
  phase 2; agent-hosting.md, "A session's record for the list, as
  built"). The last activity is on the job clock, so a restart clears it,
  and an age shown across a restart waits on a wall clock reaching jobs
  (rdm:task/agent-activity-wall-clock).
- **Groups** come from the attention order the list already uses; a group
  header is a fold, so idle sessions can be folded away.
- *As built* (agent-launcher-and-list phase 3): `listed` returns a row's
  cells (`AgentsApi.ListedCell`, a text and an optional face) and is
  handed what to show as data (`AgentsApi.ListedShown`: whether it runs,
  its age, its workspace's branch and its first pending permission's
  title), so the next fact a row needs is a field there. acp's default
  (`Acp.Conversation.listedCells`) gives the columns above, with an
  item's label after the name (` · <label>`); an age is `-` when unknown
  (after a restart, or before the list's clock first ticks), `now` under
  a minute, then `<m>m`, `<h>h` or `<d>d`; an idle session says nothing
  while it runs, and `ended: <reason>` or `not running` when it does not.
  The reader (`Acp/Table/List.lean`) owns the rest: archived sessions
  hidden, rows indented under group rows, one set of column stops over
  every row (`Editor.Columns`, cells measured in their faces, the gap 16
  points or a space), each group a fold keyed `group <attention>` whose
  placeholder is `<Group> (<k>)`, and the header's counts, which leave out
  finished, unread sessions. Ages read the list's time, which a job,
  `agent-list-clock`, sets each minute while a list is open (agent-hosting.md,
  "The agents list"). The usage field of the mock-up is Part 3's and is
  not built.
- **Keys** (localleader in the list's mode): `o` or RET visit, `n`/`p`
  next and previous session, `a` answer the first pending permission of
  the session on the row, `k` stop it, `r` rename it, `x` archive it, `/`
  narrow by name, `N` new session (`agent-new`), `g` refresh.
  *As built* (agent-launcher-and-list phase 4): each key is a named
  command with an ex name, bound under the list mode's localleader
  (`Acp.Conversation.listMode`), so config can rebind it: `o`, and RET as
  the mode's `activate`, run `agent-visit`; `n`/`p` run
  `agent-list-next`/`agent-list-previous`, which move between session
  rows past group rows and folded groups and say so at either end; `a`
  runs `agent-list-answer`, which answers the request the row's "wants"
  cell shows, asking `Answer <ticket> (<ids>): ` as the queue does, and
  says so when none is pending; `k` runs `agent-list-stop`, with no
  confirmation, as the conversation's `k` asks none; `r` runs
  `agent-list-rename`, asking `Rename <id>: ` prefilled with the name (an
  empty answer gives the derived name back); `x` runs
  `agent-list-archive`, which refuses a running session ("stop it first
  (k)") and one archived already; `/` runs `agent-list-narrow`, asking for
  text a name must hold, ignoring case, prefilled with the current
  narrowing (empty clears it; the header says it, and it lasts until
  cleared or the list is closed); `N` opens `agent-new`; and `g`, also the
  mode's `refresh`, runs `agent-list-refresh`, which writes the lists
  again and restarts their clock. A command acting on the row's session
  says there is no agent on a header or group row; one acting on the list
  works from any row of it. Unarchiving by key is not built: a session
  leaves the archive by running again. `v` runs `agent-list-preview`
  (phase 6, **Preview** below).
- **Rename** sets a user name on the record that the derived name never
  overwrites. The identity table already says the display name "changes
  freely"; this adds who may change it. Built in the record
  (`Change.renamed`, agent-launcher-and-list phase 2), and the key `r`
  (phase 4).
- **Archive** marks an ended session archived: hidden from the list unless
  `agent-list-all`, kept in the table so it can still be visited and
  resumed. Nothing is deleted. Built in the record (`Change.archived`,
  taken only once the session ended, agent-launcher-and-list phase 2),
  archived rows are hidden (phase 3), and the key `x` and
  `agent-list-all` are built (phase 4): `agent-list-all`, a command with
  an ex name and no key, shows the list with its archived sessions under
  a trailing group `Archived` (its fold keyed `group archived`), in id
  order, the header ending ` · all` and its counts leaving them out.
- **Preview**, optional: with `agent-list-preview` on, moving the cursor
  shows the conversation of the row in the other window without marking
  it seen, as dired's and magit's previews do.
  *As built* (agent-launcher-and-list phase 6): `agent-list-preview`, an
  ex name and the list mode's localleader `v`, turns the preview of the
  list it is run in on or off and says which; it is per list and off by
  default, and outside a list it says `not in an agents list`. A value
  before the scene (`Editor.BeforeScene`, `acp-list-preview`) notices any
  move of the list's cursor, `n`/`p`, a plain motion or a search alike,
  and returns at once unless the focused buffer is a list with its
  preview on. The row's open session is shown by its REPL buffer,
  displayed for the opener `agent-list-preview` (so a display rule can send
  previews elsewhere), a window showing it already used and otherwise a
  new one in the stack; later previews reuse the window the last one used
  while it is still open and not the list's, so moving through the rows
  piles up no windows. The focus stays in the list, put back when a
  display rule took it. A preview never marks a session seen, so a
  finished session stays unread until it is visited. A session with no
  open conversation, as after a restart, is shown read-only from its
  record (its name, agent, workspace, session id, last line and how to
  resume it) in one buffer, `*agent preview*`; nothing is sent to its
  agent and nothing asked of the REPL, and only a visit (`o`) resumes it.
  A header or group row leaves the last preview shown, and turning the
  preview off leaves the windows as they are. The every-project list
  previews alike (`Acp/Table/Preview.lean`, `Acp/Table.lean`, "The
  preview").

### Moving between sessions from anywhere

- **`agent-switch`**: minibuffer completion over every session of every
  project, annotated with attention, project and age, waiting ones first.
  The completion package's annotations carry the columns above.
  *As built* (agent-launcher-and-list phase 5): `agent-switch` with no
  text starts a one-shot job, `agent-switch-ask`, that reads the job clock
  and opens `Switch to agent: ` with that time, so ages are right whether
  or not a list is open. It offers every session not archived, in the
  list's order across projects (below), each candidate `<id> <display
  name>`, so typing filters by either, annotated `<group> · <project> ·
  <age>` (`Waiting · other · 1m`, the age `-` when unknown). Archived
  sessions are left out, as the list leaves them; `agent-visit <id>` and
  `agent-list-all` still reach them. The answer comes back to
  `agent-switch <text>`, which visits the session whose id is the text's
  first word, or says there is none; with no session at all it says
  `agent-switch: no sessions` and opens no prompt.
- **`agent-list` with a prefix** shows every project's sessions, grouped by
  project under the attention groups.
  *As built* (agent-launcher-and-list phase 5): the prefix is the
  invocation's leading `true`, which the ex name `agent-list!` hands
  `agent-list` as `w!` hands `save-buffer` its force (the editor has no
  universal argument), and a config binding may give the same invocation;
  plain `agent-list` is unchanged. The every-project list is one buffer,
  `*agents: every project*`, of no project: under each attention group, a
  row `  <project>` for each project with a session in it, in the editor's
  order of projects, then that project's sessions by id, indented four;
  the header `agents · every project` counts across projects. It hides
  archived sessions (`agent-list-all` stays per project) and keeps its
  narrowing (`/`); its rows' keys work as in a project's list, each finding
  its row's record in whichever project holds it, and `N` refuses there as
  in any buffer with no workspace.
- **In a conversation**, a localleader pair (to be chosen: `]` and `[`
  are already the code-block keys) goes to the next and previous session
  in the list's order, and the status line shows how
  many others are waiting (`2 waiting`), and a key reaches the first.
  *As built* (agent-launcher-and-list phase 5): the pair is **`}`** and
  **`{`**, `agent-next-session` and `agent-previous-session`, the shifted
  twins of the code-block keys `]` and `[`, stepping by the bigger unit as
  Vim's `}` and `{` step by paragraph; and **`w`** is
  `agent-next-waiting`, which visits the first waiting session in the
  list's order other than the conversation it is pressed in, and from any
  other buffer, by name, the first waiting session; with none it says
  `agent-next-waiting: no other session is waiting`. All three are in the
  agent chat's minor mode, `agent-chat` (repl.md, "The agent chat's minor
  mode"). Next and previous act only in a conversation, and say so
  elsewhere; they do not wrap, and say so at either end. The count is the
  mode-line segment **`agent-waiting`**, registered by `acp` and named by
  the core's default listing before `agent-settings`: `<n> waiting`, plain
  text, from a value acp keeps on each agent REPL buffer, counting the
  waiting sessions of every project other than that buffer's, none at 0.
  It takes no click (the editor's chrome takes none, and the owner chose a
  key over a followable field on 2026-12-05): `w` reaches the session. It
  shows in agent conversations only, since a segment sees only its own
  window's buffer; a count in every buffer belongs to
  rdm:task/global-attention-system.
- **The list's order across projects**, which the every-project list's
  rows, `agent-switch`'s candidates, `}`/`{` and `w` all read, is: every
  session not archived, by attention, then by its project's place in the
  editor's order of projects, then by id (`Acp.Table.everyOrder`,
  `packages/acp/Acp/Table/Every.lean`). Restricted to one project it is
  that project's list order. It is read again at each press. A visit
  marks a finished session seen, which makes it idle and moves it to the
  order's end, so `}` read over the order as it now stands would skip
  every session after it (with 1 waiting, 5 finished, 4 working and 2
  idle, `}` from 1 visits 5, and `}` in 5 would find no next session).
  *As built* (phase 5 review): `}` and `{` step as a run
  (`Acp.Table.step`, pure, pinned in acp-test's `everyChecks`). A run
  holds the session its last step visited and the sessions its steps
  found finished; while such a session stays idle, a step of the run
  ranks it as finished, so the run walks the order as it stood: `}` from
  1 visits 5, 4 and 2, and `{` from 2 visits 4, 5 and 1. A press in a
  conversation the run's last step did not visit (one reached by
  `agent-visit`, `w`, `agent-switch` or the buffer list) starts a new run
  over the order as it stands. A marked session that runs or waits again
  ranks by its attention. The list itself, `agent-switch` and `w` read
  the order as it stands.
- **Where a session is shown.** `agent-switch`, `}`, `{` and `w` show the
  session's REPL buffer in the asking window when no display rule matches
  (the fallback `.focused`), as switching buffers does, so stepping
  through sessions piles up no windows; the opener is the command's own
  name, so a display rule can send it elsewhere. A visit that resumes goes
  through the REPL's open with that opener, and the REPL's display rules
  decide where the new buffer goes. `agent-visit` keeps its display.
- **"Go to whatever waited longest"** and notifications stay
  rdm:task/global-attention-system's. This part keeps what it needs as
  data on the record and does not build a second attention system.

*Tests.* As acp's today: the list's description and row map from records
(pure, `acp-test`), its order and grouping, the record's new fields in
`agents-api`'s reducer with its existing theorems kept
(`attention_ignores_activity`, `stalled_keeps_attention`), rename and
archive surviving a restart on the stepped host (built:
`AcpTest/Linked/Acp/Table.lean`), and the launcher's
transient driving the start API on the stepped host with the scripted
agent.

**Done looks like.** WHEN I start a session THEN one transient asks for
the agent, the workspace (a new worktree deferred) and a name, and I type the
first prompt in the conversation; WHEN I open the agents list THEN
sessions are grouped by attention in aligned columns with what each wants
and how long ago it last did something, and one key takes me to the next
one; WHEN I am anywhere THEN `agent-switch` reaches any session of any
project.

## Part 3: a usage tracker

**Goal.** At a glance, how much of each plan's limits I have left and when
they reset, and what API usage has cost today and this month, for every
provider I use, in one place and in the status line; and a warning before
a limit is hit, not after.

### Two kinds of usage, one model

Providers sell two different things and report them differently:

- **API billing**: tokens and money, per organisation, workspace, key or
  model, over a period. Reported by an admin-scoped usage and cost API,
  usually some hours late.
- **Subscriptions** (Claude Pro and Max, ChatGPT Plus and Pro through
  Codex, Google's AI plans through Gemini CLI): no bill per token, but
  rate-limit windows (a rolling few hours, a week) whose use is shown as a
  fraction and a reset time, reported by the agent's own client, often
  through undocumented means.

And one that belongs to a session, not an account:

- **Context**: how much of the context window a session uses, which ACP
  already sends (`usage_update`).

The tracker models all of them as **meters** read at a time:

```lean
namespace UsageApi

/-- Who is billed or limited: a provider's account as the user names it.
Never a credential, an email or an organisation id. -/
structure Account where
  provider : String      -- "anthropic", "openai", "google", …: an open set
  label    : String      -- the user's own name for it, "work API", "Max"
  plan     : Plan

inductive Plan where
  | api                               -- billed per use
  | subscription (name : String)      -- "Max 5x", "Plus", "AI Pro"

/-- What is being measured. -/
inductive Meter where
  /-- Money spent in a period: billed, or an estimate from list prices. -/
  | spend (period : Period) (basis : Basis)
  /-- Tokens used in a period, by direction and model when known. -/
  | tokens (period : Period) (model : Option String)
  /-- A subscription's rate-limit window: its length and when it resets. -/
  | window (name : String) (length : Option Duration) (resetsAt : Option Instant)
  /-- One session's context window (ACP's `usage_update`). -/
  | context (session : Nat)

inductive Basis where
  | billed      -- the provider's cost report
  | estimated   -- computed here or by an agent from token counts

/-- A reading of one meter. -/
structure Reading where
  account  : Account
  meter    : Meter
  used     : Quantity           -- tokens, a decimal amount and currency, or a fraction
  limit    : Option Quantity     -- a plan's limit or the user's budget, when known
  asOf     : Instant             -- when the provider says the data is complete to
  read     : Instant             -- when we read it
  source   : String              -- which source produced it, for the usage buffer
```

A `Quantity` is a count, an amount (a decimal string and a currency, as
`AgentsApi.Usage` already keeps cost, so no float rounds money) or a
fraction in basis points. `asOf` and `read` are both kept because API cost
data lags by hours and the user must see how stale a number is.

### Sources: the port each provider implements

`usage-api` is an interface package (extension-points.md's three layers):
it defines the model above, a **source** registration point and the pure
core. Each provider is an implementation package that registers sources.
The core never names a provider.

```lean
/-- A source of readings, registered at the extension point
`UsageApi.Source` (`Extension.add`). -/
structure Source where
  name     : String
  /-- The accounts this source reads, from config. -/
  accounts : Array Account
  /-- How it delivers readings. -/
  kind     : SourceKind

inductive SourceKind where
  /-- Asked on a schedule: a job that returns readings. The core owns the
  schedule (an interval, the source's minimum, and backoff). -/
  | polled (every : Duration) (minimum : Duration) (read : Range → Job (Array Reading))
  /-- Pushed: readings arrive as events (ACP's usage updates, a watched log). -/
  | pushed
```

The core is pure, as the agent table is: a reducer from readings and
budget settings to a `UsageState` (the latest reading of each meter, with
its history for the current period), and derived values: what the status
line shows, what is near a limit, what is stale. It is tested on its own
with hand-built readings, and every source is tested with a fake for its
transport.

**Budgets and warnings are the core's, not the providers'.** Config sets
a monthly spend budget per account and thresholds (default 75% and 90%) on
any meter; crossing one is an event the core emits once per period, which
the status line shows and rdm:task/global-attention-system can take as a
source. A provider's own limit, when it reports one, is just `limit`.

### Where it is shown

- **The status line**: one field, the most pressing meter (the fullest
  subscription window, or today's spend against the budget), in
  `usage.ok`, `usage.warn` or `usage.over`, linked to the usage buffer.
  Which meter is chosen is a function of the state, in the core, and
  config may pick a fixed one.
- **`*usage*`**: every account, its meters as aligned columns with a bar
  for windows, the reading's age (`as of 3h ago`), a fold per account with
  the per-model tokens of the period, and `g` to refresh.
- **The conversation**: the context meter moves from the header row to the
  conversation's status fields (`ctx 62%`), and the session's estimated
  cost appears there when the agent sends one.
- **The agents list**: the header's totals, as in the mock-up above.

### Providers

The tracker is generic; each provider is a package. What each can give,
from what is known today. Rows marked *spike* are unverified and are the
first phase's to confirm before any adapter is written.

| Provider | Plan | Source | What it gives | Notes |
|---|---|---|---|---|
| Any ACP agent | any | ACP `usage_update`, pushed by `acp` | a session's context use and, when the adapter sends it, its cost | Built today; `acp` registers a pushed source. Cost is `estimated` |
| Anthropic | API | Usage and Cost Analytics API, `GET /v1/organizations/analytics/usage` and `/analytics/cost` (beta header `analytics-usage-cost-2026-08-24`) | tokens and USD by model, workspace, key | Needs an Admin API key or `org:admin` token (Console), or a `read:analytics` key (Enterprise). Lands in 4 to 24 hours; `data_refreshed_at` is our `asOf`. Polled hourly |
| Anthropic | API, same day | Legacy `GET /v1/organizations/usage_report/messages`, `bucket_width=1h` | today's tokens, about 30 minutes behind | Poll no more than about once a minute. Dollars come from the tokens times list prices, so `estimated` |
| Anthropic | Claude Pro/Max | Claude Code's own records: its session logs' per-message usage, and the limit windows `/usage` shows | tokens per session and day; window use and reset | *spike*: no documented endpoint for the windows; the log format is Claude Code's and unversioned |
| OpenAI | API | Organization usage and costs endpoints (`/v1/organization/usage/completions`, `/v1/organization/costs`) | tokens by model and project; USD by day | *spike*: confirm paths, auth (admin key) and lag |
| OpenAI | ChatGPT via Codex | Codex's rate-limit reports (primary and secondary windows: percent used, reset) in its session events | window use and reset | *spike*: where Codex exposes them (its session files, its app-server protocol, or an ACP adapter's `_meta`) |
| Google | Gemini API | Cloud Monitoring metrics for the Generative Language API; Cloud Billing export | requests and tokens; cost by day from billing export | *spike*: there is no single usage endpoint; probably the heaviest adapter, and maybe the last |
| Google | AI Pro/Ultra, Code Assist | Gemini CLI's quota reporting | daily request quota use | *spike* |

New providers (Mistral, a proxy such as OpenRouter or LiteLLM with its
own spend API, a self-hosted model with no cost at all) are packages that
register sources; nothing in `usage-api` changes for them.

### Transport, credentials and privacy

- **HTTP.** The Rust library has no HTTP client today. Following
  "prefer an existing library, behind a port", one crate,
  `usage-http` (a package's native library, packages.md), wraps a pinned
  client (`ureq`, rustls, no async runtime) behind a port of one method,
  "GET this URL with these headers, give me the status and the body",
  with a fake that replays recorded responses. Each provider's parser is
  pure and runs over recorded fixtures checked into the repo, as acp's
  `replay.rs` does; no test reaches the network.
- **Local files** (Claude Code's and Codex's logs) are read through the
  file and watch services, never by a source opening paths itself, so
  tests use the fakes, and following a growing log is a watch, not a poll.
- **Credentials** never enter editor state, the store, the journal, a log
  or an error message. Config names how to get a secret, not the secret:
  an environment variable's name, or a command (`security
  find-generic-password -s … -w`, `op read …`, `pass …`) run through the
  process service when a request is made. The crate holds it only for the
  request. A refusal says which account failed and the HTTP status, never
  the header.
- **Least privilege.** The doc for each provider says which key scope is
  enough and recommends a read-only one (Enterprise's `read:analytics`,
  or a dedicated admin key the user can revoke). An admin key can manage
  the organisation; the editor uses it only for the usage reads.
- **No account details.** An `Account` is the user's label, never an
  email or organisation id, consistent with the decision that the ACP
  client drops `auth/status_update` before anything formats it.
- **No undocumented endpoint by default.** A source that relies on an
  undocumented API or an unversioned file format is opt-in, says so in its
  registration, and fails closed (no reading, a note in `*usage*`) when the
  shape changes, rather than showing a wrong number.

**Done looks like.** WHEN I use Claude through a Max plan and the API,
and Codex through ChatGPT THEN the status line shows the meter closest to
its limit, `*usage*` shows every account's windows with reset times and
today's and this month's spend with how fresh each number is, and I am
warned once as a budget or window passes 75% and 90%.

## Part 4: slash-command completion

**Goal.** Typing `/` at the start of a prompt in the conversation's input
region offers the commands the agent says it has (Claude Code's built-in
commands, the user's skills and custom commands), each with its
description, and accepting one leaves `/name ` ready for its arguments,
with the agent's hint for them shown.

### Where things stand

- **The agent already sends the list.** ACP's
  `available_commands_update` carries `availableCommands`, each a `name`,
  a `description` and an optional `input` with a `hint`. The spike saw it
  on every run, and it was the largest message: 27,490 bytes, the user's
  skills and commands (agent-hosting.md, "The ACP spike").
- **The client drops it.** `packages/acp/rust/src/filter.rs` lists it
  among the updates kept as no event, and its test pins that.
- **Sending one needs nothing new.** In ACP a command is run by sending
  a prompt whose text starts with `/name`; the input region's
  `agent-send-input` already sends the text as typed.
- **The core has in-buffer completion with triggers.** An at-point source
  (`lean/Editor/Completion/AtPoint.lean`) answers a region and named
  completion sources, is asked when one of its `triggers` is typed or when
  typing pauses, and is listed per mode (`Mode.atPoint`). The default
  package `at-point` runs it, and the `completion` package's styles and
  display show the candidates with an annotation column.

### Design

**1. Keep the list (the crate, `agents-api`).** The filter turns
`available_commands_update` into an event, `Event.commands`, carrying the
whole list as plain data:

```lean
/-- A command the agent offers, from `available_commands_update`. -/
structure AgentCommand where
  name        : String          -- without the leading `/`
  description : String
  hint        : Option String   -- `input.hint`, what its arguments are
```

The list replaces the previous one whole: the protocol sends the full set
each time, never a change. `_meta` is dropped as everywhere else. The
event line uses the codec's existing escapes, one record a command. A list
of 27 kB arrives about once a session, so no batching beyond today's is
needed.

**2. Hold it on the conversation (`acp`).** `Conversation.State` gains
`commands : Array AgentCommand`, set by the reducer from the event and
never drawn into the buffer, so a list update costs no redraw (the redraw
plan names no item for it, as for a usage event). It is not in the agent
table and not persisted: a resumed session gets the list again from the
agent (to confirm in phase 1: that `session/load` is followed by an
`available_commands_update`; if not, the list is empty until the agent
sends one, and completion offers nothing rather than a stale list).

**3. Complete it (`acp`).** Two registrations, both pure over the editor
port:

- **A completion source**, `agent-commands`, category `agent-command`:
  the candidates are the focused conversation's commands, each shown as
  `/name` with its description as the annotation and its hint after it
  (`/review  Review a pull request  ‹PR number›`). Matching is the user's
  completion style, as in every prompt, so `/rv` finds `/review` under the
  default fuzzy style.
- **An at-point source**, `agent-command-at-point`, in the conversation
  mode's `atPoint` list, trigger `/`. It answers only when the `/` is the
  first non-blank character of the input region; anywhere else (a path, a
  `/` in prose, the transcript above the region) it answers nothing, so
  no other completion is shadowed. Its region is from the `/` to the end
  of the word, so completing replaces what was typed.
- **Accepting** inserts `/name` and a space. When the command has a hint,
  the echo area shows it (`/review: PR number`) until the next edit;
  when it has none, nothing more happens. The cursor stays in the input
  region: completing never sends.
- **With no list yet** (before the agent sends one, or an agent that
  advertises none), the at-point source answers nothing and the loop's
  usual `noCompletions` says so when the key asked explicitly.

**4. Find commands without typing `/` (`acp`).**

- **`agent-command`** (localleader `/` in a conversation): a minibuffer
  prompt over the same source; choosing one puts `/name ` in the input
  region, replacing its first word if that is already a command, and
  leaves the cursor after it. It is the discoverable way in and the one a
  binding or a package calls.
- **`agent-prompt`'s minibuffer prompt** gets the same at-point source,
  so a prompt sent from the minibuffer completes commands too.
- **`agent-describe-commands`**: a read-only buffer listing the session's
  commands as aligned columns (name, hint, description), for reading the
  whole set; RET on a row does what `agent-command` does.

**5. Show what was sent (`acp`, view).** A sent prompt whose text starts
with a known command draws `/name` in a face of its own
(`agent.prompt.command`), through the default view's `prompt` field, so
a turn started by a command reads as one. The text is unchanged.

### What this part does not do

- **Commands of the editor's own** (a `/usage` that opens `*usage*`, a
  `/new` that runs the launcher). ACP has no notion of client-side
  commands, and an editor command named like an agent's would shadow it
  without the user knowing. Left as an open question; the editor's own
  actions stay commands and keys.
- **Running a command by any other path than its prompt text.** The
  protocol has none.
- **Completing a command's arguments.** The protocol gives one free-text
  hint and no structure. A later source could complete paths or rdm
  references after particular commands, keyed by name, but nothing here
  depends on it.

### Phases

1. **Keep the list.** The filter's event, its line in the codec, the Lean
   codec and `Event.commands`; the reducer's `commands` field. Confirm
   against the live adapter what a `session/load` sends, and record a
   fixture of a real (scrubbed) `available_commands_update` for the
   replay. *Tests:* the filter test that pins the update as dropped now
   pins the kept list, `_meta` dropped; a replay of the recorded fixture
   gives the expected event; the codec's round trip, a hint with tabs
   and line feeds among it; the reducer replaces the list whole and plans
   no redraw.
2. **Complete at the start of the input region.** The completion source,
   the at-point source and its place in the conversation mode, accepting
   with the hint in the echo area. *Tests:* the at-point source on the
   core's at-point contract (`AtPointContract`: it reads and does not
   write); its answers at the region's start, after leading blanks, in
   the middle of a prompt, in the transcript and with an empty list; on
   the stepped host with the scripted agent advertising two commands:
   typing `/` in the input region shows both with their descriptions,
   accepting one leaves `/name ` and the cursor after it, and sending
   sends exactly that text.
3. **Find and read commands.** `agent-command`, the at-point source on
   `agent-prompt`'s prompt, `agent-describe-commands`, and the command
   face on sent prompts. *Tests:* `agent-command` puts the chosen command
   in the region and replaces a command already there; the list buffer's
   description and row map, as the agents list's; the view's prompt
   description has the command span over exactly `/name` and none for an
   unknown name.

**Done looks like.** WHEN I type `/` at the start of a prompt in a
Claude Code conversation THEN my skills and the agent's commands are
offered with their descriptions, `/rv` narrows to `/review`, accepting it
leaves `/review ` with its argument hint shown, and sending runs it in the
agent.

## Order of work

Each part stands alone; within a part, the order matters.

1. **Spacing**: `RowSpace` in layout and rich text; the measure; the
   default view's gaps, faces, header and markers; then, separately, block
   fills.
2. **Sessions**: the record's new fields (`lastActivity`, `lastLine`, user
   name, archived) and the list as columns and groups; list keys; the
   launcher over the start API (coordinated with agents-for-packages
   phase 2); `agent-switch` and the cross-project list; preview.
3. **Usage**: a spike that settles every *spike* row above and records
   fixtures; `usage-api` with the model, the core and the fakes; `acp` as
   a pushed source and the status field; `usage-http` and the Anthropic
   API sources; the local-log sources for Claude Code and Codex; OpenAI's
   API; Google's.

4. **Slash commands**: keep the list; complete it in the input region;
   the command picker, the list buffer and the prompt face. It depends on
   none of the other parts and is the smallest, so it can go first.

Part 1's header change and Part 3's status field touch the same row: if
Part 1 lands first, the header keeps a usage field until Part 3 moves it.

## Open questions

- **Row space or face padding.** `RowSpace` keeps faces free of layout
  boxes, as decided. If more buffers want space around styled blocks
  (headings in rendered Markdown), is a per-face `spaceAbove` simpler for
  theme authors, at the cost of reopening that decision?
- **The measure's unit**: points or em of the buffer's base face. Em
  follows a font-size change; points match the rest of layout's lengths.
- **The prompt's marker.** Removing `> ` loses the one visual cue that
  survives a plain-text copy. Keep it in a dim face instead?
- **Cross-project sessions.** The agent table lives in each project's
  store. A cross-project list reads every project's; should a session
  index across projects exist, or is reading each store enough?
  *Answered* (agent-launcher-and-list phase 5): reading each store is
  enough. `Acp.Table.everyTable` reads every project's table from its
  store, as `AgentsApi.sessionsWithItem` reads them, and no index is
  built.
- **Subscription windows without an API.** If Anthropic, OpenAI or Google
  offers no supported way to read plan limits, is a source built on the
  agent client's own records acceptable, given that it can break on any
  release of that client?
- **Estimates vs bills.** Should estimated spend (tokens times list
  prices) and billed spend ever be summed, or always shown apart?
- **Polling while idle.** Should API sources poll when no agent is running
  and no usage view is open, or only on demand and on a long interval?
- **Editor-side slash commands.** Should the input region offer commands
  of the editor's own beside the agent's (`/usage`, `/new`)? If so, under
  a prefix no agent uses, so one can never shadow an agent's command.
- **Where usage lives.** Per project (as the agent table) or per user?
  Accounts and budgets are the user's, which suggests a user-level store
  the editor does not yet have.
