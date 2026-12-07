import Acp.Chat
import Acp.ClaudeCode
import Acp.Conversation.History
import Acp.Conversation.Input
import Acp.Conversation.Navigate
import Acp.Conversation.OpenUrl
import Acp.Conversation.Redraw
import Acp.Conversation.Rendered
import Acp.Conversation.Settings
import Acp.Conversation.SettingsMenu
import Acp.Conversation.State
import Acp.Conversation.Store
import Acp.Conversation.View
import Acp.Generated
import Acp.Launcher
import Acp.Permissions
import Acp.Repl
import Acp.Repl.Keys
import Acp.Table
import Acp.Table.Visit
import BuffersApi
import Editor.Api
import Editor.Command.Call
import Editor.Links
import Editor.Mode
import ReplApi.Open
import TransientApi

/-!
# Sessions and the conversation buffer

A session with an agent in one of the current project's workspaces, and
the conversation buffer that shows it (`docs/design/agent-hosting.md`,
"Sessions and the conversation, as built"). Written over the editor API
and `agents-api` alone: the service is reached through `AgentsApi.Job`, by
its name, so this module imports nothing of the crate's binding
(`Acp.Real`), and `acp`'s tests run it with no Rust.

## The chat is a REPL buffer (repl-mode phase 6)

An agent's chat is a REPL buffer on acp's backend (`Acp/Repl.lean`;
docs/design/agent-hosting.md, "The chat on the REPL, as built"):

- **`agent-start`** resolves the workspace, the agent and the first prompt
  as below, mints the agent table's record's id, then asks the REPL to
  open a buffer (`ReplApi.open`): the backend named after the agent when
  one is registered, else `claude-code`'s, in the workspace at the root,
  tagged with the record and the agent (`Acp.Repl.Tag`), named
  `*agent: <agent> <workspace>*` (made free by the REPL), its first input
  the first prompt, shown for the opener `agent-start` when the request
  visits. The open answers with the buffer it made, and only then is the
  record added and its mirror conversation (`Acp/Chat.lean`) saved, shown
  in that buffer; a refused open (no REPL, say) is said under
  `agent-start` with the REPL's words, and leaves no record and no mirror.
  `agent-visit`'s resume asks the same, resuming the session id, for the
  opener `agent-visit`: always a new REPL buffer, its fresh mirror saved
  and its record marked resuming only once the buffer is made, a refusal
  said under `agent-visit` and the record left as it was.
- **A REPL buffer's mirror** is marked so (`chat`) as soon as the REPL has
  made its buffer, before its session's open is posted and linked, and
  every command below dispatches on that mark, never on the link: in the
  window before the link the aliases run the REPL's commands (a prompt is
  queued by the REPL until its session starts), and `agent-stop` ends the
  mirror at once, the session its open then names stopped, never run
  (`Acp.Repl.relink`).
- **The commands the REPL owns** are aliases in a REPL buffer of a mirror:
  `agent-prompt [text]` runs `repl-send <text>`, so a prompt sent mid-turn
  is queued, and asks `Prompt: ` with no text; `agent-send-input` runs
  `repl-send`; `agent-cancel` `repl-interrupt`; `agent-previous-prompt` and
  `agent-next-prompt` `repl-previous-input` and `repl-next-input`; and
  `agent-next-turn` and `agent-previous-turn` the REPL's turn keys. Their
  refusals are the REPL's, in its words.
- **The agent's own commands**, in the minor mode `agent-chat`
  (`Acp/Repl/Keys.lean`): `agent-activate` follows the tool call on the
  cursor's row, read from the REPL buffer's folds (`Acp.Repl.callAt`) and
  the mirror, and elsewhere runs `repl-activate`; the code keys read the
  buffer's code folds (`Acp.Repl.codeBlocks`); `agent-show-output <id> <n>`
  starts `acp-repl-show-output`; an answer of a mirror's request goes
  through `Acp.Repl.answer`; and `agent-stop` starts `acp-repl-halt`, the
  backend's own stop, so the REPL shows the session's end and the buffer
  stays. Settings, the settings transient and URLs work over the mirror as
  over the chat's conversation.
- **Closing** a REPL buffer orders the stop through the REPL, which ends
  the pump and its child and audits the stop's tickets; acp's hook only
  drops the mirror and records the record stopped, `buffer closed`.

The buffer `agent-conversation` the sections below describe, its job
`agent-session` and its posts `agent-opened` and `agent-events` stay in the
tree and registered until phase 7, and no command reaches them (D16).

## The commands

- **`agent-start [root]`** starts a session in one of the focused buffer's
  project's workspaces: the one whose root the text names, or the buffer's
  own with none. It refuses a buffer with no workspace, a workspace whose
  location cannot run commands, and an agent name nobody registered
  (`Acp.defaultAgent`, `claude-code`, unless config replaced it). Otherwise
  it makes the conversation and its buffer, shows it where the display
  rules say for the opener `agent-start`, its cursor at the start of the
  input region, and starts the job `agent-session` keyed
  `agent-session <n>`. A package runs it with a start request
  (`AgentsApi.start`, `agents-api`'s `AgentsApi/Start.lean`), whose
  arguments name the root, the agent and a first prompt: the session is
  that agent's, in the workspace of the calling buffer's project at that
  root, and the first prompt is sent once the session has opened, through
  `agent-prompt`'s path (`sendPrompt`), and never before. A blank first
  prompt is refused. The workspace is resolved, and every refusal said, by
  `agents-api` (`AgentsApi.startingWorkspace`, `StartRefusal.describe`),
  typed or requested, so the words are one function's. A request that
  names an item (`AgentsApi.SessionItem`) has it kept in the session's
  record and its conversation, whose header shows its label; a typed
  `agent-start` names none. A request may give no first prompt, which
  sends none; may name the session, a name kept as its record's user's
  name (`AgentRecord.userName`) and in its conversation, whose header
  shows it and which the agents list shows as its name; and may ask that
  the conversation not be shown (`visit` false), so its buffer is made
  and the focused view and its cursor are left where they were. A typed
  `agent-start` gives no prompt and no name, and is shown.
- **`agent-new`** opens the launcher, the transient `agent-new`
  (`Acp/Launcher.lean`, pure), defined with `TransientApi.define` and
  drawn by the transient implementation, whose provider
  (`launcherProvider`) reads the registered agents, the current buffer's
  project's workspaces and its agent table (`launcherScene`). Its
  suffixes **`agent-new-start`** (`RET`) and
  **`agent-new-start-background`** (`s`) ask for the session the values
  they are handed describe with `AgentsApi.start` (`launch`), never
  through `agent-start` directly, so the launcher is a front end to the
  start request: `RET` shows the conversation, its cursor at the start of
  the input region, and `s` shows nothing. Neither sends a prompt, and
  neither has an ex name.
- **`agent-prompt [text]`**, in a conversation buffer: sends the text as a
  prompt, or asks `Prompt: ` for one. It refuses before the session is
  open, and while a prompt is on its way or a turn is in flight. The prompt
  is shown at once, and labelled with its turn by the service's reply.
- **`agent-send-input`** (localleader `s`), in a conversation buffer: sends
  the input region's text, trimmed of surrounding whitespace, as
  `agent-prompt` sends a prompt (`sendPrompt`, one path), so its refusals
  are `agent-prompt`'s, word for word; once the order started, the region
  is emptied. A blank region says there is no prompt. On any refusal the
  region is left as it was (`Acp/Conversation/Input.lean`).
- **`agent-previous-prompt`** and **`agent-next-prompt`** (localleader
  `P` and `N`, agent-chat-interface phase 8), in a conversation buffer:
  walk the input region through the conversation's history of sent
  prompts, its prompt items with consecutive duplicates collapsed
  (`Acp/Conversation/History.lean`). The first puts the prompt sent before
  the one shown in the region, the newest first; the second the next newer
  one, and past the newest the text the region held before the walk
  began. Each puts the cursor at the region's end and sends nothing. At
  either end each says there is no earlier or no newer prompt and leaves
  the region as it was. A send, or an edit in the region, ends the walk.
- **`agent-activate`**, the mode's `activate`: with the cursor in the input
  area, the marker's row or the region, it runs `agent-send-input`;
  anywhere else `agent-follow-call`, whose messages it keeps. It has no ex
  name.
- **`agent-answer <ticket> <option-id>`**: answers a pending permission
  request with one of the options it offered, and refuses anything else
  without sending; once the service took the answer the ticket is shown
  answered. It shares one path with the queue's answer (`answerTicket`).
  A pending request's option spans run it with two arguments, the ticket
  as a number and the option's id as one string, so an id with spaces is
  not split; typed, its one text is split at spaces. A REPL item's option
  spans run it with a third argument, the REPL session's number, which
  answers that session's request instead (`Acp/Repl.lean`).
- **`agent-cancel`**: cancels the turn in flight, or says there is none.
- **`agent-stop`**: cancels the session's job by its key, which ends its
  child, and notes `session stopped`.
- **`agent-follow-call`**, which the mode's `activate` runs off the input
  area: follows the location of
  the tool call on the cursor's row as its span does (`callTarget`,
  through `Links.followTarget`), so the place it leaves goes on the jump
  list and the file is visited in the editor. It is how `RET` follows a
  folded call, whose placeholder holds no link. Off a call it says there
  is no tool call on the line; on a call with no location, that it names
  no file; and on one whose first location's path is relative, that the
  path is not absolute and so cannot be opened.
- **`agent-show-output <id>`**, run by a tool call's hidden-lines span:
  shows the call `id` of the buffer's conversation whole, for good
  (`Conversation.shownWhole`), rewriting that call's item alone; it
  refuses an id that is no tool call of the conversation.
- **`agent-next-turn`** and **`agent-previous-turn`**, the mode's
  `nextItem` and `previousItem`: put the cursor on the first byte of the
  next turn, or of the one before it, a turn starting at a prompt or a
  replayed user's message; **`agent-next-code`** and
  **`agent-previous-code`** (localleader `]` and `[`): the same over code
  blocks, the fenced blocks of the prompts and messages, revealing the
  landing; **`agent-copy-code`** (localleader `y`): sets the unnamed
  register (`Register.unnamedName`) to the code block on the cursor's row,
  without its fence lines, line-wise, so `p` puts it. None wraps; at
  either end each says there is no turn or code block after or before the
  cursor, and off a block the copy says there is none at the cursor. A
  move is no jump. Where they are is read as `agent-follow-call` reads
  rows (`Acp/Conversation/Navigate.lean`, `Redraw.startsFor`).
- **`agent-open-url <url>`** and its continuation
  **`agent-open-url-confirm <answer> <url>`**, run by a guarded URL link
  of an agent's text (agent-chat-interface phase 6;
  `Acp/Conversation/References.lean`, `Acp/Conversation/OpenUrl.lean`):
  the first refuses a text that is no URL and otherwise asks
  `Open <url>? (y or n) `, the whole destination; the second opens the URL
  through the core's `url-open` on `y` or `yes` and says it did not
  otherwise. Neither has an ex name.
- **`agent-set-option [setting [value]]`** and its continuation
  **`agent-set-option-value <value> <setting>`** (agent-model-control
  phase 2; `Acp/Conversation/Settings.lean`), in a conversation buffer:
  set one of the session's settings, as the agent advertises them. Typed,
  its one text is split at spaces. With no words it asks `Setting: ` over
  the settings that offer choices, in the agent's order, each by its id,
  labelled by its name and annotated with its current value's name, and
  the answer comes back to it; with one word it asks `<setting name>: `
  over that setting's choices, the current one annotated `current`, whose
  answer goes to `agent-set-option-value`, which has no ex name; with two
  it sends the order at once. A value is sent as a choice's id: a choice's
  name as that choice's id, and any other text as typed, which the agent
  decides on. It refuses, in the echo area and sending nothing, a buffer
  that is no conversation's, a session not open yet, a session that offers
  no settings, a setting it does not offer, more than two words and a
  blank value; a turn in flight is not refused. The order is answered once
  the agent has: its new list comes first, as the settings event, which
  the readout follows, and a refusal is said in the echo area,
  `agent-set-option: refused: <the agent's words>`, the session going on.
- **`agent-settings`** (localleader `o`, agent-model-control phase 3;
  `Acp/Conversation/SettingsMenu.lean`), in a conversation buffer: opens
  the transient `agent-settings`, defined with `TransientApi.define` and
  drawn by the transient implementation, whose provider
  (`settingsProvider`) computes its rows from the conversation when it
  opens: the model, the effort and the mode, in that order, of those the
  session offers, each a choice of the agent's values showing the current
  one's name. The effort row is inactive while the model row differs from
  the session's model. It has no ex name.
- **`agent-settings-apply`**, the suffix of `agent-settings` (its `s`):
  sends one order a row whose value it is handed differs from the value
  the row opened with, which the provider keeps (`openingStore`), and from
  the session's current value, in row order, through `agent-send`: a set
  of the setting, or `setMode` for a mode row of the session's own modes.
  A row unset, or not applying, sends nothing, nor does one left alone
  while the agent changed it under the open menu. With no row changed it says
  `agent-settings-apply: nothing changed` and sends nothing; it refuses,
  in the echo area, a buffer that is no conversation's, an ended
  conversation, a session not open yet and one that offers no settings.
  The replies come back as `agent-set-option`'s do, a refusal said
  `agent-settings-apply: <the refusal>`. It has no ex name.

A tool call is folded and unfolded by the core's folds mode
(`fold-toggle`, the `toggle` role), over the fold the view declares: that
changes no text and writes nothing.

Only `agent-set-option` and `agent-settings-apply` send a configuration
option, and only `agent-settings-apply` sends a mode, each on the user's
order: the session keeps the mode and the settings the user's Claude
settings give it until the user sets one, and the buffer shows the mode the
session reports. Each order's `agent-send` carries the name of the command
that sent it, under which a refused set of a setting or of the mode is said
(`Settings.refused?`).

## The mode line

The conversation's model and effort, by name (`Settings.readout`), are
kept on its buffer as the value `agent-settings` whenever they change
(`showSettings`): from the opening and each settings event, and `.null`
once the conversation has ended, or while a resumed one has no session
yet. The package registers the mode-line segment `agent-settings`, which
draws them (`Settings.segment`), and the core's default listing names it.
It registers the segment `agent-waiting` too (`Acp.Table.waitingSegment`),
which the default listing names before `agent-settings`: the count of the
other waiting sessions of every project that `Acp.Table.showWaiting` keeps
on each chat's REPL buffer, written on every table change, on each change
of a mirror and once a started chat's mirror is saved.

## The jobs, and one post a batch

The session job (`agent-session`, registered over `AgentsApi.Agent` so its
work sees the registered agents) opens the session, or loads it given a
session id, posts `agent-opened` with whether it loaded and with the first
prompt a start request gave it, if any, which it carries in its arguments
and hands the editor thread only in that post, once the service answered
the open (`agent-opened` then sends it; a refused open posts no opening,
so no prompt goes out), and loops on
`next`: each batch, everything the service held when it was taken,
becomes **one** post of `agent-events`, stamped with the job clock's time
for the stall watchdog, so one turn of the loop and one scene; after each post it waits `batchPause` on the job clock (`sleep`,
the fake clock on a stepped host), so a session posts at most about twenty
times a second, each post carrying everything since the last take. It
ends on the session's end or a refusal, noting how. Each order goes out
from a job of its own (`agent-send`), whose reply is applied by its
command.

## The buffer

Read-only, named `*agent: <agent> <label>*` or the first free name of it,
in the session's workspace, in the major mode `agent-conversation`. Its
text is the conversation rendered by the view chosen at
`AgentsApi.ConversationView` (`Acp/Conversation/Render.lean`), each item's
rich-text description in turn. It is written whole once, when the buffer
is made or a session is resumed into it, and after that spliced item by
item (`Acp/Conversation/Redraw.lean`, `Acp.Generated.splice`): each change
rewrites only what changed between the conversation before and after it,
so a chunk rewrites its message, a tool call or a request for its full
output its item, a usage, title or mode event the header, and a new item
is appended at the end; folding a call writes nothing, and a rewritten
call keeps its fold's state by its key.
What the buffer shows is recorded as extents, the bytes and rows of the
header and of each item (`shownStore`), which the next redraw plans from
and `agent-follow-call` reads its map of rows from (`Redraw.rowMapFor`, a fresh
render's when the record is missing or stale), and the turn and code-block
commands their items' starts (`Redraw.startsFor`); a record that disagrees with
the buffer is written whole again. Its prompts and messages are their
rendered Markdown (`Acp/Conversation/Rendered.lean`): before each write the
items it writes (`Redraw.renders`) are rendered through the core's
rendered-markdown view, each item's document kept on the buffer under
`item <i>` and extended on a chunk, so a streamed reply renders only its
tail's blocks; a refused parse shows the text as it is.

The transcript is followed by the input region's marker, `-- prompt: `,
with no line feed, the last of the generated part, and the buffer's
editable tail starts at the marker's end (`makeBuffer` gives it a tail from
0, which the first write moves there): the input region is whatever the
user types after the marker (agent-chat-interface phase 7;
`Acp/Conversation/Input.lean`). The transcript is planned over the
generated part's end (`BufferId.generatedEnd`), new items inserted before
the marker, so no write reaches the region, and the region keeps its text
across every write. It is never rendered as Markdown and holds no part.
The prompts sent from it, and with `agent-prompt`, are its history, which
`P` and `N` walk it through (phase 8): the walk is kept in `walkStore` by
the conversation's number, and closing the buffer drops it too.

Around each write, a view whose cursor is on the transcript's last line
follows the transcript's end; one in the input area, on the marker's row
or in the region, stays where it was against the region; every other keeps
its cursor's row, clamped to the transcript (`Acp.Generated.keepingCursors`,
its `trailer` the marker). A view that follows, on the last line or in the
input area, also has its scroll placed so that the transcript's newest row
is shown, and every other keeps its top row (agent-chat-interface phase 9,
`Acp.Generated`'s "What a view shows"). `agent-start` (unless a start request asks not to visit), and a resume
into a new buffer, put the cursor of the view that shows the buffer at
the start of the input region (`displayInRegion`), so it follows from the session's
first output. Closing it cancels the session's job and drops
its conversation and its record (`BuffersApi.Closing`); the region's
unsent text goes with it.

The conversations and their records are kept in unscoped stores (`store`,
`shownStore`, `Acp/Conversation/Store.lean`), so they survive a reload of
config.

## The agent table, the list and resume

Every session is a record of its project's agent table
(`AgentsApi/Table.lean`; `Acp/Table.lean`), kept in the project's store
across a restart. `agent-start` mints its id (`Acp.Table.mint`), which is
its conversation's number, and adds its record, with the start request's
item, which nothing changes after; a resume gives its conversation the
record's item. The commands feed it
the session's opening, each batch's events, each prompt, its reply, each
answer taken and each stop, so its attention and activity follow the
session. A stall watchdog marks a working agent silent past
`AgentsApi.AgentRecord.stallTimeout` as of unknown activity.

- **`agent-list`** shows the agents list of the focused buffer's project,
  its sessions ordered by attention (`Acp/Table/List.lean`), in one buffer
  made if none is open, where the display rules say for the opener
  `agent-list`; it refuses a buffer with no workspace. It sets the list to
  hide archived sessions and keeps its narrowing. With its prefix, a
  leading `true`, which the ex name **`agent-list!`** hands it as `w!`
  hands `save-buffer` its force, it shows the every-project list instead
  (agent-launcher-and-list phase 5; `Acp/Table/Every.lean`): every
  project's sessions under the attention groups, grouped by project within
  each, in one buffer, `*agents: every project*`, of no workspace, from any
  buffer. Its rows' keys work as in a project's list, each finding its
  row's record in whichever project holds it; `N` refuses there, as in any
  buffer with no workspace.
- **`agent-list-all`** shows the same list with its archived sessions,
  under a trailing group `Archived`, the header ending ` · all`; it has no
  key in the list, and refuses as `agent-list` does.
- **`agent-visit [id]`** visits the agent the text names, or the one on
  the cursor's row of an agents list (the list mode's `activate` and
  localleader `o`):
  it shows its conversation's buffer, or, when this process holds none, as
  after a restart, makes one and resumes the session with the protocol's
  session load from the agent's own store, its history replayed into the
  buffer; or says it never opened a session (`Acp/Table/Visit.lean`). A
  visit marks the agent seen. A load is made once, on the first visit;
  one the agent refused is tried again by the next visit, in its buffer.
  Nothing loads a session at a restart or when the list is shown.

Reaching any session from anywhere (agent-launcher-and-list phase 5;
docs/design/agent-sessions-and-usage.md, "Moving between sessions from
anywhere") reads one order of every project's sessions not archived
(`Acp.Table.everyOrder`): by attention, then by the project's place in the
editor's order, then by id, read again at each use. Each command below
visits as `agent-visit` does (`visitRecord`), its opener its own name, and
shows the session's buffer in the asking window when no display rule
matches (`.focused`), so stepping through sessions piles up no windows; a
resume goes through the REPL's open, whose display rules decide.

- **`agent-switch [text]`** visits the session whose id is the text's
  first word, or says `agent-switch: no session <text>`. With no text it
  starts the one-shot job `agent-switch-ask`, keyed by its name, which reads
  the job clock and hands the loop the command that opens the prompt
  `Switch to agent: ` (`askSwitch`), its continuation `agent-switch`
  itself, over every session in the order, each `<id> <name>` annotated
  `<group> · <project> · <age>` (`Acp.Table.switchCandidates`), so ages are
  right whether or not a list is open. With no session it says
  `agent-switch: no sessions` and opens no prompt.
- **`agent-next-session`** and **`agent-previous-session`** (`agent-chat`'s
  localleader `}` and `{`), in a conversation, visit the session after or
  before it in the order as a run of presses sees it (`Acp.Table.step`,
  its run kept in `Acp.Table.steppingStore`): a finished session a step
  visits, and so marks seen, keeps its place for the run's later steps,
  so repeated presses walk every session; they do not wrap, and at either
  end say there is no next or previous session. Outside a conversation
  they say `<name>: not in an agent conversation`.
- **`agent-next-waiting`** (`agent-chat`'s localleader `w`, and by name
  anywhere) visits the first waiting session in the order other than the
  conversation it is pressed in, or says no other session is waiting.

The list's mode binds a key to each of the commands below, under its
localleader, every one a named command with an ex name first, so config
can rebind it (agent-launcher-and-list phase 4). Those that act on the
session on the cursor's row (`o`, `RET`, `a`, `k`, `r`, `x`) read it as
`agent-visit` does (`rowAgent`), and say `<name>: no agent on this line`
on a header or group row or outside a list; those that act on the list
(`n`, `p`, `/`, `g`, `v`) take any row of one, and say `<name>: not in an
agents list` elsewhere.

- **`agent-list-next`** and **`agent-list-previous`** (`n`, `p`) put the
  cursor on the next or previous session row (`Acp.Table.nextSession`,
  `previousSession`), past the header, the group rows and the rows of a
  folded group (`BufferId.shownFolds`); at either end each says there is
  no next or previous session and leaves the cursor. They are not the
  `nextItem` and `previousItem` roles, so `j` and `k` still move by line.
- **`agent-list-answer [option-id]`** (`a`) answers the first pending
  permission of the row's live session, the one its row shows: with the
  option given, or asking `Answer <ticket> (<ids>): ` as the queue does
  (`askAnswer`, `answerTyped`, `answerTicket`); with none pending, or no
  live session, it says `<name> has no pending permission` and sends
  nothing.
- **`agent-list-stop`** (`k`) stops the row's session as `agent-stop`
  does (`stopConversation`), asking nothing; of a session not running it
  says so.
- **`agent-list-rename [name]`** (`r`) renames the row's session
  (`Change.renamed`): with the name given, or asking `Rename <id>: `
  prefilled with its display name, the answer coming back with the id. An
  empty name clears the user's name, so the title's name shows again; the
  prefilled name accepted as it is pins it.
- **`agent-list-archive`** (`x`) archives the row's ended session
  (`Change.archived`), whose row then leaves `agent-list`; it refuses a
  running one (`… is running; stop it first (k)`) and, in
  `agent-list-all`, one archived already. A session leaves the archive by
  running again, as a visit resumes it.
- **`agent-list-narrow [text]`** (`/`) narrows the list to the sessions
  whose display name holds the text, ignoring case, or asks `Narrow to
  names containing: ` prefilled with the current narrowing; an empty
  answer clears it. The narrowing is the list's own filter
  (`Acp.Table.setFilter`), kept until cleared or the list is closed.
- **`agent-new`** (`N`) opens the launcher from the list, whose own
  workspace it starts in.
- **`agent-list-refresh`** (`g`, and the mode's `refresh`) writes every
  list again and restarts the list's clock at once, so ages are read from
  the job clock now.
- **`agent-list-preview`** (`v`, agent-launcher-and-list phase 6) turns
  the list's preview on or off and says which (`Acp.Table.previewCommand`;
  `Acp/Table.lean`, "The preview"): while it is on, the row under the
  cursor is shown in another window as the cursor moves, the focus kept in
  the list, never marked seen and never resumed. Elsewhere it says
  `agent-list-preview: not in an agents list`.

## The queue, the policy and the audit log

- **`agent-queue`** shows the queue of the focused buffer's project, its
  pending permission requests across its sessions, in one buffer made if
  none is open (`Acp/Permissions.lean`), where the display rules say for
  the opener `agent-queue`; it refuses a buffer with no workspace.
- **`agent-queue-answer [option-id]`**, in a queue buffer (the mode's
  localleader `a`): answers the request on the cursor's row, or asks
  `Answer <ticket> (<ids>): ` for the option, the prompt's continuation
  carrying the conversation and the ticket, so a queue that changed while
  it was open still answers the request it asked about. It refuses a row
  with no request, and otherwise answers as `agent-answer` does
  (`answerTicket`), by the conversation and the ticket together.
- **The policy** chosen at `AgentsApi.PermissionPolicy` decides each
  request a batch leaves pending, once, as the batch is applied
  (`agent-events`; `Acp/Permissions/Policy.lean`): to ask, which sends
  nothing, or one of the request's own options, sent by `agent-send` with
  the origin `policy`. A batch with no request decides nothing.
- **The audit log**: each request is recorded `asked` and `decided` as its
  batch is applied, `withdrawn` by a cancel, `answered` or `refused` by
  `agent-send`'s reply with who answered, and `closed` when its conversation
  ends with it pending (`Acp/Permissions/Audit.lean`, written by
  `Acp.Permissions.audit`).
-/

namespace Acp.Conversation

open Editor
open AgentsApi

/-- The name of the command that starts a session: `agents-api`'s, which a
start request runs by name (`AgentsApi.startName`). -/
def startName : String :=
  AgentsApi.startName

/-- The name of the command that sends a prompt. -/
def promptName : String :=
  "agent-prompt"

/-- The name of the command that sends the input region's text as a prompt. -/
def sendInputName : String :=
  "agent-send-input"

/-- The name of the command that puts the prompt sent before the one shown
in the input region. -/
def previousPromptName : String :=
  "agent-previous-prompt"

/-- The name of the command that puts the next newer sent prompt, or past
the newest the text from before the walk, in the input region. -/
def nextPromptName : String :=
  "agent-next-prompt"

/-- The name of the conversation mode's `activate`: it sends the input
region in the input area and follows the tool call on the row elsewhere. -/
def activateName : String :=
  "agent-activate"

/-- The name of the command that cancels the turn in flight. -/
def cancelName : String :=
  "agent-cancel"

/-- The name of the command that stops the session. -/
def stopName : String :=
  "agent-stop"

/-- The name of the command the session job posts its opened session to. -/
def openedName : String :=
  "agent-opened"

/-- The name of the command the session job posts each batch to. -/
def eventsName : String :=
  "agent-events"

/-- The name of the job that runs a session. -/
def sessionJob : String :=
  "agent-session"

/-- The name of the job that sends a session an order. -/
def sendJob : String :=
  "agent-send"

/-- The name of the command that shows the queue of a project's permission
requests. -/
def queueName : String :=
  "agent-queue"

/-- The name of the command that answers the request on the queue's row. -/
def queueAnswerName : String :=
  "agent-queue-answer"

/-- The name of the command that shows a project's agents list. -/
def listName : String :=
  "agent-list"

/-- The name of the command that visits an agent. -/
def visitName : String :=
  "agent-visit"

/-- The name of the command that shows a project's agents list with its
archived sessions. -/
def listAllName : String :=
  "agent-list-all"

/-- The name of the command that moves to the next session row of an
agents list. -/
def listNextName : String :=
  "agent-list-next"

/-- The name of the command that moves to the previous session row of an
agents list. -/
def listPreviousName : String :=
  "agent-list-previous"

/-- The name of the command that answers the first pending permission of
the session on the list's row. -/
def listAnswerName : String :=
  "agent-list-answer"

/-- The name of the command that stops the session on the list's row. -/
def listStopName : String :=
  "agent-list-stop"

/-- The name of the command that renames the session on the list's row. -/
def listRenameName : String :=
  "agent-list-rename"

/-- The name of the command that archives the session on the list's row. -/
def listArchiveName : String :=
  "agent-list-archive"

/-- The name of the command that narrows an agents list by name. -/
def listNarrowName : String :=
  "agent-list-narrow"

/-- The name of the command that writes the agents lists again and
restarts their clock. -/
def listRefreshName : String :=
  "agent-list-refresh"

/-- The ex name that runs `agent-list` with its prefix, `true`: the
every-project list. -/
def listEveryExName : String :=
  "agent-list!"

/-- The name of the command that visits any session of any project,
asking for it with completion. -/
def switchName : String :=
  "agent-switch"

/-- The name of the one-shot job that reads the job clock for
`agent-switch`'s prompt. -/
def switchJob : String :=
  "agent-switch-ask"

/-- The label of `agent-switch`'s prompt. -/
def switchLabel : String :=
  "Switch to agent: "

/-- The name of the command that visits the next session in the order
across projects, from a conversation. -/
def nextSessionName : String :=
  "agent-next-session"

/-- The name of the command that visits the previous session in the order
across projects, from a conversation. -/
def previousSessionName : String :=
  "agent-previous-session"

/-- The name of the command that visits the first waiting session other
than the conversation it is pressed in. -/
def nextWaitingName : String :=
  "agent-next-waiting"

/-- The name of the conversation buffer's major mode. -/
def modeName : String :=
  "agent-conversation"

/-- The name of the command that sets one of the session's settings. -/
def setOptionName : String :=
  "agent-set-option"

/-- The name of the command a setting's prompt of values answers. -/
def setOptionValueName : String :=
  "agent-set-option-value"

/-- The label of the prompt `agent-set-option` asks for a setting with. -/
def settingLabel : String :=
  "Setting: "

/-- The label of the prompt `agent-prompt` asks with. -/
def promptLabel : String :=
  "Prompt: "

/-- How long the session job waits after posting a batch before it takes the
next, in milliseconds: so it takes at most once a pause. -/
def batchPause : Nat :=
  50

/-- The most batches a session takes: more than any session lives for. -/
def takeLimit : Nat :=
  1000000000

/-- The key the session job of the conversation `number` runs under. -/
def sessionKey (number : Nat) : String :=
  s!"{sessionJob} {number}"

/-! ## The conversations and their buffers -/

/-- Writes `conversation`'s buffer again (the module docs): what changed
since `previous`, as the buffer's record says it shows it
(`Redraw.plan`), or the whole of it with no `previous` or no record
(`Redraw.whole`), and keeps the record of what it then shows. The prompts
and messages it writes (`Redraw.renders`) are rendered as Markdown first,
each from the document the buffer keeps for it
(`Acp/Conversation/Rendered.lean`). Its plan is over the generated part,
the transcript then the input region's marker, so the region is never
written. A view whose cursor is on the transcript's last line follows its
end, one in the input area stays where it was against the region, and
every other keeps its cursor's row, clamped to the transcript. A view that
follows, on the last line or in the input area, also has its scroll placed
so that the transcript's newest row is shown, and every other keeps its
top row. -/
def redraw (previous : Option Conversation) (conversation : Conversation) : EditorM Unit := do
  let some index := conversation.buffer | return
  let id : BufferId := ⟨index⟩
  let .ok text ← id.text | return
  let generatedLength ← id.generatedEnd text
  let view ← chosenView
  let record ← shown? conversation.number
  let rendered ←
    Rendered.renderItems id conversation
        (Redraw.renders previous record conversation generatedLength)
  let made :=
    match previous, record with
    | some before, some shown => Redraw.plan view rendered before shown conversation generatedLength
    | _, _ => Redraw.whole view rendered conversation generatedLength
  Generated.splice id (made.writes.map fun write => (write.start, write.stop, write.piece))
      (follow := true) (trailer := Input.markerBytes)
  saveShown made.shown

/-- Makes a conversation buffer called `name` in `workspace` (the module
docs): read-only, with an editable tail from 0, which its first write moves
to the input region's marker's end, and in the mode `agent-conversation`.
None when the buffer could not be made. -/
def makeBuffer (name : String) (workspace : Workspace) : EditorM (Option BufferId) := do
  let .ok id ← createBuffer name "" | return none
  discard <| id.setReadOnly true
  discard <| id.setEditableFrom (some 0)
  Workspace.setBufferWorkspace id workspace.location
  discard <| id.setMajorMode modeName
  return some id

/-- The input region of the buffer `id` (`Acp/Conversation/Input.lean`):
the byte it starts at, the generated part's end, and its text; none for a
buffer with no editable tail. -/
def Input.regionOf (id : BufferId) : EditorM (Option (Nat × String)) := do
  let some buffer := (← editorState).buffer? id | return none
  if buffer.editableFrom.isNone then
    return none
  let start ← id.generatedEnd buffer.text
  return some (start, ← buffer.text.slice start (← buffer.text.byteLength))

/-- Replaces the input region of the buffer `id` with `text`, as a
command's edit, which starts at the boundary and so is the tail's; nothing
for a buffer with no editable tail. -/
def Input.replaceRegion (id : BufferId) (text : String) : EditorM Unit := do
  let some (start, _) ← Input.regionOf id | return
  let .ok held ← id.text | return
  held.replaceRange start (← held.byteLength) text

/-- Records in the audit log that `conversation`'s pending tickets are
closed, for `reason`, unless it has ended already: whoever ends a
conversation closes its tickets, once. Its session's end that comes as a
batch closes them as the batch is audited (`Permissions.recordsOf`). -/
def closeTickets (conversation : Conversation) (reason : String) : EditorM Unit := do
  if conversation.ended.isNone then
    Permissions.audit (Permissions.closedRecords conversation reason)

/-! ## The jobs and the commands they hand the loop -/

/-- The arguments `agent-send` is started with: the conversation, the
session, who gives the order, the name of the command that sent it, and the
order. -/
def sendArguments (number session : Nat) (origin : Permissions.Origin) (sender : String)
    (order : Order) : List Argument :=
  [.nat number, .nat session, .str origin.word, .str sender] ++ Request.orderArguments order

/-- The command a finished session job hands the loop: how the session
ended is kept and noted, and its pending tickets audited closed unless the
conversation has ended already (`closeTickets`): the batch of its end, or
`agent-stop`, closed them. -/
def endedCommand (number : Nat) (how : String) : EditorM Unit := do
  if let some conversation← conversation? number then
    closeTickets conversation (Permissions.endedReason how)
  Acp.Table.change number #[.stopped how]
  update number fun conversation =>
      { conversation.closePending with
            ended := conversation.ended.orElse fun _ => some how, turn := none }.noted
        s!"session ended: {how}"

/-- The ending of the session's end, if `batch` holds it. -/
def endingOf (batch : Batch) : Option Ending :=
  batch.events.findSome? fun event =>
    match event with
    | .ended how => some how
    | _ => none

/-- The session job's arguments: the conversation `number`, the agent's name,
the root, the session id to load, if any, and the first prompt, if any. -/
def sessionArguments (number : Nat) (agent root : String)
    (sessionId? firstPrompt? : Option String) : List Argument :=
  [.nat number, .str agent, .str root] ++ Arguments.optionalString sessionId? ++
    Arguments.optionalString firstPrompt?

/-- The session job's arguments read back (`sessionArguments`). -/
def sessionArguments? :
    List Argument → Option (Nat × String × String × Option String × Option String)
  | .nat number :: .str agent :: .str root :: rest => do
    let (sessionId?, rest) ← Arguments.optionalString? rest
    let (firstPrompt?, rest) ← Arguments.optionalString? rest
    if rest.isEmpty then
      some (number, agent, root, sessionId?, firstPrompt?)
    else
      none
  | _ => none

/-- The session job (the module docs): opens the session of the agent named
in its arguments among `agents`, in its root, or, given a session id, loads
that session from the agent's own store; posts it, with its first prompt,
if it has one, and posts each batch, waiting `batchPause` on the job clock
after each. The first prompt goes to the editor thread only in the post of
the opened session, so it is sent after the open and once. -/
def sessionWork (agents : Array Agent) (arguments : List Argument) : Work := fun _ => do
  let some (number, name, root, sessionId?, firstPrompt?) := sessionArguments? arguments
    |
    throw
        s!"{sessionJob}: its arguments are not a conversation, an agent, a root, maybe a session and maybe a first prompt"
  let some agent := Agent.choose agents name
    | return endedCommand number s!"no agent named {name}"
  let reply ←
    match sessionId? with
    | none =>
      AgentsApi.Job.open agent root
    | some sessionId =>
      AgentsApi.Job.load agent root sessionId
  match reply with
  | .error refusal =>
    let failed :=
      if sessionId?.isSome then "the session did not resume" else "the session did not open"
    return endedCommand number s!"{failed}: {refusal.describe}"
  | .ok opened =>
    post
        { command := openedName,
          arguments :=
            .nat number ::
              .bool sessionId?.isSome ::
              (Arguments.optionalString firstPrompt? ++ opened.toArguments) }
    for _ in [0:takeLimit] do
      match ← AgentsApi.Job.next opened.session with
      | .error refusal =>
        return endedCommand number refusal.describe
      | .ok batch =>
        post
            { command := eventsName, arguments := .nat number :: .nat (← now) :: batch.toArguments }
        if let some how := endingOf batch then
          return endedCommand number how.describe
        sleep batchPause
    return endedCommand number s!"no end after {takeLimit} batches"

/-- The command a finished `agent-send` hands the loop: the reply to `order`,
given by `origin` and sent by the command `sender`, applied to the
conversation `number`, an answer's reply audited, and a set of a setting or
of the mode the agent refused said in the echo area under `sender`'s name
(`Settings.refused?`). -/
def sentCommand (number : Nat) (origin : Permissions.Origin) (sender : String) (order : Order)
    (reply : Except Refusal Sent) : EditorM Unit := do
  if let some said := Settings.refused? sender order reply then
    message said
  if let .answer ticket optionId := order then
    Permissions.audit (Permissions.sentRecords number ticket optionId origin reply)
  match order, reply with
  | .prompt _, .ok sent =>
    Acp.Table.change number #[.sent sent.turn]
  | .prompt _, .error _ =>
    Acp.Table.change number #[.sent none]
  | .answer ticket _, .ok _ =>
    Acp.Table.change number #[.answered ticket]
  | _, _ =>
    pure ()
  update number fun conversation =>
      match order, reply with
      | .prompt _, .ok sent =>
        match sent.turn with
        | some turn => conversation.sent turn
        | none => { conversation with awaiting := false }
      | .prompt _, .error refusal =>
        { conversation with awaiting := false }.noted s!"{promptName}: {refusal.describe}"
      | .answer ticket optionId, .ok _ => conversation.answered ticket optionId
      | .answer _ _, .error refusal => conversation.noted s!"{answerName}: {refusal.describe}"
      | .cancel, .error refusal => conversation.noted s!"{cancelName}: {refusal.describe}"
      | _, _ => conversation

/-- `agent-send`: hands its session its order and finishes with the reply. -/
def sendWork (arguments : List Argument) : Work := fun _ => do
  let .nat number :: .nat session :: .str word :: .str sender :: rest := arguments
    |
    throw
        s!"{sendJob}: its arguments are not a conversation, a session, an origin, a sender and an order"
  let some origin := Permissions.Origin.ofWord? word
    | throw s!"{sendJob}: {word} is no origin"
  let some order := Request.order? rest | throw s!"{sendJob}: its arguments hold no order"
  return sentCommand number origin sender order (← AgentsApi.Job.send session order)

/-- Starts `agent-send` with `order` for `conversation`'s session, given by
`origin` and sent by the command `name`, or says under `name` that it is not
open. Whether it started. -/
def sendOrder (name : String) (conversation : Conversation) (order : Order)
    (origin : Permissions.Origin := .user) : EditorM Bool := do
  let some session := conversation.session |
    do
      message s!"{name}: the session is not open yet"
      return false
  match ← startJob sendJob (sendArguments conversation.number session origin name order) with
  | .error refusal =>
    message s!"{name}: {refusal.describe}"
    return false
  | .ok () =>
    return true

/-- `agent-events`: the conversation and a batch of its session's events,
applied; each request it leaves pending decided by the policy and audited,
and a chosen answer sent (the module docs). -/
def eventsCommand (call : Call) : EditorM Unit := do
  let .nat number :: .nat time :: rest := call.arguments | return
  let some batch := Batch.ofArguments? rest | return
  update number (·.applyBatch batch)
  Acp.Table.change number (#[.heardAt time] ++ batch.events.map .event)
  let some conversation ← conversation? number | return
  for (request, option) in ← Permissions.settle conversation batch do
    discard <| sendOrder answerName conversation (.answer request.ticket option.id) .policy
  -- Closed once audited: `recordsOf` read them pending.
  if (endingOf batch).isSome then
    update number (·.closePending)

/-! ## The user's commands -/

/-- What `agent-start` was asked by `call`, as a start request
(`AgentsApi.Start`) with its root optional: a request gives its own root,
agent, first prompt, item, name and `visit`; typed, the root the text
names, if any, the default agent, no prompt, no item, no name, and the
conversation visited. -/
def startAsked (call : Call) : Option String × Start :=
  match Start.ofArguments? call.arguments with
  | some request => (some request.root, request)
  | none =>
    let named :=
      match call.arguments with
      | .str text :: _ => if text.trimAscii.isEmpty then none else some text.trimAscii.toString
      | _ => none
    (named, { root := named.getD "" })

/-- Displays the new conversation buffer `id` for the command `opener` acting
on the view `asking` (`BufferId.display`), with the cursor of the view it is
shown in at the start of the input region, so that view follows the
session's output from its first and the user can type at once (the module
docs, "The buffer"). -/
def displayInRegion (id : BufferId) (asking : ViewId) (opener : String) : EditorM Unit := do
  let .ok view ← id.display asking opener | return
  let .ok text ← id.text | return
  Jumps.placeCursor view (← id.generatedEnd text)

/-- The REPL backend a session of the agent `agent` runs on: the one named
after it, when one is registered, else Claude Code's, which acp always
registers (the module docs). -/
def replBackend (agent : String) : EditorM String := do
  match ← ReplApi.Backend.named agent with
  | some _ =>
    return agent
  | none =>
    return Acp.claudeCode.name

/-- Asks the REPL to open `request` for the command `name`, and answers the
buffer it made, or says under `name` why it made none and answers none
(the module docs, "The chat is a REPL buffer"). The caller keeps its
record and its mirror only once it has a buffer, so a refused open leaves
neither. -/
def openRepl (name : String) (call : Call) (request : ReplApi.Open) : EditorM (Option BufferId) :=
  do
  match ← ReplApi.open call.target request with
  | .ok id =>
    return some id
  | .error refusal =>
    message s!"{name}: {refusal.describe}"
    return none

/-- `conversation` shown in the REPL buffer `id`, marked a REPL buffer's
mirror (`chat`), so the commands find it in its buffer, and act as the
REPL's aliases, before its session's open is linked (`Acp.Repl.link`). -/
def inReplBuffer (conversation : Conversation) (id : BufferId) : Conversation :=
  { conversation with
    buffer := some id.index, chat := true }

/-- `agent-start` (the module docs). -/
def startCommand (call : Call) : EditorM Unit := do
  let (root?, request) := startAsked call
  let item := request.item
  let workspace ←
    match ← AgentsApi.startingWorkspace call.target root? with
    | .ok workspace =>
      pure workspace
    | .error refusal =>
      message refusal.describe
      return
  let some agent ← Agent.named request.agent | message (StartRefusal.noAgent request.agent).describe
  if request.prompt.any (·.trimAscii.isEmpty) then
    message StartRefusal.noPrompt.describe
    return
  let number ← Acp.Table.mint
  let started : Conversation :=
    { number, agent := agent.name, location := workspace.location, item, name := request.name }
  let some id ←
    openRepl startName call
        { backend := ← replBackend agent.name, context := .workspace started.root
          tag := some ({ record := number, agent := agent.name } : Acp.Repl.Tag).encode
          name := some s!"*agent: {agent.name} {workspace.label}*", input := request.prompt
          visit := request.visit, opener := startName } | return
  discard <|
      Acp.Table.add
        { id := number, agent := agent.name, location := workspace.location, item
          userName := request.name }
  save ((started.inReplBuffer id).noted s!"starting {agent.name} in {started.root}")
  Acp.Table.showWaiting

/-- The conversation of `call`'s buffer, or what `name` says when it is
none's. -/
def ofCall? (name : String) (call : Call) : EditorM (Option Conversation) := do
  match ← ofBuffer? call.target.window.buffer with
  | some conversation =>
    return some conversation
  | none =>
    message s!"{name}: {call.target.buffer.name} is not a conversation buffer"
    return none

/-- Sends `text` as `conversation`'s prompt, or says under `agent-prompt`
why it may not be: the session is not open yet, or a turn is in flight.
Once its order started, the prompt is shown. Whether it started: the one
path of `agent-prompt` and `agent-send-input`. -/
def sendPrompt (conversation : Conversation) (text : String) : EditorM Bool := do
  if conversation.session.isNone then
    message s!"{promptName}: the session is not open yet"
    return false
  if conversation.busy then
    message s!"{promptName}: a turn is in flight"
    return false
  if ← sendOrder promptName conversation (.prompt text) then
    update conversation.number (·.prompted text)
    Acp.Table.change conversation.number #[.prompted]
    return true
  return false

/-- `agent-opened`: the conversation, the first prompt the session was
started with, if any, and its opened session. The opening is applied, and
then a first prompt is sent through `sendPrompt`, the one path of
`agent-prompt`: it is carried nowhere else, so it goes out once, and only
now that the session is open. A loaded session is sent none. -/
def openedCommand (call : Call) : EditorM Unit := do
  let .nat number :: .bool loaded :: rest := call.arguments | return
  let some (firstPrompt?, rest) := Arguments.optionalString? rest | return
  let some opened := Opened.ofArguments? rest | return
  update number (·.opened opened loaded)
  Acp.Table.change number #[if loaded then .resumed opened.sessionId else .opened opened.sessionId]
  if let some text := firstPrompt? then
    unless loaded do
      if let some conversation← conversation? number then
        discard <| sendPrompt conversation text

/-- Runs the REPL's command `name` with `arguments` on `call`'s target: an
alias of the chat's command in a REPL buffer (the module docs). -/
def replAlias (name : String) (arguments : List Argument) (call : Call) : EditorM Unit :=
  discard <| runCommand name { target := call.target, arguments }

/-- `agent-prompt` (the module docs): the text is its first argument; an
answer of its prompt comes back with `true` after it. -/
def promptCommand (call : Call) : EditorM Unit := do
  let some conversation ← ofCall? promptName call | return
  match call.arguments with
  | .str text :: rest =>
    if !text.trimAscii.isEmpty then
      if conversation.chat then
        replAlias ReplApi.sendName [.str text] call
      else
        discard <| sendPrompt conversation text
    else
      if rest matches .bool true :: _ then
        message s!"{promptName}: no prompt"
      else
        ask
  | _ =>
    ask
where
  /-- Opens the prompt for a prompt's text, whose answer comes back to
  `agent-prompt`. -/
  ask : EditorM Unit :=
    discard <| prompt promptLabel { command := promptName, arguments := [.bool true] }

/-- `agent-send-input` (the module docs): sends the input region's text,
trimmed (`Input.promptOf?`), as `agent-prompt` sends a prompt, its
refusals `agent-prompt`'s, and once the order started empties the region.
A blank region says there is no prompt; on any refusal the region is left
as it was. -/
def sendInputCommand (call : Call) : EditorM Unit := do
  let some conversation ← ofCall? sendInputName call | return
  if conversation.chat then
    replAlias ReplApi.sendName [] call
    return
  let id := call.target.window.buffer
  let some (_, region) ← Input.regionOf id | message s!"{promptName}: no prompt"
  let some text := Input.promptOf? region | message s!"{promptName}: no prompt"
  if ← sendPrompt conversation text then
    Input.replaceRegion id ""

/-- One press of the prompt history's walk under `name`: `step` decides
from the conversation's items, the walk it holds and the region's text
(`Acp/Conversation/History.lean`); a shown text replaces the region, the
cursor goes to the region's end and the walk is kept, or dropped once it
ended; a refusal leaves the region, the cursor and the walk as they are. -/
def walkHistory (name : String) (step : Conversation → Option History.Walk → String → History.Step)
    (call : Call) : EditorM Unit := do
  let some conversation ← ofCall? name call | return
  if conversation.chat then
    replAlias
        (if name == previousPromptName then ReplApi.previousInputName else ReplApi.nextInputName) []
        call
    return
  let id := call.target.window.buffer
  let some (start, region) ← Input.regionOf id | message s!"{name}: no input region"
  match step conversation (← walk? conversation.number) region with
  | .show text walk =>
    Input.replaceRegion id text
    Jumps.placeCursor call.target.window.id (start + text.utf8ByteSize)
    match walk with
    | some walk =>
      saveWalk walk
    | none =>
      dropWalk conversation.number
  | .noEarlier =>
    message s!"{name}: no earlier prompt"
  | .noNewer =>
    message s!"{name}: no newer prompt"

/-- `agent-previous-prompt` (localleader `P`, the module docs): puts the
prompt sent before the one shown in the input region, the newest first. -/
def previousPromptCommand (call : Call) : EditorM Unit :=
  walkHistory previousPromptName
    (fun conversation => History.previous conversation.number conversation.items) call

/-- `agent-next-prompt` (localleader `N`, the module docs): puts the next
newer sent prompt in the input region, and past the newest the text it held
before the walk began. -/
def nextPromptCommand (call : Call) : EditorM Unit :=
  walkHistory nextPromptName (fun conversation => History.next conversation.items) call

/-- Answers the permission request `ticket` of `conversation` with the
option `optionId`, the user's answer, or says under `name` why not: the
ticket is not pending, or the request did not offer the option. The one
path of `agent-answer` and `agent-queue-answer`. -/
def answerTicket (name : String) (conversation : Conversation) (ticket : Nat) (optionId : String) :
    EditorM Unit := do
  match conversation.permission? ticket with
  | some (_, options, .pending) =>
    if options.any (·.id == optionId) then
      match conversation.repl with
      | some session =>
        Acp.Repl.answer session ticket optionId
      | none =>
        discard <| sendOrder name conversation (.answer ticket optionId)
    else
      message s!"{name}: the request {ticket} offers no option {optionId}"
  | _ =>
    message s!"{name}: no permission request {ticket} is pending"

/-- `agent-answer <ticket> <option-id>` (the module docs): typed, its one
text argument split at spaces; run by a permission option's span, the
ticket and the option's id as two arguments, the id kept whole. With a
third argument, a REPL session's number, as a REPL item's option span runs
it, it answers that REPL session's request (`Acp.Repl.answer`), whatever
the calling buffer. -/
def answerCommand (call : Call) : EditorM Unit := do
  if let .nat ticket :: .str optionId :: .nat session :: _ := call.arguments then
    Acp.Repl.answer session ticket optionId
    return
  let some conversation ← ofCall? answerName call | return
  match call.arguments with
  | .nat ticket :: .str optionId :: _ =>
    answerTicket answerName conversation ticket optionId
  | arguments =>
    let words :=
      match arguments with
      | .str text :: _ => (text.splitOn " ").filter fun (word : String) => !word.isEmpty
      | _ => []
    let [ticketText, optionId] := words
      | message s!"{answerName}: give a ticket and an option's id"
    let some ticket := ticketText.toNat? | message s!"{answerName}: {ticketText} is no ticket"
    answerTicket answerName conversation ticket optionId

/-- `agent-queue` (the module docs). -/
def queueCommand (call : Call) : EditorM Unit := do
  let some (workspace, project) := (← editorState).workspaceOf? call.target.window.buffer
    | message s!"{queueName}: {call.target.buffer.name} has no workspace"
  Permissions.showQueue call.target.window.id workspace.location project queueName

/-- Answers, under `name`, the request `ticket` of the conversation
`number` with `optionId`, the answer typed at `askAnswer`'s prompt or
given to the command: refused as not pending when the conversation is
gone, and as no option when the answer is empty; otherwise as
`agent-answer` answers (`answerTicket`). -/
def answerTyped (name : String) (number ticket : Nat) (optionId : String) : EditorM Unit := do
  let some conversation ←
    conversation? number | message s!"{name}: no permission request {ticket} is pending"
  if optionId.isEmpty then
    message s!"{name}: no option"
  else
    answerTicket name conversation ticket optionId

/-- Asks `Answer <ticket> (<ids>): ` for the option, one of `options`, to
answer the request `ticket` of the conversation `number` with, the answer
going to the command `name` with the conversation and the ticket after it,
so it answers the request it asked about whatever changed while the prompt
was open. -/
def askAnswer (name : String) (number ticket : Nat) (options : Array PermissionOption) :
    EditorM Unit := do
  let ids := ", ".intercalate (options.toList.map (·.id))
  discard <|
      prompt s!"Answer {ticket} ({ids}): "
        { command := name, arguments := [.nat number, .nat ticket] }

/-- `agent-queue-answer [option-id]` (the module docs): the option's id is
its first argument; a prompt's answer comes back with the conversation and
the ticket after it. -/
def queueAnswerCommand (call : Call) : EditorM Unit := do
  match call.arguments with
  | .str text :: .nat number :: .nat ticket :: _ =>
    answerTyped queueAnswerName number ticket text.trimAscii.toString
  | arguments =>
    let text :=
      match arguments with
      | .str text :: _ => text.trimAscii.toString
      | _ => ""
    let some (project, found) ←
      Permissions.queueOf?
          call.target.window.buffer | message s!"{queueAnswerName}: no request on this line"
    let some row ←
      Generated.cursorRow call.target.window.id
          call.target.buffer.text | message s!"{queueAnswerName}: no request on this line"
    let some (number, ticket) := ((Permissions.render (← chosenView) project found).2[row]?).join
      | message s!"{queueAnswerName}: no request on this line"
    if !text.isEmpty then
      answerTyped queueAnswerName number ticket text
    else
      let options :=
        ((found.find? fun entry =>
                  entry.conversation == number && entry.request.ticket == ticket).map
              (·.request.options)).getD
          #[]
      askAnswer queueAnswerName number ticket options

/-- Shows, under `name`, the agents list of the focused buffer's project,
with its archived sessions when `all`: `agent-list` and `agent-list-all`
(the module docs). -/
def showListOf (name : String) (all : Bool) (call : Call) : EditorM Unit := do
  let some (workspace, project) := (← editorState).workspaceOf? call.target.window.buffer
    | message s!"{name}: {call.target.buffer.name} has no workspace"
  Acp.Table.showList call.target.window.id workspace.location project name (all := all)

/-- `agent-list` (the module docs): with its prefix, a leading `true`, as
`agent-list!` hands it, the every-project list, which needs no
workspace. -/
def listCommand (call : Call) : EditorM Unit :=
  match call.arguments with
  | .bool true :: _ => Acp.Table.showEveryList call.target.window.id listName
  | _ => showListOf listName false call

/-- `agent-list-all` (the module docs). -/
def listAllCommand (call : Call) : EditorM Unit :=
  showListOf listAllName true call

/-- The agent on the cursor's row of the agents list `call` is in, or what
the command `name` says when there is none: on a header or group row, or
in a buffer that is no agents list, there is no agent on the line. The
row is read from the list's map of rows drawn with its own filter
(`Acp.Table.listed?`), so it matches the text. -/
def rowAgent (name : String) (call : Call) : EditorM (Except String AgentRecord) := do
  match ← Acp.Table.rowRecord? call.target with
  | none =>
    return .error s!"{name}: no agent on this line"
  | some (id, none) =>
    return .error s!"{name}: no agent {id}"
  | some (_, some record) =>
    return .ok record

/-- The agent `agent-visit` asked from `call` visits: the id its text
names, or the agent on the cursor's row of an agents list; or what it says
when there is none. -/
def visitedAgent (call : Call) : EditorM (Except String AgentRecord) := do
  let named :=
    match call.arguments with
    | .str text :: _ => if text.trimAscii.isEmpty then none else some text.trimAscii.toString
    | _ => none
  match named with
  | some text =>
    let some id := text.toNat? | return .error s!"{visitName}: {text} is no agent's id"
    let some (_, record) ← Acp.Table.locate? id | return .error s!"{visitName}: no agent {id}"
    return .ok record
  | none =>
    rowAgent visitName call

/-- Resumes, for the command `name`, the session `sessionId` of `record` in
a conversation of its id, in a new REPL buffer shown for `call` with the
opener `name`, whatever buffer `buffer?` an earlier session was shown in:
acp's backend loads it from the agent's own store (the module docs). Its
refusals are said under `name`. -/
def resume (name : String) (call : Call) (record : AgentRecord) (sessionId : String)
    (buffer? : Option Nat) : EditorM Unit := do
  let state ← editorState
  let some workspace := state.workspaces.workspace? record.location
    | message s!"{name}: {record.location.describe} is no workspace"
  unless workspace.location.can.runCommands do
    message
        s!"{name}: {workspace.label} is {workspace.location.describe}, where commands cannot run"
    return
  let resumed : Conversation :=
    { number := record.id, agent := record.agent, location := record.location
      sessionId := some sessionId, item := record.item, name := record.userName }
  -- Always a new REPL buffer: one an earlier session was shown in keeps
  -- what it shows, and the user closes it.
  let _ := buffer?
  let some id ←
    openRepl name call
        { backend := ← replBackend record.agent, context := .workspace resumed.root
          resume := some sessionId
          tag := some ({ record := record.id, agent := record.agent } : Acp.Repl.Tag).encode
          name := some s!"*agent: {record.agent} {workspace.label}*", opener := name } | return
  save
      ((resumed.inReplBuffer id).noted
        s!"resuming {record.agent} session {sessionId} in {resumed.root}")
  Acp.Table.change record.id #[.resuming]

/-- Visits `record` for the command `name` (the module docs): shows its
conversation's buffer for the opener `name`, with no display rule matching
where `fallback` says, a new window in the stack unless the caller gives
another, and marks it seen; or resumes its session (`resume`); or says
under `name` why not (`Acp/Table/Visit.lean`). The one visit of
`agent-visit`, `agent-switch`, the conversation's next and previous session
and `agent-next-waiting`. -/
def visitRecord (name : String) (call : Call) (record : AgentRecord)
    (fallback : DisplayTarget := .stack) : EditorM Unit := do
  match Acp.Table.Visit.decide record (← conversation? record.id) with
  | .show index =>
    discard <| (BufferId.mk index).display call.target.window.id name (fallback := fallback)
    Acp.Table.change record.id #[.seen]
  | .resume sessionId buffer? =>
    resume name call record sessionId buffer?
  | .refuse words =>
    message s!"{name}: {words}"

/-- `agent-visit [id]` (the module docs). -/
def visitCommand (call : Call) : EditorM Unit := do
  match ← visitedAgent call with
  | .ok record =>
    visitRecord visitName call record
  | .error said =>
    message said

/-- Every project's sessions in the order across projects, as they stand
now (`Acp.Table.everyOrder`). -/
def everyOrderNow : EditorM (Array Acp.Table.Placed) := do
  return Acp.Table.everyOrder (← Acp.Table.everyNamed)

/-- Opens `agent-switch`'s prompt over every project's sessions, their
ages read at `time` on the job clock: the command the job `agent-switch-ask`
hands the loop (the module docs). With no session, says so and opens
none. -/
def askSwitch (time : Nat) : EditorM Unit := do
  let order ← everyOrderNow
  if order.isEmpty then
    message s!"{switchName}: no sessions"
    return
  let candidates :=
    Acp.Table.switchCandidates order fun record => record.lastActivity.map (time - ·)
  if let .error refusal←
      prompt switchLabel { command := switchName } (sources :=
        [.given (Completion.Source.fixed "agent-sessions" "agent-session" candidates)]) then
    message s!"{switchName}: {refusal.describe}"

/-- The job `agent-switch-ask`: reads the job clock and hands the loop the
command that opens `agent-switch`'s prompt with that time. -/
def switchWork (_ : List Argument) : Work := fun _ => do
  return askSwitch (← now)

/-- `agent-switch [text]` (the module docs): with text, visits the session
its first word names; with none, asks for one. -/
def switchCommand (call : Call) : EditorM Unit := do
  let text :=
    match call.arguments with
    | .str text :: _ => text.trimAscii.toString
    | _ => ""
  if text.isEmpty then
    if let .error refusal← startJob switchJob [] (key := some switchJob) then
      message s!"{switchName}: {refusal.describe}"
    return
  let first := ((text.splitOn " ").headD "").trimAscii.toString
  let some id := first.toNat? | message s!"{switchName}: no session {text}"
  let some (_, record) ← Acp.Table.locate? id | message s!"{switchName}: no session {text}"
  visitRecord switchName call record (fallback := .focused)

/-- Visits, under `name`, the session after the conversation `call` is in
in the order across projects, or before it when not `forward`, as the run
of steps held sees it (the module docs; `Acp.Table.step`), and keeps the
run after the step: in the asking window, unless a display rule says
otherwise. Outside a conversation, and at either end, says so and visits
nothing. -/
def stepSession (name : String) (forward : Bool) (call : Call) : EditorM Unit := do
  let some mirror ←
    ofBuffer? call.target.window.buffer | message s!"{name}: not in an agent conversation"
  match Acp.Table.step (← Acp.Table.everyNamed) (← Acp.Table.stepping) mirror.number forward with
  | some (placed, run) =>
    Workspace.setUnscoped Acp.Table.steppingStore (some run)
    visitRecord name call placed.record (fallback := .focused)
  | none =>
    message s!"{name}: no {if forward then "next" else "previous"} session"

/-- `agent-next-session` (the module docs). -/
def nextSessionCommand (call : Call) : EditorM Unit :=
  stepSession nextSessionName true call

/-- `agent-previous-session` (the module docs). -/
def previousSessionCommand (call : Call) : EditorM Unit :=
  stepSession previousSessionName false call

/-- `agent-next-waiting` (the module docs): visits the first waiting
session in the order across projects other than the conversation it is
pressed in, if any, in the asking window unless a display rule says
otherwise; or says no other session is waiting. -/
def nextWaitingCommand (call : Call) : EditorM Unit := do
  let mirror ← ofBuffer? call.target.window.buffer
  match Acp.Table.firstWaiting (← everyOrderNow) (mirror.map (·.number)) with
  | some placed =>
    visitRecord nextWaitingName call placed.record (fallback := .focused)
  | none =>
    message s!"{nextWaitingName}: no other session is waiting"

/-- The setting `agent-set-option` offers under `id` in `conversation`, or
none, said in the echo area. -/
def offeredSetting? (conversation : Conversation) (id : String) : EditorM (Option Setting) := do
  match Settings.setting? conversation.settings id with
  | some setting =>
    return some setting
  | none =>
    message s!"{setOptionName}: the session offers no setting {id}"
    return none

/-- Sends the set of `setting` to the value `text` names
(`Settings.resolveValue`) for `conversation`'s session, or says that a
blank text gives no value. -/
def setSetting (conversation : Conversation) (setting : Setting) (text : String) : EditorM Unit :=
  do
  let text := text.trimAscii.toString
  if text.isEmpty then
    message s!"{setOptionName}: no value for {setting.id}"
  else
    discard <|
        sendOrder setOptionName conversation
          (.setConfigOption setting.id (Settings.resolveValue setting text))

/-- Opens the prompt `<setting name>: ` over `setting`'s choices, whose
answer goes to `agent-set-option-value` with the setting's id after it, or
says why it could not. -/
def askValue (setting : Setting) : EditorM Unit := do
  if let .error refusal←
      prompt s!"{setting.name}: " { command := setOptionValueName, arguments := [.str setting.id] }
        (sources :=
        [.given
            (Completion.Source.fixed "agent-setting-values" "agent-setting-value"
              (Settings.choiceCandidates setting))]) then
    message s!"{setOptionName}: {refusal.describe}"

/-- `agent-set-option [setting [value]]` (the module docs): typed, its one
text split at spaces; the answer of its prompt for a setting comes back
with `true` after it. -/
def setOptionCommand (call : Call) : EditorM Unit := do
  let some conversation ← ofCall? setOptionName call | return
  if conversation.session.isNone then
    message s!"{setOptionName}: the session is not open yet"
    return
  if (Settings.offered conversation.settings).isEmpty then
    message s!"{setOptionName}: the session offers no settings"
    return
  let (words, answered) :=
    match call.arguments with
    | .str text :: rest =>
      ((text.splitOn " ").filter fun (word : String) => !word.isEmpty, rest matches .bool true :: _)
    | _ => ([], false)
  match words with
  | [] =>
    if answered then
      message s!"{setOptionName}: no setting"
    else
      if let .error refusal←
          prompt settingLabel { command := setOptionName, arguments := [.bool true] } (sources :=
            [.given
                (Completion.Source.fixed "agent-settings" "agent-setting"
                  (Settings.settingCandidates conversation.settings))]) then
        message s!"{setOptionName}: {refusal.describe}"
  | [id] =>
    let some setting ← offeredSetting? conversation id | return
    askValue setting
  | [id, value] =>
    let some setting ← offeredSetting? conversation id | return
    setSetting conversation setting value
  | _ =>
    message s!"{setOptionName}: give a setting and a value"

/-- `agent-set-option-value <value> <setting>`, the continuation of a
setting's prompt of values (the module docs). -/
def setOptionValueCommand (call : Call) : EditorM Unit := do
  let some conversation ← ofCall? setOptionName call | return
  let .str text :: .str id :: _ := call.arguments | return
  let some setting ← offeredSetting? conversation id | return
  setSetting conversation setting text

/-- The provider of `agent-settings` (`Acp/Conversation/SettingsMenu.lean`):
the rows of the conversation of the origin's buffer, read from memory, so it
has no refresh; it keeps what each row opens with
(`SettingsMenu.opening`), which the suffix compares with. -/
def settingsProvider : TransientApi.Provider :=
  { name := SettingsMenu.name
    compute := fun call t => do
      let conversation? ← ofBuffer? call.target.window.buffer
      if let some conversation := conversation? then
        saveOpening (SettingsMenu.opening conversation)
      return SettingsMenu.provided conversation? t }

/-- What the launcher's provider reads of the editor from the origin of
`call` (`Acp/Launcher.lean`): the registered agents' names, the root and
label of each workspace a session of the origin buffer's project may start
in (`AgentsApi.startableWorkspaces`, the rule `agent-start` accepts a root
by), the origin's own root, and the project's agent table. With no
workspace, the agents alone. -/
def launcherScene (call : Call) : EditorM Launcher.Scene := do
  let state ← editorState
  let agents := (← Extension.values Agent).map (·.name)
  let some (own, project) := state.workspaceOf? call.target.window.buffer | return { agents }
  let places :=
    (AgentsApi.startableWorkspaces project.identity
          (state.workspaces.workspaces.map Prod.fst)).filterMap
      fun (workspace : Workspace) =>
      workspace.location.root?.map fun root => { root := root.toString, label := workspace.label }
  return {
      agents, places, own := own.location.root?.map (·.toString)
      records := ← Acp.Table.records project.identity }

/-- The provider of `agent-new` (`Acp/Launcher.lean`): its rows and the
values they open on, of the editor as `launcherScene` reads it from the
origin. It reads memory alone, so it has no refresh. -/
def launcherProvider : TransientApi.Provider :=
  { name := Launcher.name
    compute := fun call t => do
      return Launcher.provided (← launcherScene call) t }

/-- `agent-new-start` (with `visit` true) and `agent-new-start-background`
(false), the suffixes of `agent-new`: ask for the session the values they
are handed describe (`Launcher.request`) with `AgentsApi.start`, as any
package does, never through acp's `agent-start` directly, so the launcher
is a front end to the start request. -/
def launch (visit : Bool) (call : Call) : EditorM Unit := do
  let own :=
    ((← editorState).workspaceOf? call.target.window.buffer).bind fun (workspace, _) =>
      workspace.location.root?.map (·.toString)
  discard <|
      AgentsApi.start call.target
        (Launcher.request (TransientApi.Chosen.optionValue? call) own visit)

/-- `agent-settings-apply`, the suffix of `agent-settings` (the module
docs): sends one order a row whose value it is handed differs from the
value it opened with, or says why it sends none. -/
def settingsApplyCommand (call : Call) : EditorM Unit := do
  let name := SettingsMenu.applyName
  let some conversation ← ofCall? name call | return
  if conversation.ended.isSome then
    message s!"{name}: the session has ended"
    return
  if conversation.session.isNone then
    message s!"{name}: the session is not open yet"
    return
  if (SettingsMenu.rows conversation).isEmpty then
    message s!"{name}: the session offers no settings"
    return
  let openedWith := ((← opening? conversation.number).map (·.values)).getD #[]
  dropOpening conversation.number
  let orders := SettingsMenu.orders conversation openedWith (TransientApi.Chosen.optionValue? call)
  if orders.isEmpty then
    message s!"{name}: nothing changed"
    return
  for order in orders do
    discard <| sendOrder name conversation order

/-- `agent-cancel` (the module docs). -/
def cancelCommand (call : Call) : EditorM Unit := do
  let some conversation ← ofCall? cancelName call | return
  if conversation.chat then
    replAlias ReplApi.interruptName [] call
    return
  if conversation.turn.isSome then
    discard <| sendOrder cancelName conversation .cancel
  else
    message s!"{cancelName}: no turn in flight"

/-- Stops the session of `conversation`: a REPL session's by the backend's
own stop (`acp-repl-halt`), so the REPL shows its end; a REPL buffer's
mirror no session of which is linked yet is ended now, and its session
is stopped when its open is posted (`Acp.Repl.relink`); otherwise cancels
its job by its key, which ends its child, closes its pending tickets and
notes `session stopped`. The one path of `agent-stop` and
`agent-list-stop`. -/
def stopConversation (conversation : Conversation) : EditorM Unit := do
  if let some session := conversation.repl then
    match ← startJob Acp.Repl.haltJob [.nat session] with
    | .error refusal =>
      message s!"{stopName}: {refusal.describe}"
    | .ok () =>
      pure ()
    return
  if conversation.chat then
    if let some (after, changes) :=
        Acp.Repl.onStoppedUnlinked conversation Permissions.stoppedReason then
      update conversation.number fun _ => after
      Acp.Table.change conversation.number changes
    return
  cancelJob (sessionKey conversation.number)
  closeTickets conversation Permissions.stoppedReason
  Acp.Table.change conversation.number #[.stopped "session stopped"]
  update conversation.number fun conversation =>
      { conversation.closePending with
            ended := conversation.ended.orElse fun _ => some "stopped", turn := none
            awaiting := false }.noted
        "session stopped"

/-- `agent-stop` (the module docs). -/
def stopCommand (call : Call) : EditorM Unit := do
  let some conversation ← ofCall? stopName call | return
  stopConversation conversation

/-- The agent on the cursor's row of the agents list of `call`
(`rowAgent`), or none, what the command `name` says of it said in the echo
area. -/
def agentOnRow (name : String) (call : Call) : EditorM (Option AgentRecord) := do
  match ← rowAgent name call with
  | .ok record =>
    return some record
  | .error said =>
    message said
    return none

/-- The records and the map of rows of the agents list `call` is in, or
none, said under `name` in the echo area. -/
def listCall? (name : String) (call : Call) :
    EditorM (Option (Array AgentRecord × Array (Option Nat))) := do
  let found ← Acp.Table.listed? call.target.window.buffer
  if found.isNone then
    message s!"{name}: not in an agents list"
  return found

/-- Moves the cursor, under `name`, to the session row `step` finds from its
row in the agents list's map of rows, a row inside a folded group hidden;
or says there is no `which` session and leaves it. -/
def moveSession (name which : String) (step : Array (Option Nat) → (Nat → Bool) → Nat → Option Nat)
    (call : Call) : EditorM Unit := do
  let some (_, map) ← listCall? name call | return
  let text := call.target.buffer.text
  let row := (← Generated.cursorRow call.target.window.id text).getD 0
  let shown ← call.target.window.buffer.shownFolds
  match step map (fun row => (Fold.cover shown row).isSome) row with
  | some target =>
    Jumps.placeCursor call.target.window.id (← text.offsetOf ⟨target, 0⟩)
  | none =>
    message s!"{name}: no {which} session"

/-- `agent-list-next` (the module docs). -/
def listNextCommand (call : Call) : EditorM Unit :=
  moveSession listNextName "next" Acp.Table.nextSession call

/-- `agent-list-previous` (the module docs). -/
def listPreviousCommand (call : Call) : EditorM Unit :=
  moveSession listPreviousName "previous" Acp.Table.previousSession call

/-- `agent-list-answer [option-id]` (the module docs): the option's id is
its first argument; a prompt's answer comes back with the conversation and
the ticket after it. -/
def listAnswerCommand (call : Call) : EditorM Unit := do
  match call.arguments with
  | .str text :: .nat number :: .nat ticket :: _ =>
    answerTyped listAnswerName number ticket text.trimAscii.toString
  | arguments =>
    let some record ← agentOnRow listAnswerName call | return
    let none_ := s!"{listAnswerName}: {record.name} has no pending permission"
    let some (conversation, request) :=
      Acp.Table.rowRequest (← conversations) record.id | message none_
    let text :=
      match arguments with
      | .str text :: _ => text.trimAscii.toString
      | _ => ""
    if text.isEmpty then
      askAnswer listAnswerName conversation.number request.ticket request.options
    else
      answerTicket listAnswerName conversation request.ticket text

/-- `agent-list-stop` (the module docs). -/
def listStopCommand (call : Call) : EditorM Unit := do
  let some record ← agentOnRow listStopName call | return
  let some conversation := Acp.Table.liveOf (← conversations) record.id
    | message s!"{listStopName}: {record.name} is not running"
  stopConversation conversation

/-- `agent-list-rename [name]` (the module docs): the name is its first
argument; a prompt's answer comes back with the agent's id after it. -/
def listRenameCommand (call : Call) : EditorM Unit := do
  match call.arguments with
  | .str text :: .nat id :: _ =>
    Acp.Table.change id #[.renamed text]
  | arguments =>
    let some record ← agentOnRow listRenameName call | return
    match arguments with
    | .str text :: _ =>
      if !text.trimAscii.isEmpty then
        Acp.Table.change record.id #[.renamed text]
        return
    | _ =>
      pure ()
    discard <|
        prompt s!"Rename {record.id}: " { command := listRenameName, arguments := [.nat record.id] }
          (initial := record.name)

/-- `agent-list-archive` (the module docs). -/
def listArchiveCommand (call : Call) : EditorM Unit := do
  let some record ← agentOnRow listArchiveName call | return
  if record.archived then
    message s!"{listArchiveName}: {record.name} is archived already"
  else
    if !record.archivable then
      message s!"{listArchiveName}: {record.name} is running; stop it first (k)"
    else
      Acp.Table.change record.id #[.archived]

/-- Narrows the agents list `buffer` to the names holding `text`, trimmed,
or clears its narrowing when that is empty, and writes the lists again;
nothing once the buffer is no agents list. -/
def narrowList (buffer : BufferId) (text : String) : EditorM Unit := do
  unless (← Acp.Table.listBuffers).contains buffer.index do
    return
  let trimmed := text.trimAscii.toString
  Acp.Table.setFilter buffer
      { ← Acp.Table.filterOf buffer with name := if trimmed.isEmpty then none else some trimmed }
  Acp.Table.redrawLists

/-- `agent-list-narrow [text]` (the module docs): the text is its first
argument; a prompt's answer comes back with the list's buffer after it. -/
def listNarrowCommand (call : Call) : EditorM Unit := do
  match call.arguments with
  | .str text :: .nat index :: _ =>
    narrowList ⟨index⟩ text
  | arguments =>
    let some _ ← listCall? listNarrowName call | return
    let buffer := call.target.window.buffer
    match arguments with
    | .str text :: _ =>
      if !text.trimAscii.isEmpty then
        narrowList buffer text
        return
    | _ =>
      pure ()
    let current := ((← Acp.Table.filterOf buffer).name).getD ""
    discard <|
        prompt "Narrow to names containing: "
          { command := listNarrowName, arguments := [.nat buffer.index] } (initial := current)

/-- `agent-list-refresh` (the module docs). -/
def listRefreshCommand (call : Call) : EditorM Unit := do
  let some _ ← listCall? listRefreshName call | return
  Acp.Table.redrawLists
  Acp.Table.startClock none

/-- The tool call `id` of `conversation`, as it stands, if it has one. -/
def callNamed? (conversation : Conversation) (id : String) : Option ToolCall :=
  conversation.items.findSome? fun item =>
    match item with
    | .toolCall held => if held.id == id then some held else none
    | _ => none

/-- The conversation of `call`'s buffer and the tool call on its cursor's
row: in a REPL buffer, the call of a fold covering the row
(`Acp.Repl.callAt`); otherwise read from the map of rows of what the buffer
shows (`Redraw.rowMapFor`); or none, and what `name` says, off a call. -/
def callAtCursor (name : String) (call : Call) : EditorM (Option (Conversation × ToolCall)) := do
  let some conversation ← ofCall? name call | return none
  let row ← Generated.cursorRow call.target.window.id call.target.buffer.text
  if conversation.chat then
    let covered ← call.target.window.buffer.foldsCovered
    match (row.bind (Acp.Repl.callAt covered ·)).bind (callNamed? conversation) with
    | some held =>
      return some (conversation, held)
    | none =>
      message s!"{name}: no tool call on this line"
      return none
  -- A fresh render's rows are the buffer's: its prompts and messages as
  -- the documents its buffer keeps describe them.
  let kept ←
    match conversation.buffer with
    | some index =>
      Rendered.kept ⟨index⟩ conversation
    | none =>
      pure Rendered.none
  let map := Redraw.rowMapFor (← chosenView) kept conversation (← shown? conversation.number)
  match (row.bind (map[·]?)).join.bind (callNamed? conversation) with
  | some held =>
    return some (conversation, held)
  | none =>
    message s!"{name}: no tool call on this line"
    return none

/-- `agent-follow-call` (the module docs): follows the location of the tool
call on the cursor's row as its span does (`callTarget`,
`Links.followTarget`), so the jump is recorded and the file visited in
the editor, never handed to the system opener. A call with no location
names no file; one whose first location's path is relative is refused
with that path, since only an absolute one is followed. -/
def followCallCommand (call : Call) : EditorM Unit := do
  let some (_, held) ← callAtCursor followCallName call | return
  match callTarget held, held.locations[0]? with
  | some target, _ =>
    Links.followTarget call target
  | none, some (path, _) =>
    message s!"{followCallName}: {path} is not an absolute path, so it cannot be opened"
  | none, none =>
    message s!"{followCallName}: the tool call names no file"

/-- `agent-activate`, the activate of the minor mode `agent-chat` and of the
conversation mode (the module docs): in a REPL buffer, follows the tool
call on the cursor's row (`agent-follow-call`), and anywhere else runs
`repl-activate`, so the REPL's region still sends. In the old buffer:
with the cursor's head in the input area, at or after the transcript's end
(`Input.inInput`), sends the region (`sendInputCommand`); anywhere else
follows the tool call on its row (`followCallCommand`), so its messages are
`agent-follow-call`'s. -/
def activateCommand (call : Call) : EditorM Unit := do
  if let some conversation← ofBuffer? call.target.window.buffer then
    if conversation.chat then
      let row ← Generated.cursorRow call.target.window.id call.target.buffer.text
      let covered ← call.target.window.buffer.foldsCovered
      if (row.bind (Acp.Repl.callAt covered ·)).isSome then
        followCallCommand call
      else
        replAlias ReplApi.activateName [] call
      return
  let text := call.target.buffer.text
  let (_, transcriptEnd?) ← Generated.followedLines call.target.window.buffer text Input.markerBytes
  match ← Links.headOf call, transcriptEnd? with
  | some head, some transcriptEnd =>
    if Input.inInput head transcriptEnd then
      sendInputCommand call
    else
      followCallCommand call
  | _, _ =>
    followCallCommand call

/-- `agent-show-output <id> [n]` (the module docs): shows the tool call `id`
of REPL session `n` whole, as the REPL item's span runs it; typed with only
the id, of the conversation of the call's buffer, a REPL buffer's by its
session. -/
def showOutputCommand (call : Call) : EditorM Unit := do
  if let [.str id, .nat session] := call.arguments then
    showWhole session id
    return
  let some conversation ← ofCall? showOutputName call | return
  let id :=
    match call.arguments with
    | .str id :: _ => id
    | _ => ""
  if (callNamed? conversation id).isSome then
    match conversation.repl with
    | some session =>
      showWhole session id
    | none =>
      update conversation.number (·.shownWhole id)
  else
    message s!"{showOutputName}: no tool call {id}"
where
  /-- Starts `acp-repl-show-output` for the call `id` of REPL session
  `session`. -/
  showWhole (session : Nat) (id : String) : EditorM Unit := do
    match ← startJob Acp.Repl.showOutputJob [.nat session, .str id] with
    | .error refusal =>
      message s!"{showOutputName}: {refusal.describe}"
    | .ok () =>
      pure ()

/-! ## Moving around a conversation -/

/-- The name of the command that moves to the next turn, the mode's
`nextItem`. -/
def nextTurnName : String :=
  "agent-next-turn"

/-- The name of the command that moves to the previous turn, the mode's
`previousItem`. -/
def previousTurnName : String :=
  "agent-previous-turn"

/-- The name of the command that moves to the next code block. -/
def nextCodeName : String :=
  "agent-next-code"

/-- The name of the command that moves to the previous code block. -/
def previousCodeName : String :=
  "agent-previous-code"

/-- The name of the command that copies the code block at the cursor. -/
def copyCodeName : String :=
  "agent-copy-code"

/-- Where the turns and the code blocks of the conversation of `call`'s
buffer are (`Acp/Conversation/Navigate.lean`): the byte each turn starts
at and each code block's range, read from the record of what the buffer
shows, or a fresh render's (`Redraw.startsFor`), and the documents the
buffer keeps; or none, and what `name` says, in a buffer that is no
conversation's. -/
def landmarks (name : String) (call : Call) : EditorM (Option (Array Nat × Array (Nat × Nat))) := do
  let some conversation ← ofCall? name call | return none
  let kept ←
    match conversation.buffer with
    | some index =>
      Rendered.kept ⟨index⟩ conversation
    | none =>
      pure Rendered.none
  let view ← chosenView
  let starts := Redraw.startsFor view kept conversation (← shown? conversation.number)
  return some
      (Navigate.turnStarts conversation starts, Navigate.codeBlocks view kept conversation starts)

/-- Whether `call`'s buffer is a REPL buffer of a mirror. -/
def inRepl (call : Call) : EditorM Bool := do
  return (← ofBuffer? call.target.window.buffer).any (·.chat)

/-- The code blocks of `call`'s buffer: a REPL buffer's from its folds
(`Acp.Repl.codeBlocks`), the old buffer's from its landmarks; or none, and
what `name` says, in a buffer that is no conversation's. -/
def codeBlocksOf (name : String) (call : Call) : EditorM (Option (Array (Nat × Nat))) := do
  let some conversation ← ofCall? name call | return none
  if conversation.chat then
    return some (Acp.Repl.codeBlocks (← call.target.window.buffer.foldsCovered))
  return (← landmarks name call).map (·.2)

/-- Moves the cursor of `call`'s view to `target`, the first byte of a turn
or a code block, or says under `name` that there is no `what` `side` the
cursor. With `reveal`, the folded ranges holding the landing are unfolded
first. A move is no jump. -/
def moveTo (name what side : String) (reveal : Bool) (call : Call) (target : Option Nat) :
    EditorM Unit := do
  match target with
  | some offset =>
    if reveal then
      call.target.window.buffer.reveal offset
    Jumps.placeCursor call.target.window.id offset
  | none =>
    message s!"{name}: no {what} {side} the cursor"

/-- `agent-next-turn`, the mode's `nextItem`: puts the cursor on the first
byte of the next turn, or says there is none; it never wraps. -/
def nextTurnCommand (call : Call) : EditorM Unit := do
  if ← inRepl call then
    replAlias ReplApi.nextTurnName [] call
    return
  let some (turns, _) ← landmarks nextTurnName call | return
  let some head ← Links.headOf call | return
  moveTo nextTurnName "turn" "after" false call (Navigate.after turns head)

/-- `agent-previous-turn`, the mode's `previousItem`: puts the cursor on the
first byte of the turn before it, or says there is none. -/
def previousTurnCommand (call : Call) : EditorM Unit := do
  if ← inRepl call then
    replAlias ReplApi.previousTurnName [] call
    return
  let some (turns, _) ← landmarks previousTurnName call | return
  let some head ← Links.headOf call | return
  moveTo previousTurnName "turn" "before" false call (Navigate.before turns head)

/-- `agent-next-code`: puts the cursor on the first byte of the next code
block, shown, or says there is none. -/
def nextCodeCommand (call : Call) : EditorM Unit := do
  let some blocks ← codeBlocksOf nextCodeName call | return
  let some head ← Links.headOf call | return
  moveTo nextCodeName "code block" "after" true call (Navigate.after (blocks.map (·.1)) head)

/-- `agent-previous-code`: puts the cursor on the first byte of the code
block before it, shown, or says there is none. -/
def previousCodeCommand (call : Call) : EditorM Unit := do
  let some blocks ← codeBlocksOf previousCodeName call | return
  let some head ← Links.headOf call | return
  moveTo previousCodeName "code block" "before" true call (Navigate.before (blocks.map (·.1)) head)

/-- `agent-copy-code`: sets the unnamed register (`Register.unnamedName`) to
the code block on the cursor's row, its rows without its fence lines and
a final line feed, line-wise, so a put puts it; or says there is no code
block at the cursor and leaves the register. It writes no text. -/
def copyCodeCommand (call : Call) : EditorM Unit := do
  let some blocks ← codeBlocksOf copyCodeName call | return
  let some head ← Links.headOf call | return
  let text := call.target.buffer.text
  let row := (← text.pointOf head).row
  let lineStart ← text.offsetOf { row, column := 0 }
  let lineStop ←
    if row + 1 < (← text.rowCount) then
      pure ((← text.offsetOf { row := row + 1, column := 0 }) - 1)
    else
      text.byteLength
  match Navigate.codeAt blocks lineStart lineStop with
  | some block =>
    let register := Navigate.copied (← text.read) block
    setRegister Register.unnamedName register
    let lines := Navigate.copiedLines register
    message s!"{copyCodeName}: copied {lines} {if lines == 1 then "line" else "lines"}"
  | none =>
    message s!"{copyCodeName}: no code block at the cursor"

/-- What closing a buffer does: a queue buffer is dropped from the queue
store; a REPL buffer's mirror is dropped and its record stopped `buffer
closed`, the REPL's close stopping the session; an old conversation
buffer's session's job is cancelled, which ends its child, its pending
tickets audited closed, and its conversation dropped. -/
def closing (id : BufferId) : EditorM Unit := do
  Permissions.closingQueue id
  Acp.Table.closingList id
  let some conversation ← ofBuffer? id | return
  if conversation.chat then
    -- The REPL's own close orders the stop, which ends the pump and audits
    -- the stop's tickets: only the mirror is dropped here.
    Workspace.setUnscoped store ((← conversations).filter (·.number != conversation.number))
    dropOpening conversation.number
    Acp.Table.change conversation.number #[.stopped "buffer closed"]
    Permissions.redrawQueues
    return
  cancelJob (sessionKey conversation.number)
  closeTickets conversation "buffer closed"
  Workspace.setUnscoped store ((← conversations).filter (·.number != conversation.number))
  dropShown conversation.number
  dropWalk conversation.number
  dropOpening conversation.number
  Acp.Table.change conversation.number #[.stopped "buffer closed"]
  Permissions.redrawQueues

/-- The conversation buffer's major mode: `activate` sends the input region
in the input area and elsewhere follows the location of the tool call on
the cursor's row (`agent-activate`), `nextItem` and `previousItem` move to
the next and previous turn, the localleader's `p`, `s`, `c` and `k`
prompt, send the input region, cancel and stop, its `P` and `N` walk the
input region back and forward through the sent prompts, its `]`, `[` and `y`
move to the next and previous code block and copy the one at the cursor, and
its `o` opens the transient `agent-settings`.
Its tool calls are folded and unfolded by the core's folds mode, whose
`toggle` goes before this mode's keymaps in a buffer with foldable
ranges. -/
def conversationMode : Editor.Mode :=
  { name := modeName
    roles :=
      [(Role.activate, activateName), (Role.nextItem, nextTurnName),
        (Role.previousItem, previousTurnName)]
    locals :=
      [("p", promptName), ("s", sendInputName), ("P", previousPromptName), ("N", nextPromptName),
        ("c", cancelName), ("k", stopName), ("]", nextCodeName), ("[", previousCodeName),
        ("y", copyCodeName), ("o", SettingsMenu.name)]
    roleDescs :=
      [(Role.activate, "send the input region, or follow the tool call's location"),
        (Role.nextItem, "next turn"), (Role.previousItem, "previous turn")]
    localDescs :=
      [("p", "prompt the agent"), ("s", "send the input region"), ("P", "previous sent prompt"),
        ("N", "next sent prompt"), ("c", "cancel the turn"), ("k", "stop the session"),
        ("]", "next code block"), ("[", "previous code block"), ("y", "copy the code block"),
        ("o", "agent settings")] }

/-- The agents list's major mode: `activate` and the localleader's `o`
visit the agent on the cursor's row, `refresh` and `g` write the lists
again, `n` and `p` move to the next and previous session, `a` answers the
row's first pending permission, `k` stops its session, `r` renames it, `x`
archives it, `/` narrows the list by name, `N` opens `agent-new` and `v`
turns the preview on and off (`agent-list-preview`). Its
groups are folded and unfolded by the core's folds mode, whose `toggle`
goes before this mode's keymaps. -/
def listMode : Editor.Mode :=
  { name := Acp.Table.modeName
    roles := [(Role.activate, visitName), (Role.refresh, listRefreshName)]
    locals :=
      [("o", visitName), ("n", listNextName), ("p", listPreviousName), ("a", listAnswerName),
        ("k", listStopName), ("r", listRenameName), ("x", listArchiveName), ("/", listNarrowName),
        ("N", Launcher.name), ("g", listRefreshName), ("v", Acp.Table.previewName)]
    roleDescs :=
      [(Role.activate, "visit the agent on this line"), (Role.refresh, "refresh the list")]
    localDescs :=
      [("o", "visit the agent on this line"), ("n", "next session"), ("p", "previous session"),
        ("a", "answer its permission"), ("k", "stop the session"), ("r", "rename the session"),
        ("x", "archive the session"), ("/", "narrow by name"), ("N", "new agent"),
        ("g", "refresh the list"), ("v", "preview as you move")] }

/-- The queue buffer's major mode: the localleader's `a` answers the request
on the cursor's row. -/
def permissionsMode : Editor.Mode :=
  { name := Permissions.modeName, locals := [("a", queueAnswerName)]
    localDescs := [("a", "answer the request on this line")] }

end Acp.Conversation

namespace Acp

open Editor
open Acp.Conversation

/-- What the package `acp` registers (the module docs): Claude Code's adapter
at `AgentsApi.Agent`, the default view at `AgentsApi.ConversationView`, the
default policy, which asks, at `AgentsApi.PermissionPolicy`, the commands,
the jobs, the modes, the mode-line segments `agent-settings` and
`agent-waiting`, the transient
`agent-settings` with its provider (`TransientApi.define`), the launcher
`agent-new` with its provider and its suffixes, the closing hook, the
agents lists' preview's value before the scene (`Acp.Table.previewScene`)
and the ex names; and acp's REPL backend (`Acp.Repl.register`). -/
def setup : SetupM Unit := do
  Extension.add claudeCode
  Extension.add defaultView
  Extension.add AgentsApi.PermissionPolicy.ask
  commandWith startName startCommand
  commandWith promptName promptCommand
  commandWith sendInputName sendInputCommand
  commandWith previousPromptName previousPromptCommand
  commandWith nextPromptName nextPromptCommand
  commandWith activateName activateCommand
  commandWith answerName answerCommand
  commandWith cancelName cancelCommand
  commandWith stopName stopCommand
  commandWith followCallName followCallCommand
  commandWith showOutputName showOutputCommand
  commandWith nextTurnName nextTurnCommand
  commandWith previousTurnName previousTurnCommand
  commandWith nextCodeName nextCodeCommand
  commandWith previousCodeName previousCodeCommand
  commandWith copyCodeName copyCodeCommand
  commandWith openedName openedCommand
  commandWith eventsName eventsCommand
  commandWith queueName queueCommand
  commandWith queueAnswerName queueAnswerCommand
  commandWith listName listCommand
  commandWith visitName visitCommand
  commandWith listAllName listAllCommand
  commandWith listNextName listNextCommand
  commandWith listPreviousName listPreviousCommand
  commandWith listAnswerName listAnswerCommand
  commandWith listStopName listStopCommand
  commandWith listRenameName listRenameCommand
  commandWith listArchiveName listArchiveCommand
  commandWith listNarrowName listNarrowCommand
  commandWith listRefreshName listRefreshCommand
  commandWith Acp.Table.previewName Acp.Table.previewCommand
  commandWith switchName switchCommand
  commandWith nextSessionName nextSessionCommand
  commandWith previousSessionName previousSessionCommand
  commandWith nextWaitingName nextWaitingCommand
  commandWith References.openUrlName OpenUrl.openUrlCommand
  commandWith References.confirmUrlName OpenUrl.confirmUrlCommand
  commandWith setOptionName setOptionCommand
  commandWith setOptionValueName setOptionValueCommand
  TransientApi.define SettingsMenu.transient (provider := some settingsProvider)
  commandWith SettingsMenu.applyName settingsApplyCommand
  TransientApi.define Launcher.transient (provider := some launcherProvider)
  commandWith Launcher.startName (launch true)
  commandWith Launcher.backgroundName (launch false)
  Extension.workJob AgentsApi.Agent sessionJob sessionWork
  workJob sendJob sendWork
  workJob Permissions.auditJob Permissions.auditWork
  workJob Acp.Table.stallJob Acp.Table.stallWork
  workJob Acp.Table.clockJob Acp.Table.clockWork
  workJob switchJob switchWork
  AgentsApi.Table.store.keptAcrossRestart (keep := AgentsApi.Table.keep)
  defineMode conversationMode
  defineMode Acp.Repl.chatMode
  defineMode permissionsMode
  defineMode listMode
  defineSegment Settings.segment.name Settings.segment.fields
  defineSegment Acp.Table.waitingSegment.name Acp.Table.waitingSegment.fields
  Extension.add ({ name := "acp", closing } : BuffersApi.Closing)
  Extension.add Acp.Table.previewScene
  exCommand startName startName (takes := .text)
  exCommand promptName promptName (takes := .text)
  exCommand sendInputName sendInputName
  exCommand previousPromptName previousPromptName
  exCommand nextPromptName nextPromptName
  exCommand answerName answerName (takes := .text)
  exCommand cancelName cancelName
  exCommand stopName stopName
  exCommand queueName queueName
  exCommand queueAnswerName queueAnswerName (takes := .text)
  exCommand listName listName
  exCommand listEveryExName listName (arguments := [.bool true])
  exCommand visitName visitName (takes := .text)
  exCommand listAllName listAllName
  exCommand listNextName listNextName
  exCommand listPreviousName listPreviousName
  exCommand listAnswerName listAnswerName (takes := .text)
  exCommand listStopName listStopName
  exCommand listRenameName listRenameName (takes := .text)
  exCommand listArchiveName listArchiveName
  exCommand listNarrowName listNarrowName (takes := .text)
  exCommand listRefreshName listRefreshName
  exCommand Acp.Table.previewName Acp.Table.previewName
  exCommand switchName switchName (takes := .text)
  exCommand nextSessionName nextSessionName
  exCommand previousSessionName previousSessionName
  exCommand nextWaitingName nextWaitingName
  exCommand setOptionName setOptionName (takes := .text)
  exCommand Launcher.name Launcher.name
  Acp.Repl.register

end Acp
