# Agents

How the editor dispatches coding agents and interacts with them. Reviewing
what they produce is in
[review-and-navigation.md](review-and-navigation.md).

This draws on a research pass over existing tools and on the `edmacs`
record of building agent tooling in Emacs. Protocol details first came from
fetched documentation that was machine-summarised; the ACP spike of
2026-11-23 ("The ACP spike", below) checked them against the Rust SDK's
source and against what Claude Code's adapter actually sent, and where they
differ the spike's are the ones to build on.

## Two front ends, one agent table

`edmacs` settled on keeping both a terminal and a protocol front end, and
the research agrees neither is enough alone.

| | Protocol (ACP) | Terminal |
|---|---|---|
| What it is | Structured messages between editor and agent | The agent's own terminal UI in a grid view |
| Strengths | Tool calls and diffs as data; permission requests as requests; sessions can be listed and resumed; the editor can build review UI on it | Every agent feature the day it ships; the agent's own hooks and config run; works for any agent |
| Weaknesses | Lags the agent's own UI; adapter-dependent; the agent's shell hooks do not run under the Claude adapter | State must be inferred from hooks and terminal escape sequences; no structured diffs |

Both write to the same agent table, so the agents list, attention order and
notifications do not care which front end a session uses. Notifications
and a global jump belong to rdm:task/global-attention-system, which agents
and compile both feed; the agent table keeps attention as data for it.

## ACP

The editor is an ACP client. ACP is JSON-RPC, normally over the stdio of an
agent subprocess. The agent streams session updates (message chunks, plans,
tool calls with diffs and locations, usage) and calls back into the editor
for permission, for file reads and writes, and to run commands.

**The ACP client (the package `acp`, its Rust crate and an interface
package `agents-api`; decided by the owner, 2026-11-23):**
- Spawning the agent process through the Rust process service, which
  owns it (environment, group kill, reaping, shutdown). A Lean job opens
  it as a streaming child (`Process.start`, `lean/Editor/Process.lean`),
  framed by line, and hands it to the package's crate, which takes its
  streams over and runs the protocol's Rust SDK on them, Rust to Rust
  (transport design "C"; the primitive is built,
  [rust-library.md](rust-library.md), "Handing a streaming child to a
  package's crate, as built"). Lean gets plain events from the crate (a message
  chunk, a tool call, a permission request), never JSON-RPC
  ([packages.md](packages.md), "Behind a port, so it stays replaceable").
- Serving the agent's requests while the editor's own prompt request is
  pending.
- Tracking outstanding requests, and answering every pending permission
  request "cancelled" when a turn is cancelled. This is a protocol rule, so
  it lives in the client, where config cannot get it wrong.
- Not built by rdm:roadmap/acp-agents: serving file reads from unsaved
  buffer text and routing file writes through the edit log. Claude Code's
  adapter never uses `fs/*` ("The ACP spike"), so both are later work, and
  per-edit provenance is to come from the tool calls' diffs, also later.
  Until buffer-backed serving is built, the client advertises no `fs`
  capability, so no agent can write through it by accident.
- Batching updates per frame before they reach the editor thread.

**Policy, overridable from config:**
- Which agents exist and how they are launched (command, arguments,
  environment, MCP servers).
- The conversation view: how messages, thoughts, plans and tool calls are
  shown and folded.
- Permission policy and presentation.
- Everything in the agent table.

### The ACP client, as built (acp-agents phase 4)

Two packages, both opt-in: **`agents-api`** (`packages/agents-api/`), the
interface, and **`acp`** (`packages/acp/`), its implementation, whose crate
`acp-service` (`packages/acp/rust/`) runs the SDK, shipped since
`package-native-libraries` phase 5 as a library of its own, which the
package-set build stages beside the editor and acp's glue loads when the
editor starts ([packages.md](packages.md), "acp, ported, as built"). The
default set requires neither (owner decision, 2026-11-26), since the
bundle stages no package's library yet. `mise run install`
builds acp's library from the checkout into the package's `lib/` and adds
both to the user's config, whose `:reload` in the installed app then runs
no Cargo; after updating the checkout, run it again. The fixture set
(`tests/packages/`) requires them, so the gate covers them.

- **The port is a package service, `agents`** (`AgentsApi.serviceName`),
  whose vocabulary and reply types `agents-api` owns
  (`AgentsApi/Request.lean`): `open` hands the service a streaming child a
  job opened (`AgentsApi.Job.open` starts the agent's command with its
  input piped and each stream bounded at `AgentsApi.lineBound`) with the
  session's directory and MCP servers, and answers the session (`Opened`:
  the service's number for it, the agent's session id, the mode and the
  modes, and the agent's settings in its order, "The agent's settings, as
  kept"); `load` (phase 7) does the same for a session the agent holds in
  its own store, named by its id, whose history the agent replays as its
  first events (`AgentsApi.Job.load`); `next` waits for the session's next
  events (`Batch`); `send` hands it an order from any job (`Sent`). `acp` registers the service
  through `Package.services`, as echo does; consumers import
  `agents-api` alone, and nothing imports `acp`.
- **A session is one long-lived job** that opens it and loops on `next`;
  the session's child is that job's, so it ends with it. `next` is a long
  poll: a flush of the service does not wait for it, and a second `next` of
  a session while one is pending is refused at its start. A prompt does not
  block: `send (.prompt text)` is answered once the prompt is on its way,
  with its turn, and the turn's end is an event, so an answer to a
  permission request goes out while the prompt is pending.
- **The plain events** (`AgentsApi/Event.lean`): a chunk of the reply
  with its message id; a chunk of the user's message with its id (phase
  7: what a load replays); a tool call, whole, its updates merged (the fields
  present change the held call, and content and locations replace the
  held ones, so a diff is replaced, never appended); a permission request
  parked under a ticket in its turn, with the agent's options; a ticket
  withdrawn by a cancel; usage, with the cost's amount as decimal text;
  the title; the mode; the agent's settings, each change the whole new
  list (agent-model-control phase 1, "The agent's settings, as kept"); a
  turn's end with its stop reason; and the session's end, its last event.
  Dropped: the commands list, thought chunks, plans, every `_meta`, the agent's
  standard error, and `auth/status_update` and `_auth/status_update`,
  which the session registers no handler for, so the SDK ignores them and
  nothing formats them; the crate installs no logger.
- **The orders** (`AgentsApi/Order.lean`): `prompt`, `cancel`, `setMode`,
  `setConfigOption id value` (agent-model-control phase 2, "Setting one,
  and the mode line, as built") and `answer ticket optionId`. A set of a
  setting is answered once the agent has answered it: the agent's whole
  new list first, as the settings event, then the reply; an error the
  agent answers refuses the order with the agent's words, and the session
  goes on; and one still unanswered when the session ends is refused, `the
  session ended`. A cancel answers every parked request of
  the current turn `cancelled` (posting `withdrawn`), marks the turn
  cancelled, so a later request of it is answered `cancelled` at once and
  posted withdrawn, and then sends `session/cancel`. An answer goes
  straight to the parked `Responder` from the caller's thread, under the
  tickets' lock; a second answer, or one to a ticket never asked, is
  refused. A response whose id matches no request the client sent is
  dropped by the SDK, routed to nobody, and the session goes on.
- **What the client offers and sends**: `initialize` offers no `fs` and no
  `terminal` (the SDK's defaults); nothing in the crate sends
  `session/set_mode`, `session/set_config_option` or `CLAUDE_CONFIG_DIR` by
  itself, and `AgentsApi.Agent` has no field for a mode or for Claude's
  config. The editor sends no setting of its own: a setting goes out only
  when a caller orders it, as `setMode` does, which exists because the
  protocol has it (`docs/design/README.md`, "The user's Claude settings",
  amended 2026-12-03). The order that sets a config option,
  `setConfigOption`, is the other; only `agent-set-option`, on the user's
  order, sends one.
- **Across the C boundary** the crate's replies are text that `acp` alone
  defines (`rust/src/event.rs`; one event a line, a kind word and
  tab-separated escaped `name=value` fields), which `Acp/Codec.lean` reads
  into `agents-api`'s types; both are pinned on the same golden lines. A
  line that does not read is a refusal, never a panic. Not JSON, which
  would need a JSON reader no package's library may import; not glue that
  builds Lean objects, which would put every field in C.
- **The line bound** is sixteen mebibytes a stream (`AgentsApi.lineBound`).
  The adapter's largest observed line is 27,490 bytes and a whole-file
  edit about three times the file, so this takes files of about 5 MB. A
  line past it ends the session (`ended lineTooLong`): skipping a JSON-RPC
  line could drop a response and leave a request waiting for ever, while
  ending is safe and seen.
- **How a session's end is shown**: when the agent ends by itself, the
  crate puts `ended how` last in the final batch, and a later `next` is
  refused; when the session job is cancelled, the runner withdraws its
  `next` first, the crate posts nothing, and the job's own outcome,
  `cancelled`, is the end the editor sees. An `open` withdrawn before its
  reply is taken leaves a session no job knows the number of, so the
  crate drops its link, which ends the session once it is open, and frees
  its state at that end rather than holding its events for a `next` that
  cannot come. A session whose job is cancelled with no request of it in
  flight, between two `next`s, is not yet freed: the crate never hears of
  that cancel, and holds its last events. The conversation's pause between
  takes (below) makes this the usual way `agent-stop` and a closed buffer
  end a session; what is held is at most one pause's events, freed at the
  process's exit (rdm task `acp-session-cancelled-between-nexts-keeps-tail`).
  Phase 7 left it open: fixing it is a release request of the service, with
  a contract property, the fake, the crate, the binding and a job on every
  stop path, which none of that phase's criteria needed, and the leak is
  bounded. Its one lifecycle change in the crate frees the queued history
  of a load whose open was refused, which would otherwise leak every time.
- **The protocol's rules are proved** on a pure model in `agents-api`'s
  test library (`AgentsApiTest/Protocol.lean`,
  `AgentsApiTest/Protocol/Theorems.lean`): every response answers exactly
  one outstanding request, every parked request is answered exactly once,
  and after a cancel no permission request of that turn is pending. The
  fake of the service (`AgentsApiTest/Fake.lean`) keeps its bookkeeping
  with the model's step, and the contract (`AgentsApiTest/Contract.lean`)
  holds the fake and the crate to the same properties.
- **Tests**: the crate's session runs on a `LocalPool` its tests step over
  a scripted transport; the replay of the hand-written fixtures
  (`rust/tests/fixtures/`) pins what the client sends and the events it
  produces; a session over the fake runs on the stepped host
  (`AgentsApiTest/Linked/AgentsApi/Session.lean`); and `acp`'s linked test
  runs the contract and a whole session on the real crate over a scripted
  agent executable, a POSIX `sh` script that exits 0 only if it read
  exactly the lines it expects (`AcpTest/ScriptedAgent.lean`).

### Sessions and the conversation, as built (acp-agents phase 5)

Since repl-mode phase 6 the chat is a REPL buffer, and the conversation
buffer this section describes is reached by no command (its code stays
until phase 7): what it says of the session, the commands' names and the
store holds over a mirror, and what it says of the buffer is the REPL's;
"The chat on the REPL, as built (repl-mode phase 6)", below, says what
changed, and [repl.md](repl.md) is the buffer.

The conversation is `acp`'s (`packages/acp/Acp/Conversation.lean` and the
modules under `Acp/Conversation/`), written over the editor API and
`agents-api` alone, so `acp`'s tests run it with no Rust; how each item is
shown is `agents-api`'s extension point. `acp` no longer registers the
service alone: its setup (`Acp.setup`) registers what follows.

- **Claude Code's adapter is registered by `acp`** (`Acp.claudeCode`,
  `Acp/ClaudeCode.lean`): `claude-agent-acp` with no arguments, the
  editor's environment as it is (nothing cleared, set or unset, so no
  `CLAUDE_CONFIG_DIR`) and no MCP server, named `claude-code`, the name the
  commands start (`Acp.defaultAgent`). Not a default package: `acp` and
  `agents-api` stay out of the default set (owner decision, 2026-11-26;
  a package outside the repository requires `agents-api` by git at a
  nightly tag, docs/design/packages.md, "A config directory requires the
  core and the set"),
  and only an ACP implementation can drive the adapter, so the registration
  is the default exactly when `acp` is in the user's set. Config replaces
  it by registering an `AgentsApi.Agent` of that name.
- **The commands**: `agent-start [root]` starts a session in one of the
  focused buffer's project's workspaces (the one whose root the text names,
  or the buffer's own), refusing a buffer with no workspace, a location
  where commands cannot run and an agent nobody registered, and a package
  runs it with a start request, which also names the agent and a first
  prompt ("Starting a session from a package, as built", below);
  `agent-prompt [text]` sends a prompt, or asks for one, refusing before
  the session is open and while a prompt is on its way or a turn is in
  flight; `agent-answer <ticket> <option-id>` answers a pending permission
  request with an option it offered, and sends nothing otherwise, the one
  path the queue's answer shares ("Permissions, as built"), and the
  command a pending request's option span runs, with the ticket and the
  option's id as two arguments so an id is never split;
  `agent-send-input` sends the input region's text as `agent-prompt` sends
  a prompt, its refusals `agent-prompt`'s, and empties the region ("The
  input region", below); `agent-previous-prompt` and `agent-next-prompt`
  (ex names the same) walk the input region back and forward through the
  session's sent prompts ("The prompt history", below); `agent-cancel`
  cancels the turn in flight;
  `agent-stop` cancels the session's job by its key, ending its child;
  `agent-activate`, the mode's `activate`, runs `agent-send-input` with the
  cursor in the input area and `agent-follow-call` anywhere else;
  `agent-follow-call` follows the location of the tool call on the cursor's
  row as its span does; `agent-show-output <id>`, which a call's
  hidden-lines span runs, shows that call's output whole; and
  `agent-next-turn`, `agent-previous-turn`, `agent-next-code`,
  `agent-previous-code` and `agent-copy-code` move around the
  conversation and copy a code block ("Moving around a conversation",
  below); and `agent-set-option [setting [value]]`, with its continuation
  `agent-set-option-value`, sets one of the session's settings ("Setting
  one, and the mode line, as built", below). Each but `agent-activate`,
  `agent-follow-call`, `agent-show-output`, `agent-set-option-value` and
  those five has an ex name. **No command, job or handler sends
  `session/set_mode`, and only `agent-set-option`, on the user's order,
  sends a configuration option**: the session keeps the mode the user's
  Claude settings give it, and the buffer shows the mode the session
  reports, from `session/new` and each `current_mode_update`. The
  conversation keeps the agent's latest list of settings
  (`Conversation.settings`), from the open and each settings event,
  replaced whole, and the mode line shows its model and effort.
- **One post a batch.** The session job (`agent-session`, registered over
  `AgentsApi.Agent`) opens the session, posts it, and loops on `next`:
  each batch, everything the service held when it was taken, is **one**
  post of `agent-events`, so one editor-queue event, one turn of the loop
  and one published scene. After each post the job sleeps
  `Acp.Conversation.batchPause`, 50 ms, on the job clock (JobM's `sleep`,
  as compile's run does): the library's timers in the editor, the fake
  clock on a stepped host. So, per take: on a stepped host every event
  queued between two turns, into a parked `next` or across a pause, is in
  one batch; on a real host the job takes at most once a pause, about
  twenty posts a second a session, each carrying everything since the last
  take, never one event a post. A post cannot wait until the loop has
  handled it, so no take can include what arrives after it; that holds
  per take, and is all the docs promise. Each order goes out from a job of
  its own (`agent-send`), whose reply its command applies. A REPL buffer
  on acp's backend batches the same way, with no post a batch from acp:
  acp's pump applies each agents batch at its service `acp-repl`, which
  queues, and repl's session job takes everything queued in one `next`,
  posts one `repl-events` and sleeps `Repl.batchPause`, so agents batches
  arriving in the pause join one REPL batch ("acp as a REPL backend, as
  built", below).
- **The conversation's state is a store** (`Acp.Conversation.store`, in
  the unscoped store, so it survives a reload of config; a restart drops
  it on purpose, and a resumed session's items come back from the agent,
  "The agent table and resume, as built" below), and the buffer is written
  from it after each change (`Acp/Conversation/State.lean`, `Render.lean`,
  `Redraw.lean`; "The buffer, written item by item", below): a chunk joins the
  message of its id in its own turn, after the last prompt or replayed
  user's message, so a new turn's message that reuses an earlier turn's
  id is a message of its own (a resumed session's new reply was once
  appended to the replayed one, `Done.Done.`; repl-mode phase 5), a tool
  call replaces the item of its id whole, a live call never a replayed
  one, so the
  pre-run diff of the edit's own strings is replaced by the whole file's,
  a permission request is pending until the service withdraws it or acp's
  answer to it is taken, both final, and a turn's end marks no ticket.
- **The buffer** is read-only, named `*agent: <agent> <label>*`, in the
  session's workspace and the major mode `agent-conversation` (`activate`,
  `next-item` and `previous-item`, and the localleader's `p`, `s`, `P`,
  `N`, `c`, `k`, `]`, `[` and `y`; `toggle` is the core's folds
  mode's, since every tool call is a foldable range, and `next-link` and
  `previous-link`, with `activate` on a link, are the core's links mode's,
  whose keymaps go first in a buffer with links), and shown where the display
  rules say for the opener `agent-start`. Its text is the transcript, then
  the input region's marker row and the input region, the buffer's
  editable tail ("The input region", below). It is ordinary buffer text, so
  evil's motions and search work in it. The cursor rule is read over the
  transcript: a view whose cursor, collapsed, is on the transcript's last
  line follows its end, one in the input area stays where it was against
  the region, where the core keeps it, and every other keeps its
  selection's two ends, each at its row and column, clamped to the new
  text, so a cursor keeps its column and a selection being made (`v` and a
  motion) keeps the text between its ends. A view whose selection is not
  collapsed is kept even on the last line, so streamed output does not
  take the selection away (task agent-conversation-visual-selection). A view that
  follows, whose cursor is on the transcript's last line or in the input
  area, has its scroll placed so that the transcript's newest row is
  shown, and every other keeps its cursor's row and its top row
  ("Autoscroll", below). `agent-start` puts the cursor in the input
  region. Closing it stops the session (`BuffersApi.Closing`).
- **The buffer, written item by item** (agent-chat-interface phase 1).
  It is written whole once, when `agent-start` makes it or a session is
  resumed into it, and after that spliced: each change rewrites only what
  differs between the conversation before and after it
  (`Acp/Conversation/Redraw.lean`, `Redraw.plan`), each write one
  `BufferId.spliceRichText` of one byte range
  ([text-and-display.md](text-and-display.md), "The rich-text description,
  as built"). A chunk rewrites its message, a tool call or a request to
  see its output whole its item, a `usage`, `title` or `mode` event the
  header, and a new item is inserted at the transcript's end, before the
  input region's marker (phase 7); nothing else's bytes are
  edited, and folding or unfolding a call writes nothing at all. What the buffer
  shows is kept as extents, the bytes and rows of the header and of each
  item as last written, in the unscoped store `acp-conversation-shown`
  (plain numbers: the rich-text description is never serialised), and
  the map of rows `agent-follow-call` reads is derived from them, so no view
  runs to find a row and the map describes the buffer as written, even
  after a reload changed the view; with no record, or one of another
  conversation or item count, it is a fresh render's
  (`Redraw.rowMapFor`). A record that disagrees with the
  buffer (another item count, another byte total) is written whole again
  and recorded afresh. The cursor rule holds around every write, whole or
  spliced (`Acp.Generated.keepingCursors`). The queue and the agents list
  are still written whole, from their own descriptions.
- **Messages and prompts render as Markdown** (agent-chat-interface phase
  2). The view's `prompt` and `message` are handed the core's
  rendered-markdown description of their text (`Doc.richText`, through
  `Markdown.renderDocument` and `Markdown.appendDocument`;
  [text-and-display.md](text-and-display.md), "Rendered markdown, as
  built"): prose in the prose face, a fence in the monospace face with its
  language's highlighting, a table aligned by align-to stops and a link a
  followable span to its destination. The default returns it, a prompt's
  behind `> `, and a replayed user's message is shown as a prompt is.
  **Agent text launches nothing**: every item is rendered with a `file:`
  link made the location of its path (`Rendered.options`,
  `fileUrls := .location`; [text-and-display.md](text-and-display.md),
  "Rendered markdown, as built"), so following one opens the file in the
  editor and never hands the URL to the system opener, which could start
  the `.app` or run the `.command` it names. A prompt-injected agent's
  `[README.md](file:///tmp/x.command)` hides its destination behind its
  text, and a file the agent wrote has no quarantine flag. An `https` or
  `mailto` link is a URL in the document, and the description the view is
  handed asks before it opens one (`Rendered.described`; phase 6,
  "Following references and links", below).
  `acp` keeps one document an item on the buffer, under `item <i>`
  (`Buffer.documents`, which no rich-text write drops), and extends it on
  a chunk (`Acp/Conversation/Rendered.lean`, `step`), so a streamed reply
  renders only its tail's blocks (`Doc.rendered`); it renders only the
  items a redraw writes (`Redraw.renders`, the list the plan writes from).
  A refused parse, as before the declared grammars' registration has
  answered, drops the item's document and shows its text as one plain
  line, as before. Each piece's fold keys are scoped by its item
  (`ConversationView.scope`: `item <i>: code 1`, the header's `header:
  …`), so the folds of two messages never share a key and a toggled one
  keeps its state across a re-render of its own message. A changed
  message is still spliced over its whole extent: the render is
  incremental, the buffer edit is not. The header's five fields and a
  turn's end are drawn in faces of the core's vocabulary of their own
  (`agent.header.agent`, `.root`, `.title`, `.mode`, `.usage`,
  `agent.turn-marker`), none setting a family, so the header stays
  monospace. Markdown faces stay out of tool output, which is never
  rendered as Markdown (below), and out of the input region, which is
  never rendered and holds no part (phase 7, "The input region", below).
  Following a `path:line` reference or a link is phase 6's, below.
- **Tool calls fold, show their output in place, and link**
  (agent-chat-interface phase 3; `Acp/Conversation/View.lean`,
  `toolCallRich`, `permissionRich`):
  - **The fold is the core's.** The default view writes a call with all
    its content, `[-] <kind>: <title> (<status>) <location>` and then each
    item of it, under one fold over all its rows, keyed `tool call`,
    declared folded, whose placeholder is the summary row as `[+] …`. The
    reader scopes the key by the item (`item <i>: tool call`), so a call
    rewritten by an update keeps the user's toggle (`Fold.merge`). `TAB` is
    the core's `fold-toggle` ([text-and-display.md](text-and-display.md),
    "Folds, as built"), which never touches the text; the conversation
    keeps no fold state, and a tree of the store written before, holding
    `unfolded`, is read with that field ignored. A search that lands in a
    folded call unfolds it, as every jump does.
  - **Output is cut, never lost.** Each text of a call's output longer
    than the view's `outputLines` (ten) shows its first lines up to it,
    then the row `  (<k> more lines)`, a span that runs
    `agent-show-output <id>`: the conversation then keeps the call in
    `whole` and rewrites that call's item alone, every line shown, its
    fold's state kept. The field is handed the limit (`some outputLines`,
    or none once whole), so config changes the count without rebuilding
    the field, and the conversation's root, beside it in one structure
    (`ToolCallShown`), against which the output's references resolve
    (phase 6).
  - **Diffs are shown whole**, the path in `diff.header`, each removed
    line from its `- ` in `diff.removed` and each added one in
    `diff.added` (`Acp/Conversation/Diff.lean`'s typed rows, `diffRows`),
    drawn over the content's `agent.tool-output` span, the monospace
    family alone, so output stays monospace whatever it sits in. Output
    is never rendered as Markdown and holds no `text.*` face.
  - **The location is followable, from agent data, never as a URL.** The
    summary row's place text is a `.location` span to the call's first
    location, on its line (read from 1; no line is the first row), only
    when the path is absolute: a relative one is not linked. Following it
    goes through `Links.followTarget` and `Jumps.goTo`, which records the
    conversation's place on the jump list and visits the file in the
    editor; no agent path reaches the system opener. A folded call's
    placeholder holds no link (the core hides links under a shown fold),
    so `RET` there runs the mode's `activate`, `agent-follow-call`, which
    follows the same target the same way. `path:line` text inside tool
    output is linked by phase 6 (below); the summary row keeps this
    absolute-only rule.
  - **A permission's options answer it.** While a request is pending each
    option's name in `[…]` is a span running `agent-answer` with the item's
    own ticket and the option's id, the same checks, order and origin
    (`user`) as typing it, in the conversation of the buffer that holds
    it; once withdrawn, answered or closed its row has no links.
- **Moving around a conversation** (agent-chat-interface phase 4;
  `Acp/Conversation/Navigate.lean`, the commands in
  `Acp/Conversation.lean`). The keys follow the mode's roles and the
  localleader, so each input scheme puts them where its own list buffers
  have them:

  | Key (test scheme / Vim) | Role or localleader | Command | What it does |
  |---|---|---|---|
  | `C-n` / `j` | `next-item` | `agent-next-turn` | the cursor to the first byte of the next turn |
  | `C-p` / `k` | `previous-item` | `agent-previous-turn` | the cursor to the first byte of the previous turn |
  | `C-c ]` / `SPC m ]` | localleader `]` | `agent-next-code` | the cursor to the first byte of the next code block, revealed |
  | `C-c [` / `SPC m [` | localleader `[` | `agent-previous-code` | the cursor to the first byte of the previous code block, revealed |
  | `C-c y` / `SPC m y` | localleader `y` | `agent-copy-code` | the code block at the cursor, without its fence lines, line-wise into the unnamed register, so `p` puts it |

  Under the Vim scheme `j` and `k` are these roles in normal state only: in
  the visual states a role's key is the state's own (`Bound.role`,
  `docs/design/keymaps-and-modes.md`, "Mode keys"), so `v j y` and
  `V j y` select and yank code as anywhere else.

  - **A turn** starts at the first byte of a prompt's item, a prompt or a
    replayed user's message, and runs to the next; the start's note
    belongs to none.
  - **A code block** is a fold that a prompt's or a message's own
    description keys with the core Markdown's code key
    (`Markdown.codeKey`, picked by `Markdown.isCodeKey`;
    [text-and-display.md](text-and-display.md), "Rendered markdown, as
    built"), over exactly a fence's content rows. An indented block
    declares no fold, so it is none. A config view that wraps or returns
    the rendered description keeps its code blocks; one that builds its
    own text, dropping the rendered Markdown's folds, has none
    (`AgentsApi/View.lean`).
  - **Moves never wrap and are no jumps.** Next is the first start strictly
    after the cursor's head, previous the last strictly before it, so
    previous from inside a turn or a block goes to its own start. At
    either end the command says `no turn after the cursor` (or `before`,
    or `no code block …`) and leaves the cursor; the jump list is not
    touched, as `link-next` does not touch it. A code-block move reveals
    its landing (`BufferId.reveal`), so a folded block is shown.
  - **The copy** is the first block whose rows meet the cursor's row, on
    its placeholder too when folded; it says `copied <k> lines`, writes no
    text and no clipboard, and off every block says `no code block at the
    cursor` and leaves the register. The register is the core's unnamed
    one (`Register.unnamedName`, `"`), which evil's `p` puts.
  - **Positions** come from the rule `agent-follow-call` reads rows by:
    the items' starts from the extents record, or a fresh render's when it
    is missing or stale (`Redraw.startsFor`), the documents the buffer
    keeps (`Rendered.kept`) and the view's own folds, so no command renders.
- **Following references and links** (agent-chat-interface phase 6;
  `Acp/Conversation/References.lean`, `Acp/Conversation/OpenUrl.lean`).
  The conversation adds no binding for links: the keys are the core's
  links mode's, which goes first in a buffer with links, and the input
  scheme's jump back:

  | Key (test scheme / Vim) | Role | Command | What it does |
  |---|---|---|---|
  | `M-n` / `] l` | `next-link` | `link-next` | the cursor to the first byte of the next followable span; a folded call's output is skipped |
  | `M-p` / `[ l` | `previous-link` | `link-previous` | the same, backwards |
  | `RET` on a span | `activate` | `link-follow` | a location visited as a jump; a URL asks `Open <url>? (y or n) ` (`agent-open-url`, `agent-open-url-confirm`); a command run |
  | `RET` off a span | `activate` | `agent-activate` | the tool call's location (phase 3, `agent-follow-call`), or in the input area a send (phase 7) |
  | — / `C-o` | the scheme's jump back | `jump-backward` | back to the conversation after a followed location |

  - **What is linked, and where.** One rule, the core's
    `Markdown.references` ([text-and-display.md](text-and-display.md),
    "Rendered markdown, as built"), reads every reference in a
    conversation: a bare `http(s)://` token, a `path:line[:column]` token,
    and the `path:line[:column]` that starts a `path:line:text` token, a
    grep or ripgrep `-n` line's shape. In prompts and messages it is the
    rendered-markdown view's (prose and code spans, never fenced code),
    beside the Markdown links. In a tool call it reads each shown row of a
    text of the call's output (`References.outputLinks`, through the
    default view's `textRows`), at the row's offsets: not the summary row,
    whose place keeps phase 3's absolute-only rule, not a diff's rows,
    which are file content, not the hidden-lines row, and not the
    permissions queue's plain lines. Compile's matcher is not reused: it
    is an implementation package's, which the three-layer rule keeps acp
    from importing, and is built for a compilation buffer's sites.
  - **A relative path resolves against the workspace root.** An ACP
    session's working directory is its workspace root, since acp starts
    the agent there, so `cargo`'s `src/main.rs:4:18` and a relative grep
    line name files under it, in output as in prose. The reader hands the
    view the root as data (`ToolCallShown.root`,
    `conversation.location.root?`); with none, a relative reference is not
    linked and an absolute one is. A `..` that leaves the root is allowed:
    following only visits a file in the editor, as an absolute path in the
    same output could.
  - **Never the system opener for a path.** A recognised `path:line` is a
    `.location`, visited through `Jumps.goTo`, which records the
    conversation's place on the window's jump list, so `C-o` returns the
    cursor to the reference. A bare `file:` token in output is not linked
    at all, and prose keeps phase 2's `file:` rule.
  - **An agent's URL is shown and confirmed before it is opened.** Every
    `.url` target of agent-derived text, a rendered prompt's or message's
    description (`Rendered.described`) and a tool output's references, is
    made the command `agent-open-url <url>` (`References.guardUrls`).
    Following it refuses a text the system opener would not be handed and
    otherwise asks `Open <url>? (y or n) `, the whole destination,
    whatever the link's text said; `y` or `yes`, trimmed, in any case,
    opens it through the core's `url-open` exactly as before, any other
    answer says `agent-open-url: did not open <url>`, and a cancel runs
    nothing. A bare URL whose text is its destination is confirmed too:
    one rule, one extra key, no look-alike reasoning. Echoing the
    destination on landing was rejected: `link-next` is the core's and
    says nothing on landing, and an echo would not stop a `RET`. A config
    view's own links are not rewritten; one that wraps the rendered
    description keeps the guarded targets. A scheme reference
    (`rdm:task/x`) is left as it is, since its resolver acts inside the
    editor.
  - **Moves** never wrap and are no jumps, and a link whose start a shown
    fold holds is passed over, so a folded call's output is reached once
    `TAB` unfolds it (the core's rules, `Editor/Links.lean`); following a
    location is a jump.
- **The input region** (agent-chat-interface phase 7;
  `Acp/Conversation/Input.lean`, the commands in `Acp/Conversation.lean`).
  A prompt is typed at the end of the conversation buffer, as claude-repl's
  protected `claude> ` prompt was, as well as in the minibuffer
  (`agent-prompt`, unchanged):

  | Key (test scheme / Vim) | Role or localleader | Command | What it does |
  |---|---|---|---|
  | `RET` / `RET` in the input area | `activate` | `agent-activate` → `agent-send-input` | sends the region's text, trimmed, as a prompt, and empties the region |
  | `RET` / `RET` on the transcript | `activate` | `agent-activate` → `agent-follow-call` | as before; on a link the links mode's `link-follow` goes first |
  | `C-c s` / `SPC m s` | localleader `s` | `agent-send-input` | the same send, wherever the cursor is |

  - **Now the REPL's.** The input region's rule lives in the default
    package `repl` ([repl.md](repl.md), "The input region"), and the chat
    moves onto it when it becomes a REPL backend (repl-mode phase 6); this
    copy stays until phase 7 deletes it.
  - **The layout.** The generated part is the transcript (the header, its
    empty row and the items, each ended by a line feed) followed by the
    marker `-- prompt: `, with no line feed, under `agent.turn-marker`
    (`Input.marker`, a constant of `acp`'s, not a view field, so no config
    view can make it empty or end it with a line feed). The buffer's
    editable tail ([text-and-display.md](text-and-display.md), "As built:
    read-only buffers and an editable tail") starts at the marker's end:
    `makeBuffer` gives the buffer a tail from 0, and the first write moves
    it there. The input region is what the user types after the marker, on
    its row and on any rows below. A marker on a row of its own would have
    left an empty region as the empty row after the buffer's last line
    feed, where a normal-state cursor cannot rest, and `A` and `o` on the
    marker row would have inserted before the marker's generated line
    feed; with no line feed, an empty region is reached with ordinary keys.
  - **Editing.** The core's rules decide (phase 5's guard): `G A`, or `A`
    on the marker row, types at the boundary, which is the tail's; `o` on
    the marker row opens a row of its own; `cc`, `S`, `dd`, `I` and `0`
    work on every input row after the first. Backspace at the region's
    start, which would delete the marker's last byte, is refused, and so
    are `cc`, `S`, `dd`, `I` and `i` on the marker row, each starting in the
    marker; `d$` or `D` from the region's start clears that row. Any edit
    of the transcript is refused, and one spanning the boundary is refused
    whole. In insert state `RET` inserts a line break, so a prompt runs
    over several rows; sending from insert state is `Escape` then `RET`.
  - **The send** (`sendInputCommand`): the region's text, the text port's
    slice from the generated part's end (`BufferId.generatedEnd`) to the
    text's end, trimmed of surrounding ASCII whitespace
    (`Input.promptOf?`), so a draft started with `o` sends without its
    leading line feed. It goes through `agent-prompt`'s own path
    (`sendPrompt`), so a refusal is the same text, prefix included:
    `agent-prompt: the session is not open yet` or `agent-prompt: a turn
    is in flight`; a blank region says `agent-prompt: no prompt`. Once the
    order started, the prompt is shown in the transcript and the region is
    emptied by an ordinary command edit from the boundary, which the guard
    allows, leaving the cursor at the region's start. On any refusal the
    region is left exactly as it was. `activate` sends with the cursor in
    the input area, at or after the transcript's end (`Input.inInput`), so
    on the marker's row or in the region; anywhere else it follows the
    call. Links and folds are parts, which the core keeps in the generated
    part, so no link is ever in the region and `RET` on one is the links
    mode's.
  - **No Markdown in the region.** The region is never handed to the
    rendered-markdown view (`Rendered.renderItems` renders items only), the
    core places no part in the tail, and the marker's span stops at the
    boundary, so typed `**bold**` or `# heading` is drawn as plain text in
    the buffer's default face.
  - **Writes and cursors.** The redraw plans over the generated part's end
    (`Redraw`'s `generatedLength`): `whole` writes the transcript and the
    marker, a new item is inserted at the transcript's end, before the
    marker, and the record agrees when its length and the marker's are the
    generated part's, so a streamed chunk still writes its message alone.
    No write reaches the region, so a draft survives every write, item by
    item and whole. `Acp.Generated.keepingCursors` reads the follow rule
    over the transcript, the generated part less its `trailer` (the
    marker): a cursor on the transcript's last line follows its end, one in
    the region stays where the core keeps it, at its offset within the
    region, and one on the marker's row keeps its distance from the
    region, so a user who just sent from normal state, whose cursor rests
    on the marker's last byte, stays in the input area as the reply
    streams in.
  - **Store, reload and restart.** The region's text lives in the buffer's
    text alone: neither the conversation store nor the extents record holds
    it. A reload of config keeps the buffer, and with it the draft. The
    session restore keeps no read-only buffer, so a restart loses the
    draft with the conversation buffer, as it loses the transcript, and
    `agent-visit` makes a new buffer with an empty region.
  - **What builds on it.** The prompt history (phase 8) reads the
    conversation's prompt items and replaces the region with
    `Input.regionOf` and `Input.replaceRegion`; autoscroll (phase 9) is
    built in `keepingCursors` ("Autoscroll", below).
  - **Tests**: `AcpTest.inputChecks` (the marker, the input area and the
    trim), `AcpTest.redrawChecks` (the plan over the generated part, its
    incremental property with the marker), `AcpTest.Linked`'s
    `inputChecks` (each criterion on the stepped host over `agents-api`'s
    fake) and `resumeChecks`' check that a resumed session's new buffer
    ends with an editable input region; the core's guard is
    `ModelTest.editableTailChecks`', and `BufferId.generatedEnd`
    `ModelTest.richTextTailChecks`'.
- **The prompt history (agent-chat-interface phase 8;
  `Acp/Conversation/History.lean`, the commands in
  `Acp/Conversation.lean`).** Each session keeps a history of the prompts
  it sent, which the input region is walked back and forward through, as
  claude-repl's `M-p`/`M-n` walked its input ring:

  | Key (test scheme / Vim) | Role or localleader | Command | What it does |
  |---|---|---|---|
  | `C-c P` / `SPC m P` | localleader `P` | `agent-previous-prompt` | replaces the input region's text with the prompt sent before the one shown (the newest first), and puts the cursor at the region's end |
  | `C-c N` / `SPC m N` | localleader `N` | `agent-next-prompt` | replaces it with the next newer sent prompt, and past the newest with the text the region held before the walk began |

  - **Now the REPL's.** The history's rule lives in `repl`, kept per
    backend across restarts ([repl.md](repl.md), "The history"), on the
    same `P` and `N`; the chat moves onto it in repl-mode phase 6.
  - **What the history is.** It is derived from the conversation's
    `.prompt` items, oldest first, never stored again, so it is per
    session by construction. Both send paths, the region's
    `agent-send-input` and `agent-prompt`, push a prompt item, so both
    enter it. Consecutive duplicates collapse to one entry; a prompt
    repeated apart is kept where it was sent. No entry is blank, since
    neither path sends a blank prompt, and there is no cap. It lives as
    the conversation's items do: a reload keeps it, and a closed buffer or
    a restart loses it. A session resumed after a restart starts with an
    empty history: its replayed user messages are `.userMessage` items and
    are left out.
  - **The walk.** `History.Walk` holds the conversation's number, its
    count of sent prompts when the walk began (the raw prompt items, which
    grow on every send even when a resent duplicate collapses), how far
    back from the newest it shows, the region's text when it began (the
    draft) and what it last put in the region. It is kept in the unscoped
    `walkStore` (`acp-conversation-walk`) by number, beside `shownStore`,
    with no codec across a restart, and closing the buffer drops it. A
    walk is live only while its count is the conversation's and its shown
    text is the region's, so a send by either path, or an edit in the
    region, ends it with no hook: the next `P` begins again from the
    newest, an edited region becoming the draft, so an edit is never lost
    (unlike comint, which keeps its index across an edit). `N` with no
    live walk is refused.
  - **A press** replaces the region (`Input.replaceRegion`) and places
    the calling view's cursor at its end (`Jumps.placeCursor`), wherever
    the cursor was. It sends nothing, so it works while a turn is in
    flight or after the session stopped. At the oldest entry `P` says
    `agent-previous-prompt: no earlier prompt`, and with no live walk `N`
    says `agent-next-prompt: no newer prompt`; either leaves the region,
    the cursor and the walk as they were.
  - **Why `P` and `N`.** A mode binds only roles and localleader suffixes,
    and claude-repl's `M-p`/`M-n` are the links mode's `previous-link`
    and `next-link` in the test scheme, whose keymaps go first in a buffer
    with links. Routing `C-p`/`k` by position would trap the cursor in the
    region, where it already means "to the last turn". It is one mode's
    action, so a leader suffix, not a role. `P` pairs with `p` ("prompt
    the agent"); walking from evil's insert state is `Escape` first.
  - **Tests**: `AcpTest.historyChecks` (the entries, the walk, its resets,
    a resent duplicate among them, and its tree),
    `AcpTest.claudeCodeChecks`' registration check (the mode's two
    suffixes), and `AcpTest.Linked`'s `historyChecks` (the keys over three
    prompts, both send paths and the resets, and two sessions apart, on
    the stepped host over `agents-api`'s fake).
- **Autoscroll (agent-chat-interface phase 9; `Acp/Generated/Follow.lean`,
  the wiring in `Acp.Generated.keepingCursors`).** The conversation view
  follows new output while its cursor is in the input area or on the
  transcript's last line, stops following when the cursor moves elsewhere,
  and resumes when it returns, as claude-repl's autoscroll followed until
  the cursor left the end.
  - **Now the REPL's.** The follow rule lives in `repl`, where only the
    input area follows and a send lands the sending view on its reply
    ([repl.md](repl.md), "The follow and landing rules"); the chat moves
    onto it in repl-mode phase 6.
  - **What "shows the newest output" means.** After a write, and after the
    loop's follow before the next scene: the transcript's last row is the
    visual row that holds `transcriptEnd - 1`, the transcript's final line
    feed (on a buffer with no tail, the text's last byte); a view shows the
    newest output when that row's start (`Scroll.Area.rowStart`) is the
    start of one of the rows it shows from its anchor
    (`Scroll.Area.rows`); and a view keeps its scroll position when its
    anchor is at the same row and column of the text as before the write.
  - **Follow is stateless.** Whether a view follows is decided at each
    write from where its cursor is and whether its selection is collapsed
    (`Follow.kind`, `Follow.follows`), and no per-view flag is kept. A
    view whose selection is not collapsed is kept, not followed, on the
    last line too. A cursor moved back into the region is in
    the input area at the next write, so it follows. A flag would need
    rules of its own to set and reset, would have to be kept per window
    and dropped when the window closes, kept in step with motions that
    never pass through acp, and would disagree with the cursor the moment
    the user moves.
  - **A view that follows** (its cursor on the last line, on the marker or
    in the region) has its scroll anchor placed after the write and the
    cursor placements: kept when the transcript's last row is among the
    rows it shows, the least movement, and otherwise at
    `Scroll.lineTo .bottom` of the later of its cursor and the
    transcript's last byte (`Follow.target`). For a view in the input area
    that puts its cursor's row last, the transcript's last row above it;
    for one on the last line, that line's last visual row, the cursor at
    its start above it, so a line that wraps as it streams is followed
    too. A view with no text rows (no rectangle, or no height above its
    bottom row) is skipped before any snapshot or request, as the loop's
    follow skips it, so the 0×0 stepped stage and the headless fixture
    make no more display requests than before. A follower's cursor still
    goes to the start of the last line.
  - **A kept view keeps its selection**: both ends of its primary range
    are read as points before the write and put back after it, each at its
    row, clamped to the transcript's last line, and its column, clamped to
    the row's length (`Follow.keptPoint`, the rule of the top row below).
    An end in the input area is left where the core keeps it: an anchor
    in the draft, from `v` there and `k` up into the transcript, keeps its
    place in the draft as the transcript above it grows. So a chunk that
    streams in while a selection is being made rewrites only bytes after
    it and leaves the selection, and what `y` would yank, as it was
    (`selectionChecks`).
  - **A kept view keeps its top row** as it keeps its cursor: its anchor's
    point is read before the write and the anchor placed after it at that
    row, clamped to the transcript's last line, and that column, clamped
    to the row's length (`Follow.keptPoint`). A chunk's splice of the
    range that holds the anchor, or a whole write, sends the anchor to the
    range's start; putting it back by row means neither the top row nor
    the cursor moves, so the loop's follow leaves it too. It is the row
    rule phase 1 chose for the cursor: when the header gains a row above
    the view, both keep their row numbers. The permission queue and the
    agents list keep their top rows the same way.
  - **`agent-start`, and `agent-visit`'s resume into a new buffer, put the
    cursor in the input region** (`displayInRegion`): the view that shows
    the new buffer has its cursor placed at the region's start, so it
    follows from the session's first output and the user can type at
    once. A resume into a buffer that exists already, and `agent-visit` of
    a shown session, keep each view where the user left it.
  - **Limits.** When the rows from the transcript's last row to the
    cursor's row do not fit the view (a draft taller than the view, or one
    line taller than it), the cursor's row wins, as it does for every
    view. There is no centring, `scrolljump` or per-view follow setting.
    The core reports no view's Vim state to acp, so a selection just begun
    with `v` on the transcript's last line, before any motion, is
    collapsed and still follows the next chunk.
  - **The loop's follow** (`Loop.followed`, `Scroll.follow`) is left as it
    is and runs after this, before each scene, holding the cursor and the
    scroll margin.
  - **Tests**: `AcpTest.generatedFollowChecks` (the sort, stateless, the
    target, `shown` and the clamp), `AcpTest.Linked`'s `autoscrollChecks`
    (each criterion on the stepped host over `agents-api`'s fake, with a
    sized frame read through `test-probe-scroll`, and the cursor
    `agent-start` leaves in the region), `selectionChecks` (a selection
    and a cursor's column kept across a splice and a whole write, one
    with its anchor in the draft among them, and a selection on the last
    line kept) and `resumeChecks`' check that a resumed session's new
    buffer has its cursor at the region's start.
- **How each item is shown is a choice** (`AgentsApi.ConversationView`,
  `AgentsApi/View.lean`): a structure of pure functions, one an item kind,
  each returning the core's rich-text description (`Editor.RichText`: text
  with face spans, span targets, fold ranges, align-to stops and wrap
  indents at offsets of the field's own text, which the reader moves to the
  item's place), chosen by the name `default`; `acp` registers its default view
  (`Acp.Conversation.defaultView`) and config replaces it by registering
  one of that name, built from it with a field changed if it likes. The
  default prints the header (agent and root, title, mode, usage), each
  field's value in its `agent.header` face, `> ` and the prompt's rendered
  Markdown, the message's rendered Markdown, a tool call as `[-] <kind>:
  <title> (<status>) <location>` and its content under a fold whose
  placeholder is `[+] …`, a diff as its
  path and its middle with two lines of context
  (`Acp/Conversation/Diff.lean`: the shared head and tail dropped, linear,
  right for the adapter's diffs; a hunked review is the review interface's
  later work), a permission request with its options and where it stands,
  and a turn's end under `agent.turn-marker`; the tool call's and the
  permission request's descriptions carry the fold, faces and spans of the
  bullet above. The reader terminates each
  field's text (`ConversationView.terminated`): a non-empty text with no
  final line feed is ended with one, and an empty text shows no rows, so a
  view cannot merge an item's last row into the next item's, and the map
  of rows `agent-follow-call` reads stays true.
- **Tests**: the pure parts in `acp-test`; the commands on the stepped host
  over `agents-api`'s fake in `acp`'s linked test
  (`AcpTest/Linked/Acp/Conversation.lean`: the reply, tool call and final
  diff; no `setMode` and the registration's command as the child's; a
  thousand events in one turn and one scene; an answer and a cancel forced
  in both orders; `incrementalChecks`: a batch that appends to one message
  rewrites only that message's rows, the toggle role folding a call from
  any of its rows with the text revision unchanged, the cursor rule in
  four runs, and a config view built from the
  default with the message field replaced, whose span, link and fold reach
  the buffer at the message's offsets; `renderedChecks`, on a stage whose
  syntax tree answers the core's Markdown fixtures: a reply recorded from
  a Claude Code session (`tests/markdown/agent-reply.md`) drawn as the
  core renders it at the message's place with its table's stops and its
  link, a streamed reply rendering only its tail by its document's count
  of block renders, and a refused parse showing the plain text;
  `toolCallChecks`: an unfolded call's tool-output and diff faces in the
  buffer, a long output cut and then shown whole by `RET` on its
  hidden-lines row, writing the call alone, and a call's location
  followed, unfolded through its span and folded through `RET`, into
  `notes.txt` on its line with the conversation's place on the jump list;
  `navigationChecks`: `C-n` and `C-p` walking two turns, `C-c ]` and
  `C-c [` walking `code.md`'s four fences and revealing a folded one, each
  landing read as the cursor's byte, and `C-c y` putting the rust block
  line-wise in the unnamed register and refusing an indented block;
  `followChecks`: `M-n` and `M-p` walking a message's link and reference
  and a call's two output references in order, passing over the folded
  call's output, `RET` on each reference opening its file on its line and
  the jump back (`test-jump-back`, the call `C-o` makes) returning the
  cursor to it, and `RET` on the message's link showing
  `Open https://example.com? (y or n) `;
  in `AcpTest/Linked/Acp/Permissions.lean`, `optionSpanChecks`: an
  option's span hands the fake exactly the answer typing `agent-answer`
  does, and answers only its own request; and, in
  `AcpTest/Linked/Acp/Table.lean`, `agent-visit` on a two-row listed
  session's second row); the plan's own checks
  (`AcpTest.redrawChecks`: each kind of change writes what it should, a
  call's fold keeping its key across a rewrite, and
  every plan of a session's steps spliced in turn gives exactly the whole
  render, parts and map of rows with it, rendered Markdown among them,
  and the item starts a command reads); where turns and code blocks are,
  the moves and the copy (`AcpTest.navigateChecks`), the core's code key
  (`ModelTest.markdownFoldChecks`) and evil's `p` putting a register set
  under the core's unnamed name (`EvilTest.evilRegisterChecks`);
  the default view's (`AcpTest.defaultViewChecks`: each header field's and
  a turn's end's face, a message the description it is handed and a
  prompt the same behind `> `, and a tool call's fold, faces, cut output,
  hidden-lines span and location span, its output's references resolved
  against the root and a URL guarded, and a pending permission's option
  spans); the reader handing a call the root (`AcpTest.renderChecks`);
  the rendering's (`AcpTest.renderedChecks`,
  on the stepped loop over the models: a streamed reply's document after
  each chunk the core's own chain's, and an agent's `file:` links, in a
  prompt and a message, locations and never URLs, and the description
  handed the view holding no URL target); the guard and the output's
  references (`AcpTest.referencesChecks`); the confirmation, the URL at
  `url-open` on `y` alone (`AcpTest.openUrlChecks`); the core's rendering of
  `file:` links by its options and its reference rule, the
  `path:line:text` form among it (`ModelTest.markdownTargetChecks` and
  `markdownLinkChecks`); the core's rendering of the recorded
  reply (`ModelTest.markdownReplyChecks`); and the headless fixture
  `packages/acp/tests/headless/conversation/`, run stepped only, since
  through the CLI it would start the user's real adapter. It gets its
  service fake and its setup from the packages' fixture supports
  (`AgentsApiTest/FixtureSupport.lean`, `AcpTest/FixtureSupport.lean`;
  `docs/dev-practices/headless-mode.md`, "A package's fixtures"). No check
  of this phase runs a session on a real host, so the mark that a parked
  `next` holds no activity unit is not needed yet (rdm task
  `acp-session-outside-mark-for-next`, before a conversation runs on a real
  host in a check or a CLI fixture).

### Permissions, as built (acp-agents phase 6)

What "Permissions" below asks for, in `agents-api` and `acp`. The
interface declares the policy and how a queued request is shown; `acp`
does everything that acts.

- **The policy cannot invent an answer.** `AgentsApi.PermissionPolicy`
  (`packages/agents-api/AgentsApi/Policy.lean`) is a choice by name, the
  latest registered under `default` winning, so config's replaces the
  package's. Its `decide` maps a `PermissionRequest` (the agent, the
  root, the agent's session id, the ticket, the turn, the tool call and
  the offered options) to a `Decision request`: `ask`, or `choose` with a
  `Fin request.options.size`, an index into that request's own options.
  There is no constructor that takes an option or an id. The theorem
  `answer_offered` (`AgentsApiTest/AgentsApi/Policy/Theorems.lean`)
  states that every policy's answer is none or an offered option, by that
  type alone, with its axioms pinned by `#print axioms`; `lake build`
  checks it. Config writes a policy with `Decision.ofKind` or
  `Decision.ofId`, which choose the first offered option of a protocol
  kind or an id and ask when none is offered, so it writes no proof.
- **The default asks.** `acp` registers `PermissionPolicy.ask` under
  `default`, and the reader falls back to it when nobody registered one.
- **When it runs.** Once, as a batch is applied (`agent-events`): each
  permission request the batch leaves pending, of a conversation that has
  not ended, is decided (`Acp/Permissions/Policy.lean`). A choice is sent
  by `agent-send` as the indexed option's own id, with the origin
  `policy`; an `ask` sends nothing, and the request waits in the queue. A
  request still pending after a reload or a change of policy is not
  decided again: it stays the user's. A policy's answer and the user's can
  race for one ticket while the policy's send is queued; the protocol
  takes the first and refuses the second, which is noted and audited
  `refused`.
- **Silence is normal.** A session whose mode resolves permissions itself
  never asks: its batches decide nothing, send nothing and write nothing,
  its queue says `nothing pending`, and nothing in `acp` waits on a
  request.
- **The queue.** One buffer a project, `*agent permissions: <project>*`
  (`agent-queue`, from any buffer of the project; read-only, the major
  mode `agent-permissions`, in the workspace of the buffer it was opened
  from). It is derived from the conversations on every redraw
  (`Acp/Permissions/Queue.lean`), never kept apart: every pending request
  of every conversation of the project that has not ended, by
  conversation number and then by place, so oldest session first and
  then oldest request. A strict arrival order across sessions would need
  a stamp on each request in the conversation store; phase 7 kept this
  order, since pending requests die with the agent's process and never
  cross a restart. Its text is
  `permissions of <project>`, `<k> pending` or `nothing pending`, then
  each request as the view's `queued` field lists it: by default
  `? <agent> in <root>, conversation <n>, ticket <t>: <title>`, the raw
  input, the call's content as an unfolded call shows it (so a diff is its
  path and its change), and `options: <id> (<name>), …`. Two sessions
  number their tickets apart, so a request is named by its conversation
  and its ticket together, never by the ticket alone.
- **Answering from the queue.** `agent-queue-answer [option-id]` (the
  mode's localleader `a`) answers the request on the cursor's row, or asks
  `Answer <ticket> (<ids>): `, the prompt's continuation carrying the
  conversation and the ticket, so a queue that changed while the prompt
  was open still answers the request it asked about. It and `agent-answer`
  share one path (`answerTicket`), which refuses a ticket that is not
  pending and an option the request did not offer.
- **A reload loses nothing.** The pending request is an item of its
  conversation in `acp`'s unscoped store, which a reload leaves; the queue
  is derived from it; the queue buffers' numbers and the audit's outbox
  are unscoped stores too; and the session job is a package's, which an
  install does not cancel.
- **The audit log.** `<state>/agents/permissions.log`, under the host's
  state directory (`EditorState.stateDirectory`: `XDG_STATE_HOME` or
  `HOME`, never a checkout), one file for the editor, each record naming
  its project, root, agent, the agent's session id, conversation and
  ticket. With no state directory nothing is logged. One record a line,
  as the crate's lines: a kind word, then tab-separated `name=value`
  fields, each value escaped (`Acp.Codec.escape`), so `Acp.Codec.split`
  reads a line back (`Acp/Permissions/Audit.lean`). In the order things
  happen: `asked` (the request whole: title, kind, raw input, each content
  item, each option), `decided` (the policy's name and `ask` or the chosen
  id), `answered` (with `by=user` or `by=policy`), `refused` (with the
  service's words, `AgentsApi.Refusal.describe`), `withdrawn` (a cancel
  answered it `cancelled`) and `closed` (its conversation ended with it
  pending: the session's end, `agent-stop`, or its buffer closed). So
  every request has an answer record. `closed` is written once, by
  whatever ends the conversation first: the batch that holds the session's
  end (`recordsOf`), the session job's own end when no such batch came (a
  refused `next`), `agent-stop` or the buffer's close; each later one finds
  the conversation ended and writes nothing. The batch closes the tickets
  itself because `agent-stop`'s cancel drops the job's finished command, so
  a stop typed between the batch and the job's end would otherwise leave
  them unclosed. There is no time stamp: the job
  port has no wall clock, and the order of the lines is the order of the
  events.
- **REPL sessions share the policy and the log.** A session of acp's REPL
  backend ("acp as a REPL backend, as built") takes the same path: each
  batch that holds a request, a withdrawal or the session's end is handed
  to the editor (`acp-repl-events`) and through `Acp.Permissions.settle`,
  the one function the chat's `agent-events` calls too, so the configured
  policy decides each request it leaves pending and its records are
  written as the chat's. Its records name the session `repl=<n>` where a
  chat's name `conversation=<n>` (`Acp.Permissions.Holder`), every other
  field the same. Its answers, the user's from an item's option span or
  the policy's, are audited `answered` or `refused` by their origin; and
  the tickets still pending when it ends are audited `closed` once: by
  the batch of the agent's end, the stop (`acp-repl-stop`) or the pump's
  lost session, whichever ends it first.
- **The writer.** Records go to an outbox in an unscoped store, whose
  rules are pure (`Acp/Permissions/Outbox.lean`); when no write is in
  flight its lines are handed to one job, `agent-audit`, which makes the
  log's directory and appends the text, and returns the result as a
  value. Its command drops what it wrote and starts the next. So appends
  reach the file service one at a time and in order
  ([concurrency.md](concurrency.md), "The permission audit log's writer").
- **A refused write loses no record.** A refusal of the log (a directory
  where it should be, permission denied, a full disk), or a job that
  cannot start, keeps the lines in the outbox, and the next record's write
  carries them, oldest first, so the log is whole once it can be written
  again. It is tried once a record, never in a loop, and said once until a
  write lands: `agent audit log: <path> not written: <reason>; <n> records
  kept, tried again with the next record`. Dropping the lines and saying
  the loss would leave a gap in a log whose point is that every request
  and its answer are in it, for a failure that is often passing. Kept
  lines live as long as the store, so an editor that quits before a write
  lands loses them; the message said so while it ran.
- **Why it is safe.** The only order sent for the log is an append, after
  a make of its directory: nothing saves over it, removes it or reads it.
  A record holds what the queue shows the user (title, raw input, diff,
  options) and identifiers; no environment, no Claude configuration, no
  `_meta`, no standard error and nothing of the auth notifications, which
  the crate drops before Lean sees them. A raw input may hold what the
  agent typed into a tool call, a shell command's arguments included,
  which is what the user is shown when asked. The file is the user's,
  under their state directory, with the file service's default
  permissions. It grows without bound for now (rdm task for rotation).
- **An ended session's pending tickets** leave the queue, are audited
  `closed` once, and are labelled `(closed)` in its conversation buffer
  (`PermissionState.closed`, phase 7). The session's own end in a batch is
  applied without closing them, so the batch's audit still reads them
  pending and writes the one `closed` record; the command settles them
  after (`Conversation.closePending`).
- **Tests**: the theorem and `policyChecks` in `agents-api`; the
  decisions, the queue and the records' golden lines in `acp-test`
  (`AcpTest/Acp/Permissions/`); and on the stepped host over
  `agents-api`'s fake (`AcpTest/Linked/Acp/Permissions.lean`): two
  sessions' requests in one queue, answered from it by session; a request
  across a reload; the log's orders to the file fake for an answer from
  the queue, a policy's answer, a withdrawal, `agent-stop`, the agent's
  own exit and the buffer's close; a stop typed between the batch of the
  session's end and the job's end, closed once; a record made
  while a write is in flight, which waits for the next write; a refused
  append that loses no record; a user's answer racing the policy's,
  audited `refused`; silence; the queue's refusals and prompt; the prompt
  answering the request it asked about after a withdrawal shifts the rows
  above it, and refused once its own request is withdrawn; and closing
  the queue buffer. A
  conversation no view shows is read from `acp`'s store by the check's
  `test-probe-conversation`, so two conversations of one header are told
  apart.

### The agent table and resume, as built (acp-agents phase 7)

The agent table (below) in `agents-api` and `acp`. Two stores, joined by
the agent's id:

- **The agent table** is the durable record, one a project, in the
  project's store: `AgentsApi.Table.store`, the cell `agents-table`
  (`packages/agents-api/AgentsApi/Table.lean`), declared in the interface
  as `shell-api` declares `shell-history`, so both front ends can write it
  and rdm:task/global-attention-system can read it without importing
  `acp`. `acp` registers its codec (`Table.keep`), so it is kept across a
  restart. A record holds identity, workspace, attention and activity,
  never a transcript.
- **The conversation store** stays unscoped (phase 5): the live view of a
  session running in this process. A restart drops it on purpose: keeping
  items would be a copy of the transcript. A resumed session's items come
  back from the agent through `session/load`.
- **The id the editor mints is the conversation's number**: `agent-start`
  mints one past the largest id of any project's table and any held
  conversation (`Acp.Table.mint`), so a kept id is never reused, and a
  resumed conversation takes its record's id back.

**The reducer** (`AgentRecord.apply`, `Table.apply`) is pure, over a
`TableEvent`, a mandatory agent id and a `Change`: one of the session's
typed events, or a step of the client's (prompted, the prompt's reply, an
answer taken, opened, resumed, resuming, seen, the watchdog's verdict,
stopped, renamed, archived). Identity is the minted `id`, the provider's
`sessionId`, and `AgentRecord.name`: the user's name given at the start
or by a rename (`AgentRecord.userName`, agent-launcher-and-list phases 1
and 2) when there is one, which a title never overwrites; otherwise the
title's first line cut at 60 characters, or `<agent> <id>`.

- **Attention** reads only the pending tickets, the prompt on its way, the
  turn in flight and the unread mark: `waiting`, else `working`, else
  `finished` (unread), else `idle`. **Activity** is the tool calls neither
  completed nor failed, or `unknown` once stalled. Activity never feeds
  attention: `attention_ignores_activity` and `stalled_keeps_attention` are
  proved (`AgentsApiTest/AgentsApi/Table/Theorems.lean`).
- **Unread** is set by a turn's or the session's end and cleared by a visit
  or a prompt only; a focus-based read is rdm:task/global-attention-system's.
- **A replayed history** (`replaying`, from `.resumed` to the next prompt)
  adds no work: nothing of a dead process is in flight.
- **Turn numbers belong to one process**: the crate numbers a connection's
  turns from 1, so `.opened` and `.resumed` start the record afresh
  (`AgentRecord.fresh`), its last ended turn forgotten; otherwise a resumed
  session's turn 1 would read as ended and the agent as idle while it
  works.
- **Across a restart** (`afterRestart`, the codec's keep, applied as the
  index is written) a record loses what died with its process (tickets,
  prompt, turn, work, stall, replay, generation), is marked unread when it
  was waiting or working, and says `the editor restarted` when it had no
  ending.
- **A visit that resumes** forgets the ending (`.resuming`), so a load the
  agent refuses is recorded as the session's end: `the session did not
  resume: <words>`.

**The stall watchdog**: what it decides is the pure core's
(`AgentsApi/Table.lean`), so a second front end shares it; acp's
`Acp/Table.lean` only carries it out. It watches an agent while it works
and has not stalled (`AgentRecord.watched`): one job, `agent-stall`, keyed
`agent-stall <id>`, armed at the record's generation (`heard`, the count
of events heard), waits on the job clock until `AgentRecord.stallTimeout`
(120 000 ms) from its start. It is armed once, not again for each batch,
so a stream of batches starts no jobs and costs no turns. At its deadline
its command carries out `AgentRecord.verdict`, a pure function of the
record, the generation it was armed at and the deadline: nothing once the
agent is not watched; `.stalled` at the armed generation when nothing was
heard since; armed again for `stallTimeout` after the last batch
(`heardAt`, the job clock's time the session job stamps on each batch,
taken in as `.heardAt`) when one came since and that is still ahead; and
otherwise `.stalled` at the last batch's generation. The reducer takes
`.stalled` only at the record's own generation and while it is watched.
The timeout is a constant: making it config's is later work.

**The agents list**: `agent-list` shows the focused buffer's project's
sessions in one read-only buffer, `*agents: <project>*`, in the mode
`agent-list` (`Acp/Table/List.lean`, agent-launcher-and-list phase 3). Its
header is `agents · <project>` and the counts `<w> waiting · <k> working ·
<i> idle`, or `no sessions`. Archived sessions are not shown. The rest
are grouped under `Waiting`, `Finished, unread`, `Working` and `Idle`, in
that order, each group in id order, an empty group not shown, and each
group a fold over its rows (keyed `group <attention>`, its placeholder
`<Group> (<k>)`), so the core's `fold-toggle` folds it and a rewrite keeps
it folded. Each row is the cells of the view's `listed` field
(`ConversationView.listed`, handed `ListedShown`), aligned in columns at
stops; by default its id, its name (with ` · <label>` when a package
started it on an item, "A package's item on a session, as built",
below), its agent, its workspace's branch or last path segment, its age
and what it wants: `? <title>` of its first pending permission, its last
line when finished, its work in flight when working, and, idle, `ended:
<reason>` or `not running` when no session of its id runs. Its text is
derived on every redraw: after each table change, each conversation
update and each tick of the list's clock. The clock is a job,
`agent-list-clock`, keyed by its name: showing a list starts it at once,
each tick keeps the job clock's time in an unscoped store
(`acp-agent-list-time`), writes every list again and starts it again a
minute later while a list is open, and closing the last list cancels it.
An age is that time less the record's last activity, `-` when either is
unknown.

Each list has a filter (`Acp.Table.ListFilter`, agent-launcher-and-list
phase 4), kept by its buffer in an unscoped, session-only store
(`acp-agent-list-filters`) and dropped when the list is closed: whether it
shows archived sessions, which `agent-list-all` sets and `agent-list`
clears, and the text it is narrowed to (`agent-list-narrow`), kept across
every redraw until cleared. Archived sessions shown go under a trailing
group `Archived`, out of the counts; the header's first line ends ` · all`
and ` · names with "<text>"` when they apply. The map of rows the keys
read is drawn with the list's own filter (`Acp.Table.listed?`). The
list's mode binds, under its localleader, `o` (and `RET`, its `activate`)
to visit, `n`/`p` to move between session rows, `a` to answer the row's
first pending permission, `k` to stop its session, `r` to rename it, `x`
to archive it, `/` to narrow, `N` to open `agent-new`, `g` (and its
`refresh`) to refresh, which writes every list again and restarts the
list's clock at once, and `v` to turn its preview on and off
(`Acp/Conversation.lean`, "The agent table, the list and resume").
With the preview on (`agent-list-preview`, agent-launcher-and-list
phase 6), a value before the scene (`acp-list-preview`) shows the row
under the list's cursor in another window, the focus kept in the list
and the session not marked seen (`Acp/Table.lean`, "The preview"). Each
list's preview, while on, is kept by its buffer in an unscoped,
session-only store (`acp-agent-list-previews`): what it last showed and
the window it used, dropped when the list closes. A session with no open
conversation is previewed from its record, written read-only into one
buffer, `*agent preview*`, whose number another unscoped store keeps
(`acp-agent-preview-buffer`) until it closes; nothing is resumed until a
visit.

**The every-project list** (agent-launcher-and-list phase 5;
`Acp/Table/Every.lean`): `agent-list` with its prefix, a leading `true`
that the ex name `agent-list!` hands it, shows one more list, of every
project's sessions, from any buffer: one read-only buffer,
`*agents: every project*`, in the mode `agent-list` and in no workspace,
its number kept in an unscoped, session-only store
(`acp-agent-every-list`) and dropped when it closes. Its header is
`agents · every project` with the counts across every project; under each
attention group comes a row `  <project>` for each project with a session
in that group, in the editor's order of projects, then that project's
session rows by id, indented four; the project rows map to no agent, so
`n` and `p` pass over them, and each group's fold covers them. Projects
are told apart by their place, never their name. It hides archived
sessions and keeps its filter's narrowing; its keys find a row's record in
whichever project holds it. The same order across projects (attention,
then project, then id; `Acp.Table.everyOrder`) is what `agent-switch`
completes over and what a conversation's `}`, `{` and `w` step through
(agent-sessions-and-usage.md, "Moving between sessions from anywhere").
Each store is read for it (`Acp.Table.everyTable`), and no index is built.

**Resume: `session/load`, never `session/resume`.** The phase asks for the
history to be shown; `session/resume` returns none, so showing history
after it would need the editor's own copy of the transcript. `session/load`
has the agent replay its own store as `session/update` notifications
before it answers, so the editor keeps only the session id. Both are stable
in schema 1.21.2, so no `unstable_*` feature is on. An agent that does not
advertise `loadSession` is refused (`the agent does not offer
session/load`), with no fallback. A load sends nothing else: no
`session/new`, `session/set_mode` or `session/set_config_option`, and no
`CLAUDE_CONFIG_DIR`; its `cwd` is the record's workspace root and its MCP
servers the registration's. The crate posts the history, a user's chunks
among them (`Event.userChunk`), before `opened`; the conversation shows a
user's chunk only while replaying, as a prompt.

**Visiting** is `agent-visit [id]`, from the list's row (localleader `o`)
or by id: the core has no buffer-visit hook, and a conversation buffer is
not restored. It shows the conversation of that id when one holds a
buffer; otherwise, when the record has a session id, it makes a
conversation of the record's id and resumes the session in it, loaded once
on the first visit; a load the agent refused is retried by the next visit
in its buffer; a record that never opened is refused
(`Acp/Table/Visit.lean`). Nothing loads a session at a restore or when the
list is shown.

**Tests**: AC1's table of events, the watchdog's verdict, the order, the
name, the restart's keep and the tree in `agents-api-test` (`AgentsApiTest/AgentsApi/Table.lean`),
and the two theorems; the list, the visit and the replayed user's message
in `acp-test`; and on the stepped host (`AcpTest/Linked/Acp/Table.lean`):
the stall on the fake clock, not one millisecond before; the list's order
and a visit's reorder; the table read back after a restart over the
journal's recording fake, two hosts in turn
(`AcpTest/Linked/Support/Restart.lean`), and an agent started after it
minted an id past the kept records'; a session loaded on its first
visit with its history shown, once; a refused load retried. The restart
check's second host restores before any reload, so acp's codec, which its
packages register, meets the cell at the restore, and its `keep` gives
each record's ending. The crate's `session/load` is held in Rust: the
request it sends, the history (a user's chunks among it) posted in order
before `opened`, and an agent with no `loadSession` refused
(`rust/src/session/tests.rs`), and the replay of `load.jsonl` against
`load.events` (`rust/tests/replay.rs`). `agents-api`'s contract holds the
fake and the crate, over the scripted agent (`AcpTest/ScriptedAgent.lean`),
to a load whose first events are the history in order, the user's chunk
first, and to a refused load. No test drives the built editor through a
restart: the real journal and index are the core's to test, and acp's side
of the restart is the stepped check above.

### Starting a session from a package, as built (agents-for-packages phase 2)

A package asks for a session in a given root with a first prompt through
`agents-api` alone (`packages/agents-api/AgentsApi/Start.lean`), never by
importing `acp`.

- **The start request** is data, `AgentsApi.Start`: the workspace root,
  the agent's name (`claude-code`, `AgentsApi.defaultAgent`, unless it
  names another) and the first prompt, optional since
  agent-launcher-and-list phase 1 (none sends nothing). That phase also
  added the user's name for the session (`name`, kept as the record's
  `userName`) and `visit`: true by default, the conversation shown where
  the display rules say for `agent-start`, its cursor at the start of the
  input region; false, its buffer made and nothing shown, the focused view
  and its cursor left where they were. The arguments are the kind's word,
  the root, the agent, the prompt as an optional, the item, the name as
  an optional and `visit` last, read wholly. The port grows by its fields,
  not by a method per question.
- **`AgentsApi.start target request`** runs the implementation's
  `agent-start` (`AgentsApi.startName`) by name, as part of the calling
  command, with the request as its arguments (`Start.toArguments`, the
  kind's word `start` then the fields), and answers whether a command ran.
  With no implementation registered it says `agent-start: no such
  command`. The arguments are built and read within one command, never
  persisted. So a start request is `agent-start` given structured
  arguments, and a typed `agent-start [root]` is never read as one.
- **The root is looked up in the calling buffer's project**, as a typed
  `agent-start <root>` looks it up: the workspace of that project at the
  root (`AgentsApi.startingWorkspace`, shared by the implementation and the
  start fake), taken from the workspaces a session may start in
  (`AgentsApi.startableWorkspaces`: the project's own, at a root, where
  commands can run, each root once, the first workspace at it), the one
  rule the launcher offers its roots by too. A root outside the project,
  or a worktree with no workspace open, is refused.
- **The refusals are `agent-start`'s**, as data, `AgentsApi.StartRefusal`,
  said by one function, `describe`: a buffer with no workspace, no
  workspace of the project at the root, a location where commands cannot
  run, an agent nobody registered, and, for a request alone, a first
  prompt given and blank. A typed `agent-start` says its refusals through the same
  function.
- **The first prompt is sent once the session has opened, never before,
  and once.** In `acp`, the session job carries it in its arguments and
  hands it to the editor thread only in its `agent-opened` post, made once
  the service answered the open; `agent-opened` applies the opening, then
  sends it through `sendPrompt`, the one path of `agent-prompt` and
  `agent-send-input`, so it is shown, recorded in the agent table and
  labelled with its turn by the reply as a typed prompt is. A refused open
  posts no opening, so the prompt is never sent; a loaded session is sent
  none.
- **The start contract** (`AgentsApiTest/Linked/StartContract.lean`) holds
  an implementation to this on the stepped host over the service's fake:
  nothing is asked of the service before the calling command's jobs step,
  then an open in the root and the prompt to that session after it, and
  the prompt the only order; each refusal said in `agent-start`'s words
  with nothing asked and no child started; and no order for a session
  whose child cannot start. Property 7: a request with no prompt opens
  its session and sends no order. Property 8: a request naming the
  session leaves its record with that name (`AgentRecord.name`), which
  the caller reads through the command `contract-session-names`. `agents-api`'s linked test runs it on the
  start fake (`AgentsApiTest/StartFake.lean`), the model, a package that
  registers `agent-start` for a consumer's tests, and `acp`'s on its
  `agent-start`. That `AgentsApi.start` says `agent-start: no such
  command` with no implementation is pinned by `agents-api`'s linked test
  alone (`AgentsApiTest/Linked/AgentsApi/Start.lean`), on a stage with no
  implementation: the contract's stage always holds one.

### A package's item on a session, as built (agents-for-packages phase 3)

A start request may name what the session works on, and the session's
record keeps it, so a package can show and find the sessions of one of its
items.

- **The item is opaque.** `AgentsApi.SessionItem`
  (`packages/agents-api/AgentsApi/Table.lean`) is a reference, such as an
  `rdm:` ref, and a label. Nothing parses, normalises or validates the
  reference: it is only compared, exactly, and stored. The label is only
  shown, whole. A request may name any item; none is refused.
- **In the request**: `Start.item`, none by default
  (`AgentsApi/Start.lean`). Its arguments end with the item as an optional:
  `false`, or `true`, the reference and the label. The arguments are never
  persisted, so the shape before the item needs no reading.
- **In the record**: `AgentRecord.item`. `acp`'s `agent-start` writes it
  when it adds the record, and nothing else changes it: every `Change`,
  `quiet`, `fresh` and `afterRestart` keep it, so it survives a restart.
  The conversation holds a copy (`Conversation.item`), from the request,
  or from the record on a resume; its unscoped store gained the field,
  read as none when missing, at the same version, since it is never kept.
- **The store moved to version 2.** Version 1 had no item. Its `migrate`
  rewrites a version-1 tree as version 2, each record's `item` null
  (`Table.migrateFirst`), as `VersionControl.reviewStore` migrates its
  first version; the restore applies it to the kept index, so a table kept
  by an older build survives the upgrade. The store is now at version 3
  ("A session's record for the list, as built", below), and a version-1
  tree migrates through both steps.
- **Finding the sessions of an item**: `Table.withItem` keeps the records
  whose item's reference equals the one given; a record with no item never
  matches. `AgentsApi.sessionsWithItem` (`AgentsApi/Sessions.lean`) runs it
  over every project's table, since an item may be worked on in any
  project the editor holds, each project's records in table order. An rdm
  detail buffer lists its item's sessions with it.
- **What the user sees**: the listed row gains `, item <label>` after
  `— <agent> in <root>`, and the conversation's header a row
  `item: <label>` after its title's, in no face of its own (`Header.item`;
  `Acp/Conversation/View.lean`). A session with no item looks as it did.
  The item never changes, so the header's row count never changes after
  its first write, and the incremental redraw is unchanged.
- **Nothing crosses to Rust**: the session job's arguments, the service's
  requests and acp's C interface are unchanged.
- **Tests**: the item through the codec and across a restart, kept by
  every `Change`, a hand-written version-1 tree migrated with no item, and
  `withItem`'s exact comparison, in `agents-api-test`
  (`AgentsApiTest/AgentsApi/Table.lean`); the request read back with an
  item and every prefix of it refused (`AgentsApiTest/AgentsApi/Start.lean`).
  The start contract's property 6: a request naming an item leaves exactly
  one session `sessionsWithItem` finds for its reference, with its agent,
  root and label, and none for another; property 1 also finds none for a
  request with no item. The start fake records each session it starts in
  the project's agent table, as an implementation does, so the contract
  holds of it. In `acp-test`, the header's item row byte for byte and the
  listed row, and the conversation's tree with and without the field
  (`AcpTest/Acp/Conversation/View.lean`, `State.lean`). On the stepped
  host (`AcpTest/Linked/Acp/Conversation.lean`, `Table.lean`): a request's
  item in the header and in `agent-list`; across a restart over the
  journal's recording fake, the list's row with the item and
  `sessionsWithItem` finding the session by its reference alone; and a
  resumed session's header showing the item.

### The launcher, as built (agent-launcher-and-list phase 1)

`agent-new` asks for the answers a session needs in one transient and
starts it through the start request
(`docs/design/agent-sessions-and-usage.md`, "Launching").

- **Where it lives.** `packages/acp/Acp/Launcher.lean` is pure: the
  declared transient, the `Scene` its provider reads, `fill`, `provided`
  and `request`. It imports `agents-api` and `transient-api` alone,
  nothing of acp's sessions. The wiring sits in `Acp.setup` beside
  `agent-settings`'s (`Acp/Conversation.lean`): `launcherScene`, which
  reads the scene, `launcherProvider`, and `launch`, the suffixes'
  command, which asks for the session with `AgentsApi.start` alone, never
  through acp's `agent-start` directly, so the launcher is a front end to
  the start request.
- **The rows.** Group `Session`: `a` Agent (`--agent=`, a choice of the
  names registered at `AgentsApi.Agent`, each once, in first-registration
  order), `w` Where (`--where=`, a choice of the roots of the current
  buffer's project's workspaces the editor holds that can run commands,
  each root once, in the editor's order, each labelled by
  `Workspace.label`: `AgentsApi.startableWorkspaces`, the rule
  `agent-start` accepts a root by, so the row offers no root it
  refuses) and `n` Name
  (`--name=`, an option, its placeholder `derived from the title`). Group
  `Start`: `RET` runs `agent-new-start`, `s` runs
  `agent-new-start-background`. `agent-new` has an ex name; its suffixes
  have none.
- **Defaults.** The provider opens the agent and where rows on the
  project's latest session, the record with the largest id in its agent
  table, while those values are still offered; otherwise `claude-code`,
  or the first agent, and the origin buffer's own workspace. The name
  opens unset. `transient-menu`'s remembered values, per project and
  across a restart, beat these; `transient-api`'s fake remembers nothing,
  so the tests over it see the provider's.
- **The request.** Each suffix reads the values it is handed by argument
  (`Chosen.optionValue?`), ignoring any other: an unset agent is the
  default agent, an unset where the origin's own root (or, from a buffer
  with no workspace, the empty root, and `agent-start` refuses that buffer
  with `noWorkspace`'s words), a name trimmed and an empty one none. There is no
  prompt; `RET` asks with `visit` true, `s` with false.
- **Rows added later.** The provider fills infixes by their argument and
  keeps every infix and group it does not know, and the request reads
  only its own arguments, so agent-model-control phase 4 adds its group of
  model, effort and mode rows without changing these. A new worktree and
  its branch row are not built.
- **The name** is kept in the record's `userName`, set once from the
  request when `agent-start` adds the record, as the item is, and a restart
  keeps it. This phase added no `Change` for it and kept the store at
  version 2, a missing field read as none; phase 2 added the rename and
  moved the store to version 3 ("A session's record for the list, as
  built", below). The conversation holds a copy
  (`Conversation.name`, from the request, or from the record on a resume)
  and its header a row `name: <name>` after the title's
  (`Header.name`), in no face of its own; the agents list shows it as the
  session's name.
- **Tests.** In `acp-test` (`AcpTest/Acp/Launcher.lean`): the declared
  transient, what the provider computes of a scene, its fallbacks, the
  request, and a foreign group kept and ignored. In `agents-api-test`:
  the request's new fields through its codec, the record's user's name
  and its version-2 tree without it. The start contract's properties 7
  and 8. On the stepped host over `transient-api`'s fake
  (`AcpTest/Linked/Acp/Launcher.lean`), with two checkouts of one project
  and two agents: what `agent-new` offers and opens on before and after a
  launch; `RET` reaching a probe `agent-start` registered after acp's,
  which keeps the request it is handed, so only a start by name, as
  `AgentsApi.start` runs it, is seen, with the cursor in the input region
  and no order sent; `s` leaving the focused buffer and cursor as they
  were; and a given name in the header and in `agent-list`.

### A session's record for the list, as built (agent-launcher-and-list phase 2)

The agents list (`docs/design/agent-sessions-and-usage.md`, "The agents
list") reads four facts of a session that the record now keeps, all in
`agents-api` (`packages/agents-api/AgentsApi/Table.lean`). None of them
feeds attention, and the record still holds no transcript.

- **The last activity** (`AgentRecord.lastActivity`) is the job clock's
  time of the session's last batch of events: `.heardAt` sets it beside
  `heardAt`, except while a loaded history is replayed, which is no new
  activity. A stop or an end keeps it. `afterRestart` clears it: the job
  clock (`timers::Monotonic` in editor-ffi) begins at each process's first
  read, so a time kept from a dead process compares to nothing on the new
  clock, and an age shown from it would be wrong. Across a restart an age
  needs a wall clock, which the job port does not have:
  rdm:task/agent-activity-wall-clock.
- **The last line** (`AgentRecord.lastLine`) is the first line of the
  agent's last message, trimmed and at most `AgentRecord.lineLimit` (80)
  characters. A reply comes as many chunks, so the record keeps where the
  line stands (`line`, a `MessageLine`: `closed`, `building` or
  `complete`, each with the message's id), never the message's text
  beyond that line: `building` holds the line so far untrimmed, so a
  space at its end still joins the next chunk's text, while `lastLine`
  holds it trimmed after every chunk.
  `AgentRecord.heardChunk` grows the line while a chunk of the same message
  (an id-less chunk continues an id-less message) comes and the line is not
  done; whitespace is skipped while the line is empty, and the line is done
  at the first line break or at the limit. Any other chunk begins a new
  message, whose line becomes the last line (none while it has no text).
  A tool call, a permission request, a turn's end, the session's end, a
  message of the user's and a prompt end the message; usage, the mode,
  the settings, the title and a withdrawn request do not, since they can
  come in the middle of a reply. A user's message never sets the line. A
  replayed history sets it as a live reply does. A stop, `quiet`, `fresh`
  and a restart keep it.
- **A rename** (`Change.renamed name`) sets `userName` to the trimmed name,
  or none when it is blank, so the name is derived from the title again,
  as the launcher's empty name row does. It is not cut at `nameLimit`: a
  user's name is shown whole. No other change alters the name, and a title
  never overwrites it.
- **Archive** (`Change.archived`) sets `archived` only while the record is
  `AgentRecord.archivable`, once its session ended (`ended` is set: after a
  stop, the session's end or a restart); on a running record it is a no-op,
  and `archivable` is public so a command can say why it refused. A session
  that runs again (`.opened`, `.resumed`, `.resuming`) is no longer
  archived, so an archived session is never one that runs. An archived
  record stays in the table, is kept by a restart, and is still visited
  and resumed: `Acp.Table.Visit.decide` does not read the flag. Nothing
  is deleted, and there is no unarchive change yet.
- **The store is at version 3.** `Table.migrateSecond` gives each record of
  a version-2 tree a null last activity, last line and line and `archived`
  false, and a null user's name only when the record holds none, so a
  version-2 user's name is kept; a version-1 tree migrates through
  `migrateFirst` and then `migrateSecond`. A version-3 tree always carries
  `archived` and `line`, and `decode` requires them.
- **Nothing crosses to Rust**: the session job's arguments, the `agents`
  service's requests and replies and acp's C interface are unchanged, and
  no production module of acp changed: `Acp.Table.change` folds any
  `Change`, and the conversation's batches already feed `.heardAt` and the
  events.
- **Not yet built**: the user's commands for rename and archive and the
  list's keys for them (phase 4), and hiding archived rows and the new
  columns (phase 3). A rename does not refresh an open conversation's
  header copy of the name (`Conversation.name`); phase 4 must, since only
  then can a running session be renamed by the user.
- **Tests.** In `agents-api-test` (`AgentsApiTest/AgentsApi/Table.lean`):
  a batch's time as the last activity, kept by a stop, left by a replayed
  batch and cleared by a restart; the last line built from chunks, cut at
  the limit, begun again by a new message and kept by a stop and a
  restart; a rename and a blank one; archive refused while running and
  taken once ended, kept by a restart and cleared by a resume; none of the
  facts changing attention over every row of the attention table; and
  hand-written version-2 trees migrated, with and without a user's name.
  `session_facts_keep_attention` is proved beside the table's other
  theorems (`AgentsApiTest/AgentsApi/Table/Theorems.lean`). In `acp-test`,
  an archived session decided resumed by a visit
  (`AcpTest/Acp/Table/Visit.lean`). On the stepped host
  (`AcpTest/Linked/Acp/Table.lean`), through the check's `test-rename`,
  `test-archive` and `test-facts`: a renamed session not archived while it
  runs, then stopped and archived, keeps its name and stays archived across
  a restart over the journal's recording fake, and the list shows the name.

### The agent's settings, as kept (agent-model-control phase 1)

What the agent advertises about its settings is kept as `agents-api` data:
a list of settings (`AgentsApi.Setting`) in the agent's order, each with
its id, its name, its kind, its current value and the values it offers
with their names. The protocol's types stay inside the crate
(`rust/src/filter.rs`, `settings_of`, the one place they become the
crate's own). `Opened` carries the list from `session/new` or
`session/load`, and each `config_option_update` is posted as the settings
event (`Event.settings`) with the whole new list, which replaces the held
one: a change of model can add, remove or rebuild an option, so an update
is never merged. The conversation keeps the latest list
(`Conversation.settings`, in its store). Phase 2 adds the order that sets
one and the mode line that shows them ("Setting one, and the mode line, as
built", below).

- **The kind** comes from the protocol's category: `model` from `model`,
  `effort` from `thought_level`, `mode` from `mode` (the category, not
  the session's separate `modes` state, which is kept as before). Every
  other category (`model_config`, and `speed`, which the SDK reads as an
  unknown one with its `unstable_speed_config_category` feature off), an
  unknown one and none are `other`, kept in place in the list, so nothing
  has to change to show them later.
- **A select** keeps its current value and its values in the agent's
  order; a grouped one is flattened in order, its group names dropped. **A
  boolean** is kept with the value `true` or `false` and no choices. An
  option of any other type is dropped, having no reading in these terms;
  the SDK already skips a malformed one. Descriptions and `_meta` are
  dropped.

**Claude Code's adapter, 0.114.0** (observed on 2026-12-04 in local runs
through a minimal client, each from a fresh temporary directory, logged
in, the session opening on Opus in mode `auto`: `initialize` and
`session/new`, then either `session/set_config_option` of each listed
model in turn, or one prompt `/model <model>`, which Claude Code runs as a
local command with no model call; what is marked as read is read in the
installed package's source, `session-config-options.js`):

- **The options, in order**: `model` (category `model`), `effort`
  (`thought_level`), `fast`, Fast mode (`speed`), `ultracode`
  (`model_config`), `mode` (`mode`) and `agent`, the main-thread agent
  persona (no category). All are selects for a client that does not offer
  `session.configOptions.boolean`, as ours does not: Fast mode and
  ultracode are then `off`/`on` selects, and booleans only for a client
  that offers it. So they become `model`, `effort`, `other`, `other`,
  `mode` and `other`.
- **Which are present** depends on the model and the user: `effort` only
  for a model that supports effort, with that model's levels (`default`
  first, then from `low` up to `max`); Fast mode and ultracode only for a
  model that supports them; the agent persona only when the user has
  configured an agent of their own. A switch to a model without effort
  support gave a list with no `effort` option, and a switch to a model
  with fewer levels rebuilt the option without the missing ones.
- **How a change is told**: a client's own `session/set_config_option` is
  answered with the whole new list in its response, with no
  `config_option_update` after it, unless the switched-to model cannot
  keep the mode: a switch to Haiku 4.5 in `auto` came as
  `current_mode_update` (`default`), then a `config_option_update`, the
  whole list with the mode changed and the model still the old one, then
  the response with the new list. The adapter sends a
  `config_option_update`, the whole list, when a setting changes another
  way. Observed live, a model switch it makes itself: the prompt
  `/model sonnet` came as `available_commands_update`, then
  `config_option_update` with the model `sonnet`, effort kept at its value
  and levels and Fast mode gone, then `available_commands_update`, a reply
  chunk `Set model to ... for this session only`, the prompt's response
  `end_turn` with zero usage, and after it a `session_info_update` titled
  `/model`; the prompt `/model claude-haiku-4-5-20251001` came as
  `current_mode_update` (`acceptEdits`), a reply chunk saying Auto mode is
  unavailable, then `config_option_update` with no effort, Fast mode or
  ultracode option, before the same closing messages. Read in the source,
  not observed: a change of Fast mode's state and the mode a plan's
  approval sets.

### Setting one, and the mode line, as built (agent-model-control phase 2)

The user sets one of the session's settings with `agent-set-option`, and
the conversation buffer's mode line shows the session's model and effort.
Nothing is sent unless the user orders it; there is no launcher row
(phase 4) and no remembered default.

- **The order's path.** `agents-api`'s `Order.setConfigOption id value`,
  written `setConfigOption`, the id and the value
  (`Request.orderArguments`, `Request.order?`), goes through
  `Acp/Service.lean` to the binding's `setConfigOption`, the FFI table's
  `set_config_option` and the glue's `acp_glue_set_config_option`, to the
  crate's `Order::SetConfigOption`, which sends `session/set_config_option`
  with the session, the option's id and the value as a value id
  (`rust/src/session.rs`). The client offers no
  `session.configOptions.boolean`, so the adapter sends every option as a
  select ("The agent's settings, as kept"), and a setting with no choices
  is not offered.
- **Its reply waits for the agent.** Unlike the other orders, which are
  answered once they are on their way, a set is answered once the agent
  has answered it: the crate posts the response's whole list as the
  settings event, then the order's reply, so the readout follows what the
  agent says, not what was asked (a model switch can clamp or drop
  effort). A JSON-RPC error refuses the order with its message, the
  adapter's `Invalid params: …`, which the conversation says in the echo
  area under the command that sent it, `agent-set-option: refused:
  <words>` (`Settings.refused?`), and the session goes on. A
  flush of the service waits behind a pending set, as behind an `open`.
  When a session's last event is queued, the service refuses every order
  of it still unanswered, `the session ended`: a set the agent never
  answered, or an order the session never read before it ended. The
  contract holds the fake and the crate to it (`AgentsApiTest/Contract.lean`).
- **The completion.** `agent-set-option` (ex name the same, its text split
  at spaces) with no words asks `Setting: ` over the settings that offer
  choices, in the agent's order, each by its id, labelled by its name and
  annotated with its current value's name; with one word, `<setting
  name>: ` over its choices, the current one annotated `current`, whose
  answer goes to `agent-set-option-value <value> <setting>`, with no ex
  name; with two words it sends at once. A choice's id is sent as is, a
  choice's name as its id, and any other text as typed, since the adapter
  takes aliases (`opus`, `sonnet`) its list does not name. It refuses a
  session not yet open, one that offers no settings, a setting not
  offered, more than two words and a blank value; a turn in flight is not
  refused, and the agent decides whether to take a change mid-turn
  (`Acp/Conversation.lean`, `Acp/Conversation/Settings.lean`).
- **The readout** (`Settings.readout`) is the current choice's name of
  the first setting of kind `model`, and of kind `effort`, each the value's
  id when the value is none of the choices; a part is none when the
  session does not offer that kind, and both are once the conversation has
  ended or has no session.
- **The buffer value.** `acp` writes the readout on the conversation's
  buffer as the value `agent-settings` whenever it changes, and `.null`
  when it is empty, so a resumed buffer before its load and an ended
  session show nothing, as `lsp` writes `lsp-session`.
- **The segment `agent-settings`**, registered by `acp` as data
  (`defineSegment`), reads that value: the model's name, then `<effort>
  effort`, each in `mode-line.secondary` (`Large`, `High effort`), so a
  bare level is not ambiguous on the row; a missing part gives no field.
  The core's default listing names it on the right, after
  `language-server` and before `major-mode` (`ModeLine.Order.standard`); a
  set without `acp` resolves the listing without it and says nothing, as
  for `lsp`'s segments.
- **The segment `agent-waiting`** (agent-launcher-and-list phase 5,
  `Acp.Table.waitingSegment`), registered by `acp` beside it and named by
  the core's default listing just before it: `<n> waiting` in
  `mode-line.secondary`, the number of sessions of every project waiting
  on the user other than the window's own, from the buffer value
  `agent-waiting` (`.nat n`) that acp keeps on each agent REPL buffer
  (`Acp.Table.showWaiting`: on every table change, each change of a mirror
  and once a started chat's mirror is saved, written only when it
  differs). No field at 0 or with no value, so a buffer that is no agent
  conversation draws nothing. It is plain text; the chat's `w` visits the
  first of those sessions.
- **The interface bump.** The FFI table changed shape, so acp's interface
  is 2, in `package! { interface 2; … }` and the glue's `ACP_INTERFACE`
  together: an installed older library is refused with the core's words,
  and `mise run install` again fixes it.

### The settings transient, as built (agent-model-control phase 3)

The conversation's localleader `o` opens the transient `agent-settings`,
which sets the session's model, effort and mode in one menu. `acp` defines
it with `TransientApi.define` and a provider, requiring the interface
package `transient-api`; it has no menu code of its own: the transient
implementation draws it and takes its keys
(`Acp/Conversation/SettingsMenu.lean`, `Acp/Conversation.lean`).

- **The rows**, computed by the provider when the menu opens from the
  conversation of the origin's buffer: the model (`m`, `--model=`), the
  effort (`e`, `--effort=`) and the mode (`M`, `--mode=`), in that order,
  each a choice. The model and the effort are the first setting of their
  kind that offers choices. The mode is the setting of kind `mode` when
  the agent offers one, as Claude Code's adapter does, and otherwise the
  session's own modes, the current one the mode the session reports. A
  kind the session does not offer has no row; a setting of kind `other`,
  or one that is on or off, never has one. A conversation that has ended,
  or whose session is not open, keeps no row, and the menu opens with its
  suffix alone, which says why when run.
- **What a row shows.** Its description is the setting's name (`Mode` for
  the modes), its candidates the choices' ids in the agent's order,
  labelled by their names, and it opens on the current value, so the
  menu shows the current value's name (`Large`, `High`, `Auto`). Its
  placeholder is that name too, so a row cycled back to unset, which
  leaves the setting alone, still says what the session is on. A current
  value none of the choices names leaves the row unset, its id the
  placeholder.
- **How a row is picked.** The model is read with completion, the mode
  cycles, and the effort leaves it to the implementation's threshold.
- **The effort follows the model.** The agent offers the current model's
  effort levels, so while the model row differs from the session's model
  the effort row is drawn inactive and not handed to the suffix: a data
  condition on the model row (`equals <current model>`, unmet
  `inactive`). One run never sends a model with an effort level of the
  old model's list; a model and then an effort go out in two runs.
- **What the menu opened with.** When it computes the rows the provider
  also keeps, by the conversation's number, each row's argument and the
  value it opens on, the session's value then
  (`SettingsMenu.Opening`, in an unscoped store of acp's,
  `openingStore`); the suffix reads it and drops it. The drawn menu never
  updates while it is open, and the agent may change a setting meanwhile
  (leaving plan mode mid-turn, say), so the session's value when the
  suffix runs cannot tell a row the user left alone from one they changed:
  the value the row opened with can. The provider has no refresh, so
  nothing recomputes the menu; a `transient-recompute` run by hand would
  record the values anew while the rows keep what was chosen.
- **The suffix `agent-settings-apply`** (`s`) reads each row's value from
  its call with `transient-api`'s `Chosen.optionValue?` and sends one order
  a row whose value differs from the value the row opened with, in row
  order: `setConfigOption` of the setting, or `setMode` for a mode row of
  the session's own modes, each through its own `agent-send`. A row unset,
  or not applying, sends nothing, and so does one handed the value it
  opened with, even when the agent moved the setting since, and one handed
  the session's current value, which there is no need to send. With no
  opening kept the session's current value stands in. With no row changed
  it says `agent-settings-apply: nothing changed` and sends nothing. It refuses a buffer that is no
  conversation's, an ended conversation, a session not open yet and one
  that offers no settings. Two orders of one run are two jobs on the
  pool, so the order they reach the agent in is not fixed.
- **The replies** come back as `agent-set-option`'s do: the agent's new
  list arrives as the settings event, which the buffer value
  `agent-settings` and the mode line follow. Each `agent-send` carries the
  name of the command that sent it, so a refused set of a setting, or of
  the mode, is said under that name, `agent-settings-apply: refused:
  <words>`.
- **Neither has an ex name.** The localleader binding is the way in, and
  `agent-set-option` stays the typed path.
- **A gap in the transient runtime.** `transient-menu` opens a transient
  on the values its suffix last ran with in the project, then on its saved
  default, and only then on the provider's initial values. So in the real
  menu, once `agent-settings-apply` has run in a project, the next opening
  in any conversation of it shows those remembered values rather than the
  session's. The value a row opened with is the session's, which the
  provider keeps, not the remembered one, and the suffix sends nothing for
  the session's current value, so a remembered value the session already
  has sends nothing, and one it has not is shown in its row before the
  user runs the suffix, and sent then as a change. Letting a transient opt out of remembered values is
  `transient-opt-out-of-remembered-values`, a task of the transient
  runtime; the checks of this menu run over `transient-api`'s fake, which
  remembers nothing.

### acp as a REPL backend, as built (repl-mode phase 5)

acp registers a REPL backend (`ReplApi.Backend`, [repl.md](repl.md)) for
each agent it registers, so a REPL buffer runs an agent's session
(`packages/acp/Acp/Repl.lean` and `Acp/Repl/`). Every decision is pure and
pinned by `acp`'s `lake test`; the jobs, commands and service are wiring.

- **The backend** (`Acp.Repl.backend <agent>`, public, so config can
  register one for an agent of its own): named after its agent
  (`claude-code`), its input Markdown, its sessions started in a workspace,
  no minor mode (phase 6 adds the agent's), no completion triggers. It
  carries only the agent's name, resolved at each open
  (`AgentsApi.Agent.named`), so config's agent of that name is the one
  run. Slash-command completion waits on agent-slash-commands phase 1,
  since the agents port carries no command list: a query completes none.
- **A package's Lean service holds the sessions.** The REPL's session job
  (`next`), its order jobs and acp's pump share each session's state
  through the service `acp-repl` (`Acp/Repl/Service.lean`), which acp
  brings written in Lean (`Package.leanServices`;
  [packages.md](packages.md), "Behind a port, so it stays replaceable").
  Its state (`Acp/Repl/State.lean`) holds each session's conversation, the
  same store the chat keeps (`Acp.Conversation`), the ids it has sent, the
  turn, the queue of events not yet taken, the renders owed and the waits
  parked on it; each request is one pure transition, made atomically
  ([concurrency.md](concurrency.md), "A package's Lean service is shared
  state behind one reference"). A cancel withdraws the wait it names and
  keeps the session, the path repl's close takes when it orders a stop
  and cancels its session job parked in `next`. A withdrawn
  `awaitOpened` is the one exception: repl's close of a buffer whose
  session is still starting cancels the start, so nobody holds the
  session, and the service abandons it, ended as a stop ends it; the
  pump's report that it opened, or its next batch, is then refused, and
  the pump ends with the agent's child. It runs the job port's
  package contract (`JobContract.PackageStepped.madeRig`).
- **The operations.** `start` mints a session (`create`), posts
  `acp-repl-open <n> <agent> <root> [resume]`, whose command resolves the
  agent and starts the pump, and waits (`awaitOpened`) until the pump
  reports it open, `Started` with the agent's session id, or refused, a
  refused load of a resume `cannotResume`. `next` is the service's long
  poll. An input is recorded at the service (`prompted`, the chat's
  `Conversation.prompted`), sent to the agents session, and the reply told
  back (`sent`, or `promptRefused`, which refuses the order). An
  interrupt sends the agent's `cancel` only with a turn in flight, and the
  turn ends `interrupted` from the agent's `cancelled`. A stop is told to
  the service, which queues the end, `stopped`, after the turn in flight's
  end, `interrupted`, wakes a parked `next` and refuses later requests
  `ended`, answering the tickets still pending; then `acp-repl-stop <n>
  [ticket…]` cancels the pump, which ends the child as `agent-stop` does,
  and audits those tickets `closed`.
- **The pump** (`acp-repl-session`, keyed `acp-repl-session <n>`,
  registered over `AgentsApi.ConversationView`), one job a session, owns
  the agent's child ([concurrency.md](concurrency.md), "A long-lived job
  owns a handed-over child"): it opens or loads the session through
  `AgentsApi.Job`, tells the service, then applies each agents batch
  (`apply`), whose reply is the renders it owes, draws them with the chosen
  view and hands them back (`rendered`). It posts to the editor only a
  batch the policy or the audit log reads (below). The agent's end, or a
  refused `next`, ends the session `failed`.
- **The policy and the audit log are the chat's.** A session is minted
  with its agent's name and its workspace's root, so its requests name
  them as the chat's do. An apply whose batch holds a permission request,
  a withdrawal or the session's end answers, beside the renders owed, the
  batch's permit (`Acp/Repl/Permit.lean`): the conversation after the
  batch, kept to its number, agent, workspace, session id, end and
  pending requests, with the batch. The pump posts it,
  `acp-repl-events <n> <permit>`, and the command hands it to
  `Acp.Permissions.settle`, the one function the chat's `agent-events`
  calls: the policy chosen at `AgentsApi.PermissionPolicy` decides each
  request the batch leaves pending, once, and the batch's records are
  audited, the session named `repl=<n>` ("Permissions, as built", "REPL
  sessions share the policy and the log"). An answer the policy chose is
  sent by `acp-repl-answer` with the origin `policy`. A stop or the pump's
  lost session answers the tickets still pending, settled closed at the
  service, which `acp-repl-stop` or the pump's end audits `closed`; a
  session the agent's end already ended answers none, since its batch's
  permit closed them.
- **The items** (`Acp/Repl/Map.lean`). A conversation's turn ordinal at an
  item is the number of prompts and replayed user's messages at or before
  it. A message is `<t>/message/<agent message id>` (`#<index>` with no
  id), a Markdown output item, added then appended, or replaced when its
  text was not extended; a replayed user's message `<t>/user/<id>`, a
  Markdown input item; a tool call `call/<call id>`, `replayed/call/<id>`
  before the first prompt, so a live call never updates a replayed one
  while a background call's late update still reaches it; a permission
  request `permission/<ticket>`. A call's item id has one owner, its
  encoder `callItemId` and decoder `callIdOf?` beside `itemId?`, which the
  chat's keys read a row's call back with (`Acp.Repl.callAt`). A prompt
  is the REPL's own input and a note the chat's own line, so neither is
  sent. Add, append or replace is decided as an event is queued, from the
  ids sent.
- **Renders owed, head of line.** A tool call or a permission request is a
  note item of rich text the chosen view draws (`Acp/Repl/Render.lean`:
  `toolCall` with its fold, location span and output cut at the view's
  line count, against the session's root; `permission` with its state).
  The service queues a render owed at its place, and holds every event
  behind it until the job that made the change hands it back, so the
  REPL's order is the conversation's. Each render owed carries its own
  snapshot, so a late render is never stale. A stop sends a render still
  owed as its plain summary.
- **Turns.** A turn starts once per input, at whichever comes first: the
  send's reply, or the first change after the input was handed over (the
  pump may apply the turn's first batch before the order job hears its
  reply). An item's change between turns, a late update of a call, waits
  until the next turn starts, so no item event is outside a turn after the
  first. A turn's end is `end_turn` completed, `cancelled` interrupted,
  and any other stop reason failed with it.
- **The status.** An apply that changes the session's title, usage
  (`<used> of <size>[, <amount> <currency>]`, the wording of the chat's
  header, one function both call: `Acp.Conversation.usageWords`), mode
  (its name), model or effort queues one status of the fields that
  changed.
- **The answer.** A permission item's option spans run
  `agent-answer <ticket> <option-id> <n>`: the view's span, retargeted to
  name REPL session `n` (`Render.retarget`), since the calling buffer is no
  conversation's. With that third argument, `agent-answer` starts
  `acp-repl-answer`, which checks the ticket is pending at the service,
  sends the answer to the agents session, audits its reply `answered` or
  `refused` by its origin (`by=user` here), and hands back the answered
  form; a refusal is said under `agent-answer`. The reply is audited as
  soon as it comes, by the command `acp-repl-sent`, which the job posts
  before it reports the answer at the service, so two answers of one
  request, the policy's and the user's or two of the user's, are audited
  in the order the agent took them, the one taken `answered` before the
  other `refused`, as the chat's are. The two-argument form is the
  chat's, unchanged.
- **Resume in a REPL buffer** waits for repl's own route (phase 6); a
  backend whose `start` names the resume, registered by config, runs
  acp's load path end to end (the fixture `repl-resume`).

Pinned by `AcpTest.replMapChecks`, `replStateChecks` (every scripted
sequence of the agents fake accepted by `repl-api`'s protocol model),
`replPermitChecks`, `replRenderChecks`, `replServiceChecks` (the package
contract), `claudeCodeChecks` (the registration), the linked `replChecks`
(repl-api's contract through the backend on a stepped stage, a tool call
item's fold over the whole call, folded, as added and as replaced, a
reply streamed in two chunks one Markdown item that the core's rendered
view renders, on a stage that parses the core's Markdown fixtures, the
answer, the interrupt, a start cancelled while the session opens, the policy
and the audit log: the records of a request answered from its item and of
one closed by the stop, and a configured policy's answer, and the answer's
refusals: at the session, by the agents session, and of its report after
a stop) and the fixtures `packages/acp/tests/headless/repl-*`, whose
fixture harness registers no Markdown grammar, so a Markdown item there is
drawn as its source.

### The chat on the REPL, as built (repl-mode phase 6)

Since repl-mode phase 6 an agent's chat is a REPL buffer on acp's backend
([repl.md](repl.md), "The open request and the chat"): `agent-start`, the
launcher's `RET` and `s`, a package's `AgentsApi.start` and `agent-visit`'s
resume each ask the REPL to open one, and no command reaches the old
conversation buffer, whose code stays, unused, until phase 7. What the
sections above say of the buffer itself (its header, its input region,
its history, its scroll, its rows) is now the REPL's; what they say of the
session, the table, the permissions and the settings still holds, over a
mirror.

- **The open** (`Acp/Conversation.lean`, `startCommand`): `agent-start`
  mints the agent table's record's id, then asks `ReplApi.open` for a
  buffer named `*agent: <agent> <workspace>*` (the REPL makes the name
  free) on the backend named after the agent when one is registered, else
  `claude-code`'s, in the workspace at the root, tagged with the record
  (`Acp.Repl.Tag`, `<record> <agent>`), its first prompt the request's
  `input` and its `visit` the request's. The REPL always makes a new
  buffer and a new session, so two starts in one workspace are two
  chats. The open answers with the buffer it made (`openRepl`), and only
  then does `agent-start` add the record (its item and user name) and save
  its conversation, noted `starting <agent> in <root>`, shown in that
  buffer and marked a REPL buffer's mirror (`chat`). A refused open, say a
  set with no REPL (`repl-open: no such command`), is said under
  `agent-start` in the REPL's words and leaves no record and no mirror;
  the launcher's suffixes and a package's start, which run `agent-start`,
  do the same. With the mirror marked at once, the commands find the
  conversation in its buffer before its session is open, and act as the
  REPL's aliases there: every
  command dispatches on that mark, never on the session's link, which
  comes later, when the backend's start posts `acp-repl-open`. In that
  window `agent-stop` ends the conversation `session stopped` at once,
  and the open then keeps it ended and stops the session it names
  (`acp-repl-halt`) instead of running it (`Acp.Repl.relink`); an open
  naming a buffer that has closed links and makes no mirror and stops its
  session too; and a pump whose report that it opened is refused (its
  start was cancelled) ends a mirror still live.
- **The tag** (`Acp/Repl/Chat.lean`): the backend's `start` runs the tag's
  agent when tagged, its own otherwise, and hands the tag and the buffer
  to `acp-repl-open`, whose command links the record's conversation to the
  service's session `n` and the buffer (`Acp.Repl.link`). An untagged
  start, a typed `:repl claude-code`, mints a record of its own for the
  workspace at its root, so every session is in the agent table. A
  restart, tagged the same, relinks the same record; an untagged one,
  whose start names the same buffer, relinks the conversation already
  shown in that buffer, so a buffer has one conversation and one record
  however often it restarts (`untaggedRestartChecks`).
- **The mirror** (`Acp/Chat.lean`): each REPL session has one entry in the
  conversation store, its `number` the record's, its `buffer` the REPL's,
  its `repl` the service's session, fed in order by posts from the
  backend's jobs: `acp-repl-opened <n> <loaded> <opened>` (the pump, once
  open), `acp-repl-events <n> <time> <batch> [permit]` (every batch, then
  its permit to the policy and the audit log, as in phase 5),
  `acp-repl-prompted <n> <text> [turn | refusal]` (an input's reply) and
  `acp-repl-ended <n> <how>` (the pump's end or loss, a refused open or
  load, and the stop); an answer the agent took marks the request
  answered (`acp-repl-sent`). Each is a pure step of `Acp.Repl`
  (`onOpened`, `onEvents`, `onPrompted`, `onAnswered`, `onEnded`) that
  gives the mirror and the agent table's changes. The store's `update` no
  longer redraws a buffer: it saves, writes the settings' readout and
  redraws the queues and the lists. The table, the list, the queue, the
  visit's decision, the settings transient, `agent-set-option` and the
  mode line read the mirror as they read the conversation.
- **The commands** in a REPL buffer find their mirror first and say
  `<name>: <buffer> is not a conversation buffer` without one.
  `agent-prompt <text>` runs `repl-send <text>` (so a prompt mid-turn is
  queued, never refused), `agent-send-input` `repl-send`, `agent-cancel`
  `repl-interrupt`, `agent-previous-prompt`/`agent-next-prompt` the REPL's
  history keys and `agent-next-turn`/`agent-previous-turn` its turn keys;
  their refusals are the REPL's, in its words. `agent-activate` follows a
  tool call on its row and runs `repl-activate` anywhere else.
  `agent-follow-call` and the code commands read the REPL buffer's folds
  (`ReplApi.FoldKey.parse?`, `Acp.Repl.callAt`, `codeBlocks`).
  `agent-show-output` starts `acp-repl-show-output`, which asks the
  service to show a call whole (`Request.showWhole`) and hands back the
  redrawn call. `agent-answer` and the queue's answers go through
  `Acp.Repl.answer`, its refusal said in the echo area. `agent-stop`
  starts `acp-repl-halt`, the backend's own stop: the session ends
  `session stopped` and the buffer stays. The settings commands are
  unchanged over the mirror.
- **The minor mode `agent-chat`** (`Acp/Repl/Keys.lean`), named in the
  backend's registration, gives the chat's buffers their agent-only keys;
  [repl.md](repl.md), "The agent chat's minor mode", lists them and the
  keys left free.
- **Closing** the chat's buffer: the REPL orders the stop, which ends the
  pump and the agent's child and audits the stop's tickets `closed`.
  acp's closing hook only drops the mirror and records the session
  stopped, `buffer closed`; it closes no ticket and cancels no job, so
  nothing is audited twice.
- **Resume**: `agent-visit` of a record not running asks `ReplApi.open`
  with the session's id, the record's tag and opener `agent-visit`, always
  a new buffer, in which the agent's history is replayed before any turn;
  once the open answers with the buffer it saves a fresh mirror shown in
  it and marks the record resuming. A refused open is said under
  `agent-visit` and leaves no mirror and the record as it was; a refused
  load is the mirror's end, and the next visit tries again in a new
  buffer. A record whose agent config no longer defines (renamed or
  removed) is resumed the same way, and the pump refuses it, `no such
  agent`, which ends the mirror and the record with those words.
- **No header yet**: the REPL draws none, so the title, the usage and the
  mode are the REPL's status fields, the model and the effort stay on the
  mode line, and the item's label and the name are in the agents list and
  the buffer's name (rdm:task/repl-status-header).

Pinned by the pure `replChatChecks` (the tag and the mirror's steps) and
`replKeysChecks` (the mode and the folds' code blocks and calls), the
registration in `claudeCodeChecks`, and the linked checks over
`repl-api`'s open fake (`ReplApiTest.OpenFake`, which takes open
requests and draws nothing): the conversation's, the table's, the
permissions' and the launcher's checks ported to it, `chatKeyChecks`
(the keys, and the refusals of `agent-follow-call` and the code keys and a
folded block's reveal, in a REPL buffer), `aliasChecks` (each alias runs exactly the REPL command D11 names, as the
open fake keeps each run), `openerChecks` and `oldBufferUnreachedChecks`
(`AcpTest/Linked/Acp/Chat.lean`); and on the real REPL by the fixtures
`conversation`, `chat-vim`, `chat-queue` and `chat-resume`
(`packages/acp/tests/headless/`).

### Upgrading the SDK

The SDK is pinned exactly (`agent-client-protocol = "=5.5.1"`, which pins
its schema at `=1.21.2`), and only `acp-service` may depend on it
(`deny.toml`). To upgrade: bump the pin, run `cargo test -p acp-service`,
and treat any change to a `tests/fixtures/*.events` file, or a failed
replay, as a change of wire shape to review. A bump that changes the SDK's
tree changes acp's allow list, `packages/acp/rust/deny.toml`, in the same
commit, listed again from `cargo tree -p acp-service -e normal,build,dev
--prefix none --target all`: `mise run deny` refuses a crate of acp's graph
that the list does not name.

The replay fixtures are hand-written and synthetic: the repository is
public, and no recorded transcript is committed, verbatim or scrubbed
(owner decision, 2026-11-26). They reproduce the shapes of the adapter
0.110.0, as a local recording kept out of the repository showed them, and
of the schema for what that recording lacks (a cancel,
`current_mode_update`), with placeholder values only
(`rust/tests/fixtures/README.md`).

- **What they catch**: a change in how the SDK reads or writes the shapes
  they hold: a renamed or newly required field, an unknown field or
  method refused (`name`, `_meta`, the auth notifications), a changed id
  or outcome encoding, or a change in what our client sends.
- **`load.jsonl`** (phase 7) holds a `session/load` of `sess-0001`: the
  history the agent replays as `session/update` notifications before its
  answer (a user's chunk, a reply chunk, a completed tool call and the
  title), which the client posts before `opened`. The spike never ran a
  load, so its shapes are the schema's, not a recording's.
- **`settings.jsonl`, `settings-load.jsonl` and `no-effort.jsonl`**
  (agent-model-control phase 1) hold the adapter's settings in the shapes
  of 0.114.0, with placeholder models: a new session's whole ordered
  `configOptions` and the `config_option_update` a `/model` prompt brings,
  in the order and shape the live adapter sent them: the model switched,
  effort kept and Fast mode gone; the same opening as a
  `session/load`; and an opening on a model without effort, whose list has
  no effort option ("The agent's settings, as kept").
- **`set-option.jsonl`** (agent-model-control phase 2) holds a client's
  own `session/set_config_option` answered with the whole new list, in the
  shape phase 1 observed, and one answered with the JSON-RPC error
  `-32602`, whose shape is read in the adapter's source
  (`selectSessionConfigOption`) and in JSON-RPC, not observed: the
  settings event and the order's refusal ("Setting one, and the mode line,
  as built").
- **What they do not catch**: a change in what the adapter sends. They are
  frozen at the adapter's shapes of 0.110.0 and, being hand-written, can be
  wrong where their author misread a shape. A new update kind, a renamed
  adapter field or a new auth flow goes unnoticed until someone runs the
  real adapter. When the SDK or the adapter changes, compare a fresh local
  recording, kept out of the repository, with the fixtures' shapes by
  hand, and update the fixtures with placeholder values only. Phase 5's
  dogfooding is the first run against the live adapter.

### What ACP does not cover

| Gap | How it is filled |
|---|---|
| No interactive terminal (its terminal methods run commands; no input or resize were found in the documented set) | The terminal front end |
| Features lag the agent's own UI | Use the terminal for what the adapter lacks; advertise only what the agent reports |
| The agent's shell hooks do not run; MCP config is not auto-discovered | Status from session updates for ACP sessions; a local typed listener for hook callbacks from terminal sessions; pass MCP servers explicitly |
| Work that outlives a turn is invisible | The activity axis below has an explicit "unknown"; a stall timeout |
| Sessions are tied to the client process; no standard remote transport | Persist agent records and reattach with session resume; a detached supervisor process is a later option. For remote agents see below |
| No worktrees, checkpoints or provenance | Version control in Lean; per-edit origin from the tool call's diff, in later work (not rdm:roadmap/acp-agents) |

Diffs arrive as old and new text, not as hunks, so the editor computes
hunks itself and reconciles them with the buffer, since the agent may
already have written the file. Under Claude Code's adapter the text is
whole only in the update after the tool ran; before it, and in the
permission request, it is only the edit's own strings ("The ACP spike",
below).

### The ACP spike (2026-11-23)

A time-boxed spike checked the SDK, the stream hand-off and what Claude
Code's adapter sends. Its code and the scrubbed transcripts are on the
spike's branch under `spike/` (not landed). The transcripts were to seed
the client's fixture tests; the owner decided on 2026-11-26 that no
recorded transcript is committed, so the fixtures are hand-written
("Upgrading the SDK"). Each fact says how it is known.

**The SDK** (read in the source of 5.5.1 and on crates.io; the stream point
proved by running code):

| | |
|---|---|
| Crates | `agent-client-protocol` 5.5.1 (2026-11-21), the connection, from github.com/agentclientprotocol/rust-sdk; it pins the wire types, `agent-client-protocol-schema`, exactly (`=1.21.2`) and re-exports them as `agent_client_protocol::v1::schema`, which is how they are to be named. Its `-derive` crate comes with it; `-rmcp`, `-conductor`, `-http` and others are separate and not needed |
| Licence | Apache-2.0 for the three crates it pulls in; the rest of its normal tree is MIT, Apache-2.0, Zlib, Unlicense OR MIT and Unicode-3.0. All are compatible with the editor's GPL-3.0-or-later. `deny.toml` checks bans only: checking licences waits on the owner's call on MPL-2.0 (`nucleo-matcher`, already in the tree), so acp-agents phase 4 checked the SDK's licences by hand and filed a task. Advisories, run by hand once then (`cargo deny check advisories`, which needs the network, so no gate step): none in the SDK's tree; the one finding, RUSTSEC-2026-0192 (`ttf-parser` unmaintained), comes through winit |
| Edition, MSRV | 2024, `rust-version = 1.88.0` |
| Runtime | None. No default features; tokio is a dev-dependency only. The connection is one future the caller polls (`futures::executor::block_on` on a plain thread in the spike); its tasks run inside that future. Everything is `Send`; no `spawn_local`, no `LocalSet` |
| Streams it did not open | Yes. `connect_with` takes any transport: `ByteStreams` over futures-io `AsyncRead`/`AsyncWrite`, `Lines` over a `Sink<String>` and a `Stream` of lines, or a channel of frames. The spike fed `Lines` from a plain thread doing blocking reads, as a consumer pulling a handed-over child would, and wrote through another plain thread |
| Incoming requests | Typed handlers registered on the builder (`on_receive_request` for `RequestPermissionRequest`, `ReadTextFileRequest`, `WriteTextFileRequest`, `CreateTerminalRequest` and the rest; `on_receive_notification` for `SessionNotification`). **A handler holds the dispatch loop until it returns**, so it must not await Lean's answer: it parks the request's `Responder` (`Send + 'static`, answered synchronously) under a ticket, posts a plain event and returns; the answer comes later from any thread. The spike answered a permission request so, from another thread, while the prompt was pending, then cancelled the turn and saw `stopReason: "cancelled"`. A dropped `Responder` answers with an error |
| Defaults to note | Request ids on the wire are UUID strings. The client's capabilities default to no fs and no terminal; they must be set to be offered |
| Protocol | Version 1. Version 2 is a draft behind `unstable_protocol_v2`; about thirteen more `unstable_*` flags exist |
| API churn | High. 0.8 to 0.15 broke between December 2025 and June 2026 (0.11 a new design); then 1.0.0 (2026-06-24), 2.0.0 (07-23), 3.0.0 (10-06) and 5.0.0 (11-02), with no 4. Minors come every few days. Semver is promised for the stable API from now on; the `unstable_*` API and the schema pin may move in a minor |

So the SDK fits design C: no runtime to host, any stream, and every
callback can become a parked request and a plain event. **The stream
hand-off** the spike proved is now built (acp-agents phase 2):
[rust-library.md](rust-library.md), "Handing a streaming child to a
package's crate, as built". The cost is the
churn: pin it exactly in the root lock, keep its types inside the crate
behind the `agents-api` port, and expect a major upgrade every few months.

**Claude Code's adapter** (observed: two short runs on this machine, one
prompt each, from a fresh temporary directory, through a minimal client
script; the rest read in the installed package's source):

- **Package**: `@agentclientprotocol/claude-agent-acp` 0.110.0
  (Apache-2.0, github.com/agentclientprotocol/claude-agent-acp); the old
  `@zed-industries/claude-code-acp` and `@zed-industries/claude-agent-acp`
  are deprecated renames. It is the binary `claude-agent-acp` (`node
  dist/index.js`, no arguments), newline-delimited JSON-RPC on standard
  input and output, logs on standard error. It wraps
  `@anthropic-ai/claude-agent-sdk` 0.3.330 and starts that SDK's own
  bundled CLI, not the `claude` on the `PATH`. It reuses the local Claude
  Code login with no setup. `CLAUDE_AGENT_ACP_PROTOCOL`, `CLAUDE_CONFIG_DIR`
  and `CLAUDE_CODE_EXECUTABLE` among others change it.
- **`initialize`**: `protocolVersion: 1`; `agentCapabilities` with
  `loadSession`, `promptCapabilities` (`image`, `embeddedContext`),
  `mcpCapabilities` (`http`, `sse`, `acp`), `sessionCapabilities`
  (`list`, `resume`, `fork`, `close`, `delete`, `title` and more), and
  `_meta`; `agentInfo`; `authMethods: []` for a client that offers no
  terminal auth.
- **`session/new`** answers `sessionId` (a UUID), `modes` (`default`,
  `acceptEdits`, `plan`, `auto`, `bypassPermissions`) and `configOptions`
  (selects: `model`, `effort`, `fast`, `mode`, `agent` and others); no
  top-level `models`. **The session's mode is the user's own Claude
  settings'** (`auto` here), so a session may never ask permission at all;
  `session/set_mode` with `default` was accepted and made it ask.
- **Messages seen.** Client to agent: `initialize`, `session/new`,
  `session/set_mode`, `session/prompt`, and the permission answer. Agent
  to client: the responses, `session/update`, one
  `session/request_permission`, and two notifications outside the
  protocol, `auth/status_update` and `_auth/status_update`, three each a
  run, carrying the account's email, plan and organisation (scrubbed). The
  `sessionUpdate` kinds: `agent_message_chunk` (`content: {type: "text",
  text}`, `messageId`), `tool_call`, `tool_call_update`, `usage_update`
  (`used`, `size`, `cost: {amount, currency}`), `available_commands_update`,
  `session_info_update` (`title`, `updatedAt`) and `config_option_update`.
  No `plan`, `agent_thought_chunk` or `current_mode_update` in these runs.
- **Tool calls** open empty (`tool_call` with `toolCallId`, `title`,
  `kind` `read` or `edit`, `status: "pending"`, `rawInput: {}`, empty
  `content` and `locations`) and are filled in by **incremental**
  `tool_call_update`s that send only the fields that changed: `rawInput`
  in growing versions, then `title` and `locations` (`[{path, line?}]`),
  then the result, `status: "completed"` with `rawOutput` and `content`.
  Much rides in `_meta.claudeCode` (the CLI's tool name, and its tool
  response: for an edit the whole original file and a structured patch).
  The client must merge updates into a tool call, and replace a diff, never
  append to it.
- **The permission request** (observed once): `{sessionId, toolCall:
  {toolCallId, title: "Edit notes.txt", kind: "edit", status, rawInput,
  content: [{type: "diff", path, oldText, newText}], locations: [{path}],
  name}, options}`, with options `allow-once` ("Yes", `allow_once`),
  `allow-with-updates` ("Yes, allow all edits during this session",
  `allow_always`) and `reject` ("No", `reject_once`). `name` is outside the
  schema. The diff in it is the edit's own strings, not the file. The
  adapter's source builds the options per tool and input, and can also
  offer `allow-skill-*` and `exit-plan-*` ids; it never offers
  `reject_always`; a cancel answers pending requests as denied. So
  "the options are the agent's, per request" holds.
- **Diffs**: `content: [{type: "diff", path, oldText, newText}]`. Before
  the tool runs (an update with partial input, and the permission request)
  the texts are only the replaced and replacing strings; after it, the
  whole file before and after, its last line feed trimmed.
- **Files**: the client offered `fs/readTextFile` and `fs/writeTextFile`,
  and **the agent used neither**: the CLI read and edited the file itself
  in both runs, after permission in the second. Serving reads from buffers
  and routing writes through the edit log (planned for acp-agents before the spike, now later work) cannot
  rest on the fs methods with this agent; edits are external changes,
  attributed from the tool call's diff.
- **Sizes and rate**: 36 messages, 70,624 bytes in 7.3 s for the first
  run; 43 in 8.3 s for the second. The largest message was an
  `available_commands_update`, 27,490 bytes (the user's skills and
  commands); `session/new`'s answer about 5 kB; a whole-file edit update
  1.1 kB for a three-line file. The peak, agent to client, was 12 messages
  in a second and 7 in 100 ms. Both replies were one sentence, so this
  says nothing yet about a long streamed reply.
- **The user's environment leaks in**: mode, model, skills, commands and
  subagents all come from the user's Claude settings, unless the client
  passes its own (`CLAUDE_CONFIG_DIR`, `session/set_mode`,
  `session/set_config_option`). The owner decided on 2026-11-23 that the
  editor uses the host's Claude settings as they are, and amended it on
  2026-12-03 (agent-model-control): the editor sends no setting of its
  own, no session mode, no `CLAUDE_CONFIG_DIR`, and no
  `session/set_config_option` unless the user orders it, exactly as
  `setMode` goes out only on a caller's order. A session starts on the
  host's Claude settings unless the user picks something, and a choice is
  that session's alone. A session whose settings resolve permissions
  itself may never ask; the queue tolerates that ("Permissions").

### Remote agents and sandboxes

Checked on 2026-11-11 from the ACP documentation and web search. The
status of the transport proposal and of the hosted products rests on weak
or missing sources, as marked. Remote transports are outside
rdm:roadmap/acp-agents: later work.

ACP's only stable transport is stdio. An agent running somewhere else
reaches the editor in one of three ways:

| Route | Status | For the editor |
|---|---|---|
| A tunnelled stdio: the agent launched through `ssh`, `docker exec`, `kubectl exec` or a sandbox provider's command | Works now | A different launch command to the process service; nothing else changes |
| ACP's remote transport (Streamable HTTP and WebSocket on one endpoint) | A proposal, not in the stable protocol; its stage could not be confirmed. Support in the SDKs is experimental | Not built on. The transport interface below keeps it possible |
| A local command that speaks ACP over stdio and forwards to a vendor's hosted agent | Starting to appear (one report, unconfirmed) | Ordinary stdio ACP. The likeliest way hosted agents arrive |

No hosted agent product was found to expose its cloud agents over ACP.
Several were not checked at all, so this is an absence of evidence.

Three rules follow:

- **The ACP client takes its message stream through an interface**, with
  the process service's stdio as the first implementation. A remote
  transport is then another implementation, and the model for tests is a
  scripted stream.
- **A session records where its workspace is**: a local worktree, or a
  remote one named by the git remote and branch its work comes back on.
  File reads, file writes and commands are capabilities the client offers
  only for a local workspace; a remote agent does that work itself.
- **A remote session is reviewed from its fetched branch** together with
  the session's record of tool calls and diffs. The edit log cannot
  attribute edits it never saw, so provenance for a remote session is per
  tool call from that record, not per edit.

A tunnelled session dies with its connection unless something on the far
side keeps the agent alive; session resume then reattaches to it. That is
the detached supervisor question below, on another machine.

## The agent table

A table held in compiled Lean state, persisted to disk, and updated by a
pure reducer over agent events (see [lean-runtime.md](lean-runtime.md)). Its shape comes from what
went wrong in `edmacs`.

**Identity is three separate things.** In `edmacs` one user-typed name was
the registry key, the hook routing key, the display label and part of the
buffer name, so it could not change.

| Field | Who sets it | Changes? |
|---|---|---|
| Agent id | The editor mints it | Never |
| Provider session id | The agent | Yes (for Claude Code, on `/clear`) |
| Display name | The user, at the start or by a rename; otherwise derived from the title the agent writes | Freely, by the user alone: a rename (`Change.renamed`) sets or clears the user's name; a title never overwrites it |

**State is two axes.** One status field conflated two questions.

| Axis | Question | Values |
|---|---|---|
| Attention | Does this agent want me? | Waiting for input, finished and unread, working, idle |
| Activity | Does it still have work in flight? | A set of work items, or "unknown" |

Activity never feeds attention. An agent can be idle in the conversation
while a background task runs, and the list should say so.

As built, in `agents-api` and `acp`: "The agent table and resume, as built
(acp-agents phase 7)", above.

**Ingress is typed.** Every update is an event with a mandatory agent id,
whether it came from ACP, from a hook callback on the local listener, or
from a terminal escape sequence. `edmacs` took updates through shell
interpolation into an eval channel, which produced an injection bug and
dropped updates when two sessions shared a directory.

**Other fields:** the source (which front end), the workspace root (one
canonical path, set once), where the workspace is (a local worktree, or a
remote and branch), and the item being worked on if there is one: a
package's opaque reference and label, set once by a start request ("A
package's item on a session, as built", above). For the agents list: the
last activity, the job clock's time of the last batch, cleared by a
restart; the last line, the first line of the agent's last message; and
whether the user archived it, only once it ended, kept and still
resumable. None of them feeds attention ("A session's record for the
list, as built", above).

## Permissions

The sources pull in two directions. Tools that host many agents suffer from
permission fatigue and want an editor-side policy. The `edmacs` post-mortem
warns that an editor-side gate once denied every edit by default, and that
the set of options is chosen by the agent per request, so a fixed set of
keys is wrong by construction.

The design that satisfies both:

- The **ACP client** holds outstanding requests (it must, to speak the
  protocol), cancels them correctly, and appends every request and answer
  to an audit log.
- **Policy** is a function from the request to either one of the
  options the agent offered or "ask the user". Its return type makes
  inventing an answer impossible, and that property can be stated as a
  theorem on the model.
- The **default** is to ask.
- Pending requests across all agents are one queue the user can work
  through, not a prompt per window.
- Some agent modes resolve permissions themselves and never ask; the queue
  tolerates silence.

A pending request is compiled Lean state, so a config reload while a
request is waiting loses nothing.

As built, in `agents-api` and `acp`: "Permissions, as built (acp-agents
phase 6)", above.

## Sessions and workspaces

- **Sessions do not die with a window.** Agent records persist
  independently of window layout. After a restart, sessions are listed and
  resumed lazily on first visit, using the agent's own session store rather
  than a copy of its transcript. "Restore agents" and "restore window
  layout" are separate features. As built: "The agent table and resume, as
  built (acp-agents phase 7)", above.
- **One worktree, one branch, one agent per task** is the pattern nearly
  every orchestration tool uses. Worktree lifecycle is Lean, over git:
  the version-control interface's `addWorktree` and `removeWorktree`
  ([version-control.md](version-control.md)).
  Worktrees isolate files, not privileges: they are not a security boundary.
- **Workspace identity is one stored root.** `edmacs` rebuilt its workspace
  shell three times because project identity was stored in several places
  that had to agree. Here a workspace has one canonical root, set at
  creation; everything else is derived from it.
- **A session's workspace is a workspace of the editor's**
  ([projects.md](projects.md)): its location is `local` for a worktree on
  this machine, or `branchOnly`, the git remote and the branch, for a
  remote session. A remote session registers its workspace with
  `Workspace.register` (`StateRequest.registerWorkspace`), which puts it in
  the project of its remote, beside the local checkouts of the same
  repository; a location that is not local reports that it cannot read
  files or run commands.

## Attention

Practitioners report a ceiling of roughly three to six concurrent agents,
set by review attention. One small controlled study found that a
multi-agent dashboard raised awareness and throughput but not confidence in
the output (read through a secondary summary only). So the agents list and
notifications are necessary and cheap, and they are not where the value is.

- The agents list orders by attention (built in rdm:roadmap/acp-agents
  phase 7: "The agent table and resume, as built", above).
- A notification fires when an agent starts waiting or finishes, by rules
  in Lean. This is rdm:task/global-attention-system's, not
  rdm:roadmap/acp-agents'; the agent table keeps attention as data for it
  to read.
- A jump command goes to the agent that has waited longest; also
  rdm:task/global-attention-system's.

## Dispatch through rdm

rdm does not run agents; its dispatch is a set of skills an agent session
executes. "Run this phase" is therefore: start an agent session in the right
worktree with a prompt that invokes the skill, and record the plan item in
the agent table. See review-and-navigation.md for the rdm client.

Both halves are built in the editor: a package starts a session in a given
root with a first prompt through `agents-api`'s start request, which
records the item on the session ("Starting a session from a package, as
built" and "A package's item on a session, as built", above), and
`agent-list` shows it and `AgentsApi.sessionsWithItem` finds it. What
remains is the rdm package itself (rdm's leanmacs-package roadmap).

Status: not built by rdm:roadmap/acp-agents. Dispatching rdm phases and
tasks from the editor is the roadmap after rdm:roadmap/acp-agents.

## An agent's write under an open buffer

Routing ACP's `fs/write_text_file` through the edit log, so that such a
write never races the editor, is later work ("ACP", above). Until then
the client offers no fs methods, and every agent write, from any
adapter, is an external change like any other program's; Claude Code's
adapter edits files itself even when the client offers the fs methods
("The ACP spike", above). What happens then (decided by
the daily-driver floor's phase 5):

- **Keep mine, and offer two explicit resolutions.** A buffer with unsaved
  edits is never touched by a change on disk. The staleness check, one stat
  as the window gains the focus, as the buffer is switched to and at its
  first edit, marks it `[changed on disk]` in its status line and says the
  two resolutions; a buffer with no unsaved edits has its first edit
  refused once, naming `:e` (`lean/Editor/Loop.lean`, "Files that changed
  on disk"). A plain save of it is refused, since the file is not the one
  the buffer loaded (`lean/Editor/File.lean`, "A save says what it expects
  to find").
- **`:e!` takes theirs**: the file's text comes in as one edit, of origin
  `disk`, made from a line diff of the buffer and the file
  (`packages/files/Files.lean`, "Reload"), so `u` brings the buffer's own text
  back. Taking theirs loses nothing.
- **`:w!` writes mine over theirs**: the forced save, which expects
  whatever is on disk.
- **`:e`** on a buffer with no unsaved edits takes the file's text the same
  way; with unsaved edits it is refused and says that `:e!` discards them.
- **A diff of the two**, reviewed hunk by hunk, is the third resolution. It
  waits for the Diff service's review UI (`rust-library.md`,
  `review-and-navigation.md`) and is not built.

Why: neither side is ever lost in silence (the file is untouched until
`:w!`, and the buffer's text stays reachable by undo after `:e!`), and the
choice stays with the person, which keeps the owner's rule that reloading
is an explicit action.

**The invariant**: the editor watches no file unless auto-reload is on,
and it is off by default; the reload is explicit; a config's job may
watch, as a plugin would (`FileWatch.start` is a job request config can
use). With auto-reload on (`autoread`, or `autoReload` in `setup`), a
follow job watches each file buffer's file and a change reloads a buffer
with no unsaved edits, as Emacs's auto-revert does; a buffer with unsaved
edits is only marked, and a file that is gone is marked and never reloaded
(`lean/Editor/Loop.lean`, "Auto-reload"). `FilesTest.autoReloadChecks`
pins that with the mode off no watch is open; the phase is
`phase/daily-driver-floor/phase-5-follow-files-on-disk`.

## Open questions

- **JSON throughput**: answered by moving it. The ACP package's crate
  parses with the Rust SDK and Lean gets plain events; the SDK's licence
  and fit were checked ("The ACP spike"). Still open: Lean's cost per
  event under a long streamed reply, which the spike's one-sentence
  replies (12 messages a second at most) did not reach. The redraw now
  costs the changed items, not the whole conversation ("The buffer,
  written item by item"), and a chunk renders only its message's tail
  ("Messages and prompts render as Markdown"). Still open: a changed
  message's bytes are spliced whole each batch, and the conversation store
  is encoded on every save.
- **How edits are attributed** when the agent writes files itself, as
  Claude Code's adapter does: from the tool call's final diff and its
  `_meta` patch, reconciled with the buffer as an external change. Whether
  the adapter can be made to use `fs/write_text_file` is unchecked.
- **The line bound** for an agent's stream: decided, sixteen mebibytes,
  and a line past it ends the session ("The ACP client, as built";
  [rust-library.md](rust-library.md), "The bound for ACP").
- **The user's Claude settings**: decided 2026-11-23, amended 2026-12-03
  (agent-model-control), no longer open. The editor sends no setting of
  its own: a session starts on the host's Claude settings, and a mode or
  config option goes out only when the user orders it, for that session
  alone ("The ACP spike", "The user's environment leaks in").
- **Non-standard notifications** (`auth/status_update`,
  `_auth/status_update`) carry account details: decided, the client drops
  them before anything formats them ("The ACP client, as built").
- **Keeping up with the SDK**: four major versions in five months.
  Answered for the SDK's side: the exact pin and the replay of the
  hand-written fixtures catch a change in how it reads or writes the
  shapes they hold ("Upgrading the SDK"). Still open: noticing a change in
  what the adapter sends, which only a run against the live adapter shows;
  no recurring check of it is planned.
- **A detached supervisor**: should agent processes be children of the
  editor, or of a small separate process that outlives it, as VS Code now
  does? Persisted records plus resume may be enough at first.
- **Context sharing**: how the selection, diagnostics and open files are
  offered to an agent.
- **Usage and cost**: where it comes from (ACP usage updates, the agent's
  own logs) and where it is shown.
- **Sandboxing** agents beyond worktrees.
- **Remote sessions**: how the editor learns which branch a remote agent
  pushed, whether the agent's files can be read before it pushes, and what
  keeps a tunnelled agent alive across a dropped connection.
- **Hosted agents** without ACP: whether any is worth a client of its own,
  or the terminal front end and a fetched branch are enough.
