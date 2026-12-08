# The REPL

Status: the backend port is built (repl-mode phase 1): the interface
package `repl-api` (`packages/repl-api/`), its fake backend and its
contract check. The REPL buffer is built (phase 2): the default package
`repl` (`packages/repl/`), over the point, tested on the fake alone. The
input region's send queue and its completion hook are built (phase 3).
Rich output is built (phase 4): Markdown items rendered, rich content drawn
with its faces, folds and command spans, and the buffer written item by
item. acp is a backend (phase 5), and the agent chat is a REPL buffer
opened through `repl-api`'s open request, with its backend's minor mode
(phase 6, "The open request and the chat"). The Lean editor backend is
built (phase 8): `lean-editor` (`packages/repl-lean-editor/`) evaluates
Lean on an environment of the config in force, through the core's
evaluation port ("The Lean editor backend"). The Lean project backend is
built (phase 9): `lean-project` (`packages/repl-lean-project/`) runs
leanprover-community/repl as `lake env repl` in the directory of the
nearest lakefile ("The Lean project backend"). Send to the REPL is built
(phase 10): a source buffer's region, line or top-level declaration goes to
the REPL its backends' registrations route it to, the config directory
first ("Send to the REPL").

A REPL buffer evaluates what is typed into its input region and shows the
result above it, as Emacs's `comint` and `ielm` do. It must look and behave
the same for every backend, and each backend must be connected by a
package of its own (rdm:roadmap/repl-mode, Intent). The agent chat becomes
one of these backends (phases 5 to 7; owner decision, 2026-12-05), so the
port's output vocabulary is designed now for what the chat shows, not only
for plain text.

## The split

- **`repl`**, the UI (phases 2 to 4): the buffer, its input region, its
  keys and history, the send queue, completion at point over the port's
  query, and the rendering of each item.
- **`repl-api`**, this interface (phase 1): the backend point, a session's
  vocabulary, the protocol's rules, a fake backend and the contract check.
  It registers nothing.
- **One package per backend**: `acp` for the agent chat (phase 5), the
  editor's own Lean environment, `repl-lean-editor` (phase 8), and a
  project's Lean environment, `repl-lean-project` (phase 9).

Neither the UI nor a backend imports the other: both import the interface
([extension-points.md](extension-points.md), "Three layers"). This is the
arrangement `shell-api` and `agents-api` already have between their UIs
and implementations, and it lets the UI's tests run on the fake, and each
backend be checked against the same contract.

`repl-api` is in the default set (`packages/lakefile.toml`), not only the
fixture set: `repl` is a shipped feature and the editor-environment backend
ships no package library, which is what keeps `agents-api` and `lsp-api`
opt-in. So lean-deny's layer, leave-out, module-map and lint-plugin rules
hold of it from its first commit, and its model tests import no internal
module ([packages.md](packages.md), "The packages").

## The backend point

A backend is registered at the extension point `ReplApi.Backend`
(`packages/repl-api/ReplApi/Backend.lean`) with `Extension.add`, from a
package's `setup` or config's. It is **a choice by name**: `Backend.named`
is the latest value of a name, so config's backend of a package's name
replaces the package's, as with `AgentsApi.Agent` and `LspApi.Server`
([extension-points.md](extension-points.md), "A hook, or a choice").
`Backend.registered` lists the backends for the REPL's prompt: each name
once, at the place of its first registration, with the latest value of
that name, the rule `EnvironmentApi.DirectorySource.ordered` keeps, so
config's replacement keeps the package's place.

Its registration (`Registration`, plain data) is:

- `name`, which the choice finds it by;
- `language`, the language its input is written in;
- `startsIn`: what its sessions are started in, the editor, a directory or
  a workspace;
- `minorMode`, the minor mode its buffers get, if any: how `acp` adds its
  agent-only keys (phase 6, "The agent chat's minor mode");
- `urlCommand`, the command its items' URLs run, if any (phase 6);
- `completionTriggers`, the characters after which the REPL asks for
  completions (phase 3 reads them).

It is an extension point declared by the interface package, not a new
setup request of the core, because extension-points.md prescribes that for
one interface with many implementations: the core names no feature, and
since features-as-packages phase 8 no `SetupRequest` constructor names
one. The registry keeps values by owner, so a package that is loaded,
replaced or dropped adds or removes its backends with no change to `repl`.

`acp` registers a backend for each agent it registers, `claude-code` today,
its input Markdown, started in a workspace; `Acp.Repl.backend <agent>`
lets config register one for an agent of its own
([agent-hosting.md](agent-hosting.md), "acp as a REPL backend, as built").

## A session

A backend is a record of four `JobM` operations, keyed by its own number
for each session, as `AgentsApi.Job`'s `open`, `next` and `send` are:

- **`start`** with a context (`Context`: the editor, a directory or a
  workspace root) and, to resume, the opaque id of an earlier session of
  the same backend (`Start.resume`). It answers the session's number and
  the id it can later be resumed by (`Started`), or a refusal; a backend
  that cannot resume an id refuses it (`Refusal.cannotResume`).
- **`next`**, the long poll: a batch of at least one event, or a refusal,
  `ended` once the session's end has been taken.
- **`order`**: an input, an interrupt of the turn in flight, or a stop
  (`Order`), from any job.
- **`ask`**: a query (`Query`), whose reply's type the query gives
  (`Query.Reply`). It sends no event and changes nothing of the session.
  The one query now is completion: the candidates for the input region's
  text at a cursor offset, each with a replacement range, the text, a
  label and an annotation (`Completion`, named after
  `Editor.Completion.Candidate`, which phase 3 maps them to), or none from a
  backend that does not complete.

The port grows with data, never a method per question (AGENTS.md): a new
action is an `Order` variant, a new question a `Query` variant, a new
output an `Event` variant.

`repl` runs a session as one long-lived job registered over the point
(`Extension.workJob ReplApi.Backend …`): it calls `start`, then loops on
`next`, and other jobs send it `order`s. The core gives a job no inbox, and
a child process belongs to the job that opened it
([concurrency.md](concurrency.md), "A long-lived job owns a handed-over
child", "A session's long poll"), so a backend whose session is a child
held by one job needs a service to take orders from other jobs, as `acp`'s
does. A package brings such a service written in Lean
(`Package.leanServices`, [packages.md](packages.md), "Behind a port, so it
stays replaceable"): `acp`'s backend keeps its sessions in its service
`acp-repl`, which its pump, the REPL's session job and its order jobs
reach by request (repl-mode phase 5), and phases 8 and 9 can do the same.

## The item vocabulary

A session's output is a sequence of items (`ReplApi/Item.lean`), each with
an id the backend chooses, unique in its session, a kind and content:

- **Kinds** (`Kind`): `input`, `output`, `error`, `result`, `diagnostic`
  at a line (from 1) and a column (from 0, in characters) of the turn's
  input, and `note`. The UI gives each a face.
- **Content** (`Content`): plain text; Markdown source, which `repl`
  renders (phase 4); or the core's rich-text description
  (`Editor.RichText`) for a backend that draws its own: face spans, folds
  with a placeholder, and span targets, among them a target that runs a
  named command with arguments (`LinkTarget.command`). Plain text and
  Markdown can be appended to; rich text is replaced whole.

The events (`ReplApi/Event.lean`) are:

- `add`, a new item; `append`, text appended to a plain or Markdown item,
  as a stream; `replace`, an item replaced whole by its id, such as a tool
  call whose status changed;
- `turnStarted` and `turnEnded` around the evaluation of one input, which
  ends `completed`, `interrupted` or `failed`;
- `status`, named fields for the buffer's header and mode line (the chat's
  title, usage and mode), each replacing the earlier field of its name;
- `ended`, the session's end, its last event: `stopped`, `exited` with a
  code, or `failed`.

**Items before the first input, and resume.** A session may add items
before its first input, outside any turn: a resumed agent session replays
its history that way, with replayed user inputs as `input` items. Once the
first input is taken, every item belongs to a turn. This is how phase 6
keeps the chat's resume.

**Why rich content.** The agent chat becomes a backend, and
`agents-api`'s `ConversationView` already returns `Editor.RichText` for
each item, with folds around a tool call's output and command spans on a
permission request's options ([agent-hosting.md](agent-hosting.md),
"Sessions and the conversation"). Carrying the same description through
the port lets `acp` keep drawing its items as it does, through the REPL,
with no second vocabulary.

## The protocol's rules

The rules the contract holds every backend to are a pure trace checker,
`ReplApiTest.Protocol.replay` (`packages/repl-api/ReplApiTest/Protocol.lean`),
over the client's actions (the start, an input, an interrupt, a stop, a
query) and the session's events in the order they were observed:

- the start comes first, once;
- an input only to an open session with no turn pending or in flight;
- a turn starts only after an input whose turn has not started, and ends
  only while one is in flight;
- an item is added under an id not added before; an append only to an
  added plain or Markdown item; a replace only of an added item;
- an item event only in a turn, or before the first turn. The first
  turn's start marks where the backend took the first input: what it sent
  before that may be seen after the client sent its input, the two crossing
  on the long poll;
- a status at any time before the end;
- the end only outside a turn, once, and nothing after it;
- a query changes nothing;
- at a trace's end, an interrupt has been followed by its turn's end and a
  stop by the session's end.

Each rule has a trace that keeps it and one refused for it in
`ReplApiTest.protocolChecks`.

## The fake

`ReplApiTest/Fake.lean` is a scripted backend as one pure state machine:
a script says what a fresh session sends before its first input, a
resumed session's history, the beats of each input's turn, and what an
interrupt, a stop and a completion give. An input's first beat is queued
when it is taken, and each later one only when the test steps the session,
so the UI's tests decide when a turn ends (AGENTS.md, "Deterministic
concurrency in tests"). It plays scripts verbatim and validates nothing:
a flawed backend for the contract's own tests is just a flawed script.
Its scripts echo, fail with a diagnostic, stream plain text and Markdown,
replace an item by id, send a rich item with a fold and a command span,
resume a session, and complete; three flawed ones break one rule of the
protocol each, and two break a property of the contract: an interrupt that
ends its turn `completed`, and a resume of an id never given.
`ReplApiTest.fakeChecks` pins it.

`ReplApiTest/Fake/Service.lean` holds that model behind a reference as a
package service, `repl-fake`, hosting several backends by name, with the
`Backend` value whose operations ask it (`Fake.backend`), the step as a
job's request (`Fake.stepJob`) and from a check's thread (`Fake.step`),
and its fake for a stepped stage (`Fake.packageFake`).
`ReplApiTest.serviceChecks` pins it at the runner's port, and
`ReplApiTest.backendChecks` registers two of its backends from a test
package's `setup` and reads them back from the registry.

## The contract check

`ReplApiTest/Contract.lean` is five properties, each a program over a
driver of the four operations and an `advance` step, which record what
they observe and require `Protocol.replay` to pass on it:

1. **Turns**: each of two inputs is answered by one turn.
2. **Interrupt**: an interrupt while a turn is in flight ends it
   `interrupted`, and the session then answers another input.
3. **Stop**: a stop ends the session; its end is the last event, and a
   `next` after it is refused `ended`.
4. **Completion**: a session asked the query before its input, during its
   turn and after its end sends exactly the events of one never asked.
5. **Resume**: a start naming a resumable session is accepted and sends
   only items and statuses before its first turn, and a start naming an id
   never given is refused `cannotResume`.

Every session a property starts has ended when the property is done, so a
real backend's session never outlives its job: a property that has not
seen the session's end stops it and reads until the end, recorded in its
trace; one that fails part way through stops it all the same; and a start
naming an unknown id that a backend wrongly accepts is stopped before the
property fails.

It runs two ways. On the fake's pure model, in `repl-api`'s `lake test`,
where a `next` that would wait is an error, never a hang
(`ReplApiTest.contractChecks`, which also shows that each flawed script
fails the property that sees its flaw, that a driver whose query sends an
event fails the completion property, and that every session a property
starts has ended). And in jobs through any `Backend`
(`ReplApiTest/Linked/Contract.lean`, `Contract.Driver.ofBackend` and
`Contract.inJob`): `repl-api`'s own linked test (`ReplApiTest/Linked.lean`)
runs it over the fake's service, so the job path and the pure model cannot
drift, and every real backend runs it from its own linked test.

## The REPL buffer (phase 2)

The package `repl` (`packages/repl/`, `Repl.lean`) gives every backend
registered at `ReplApi.Backend` one REPL buffer, the same for each: what
it shows and every rule it follows is decided by pure modules under
`Repl/`, which take no backend, and wired over the editor's API in
`Repl.lean`.

### What it shows

- **The buffer** is named `*repl: <backend>*`, or `*repl: <backend>
  <name>*` for a directory or a workspace context, the directory's last
  component its name. It is read-only, with an editable tail, and in the major mode
  `repl`. `repl <backend>` (ex `repl`; with no name, the prompt
  `REPL backend: ` over the registered backends, each annotated with its
  language) shows the buffer of that backend and context when one is open,
  and otherwise makes it and starts its session. The context is the
  backend's `StartsIn`: the editor, the focused buffer's workspace's root,
  or, for a directory, that root or else the directory of the buffer's
  file; with none it is refused, `repl: <buffer> is in no workspace`.
- **The generated part** is the transcript, then the marker `> ` with no
  line feed (`Repl/Render.lean`): the opening items, sent before the first
  input; each turn as its input row, `> ` and the input, then its items,
  each ended by a line feed (an empty item writes no row), then its ending's
  note when it did not complete, `-- interrupted` or `-- failed: <words>`;
  and the notes `-- session ended: <how>` and `-- session restarted`. A
  diagnostic reads `<line>:<column>: <text>`. Each kind has its face:
  `repl.prompt`, `repl.input`, `repl.output`, `repl.error`, `repl.result`,
  `repl.diagnostic` and `repl.note`. Markdown is rendered and rich content
  drawn with its parts (phase 4, "Rich output" below, R4): no kind face is
  laid under rendered Markdown, and a Markdown item whose parse is refused
  is drawn as its source in its kind's face. The status fields are kept and
  not drawn.
- **The transcript** (`Repl/Transcript.lean`) takes the session's events:
  a send adds a turn at once, so the input is shown before the backend
  takes it; `add` puts an item in the turn in flight, or, with none, among
  the opening items before a turn not yet started; `append` and `replace`
  find the last item of their id (R3), so an earlier session's item of a
  reused id is never rewritten.
- **A turn that will get no more events is closed.** When the backend
  refuses an input, its turn is closed `-- failed: not taken` (after the
  refusal's note); when a session ends, by its `ended` event, a refusal of
  `next` or a restart, every turn not yet ended, one waiting for its start
  or one in flight, is closed `-- failed: the session ended`. A closed turn
  keeps its input row and is never matched again: `turnStarted` takes the
  first turn neither started nor closed, and `add` the turn in flight, so a
  later session's events land in its own turn. A refusal that arrives after
  its session has ended, for an input of that session, is only noted.
- **Each change rewrites only the pieces that changed** (phase 4, R6): a
  replace or an append rewrites its item's bytes alone, a new item is
  inserted before the queue's rows, and a clear deletes; the buffer's first
  write, and any write whose record of extents disagrees with the buffer,
  is one splice of the whole. Around the writes each view keeps its text or
  follows (below).

### The commands and their keys

| Command | Test scheme | Vim | What it does |
|---|---|---|---|
| `repl [backend]` (ex) | none | none | Opens the REPL of a backend (above). Refused with `repl: no REPL backend is registered` and `repl: no backend named <x>`. |
| `repl-open` | none | none | Opens a new REPL buffer and session for an open request (phase 6, "The open request and the chat"); another package runs it through `ReplApi.open`. |
| `repl-activate` (role `activate`) | `RET` | `RET` | In the input area, `repl-send`; elsewhere, `repl-goto-input`. |
| `repl-send [text]` (ex) | `C-c s` | `SPC m s` | With a text, sends that text and leaves the region alone (phase 6). Otherwise sends the region, trimmed; mid-turn, queues it (phase 3, "The send queue"). An empty region resumes a paused queue. Refused, the region kept, with `no input` (nothing queued either), `the session is not started yet` and `the session has ended`. On acceptance the input is recorded in the history, its turn or queued row written and the region emptied. |
| `repl-interrupt` (ex) | `C-c c` | `SPC m c` | Orders an interrupt, pausing the send queue, or says `no turn in flight`. |
| `repl-restart` (ex) | `C-c r` | `SPC m r` | Orders a stop and starts a fresh session of the same backend and context in the same buffer once it has ended; at once when it has. |
| `repl-clear` (ex) | `C-c l` | `SPC m l` | Empties the transcript, keeping the region, the session, the history and the send queue; refused mid-turn. |
| `repl-clear-queue` (ex) | `C-c Q` | `SPC m Q` | Empties the send queue and clears its pause: `cleared <n> queued input(s)`, or `the queue is empty`. |
| `repl-previous-input`, `repl-next-input` | `C-c P`, `C-c N` | `SPC m P`, `SPC m N` | The history walk. |
| `repl-next-turn`, `repl-previous-turn` | `C-c t`, `C-c T` | `C-n`, `C-p`, `SPC m t`, `SPC m T` | To the next or previous turn's input row; never wraps, and says `no turn after the cursor` (or `before`) at either end. |
| `repl-goto-input` | `C-c i` | `SPC m i` | Puts the cursor at the region's end. |

The mode fills `activate` alone, neither `next-item` nor `previous-item`,
so the Vim scheme's `j` and `k` stay its line motions in the buffer. The
session runs as the job `repl-session`, keyed `repl-session <n>` and
registered over the point (`Extension.workJob ReplApi.Backend`), which
starts the session, posts `repl-started`, then each batch as
`repl-events`, waiting `batchPause` (50 ms) on the job clock after each;
orders go through the job `repl-order`. Closing the buffer
(`BuffersApi.Closing`) orders a stop and cancels the session job.

### The input region

Lifted from the agent conversation's (`Repl/Input.lean`): the region is
the buffer's editable tail after the marker; the input area is a cursor at
or after the transcript's end, the marker's row included; and the input a
region sends is its text trimmed of surrounding whitespace.

### The history

Each backend's sent inputs (`Repl/History.lean`), oldest first, consecutive
duplicates collapsed, capped at 1000 with the oldest dropped, in the
unscoped store `repl-history` kept across a restart of the editor through
its codec. The walk is the agent conversation's: previous shows the newest
input, then each earlier one; next the next newer, and past the newest the
region's text from before the walk. A walk is live only while the
history's count of sends and the region's text are what it left, so an
edit or a send begins it again.

### Turn movement

The turns' starts are the layout's (`Repl.Render.Positions.turnStarts`,
read from the record of extents, R9): each
turn's input row's first byte, and an opening input item's. `t` goes to
the first strictly after the cursor and `T` to the last strictly before it
(`Repl/Navigate.lean`), so `T` from inside a turn goes to its own start.

### The follow and landing rules

- **Only the input area follows** (`Repl/Generated/Follow.lean`,
  `Repl/Generated.lean`). Around each write a view whose cursor is in the
  input area keeps its place against the region and has its scroll placed
  so that the transcript's newest row is shown; every other view keeps
  both ends of its selection and its top row through the writes
  (`Follow.through`, R8): on the same text outside the rewritten ranges,
  and at its row and column within a rewritten range, clamped, the
  transcript's last line included. Acp's rule that a cursor on the
  last line follows is dropped: a turn's first output line is often the
  transcript's last, and following it would scroll the reply away.
- **A send lands the sending view** (`Repl/Landing.lean`). When the
  sending view's cursor was in the input area, its cursor is put at the
  turn's input row, which becomes its top row; when the turn's first output
  arrives, the cursor moves to that output's first byte, and the view, a
  kept one, holds its top row and cursor while the output streams. At the
  turn's end a landing whose view shows the transcript's last row puts the
  cursor back at the region's end; one whose view does not is dropped. A
  moved cursor or a selection drops the landing, so nothing moves that
  view again. A write that moves the landed cursor with its text, a
  replace of an item above it, moves the landing with it (`Landing.moved`,
  R8), so it stays live.

### The arguments codec and the record

A batch crosses from the session job to the editor thread as command
arguments through `repl-api`'s codec (`ReplApi/Arguments.lean`), whose rich
content is written by the core's codec of the rich-text description
(`Editor.RichText.toArguments`, `Editor/RichText.lean`), which owns every
part's layout. Each REPL's record (`Repl/Record.lean`: its number, buffer,
backend and context, its session, where its session and turn are, its
transcript, status and landings) is kept in the unscoped store
`repl-sessions`, not across a restart, as those arguments mapped one to
one to a stored tree, so no second codec of an item is written.

Every change of a record is a pure transition of `Repl/Record.lean`,
pinned by `ReplTest.recordChecks`: a batch's events applied
(`Record.apply`; a status replaces the field of its name in place and
appends a new one), a session's start (`Record.started`), its end
(`Record.ended`), a restart (`Record.restarted`), an order's reply
(`Record.ordered`), a send and a clear with their refusals (`Record.send`,
`Record.clear`), a send's landing (`Record.land`), and the send queue's
(phase 3): its advance (`Record.advance`), an interrupt's pause
(`Record.interrupted`) and its clear (`Record.clearQueue`). The queue and
its pause are written after the transcript's blocks. `Repl.lean` reads
the record, calls the transition and writes the result.

## The send queue (phase 3)

An input sent while a turn waits or is in flight waits its turn instead of
being refused. The queue is the transcript's (`Transcript.queued`, oldest
first, and `Transcript.paused`); which input goes when is decided by the
record's pure transitions (`Repl/Record.lean`: `Record.send`, `advance`,
`interrupted`, `clearQueue`, `restarted`, `ended` and `ordered`), pinned by
`ReplTest.recordChecks`; `Repl.lean` advances the record after every batch,
order reply and session end, and orders what the advance gives.

- **Queued** (Q1): a send while a turn is pending or in flight is accepted
  and recorded in the history at once, and the region emptied; nothing is
  said in the echo area, since the queued row shows it. A send before the
  session has started or after it has ended is still refused.
- **Drawn** (Q2): after the transcript's last block, before the marker, a
  note row `-- queued` (or `-- queued (paused)`), then each queued input,
  oldest first, as `> ` in `repl.prompt` and its text in `repl.queued`
  (faint). Queued rows are not turns, so `t` and `T` skip them; they sit
  before the marker, so a landing's last row counts them.
- **Sent in order** (Q3): when the turn before it ends, the oldest queued
  input is sent, one a turn, as the protocol keeps. An input the queue
  sends when a turn ends lands no view, and a send that only queues its
  input lands none either, so the queue's progress never moves a reader:
  a view in the transcript keeps its cursor and top row, and one in the
  input area stays at the region.
- **An interrupt pauses it** (Q4): an accepted `repl-interrupt` with inputs
  queued pauses the queue, and nothing is sent while it is paused. The
  pause is set when the command runs, not when the turn's `interrupted`
  ending arrives, so a turn that ended `completed` just before the
  interrupt was taken cannot let the next input slip through.
- **Resumed by a send** (Q5): any accepted send clears the pause. With the
  turn idle, the oldest queued input is sent now and the new text queued
  after the rest; with a turn still in flight, the new text is queued and
  the oldest goes when that turn ends. A send with an empty region resumes
  a paused queue, so nothing need be typed; with nothing queued it is
  refused `no input`. A resuming send made from the input area lands the
  sending view, as any send does, on the turn it orders now: the oldest
  queued input's, not the new text's, which is still queued. If that order
  closes its turn at once (its job could not start, Q8), nothing lands.
- **Cleared** (Q6): `repl-clear-queue` (`C-c Q`, `SPC m Q`, and ex) empties
  the queue and its pause and says how many inputs it held, or that it is
  empty. `Q` is free in repl's and acp's locals, and keeps `q` for a later
  quit.
- **A restart clears it and says so** (Q7): `-- queue cleared: <n> input(s)
  not sent`, then `-- session restarted`. While a restart waits for the
  session's end, nothing is sent from the queue. A session that ends by
  itself keeps its queue shown, paused; a send is refused `the session has
  ended`, and `repl-clear-queue` or `repl-restart` clears it. A send is
  never dropped silently.
- **A refused input pauses it** (Q8): a backend that refused one input is
  not handed the next unasked. So does an order job that cannot start.
- **`repl-clear` keeps it** (Q9): it empties the transcript's blocks and
  keeps the queue and its pause, and is still refused mid-turn.

## Completion at point (phase 3)

`repl` registers one at-point source, `repl`, in the mode's `atPoint` list
(`Repl/Complete.lean`, pure; `Repl/Complete/Listed.lean`, on the editor),
which hands the input region's text and the cursor's offset to the
session's backend as the completion query (`ReplApi.Query.complete`).

- **Region only** (C2): it answers only in a REPL buffer whose session is
  open, with the cursor at or after the input region's start; its region
  is from the region's start to the cursor, completed from the source
  `repl` (category `repl`). The marker's row and the transcript answer
  none, so the chain's next source is asked. It is asked on a key and on a
  backend trigger, never on a pause.
- **Triggers from the registration** (C1): an at-point source's triggers
  are fixed when it is registered, and each backend has its own, registered
  by other packages after `repl`'s setup. So the source declares every
  printable ASCII punctuation character (`Complete.triggerCharacters`) and
  answers a typed one only when the buffer's backend lists it in
  `completionTriggers`, read through `Backend.named`; any other punctuation
  asks once and answers none. A backend trigger outside ASCII punctuation
  is asked only by a key (an open question below).
- **The mapping** (C3): a backend candidate, in characters of the region's
  text, is offered only when `start ≤ stop ≤` the cursor's offset, as the
  region's first `start` characters, then its text, then the region's
  characters from `stop` to the cursor, labelled its label or else its
  text, with its annotation. Accepting replaces the whole region before the
  cursor, so the text between the candidate's `stop` and the cursor, which
  the backend did not ask to replace, is kept (`print(fo) x` at 11 with
  `{6, 8, "foo"}` becomes `print(foo) x`). One reaching past the cursor is
  dropped: accepting replaces the text before the cursor and keeps the
  rest.
- **Asked once** (C4): the source answers later (`Source.answeringLater`,
  `Reask.never`, not filtered): the backend is asked once a session at
  point, and the core's style narrows its candidates as more is typed. The
  generation the order carries, which the core checks, is enough: a
  candidate's text is relative to the region's start, which the session's
  marker holds.

The answer never blocks the editor thread:

1. A typed trigger, or `C-SPC`, asks the source, which reads the store
   `repl-sessions`, the buffer's text and the backend's registration, and
   answers a region at once: no `IO`, nothing waited on.
2. The loop starts the source's job `repl-complete`, registered over
   `Completion.handing`, which only hands the order to the editor thread.
3. `hand` (editor thread) checks the order's view still has its session at
   point at the order's generation, on a REPL buffer whose session is
   open, reads the region's text and the cursor's character offset, and
   starts the job `repl-ask` over the backend point; when anything is
   missing or the job is refused, the source is answered with nothing.
4. `repl-ask` (a job) asks `backend.ask session (.complete text offset)`
   and finishes with `answered`.
5. `answered` (editor thread) maps the reply and adds the candidates to
   the session at point, then answers the source; a refusal or `none`
   answers with nothing. A stale generation, or a session closed since, is
   dropped by the core.

Pinned by `ReplTest.completeChecks` (the mapping, the triggers, where it
answers, the ask's arguments), `ReplTest.listedChecks` (the source on the
models, held to the core's `AtPointContract` with the region the whole
text and empty after it, and answering none before the region on every
occasion) and `ReplTest.Linked.completionChecks` (typing `/` in
`fake-agent`'s region lists its annotated candidates, a backend with no
triggers is asked nothing, and the transcript offers nothing).

## Rich output (phase 4)

The REPL draws a backend's Markdown and rich content as the core draws
them, and writes its buffer item by item, so a replace or a streamed
append rewrites one item's bytes and leaves the rest of the transcript,
the region and every reader's place alone. Every decision below is an
unattended default (2026-12-06); the owner may revise any of them.

- **R1. Pieces** (`Repl/Render.lean`, `Render.pieces`). The generated part
  is a sequence of pieces, each with a stable key (`Render.Piece.Key`),
  each ending in a line feed, so each starts and ends at a row start: each
  turn's input row (`.input t`), each item (`.item k`), each turn's ending
  note (`.ending t`, empty while the turn runs and when it completed), each
  REPL note (`.note n`) and the whole queue (`.queue`, empty when nothing is
  queued), always last. A piece's source (the item, the input, the
  ending, the note's text, or the queued inputs and pause) decides whether
  it changed; rendering is never compared. An empty transcript is the one
  empty `.queue` piece, and its first write is the marker alone.
- **R2. An item's key** is `<id>#<n>` (`Render.itemKey`), `n` the count of
  earlier items of the same id: 0 within a session, 1 or more only for a
  later session's reuse of an id. Every fold an item's content declares is
  scoped `<item key>: <fold key>` (`Render.scopeFolds`), so two items'
  folds never share a key, and a rewrite of the item keeps their toggled
  states (`Fold.merge`). A Markdown item's document is kept on the buffer
  under `repl item <item key>` (`Rendered.documentKey`).
- **R3. `append` and `replace` reach the last item of their id**
  (`Transcript.apply`): the current session's, never an earlier session's
  of the same id.
- **R4. How content is drawn** (`Render.itemRows`). An input item keeps its
  `> ` and a diagnostic its `<line>:<column>: ` before the content. Plain
  text is drawn in its kind's face; Markdown as its document's rich text,
  its folds scoped and ended by a line feed, with no kind face under it, or,
  with no document (a refused parse), as its source in its kind's face;
  rich content as its description (spans, stops, links, folds scoped,
  indents), ended by a line feed; an empty item writes no row.
- **R5. Render options** (`Rendered.options`). A relative `path:line`
  resolves against the session's directory or workspace (none for the
  editor's context); a `file:` link is a location, opened in the editor;
  an `https` link stays a URL, followed through `link-follow`'s check and
  the `url-open` job. acp's confirmation of a URL is acp's (below).
- **R6. Item-by-item writes** (`Repl/Redraw.lean`, `Redraw.plan`). With the
  previous transcript, the record of what the buffer shows (`Shown`: the
  REPL's number, each piece's key and extent, and the keys the last redraw
  wrote) and the next transcript: when the record agrees with the buffer
  (its keys the previous pieces' keys, its byte total plus the marker the
  generated part's length), the plan walks the next pieces against the
  previous ones by key, keeps every piece of equal source, and makes one
  write of each maximal run of removed, changed or new pieces between two
  kept ones. A replace or an append is one write over exactly the item's
  extent, a new item an insertion at the next kept piece's start, so before
  the queue's rows and the marker, and a clear a deletion; a run whose old
  bytes are empty and whose new pieces are all empty is no write. Writes
  are in descending start, each `BufferId.spliceRichText`, so applied in
  order they give exactly the whole render. Otherwise, and for the first
  write, the plan is `whole`: one write of every piece and the marker. No
  write but `whole` reaches the marker, and none the region.
- **R7. Streamed Markdown is extended, not re-rendered**
  (`Repl/Rendered.lean`, `Rendered.step`). Before a plan's writes, each
  Markdown piece it writes (`Redraw.renders`) is rendered from the
  document the buffer keeps for it: kept when its source is the item's
  text, extended by the rest (`Markdown.appendDocument`) when its source is
  a proper prefix, as an `append` makes it, and rendered whole otherwise.
  The item's whole extent is then rewritten. The core pins that extending
  equals rendering whole (`ModelTest.markdownAppendChecks`), so streaming a
  Markdown item gives the buffer text and parts of sending it whole.
- **R8. The cursor rule through writes** (`Follow.through`). A kept view's
  selection ends and scroll anchor are read before the writes as offset,
  row and column. After them each is at the same offset when before every
  write's range; moved by the byte length change of the writes before it,
  so on the same text, when at or after a write's stop; and at the same
  row and column relative to the range's first row, clamped to the new
  piece's rows and the row's length, when inside a range. A whole write is
  one range, so phase 2's rule is kept exactly, and a streamed item holding
  the cursor holds its row and column. Each kept view's head before and
  after is answered, and a landing placed at the head before moves to the
  head after (`Landing.moved`).
- **R9. The extent store.** `Shown` is kept by the REPL's number in the
  unscoped store `repl-shown` (`Redraw.shownStore`, not kept across a
  restart), written by `redraw` and dropped when the buffer closes. The
  landing's step, a send's landing and the turn keys read the positions
  from it (`Redraw.layoutFor`, `Repl.positions`), and from a fresh render of
  the kept documents (`Rendered.kept`) when it is missing or stale.
- **R10. Folds and command spans are the core's.** `repl` adds no command,
  key or mode for them. An item's folds are written with its piece and
  toggled by the core's folds mode (`toggle`, `TAB` in the test scheme),
  which writes no text; its links are written with it and followed by the
  core's links mode, a command span running its command with its
  arguments; `RET` off every link still reaches `repl-activate`, so the
  region still sends.

### What moved from acp, and where it is pinned

Phase 4 lifted acp's buffer rules into `repl`, and phase 7 deleted acp's
copies, with the checks that pinned them. Each rule now lives in one
`repl` module; each behaviour those checks pinned that still holds is
pinned by the check named, and each that no longer holds is named as
dropped.

- **The input region**, acp's `Acp/Conversation/Input.lean` →
  `Repl/Input.lean`.
  - The marker with no line feed, its one span stopping at the boundary,
    and the input area at or after the transcript's end:
    `ReplTest.inputChecks`, with the marker `> `.
  - The region sent trimmed, none when blank: `ReplTest.inputChecks`. The
    chat's `agent-send-input` runs `repl-send`:
    `AcpTest.Linked.aliasChecks`.
- **The prompt history**, acp's `Acp/Conversation/History.lean` →
  `Repl/History.lean`.
  - Oldest first, consecutive duplicates collapsed, previous, next and the
    draft put back, a walk ended by an edit, a send or a resent duplicate,
    and the walk's tree: `ReplTest.historyChecks`. The chat's `P` and `N`
    reach it: `aliasChecks`.
  - Only sends enter it, never an agent's message, a note or a replayed
    user's message: `repl` records only sends (`Record.send`,
    `ReplTest.recordChecks`).
  - Changed: the history is per backend, not per conversation (settled
    rule 7).
- **The redraw item by item**, acp's `Acp/Conversation/Redraw.lean` →
  `Repl/Redraw.lean`.
  - One write per changed item, an append writing its item alone, an item
    inserted before the marker, a whole write when the record disagrees,
    the writes spliced in turn equal to the whole render, the record's
    codec and `layoutFor`'s source: `ReplTest.redrawChecks` and
    `ReplTest.Linked.redrawChecks`.
  - A toggled fold kept across a rewrite: `ReplTest.Linked.redrawChecks`
    (a rich item whose fold was toggled keeps it shown when replaced) and
    `ReplTest.renderChecks` (folds scoped by item key).
  - A tool call asked whole rewriting its item: `AcpTest.replRenderChecks`
    (drawn uncut) and `AcpTest.Linked.chatKeyChecks` (`agent-show-output`
    replaces the item).
  - Dropped: the header's own write (the REPL draws no header;
    rdm:task/repl-status-header) and the map of rows of tool-call ids (a
    call is found from its fold: `AcpTest.replKeysChecks`,
    `chatKeyChecks`).
- **Markdown streaming**, acp's `Acp/Conversation/Rendered.lean` →
  `Repl/Rendered.lean`.
  - A step keeping, extending or rendering a document, the streamed chain
    equal to the core's, documents kept apart, none on a refused parse,
    and `kept`: `ReplTest.renderedChecks` and `ReplTest.Linked.renderedChecks`
    (criterion 2).
  - `file:` links made locations, `https` still a URL:
    `ReplTest.renderedChecks`.
  - An agent's URL guarded through `agent-open-url`:
    `ReplTest.renderedChecks` (the URL command's span),
    `ReplTest.Linked.renderedChecks` (D8) and `AcpTest.claudeCodeChecks`
    (the registration's `urlCommand`); the confirmation itself,
    `AcpTest.openUrlChecks` and `AcpTest.referencesChecks`.
  - Dropped: a prompt and a message rendered alike. The REPL shows a sent
    input as a plain `> ` row and renders no Markdown in it.
- **The follow rule**, acp's `Acp/Generated/Follow.lean` →
  `Repl/Generated/Follow.lean`.
  - The region and trailer sorts, a stateless sort, a following view's
    scroll target and `shown`: `ReplTest.followChecks`.
  - A selection that is not collapsed kept: `ReplTest.followChecks`
    (`through`), `ReplTest.landingChecks` (a selection drops the landing)
    and `ReplTest.Linked.replChecks` (a selection across a write).
  - acp keeps the one rule its queue and agents list still need: every
    view of a buffer it generates is kept, each end of its selection and
    its top row back at their row and column, clamped, the last line's as
    every other's (`Acp.Generated.keptPoint`, `keepingCursors`):
    `AcpTest.generatedChecks`.
  - Dropped on purpose: a cursor on the transcript's last line follows
    (only the input area follows, "The follow and landing rules").
- **Moving around a conversation**, the view-render half of acp's
  `Acp/Conversation/Navigate.lean` → `Repl/Navigate.lean` and acp's
  `Acp/Repl/Keys.lean`.
  - A turn starts at an input, a replayed user's message among them:
    `ReplTest.renderChecks` (turn starts at an opening input item) and
    `AcpTest.replMapChecks` (a replayed user's message is an input item of
    its own id).
  - `after` and `before` over turns: `ReplTest.navigateChecks`; the chat's
    turn keys reach them: `aliasChecks`.
  - Code blocks from the Markdown's code folds, in order:
    `AcpTest.replKeysChecks`, and the keys `]`, `[` and `y` with the
    reveal and the refusals: `chatKeyChecks`.
  - acp keeps the moves over block ranges, the block at the cursor and
    its copy (`after`, `before`, `codeAt`, `copied`), pinned over block
    ranges given directly by `AcpTest.navigateChecks`.
  - Dropped: a fenced prompt's block behind `> ` (an input is no Markdown
    in the REPL) and a config view that wraps the description keeping its
    blocks (blocks are read from the buffer's folds, not from the view).
- **The buffer's description**, acp's `Acp/Conversation/Render.lean` →
  `Repl/Render.lean`.
  - A tool call under one fold scoped by its item, the view's line count,
    none once whole, the root handed to a call: `AcpTest.replRenderChecks`
    and `ReplTest.renderChecks` (scoped folds).
  - A field's text with no final line feed terminated:
    `ReplTest.renderChecks` (an item ending in a line feed gets no second
    one, an empty item no row).
  - A queued request's lines: `AcpTest.queueChecks`. The header's and the
    usage's fields: `AcpTest.replMapChecks` (the status fields, the usage
    line).
  - Dropped: the whole-buffer description with its map of rows, and a
    styled view's `message` field placed in the buffer (the chat draws a
    message as a Markdown item, not through the view's `message`).
- **The old buffer itself**, its mode `agent-conversation`, its job
  `agent-session` and its posts `agent-opened` and `agent-events`: gone,
  so phase 6's check that nothing reached them went with them. The
  registration check, `AcpTest.claudeCodeChecks`, pins that acp registers
  none of them.

`AgentsApi.ConversationView.scope`'s and `terminated`'s rules are
`Repl/Render.lean`'s (`scopeFolds`, `terminated`), and `Acp.Generated.splice`
became `Repl.Generated.keepingCursors` over a plan's writes.

What did not move: the URL guard's command (`agent-open-url`, which a
backend names as its `urlCommand`), the tool calls' `whole` set and the
default view, which draws acp's items. A Markdown item's kept document is
dropped with the buffer, not when `repl-clear` drops the item.

## The open request and the chat (phase 6)

Phase 6 lets another package open a REPL buffer and makes the agent chat
one. Everything a backend package needs is `repl-api`'s, since a backend
cannot import `repl`, an implementation package.

- **The open request** (`ReplApi/Open.lean`): `ReplApi.Open`, the backend
  to start, the context, the session to resume, the opener's tag, the
  buffer's name, a first input, `visit` and the opener, with its arguments
  codec, read wholly; `ReplApi.open` runs `repl-open` by name, as
  `AgentsApi.start` runs `agent-start`, and answers with data
  (`Except OpenRefusal BufferId`): the buffer the REPL made, or why it
  made none. A command answers its runner only whether it ran, so
  `repl-open` ends every run with `ReplApi.answerOpen`, which writes the
  answer to repl-api's unscoped store `repl-api-open-answer` (and says a
  refusal); `ReplApi.open` empties it, runs the command and reads it back
  within the one command, `noRepl` when no REPL ran it and `unanswered`
  when it wrote nothing. So the opener gets the buffer itself and never
  finds it by name. `repl-open` always makes a new
  buffer and starts a new session in it, named `freeName` of the name
  given (else `bufferName`), in the context's workspace; it puts the first
  input in the send queue (`Record.opening`), sent once the session has
  started, never before and once; and it shows the buffer by the display
  rules for the opener, the cursor at the region's start, when `visit`,
  and otherwise only makes it. Its refusals are
  `ReplApi.OpenRefusal.describe`'s: no request, `no backend named <x>`,
  `no workspace at <root>` and the buffer not made, each opening nothing
  and answered as the refusal.
- **A start carries its buffer and tag**: `ReplApi.Start.buffer`, the REPL
  buffer the session is shown in, and `Start.tag`, the opener's opaque
  tag, handed over unchanged. The record keeps the tag and the first
  start's resume; a restart starts afresh with the same tag and buffer
  and no resume.
- **The backend's minor mode is applied**: `makeBuffer` adds
  `Registration.minorMode` to every buffer of that backend, and only to
  them.
- **`repl-send [text]`**: with a non-blank text it sends that text,
  queued mid-turn as any send, and leaves the region alone and the history
  unrecorded; with none it sends the region, as before. The names of the
  commands other packages run as aliases (`sendName`, `activateName`,
  `interruptName`, the history's and the turns') are `repl-api`'s.
- **The fold-key layout** is `repl-api`'s (`ReplApi/Layout.lean`):
  `itemKey`, `<id>#<n>`, `foldKey`, `<item>: <key>`, and `FoldKey.parse?`,
  so a backend's minor mode reads the REPL buffer's folds by the
  interface's rule, not `repl`'s.
- **A backend may name the command its URLs run**
  (`Registration.urlCommand`): `repl` turns each link of that backend's
  items whose target is a URL into a span running that command with the
  URL (`Rendered.guardUrls`), the redraw reading the record's own
  backend's command (pinned on the redraw by `renderedChecks`' D8 check,
  over a backend `fake-guarded` naming `fake-open-url`). acp names
  `agent-open-url`, so the chat still asks `Open <url>? (y or n)`. This closes the open question of a
  guard on a backend's URLs.
- **An open fake and an open contract**: `ReplApiTest.OpenFake` registers
  `repl-open`, every command repl-api names for others to run
  (`ReplApi.runNames`: `repl-send` and `repl-interrupt` order the session,
  the rest are only kept, with each run's buffer and arguments, in
  `OpenFake.runs`) and a closing hook, drawing nothing, so a backend
  package's tests see which of the REPL's commands its aliases ran, with
  no REPL; the open contract (`ReplApiTest/Linked/OpenContract.lean`)
  holds it and `repl` to the same properties, among them that each name
  of `ReplApi.runNames` is registered and that `ReplApi.open` answers the
  buffer made, or the refusal, alike on both.

The chat itself, acp's mirror of each session and its commands, is
[agent-hosting.md](agent-hosting.md), "The chat on the REPL, as built
(repl-mode phase 6)".

### The agent chat's minor mode

acp's backend names the minor mode `agent-chat` (`Acp/Repl/Keys.lean`),
which only its buffers get. It fills the role `activate` with
`agent-activate` (a tool call's row follows the call; anywhere else
`repl-activate`, so `RET` in the region still sends) and binds, under the
localleader:

| Key | Command |
|---|---|
| `p` | `agent-prompt` |
| `k` | `agent-stop` |
| `]`, `[` | `agent-next-code`, `agent-previous-code` |
| `y` | `agent-copy-code` |
| `o` | `agent-settings` |
| `}`, `{` | `agent-next-session`, `agent-previous-session` |
| `w` | `agent-next-waiting` |

`}` and `{` visit the next and previous session in the order across every
project, and `w` the first other waiting session
(rdm:roadmap/agent-launcher-and-list phase 5;
[agent-sessions-and-usage.md](agent-sessions-and-usage.md), "Moving
between sessions from anywhere").

It fills neither `next-item` nor `previous-item`, so the Vim scheme's `j`
and `k` stay line motions, and it binds none of `repl`'s localleader keys.
Taken in an agent REPL buffer, under the localleader: `repl`'s `s c r l
P N t T i Q` and `agent-chat`'s `p k ] [ y o } { w`; and, in the Vim
scheme, `repl`'s `C-n` and `C-p`. Every other localleader key is free:
rdm:roadmap/agent-launcher-and-list phase 5 bound its session keys (`}`,
`{` and `w`) in `agent-chat` from those.

## The Lean editor backend (phase 8)

The backend `lean-editor` (`packages/repl-lean-editor/`) evaluates Lean
inside the editor's own interpreter, against the running editor: `repl
lean-editor` opens its REPL, an input is elaborated on an environment of
the config in force, and an input that is an `EditorM` term runs against
the editor itself.

### The evaluation port, in the core

Elaborating is the core's, behind a port, since only the core links Lean's
frontend ([overview.md](overview.md), "Config is elaborated behind a
port"): `Editor/Evaluation.lean` is the port, a job request
(`JobRequest.evaluation`) answered on the job's own thread, with a pure
model (`Editor/Evaluation/Model.lean`) and a contract both it and the real
adapter hold (`Editor/Evaluation/Contract.lean`, `ModelTest` and
`ConfigTest.evaluationContractChecks`). The real adapter is
`Editor/Config/Evaluate.lean`, beside the config elaborator.

- **Environments are held by slot.** `start` makes a slot holding the
  environment of the config in force and says its generation; `run`
  elaborates an input on a slot and answers a fresh slot holding the
  environment after it, never changing the slot it was handed; `release`
  lets one go. A slot keeps the command scopes too, so an `open` holds in
  the next input; the config root's own `open`s are not carried.
- **The host hands the adapter the environment in force** at each finished
  reload (`Config.Effect.evaluationEnvironment`): the root's environment,
  else the base's. A start before that is refused `no config environment
  yet`.

### Detection and mapping (D5)

- **A bare term is told apart by parsing first.** When Lean's term parser
  consumes the whole input it is a term; otherwise the input is commands.
  A command begins with a keyword the term parser refuses, so the two are
  never confused.
- **An `EditorM α` term** is wrapped as a program, `Evaluation.printing`,
  evaluated with `evalConst` on the job's thread and run on the editor
  thread from the evaluation job's handler, exactly as a registered
  command runs. Its value prints with `α`'s `ToString`, else its `Repr`,
  and nothing for `Unit`; a type with neither is an error at the term. It
  keeps no environment. Any other term is evaluated as `#eval` of it.
- **Commands** run through Lean's frontend on the slot's environment. An
  input that declares `initialize` is refused before any of it is
  elaborated, its slot unchanged: evaluating a declaration that reads such
  a constant would end the editor's process. Its commands are parsed first
  without being elaborated, so an `#eval` before or after the
  `initialize`, or one nested under `set_option … in`, never runs
  (`ConfigTest.evaluateChecks`). A command that only expands to
  `initialize`, through a macro the same input declares, is seen after
  elaboration, as config's is, with the input's `#eval`s already run.
- **Messages become items**: information (what `#eval`, `#check` and
  `#print` say) an `output` item; a warning or an error a `diagnostic`
  item at the input's own line and column. A program's printed value is a
  `result` item; a program the editor refuses is an `error` item, and its
  turn ends `failed`. So is a program that does not run to its end: one
  that gives up or breaks off, itself or in a command it runs
  (`runCommand`), or is interrupted. Nothing can catch such an ending, so
  the handler asks for the result job in that case before it runs the
  program (`startJobIfUnfinished`, `Editor/Api.lean`): the loop starts it
  with the reason the echo area says, the `error` item is that reason, and
  the session takes the next input.
- **A turn ends** `failed "the input did not elaborate; the session's
  environment is unchanged"` when an input's messages hold an error, and
  `completed` otherwise.

### All or nothing (D6)

A session's rules are pure (`ReplLeanEditor/Session.lean`,
`ReplLeanEditorTest.sessionChecks`): an outcome with no error keeps its
after slot and releases the old one; one with an error keeps the old slot
and releases the after slot, as a reload keeps the old config. At most one
evaluation of a session is out at a time: an input while a turn is in
flight is refused `a turn is in flight` (the REPL's send queue holds it
back), and an input after an interrupt, while the interrupted evaluation
is still out, starts its turn and waits, and is evaluated when that one
settles.

### A reload (D2; owner decision Q1, option A)

A session compares the generation in force with its slot's at each input.
When they differ it starts a fresh slot on the reloaded config, releases
the old one, and the turn's first item is the note `a new environment
started on the reloaded config`. The old environment is never carried
over: a `def` made before the reload is gone. The protocol allows an item
only inside a turn or before the first, so the note is the next input's,
not the reload's.

### The flow (D7)

- **The service `repl-lean-editor`** (`ReplLeanEditor/Service.lean`), a
  package's Lean service, holds every session behind one reference, so the
  REPL's session job, its order jobs and the evaluation jobs share them;
  each request is one atomic transition, and a `next` with nothing queued
  parks until one is.
- **An input** is the service's transition, which starts its turn at once;
  when nothing is out, the order job posts `repl-lean-evaluate <session>
  <turn> <input>`, whose command starts the job `repl-lean-evaluate`. So
  an input's first batch is its `turnStarted` alone: the evaluation has
  not run, since it waits for the editor thread to take the post.
- **The evaluation job** reads the generation, asks the service to begin
  the turn (starting afresh when it says so), runs the input on the slot,
  tells the service what it settled as, releases what the service hands
  back and posts the input it hands on. Its value is the program of an
  `EditorM` term when the turn is still live; its handler runs it and
  starts `repl-lean-result`, which tells the service what it printed, or,
  when the program did not run to its end, why.
- **An interrupt** ends the turn at once, and the job runs on: the late
  outcome adds no event and releases its after slot, and a late result is
  dropped. A stop ends a turn in flight, then the session, and releases its
  slot.
- `ask` answers no completion.

### Known limits (D9)

- Input that overflows the interpreter's stack aborts the editor, as config
  does ([lean-runtime.md](lean-runtime.md), "An exception from the
  interpreter ends the process").
- An `initialize` that only a macro of the same input expands to is
  refused after the input was elaborated, so an `#eval` in it that reads
  the constant still ends the editor.
- `#eval` of an `IO` action runs it on the evaluation job's thread with no
  guard, and an elaboration or evaluation that never ends holds its job: an
  interrupt ends the turn, but the job runs on.
- A slot leaks if a job dies between `run` and its `settle`.
- An old config's environment stays alive while a session that has taken
  no input since the reload holds it, and while a program from it runs.

### Where it is pinned

The port and its model in `model-test`; the real adapter in `config-test`
(`ConfigTest.evaluateChecks`, `evaluationContractChecks`,
`evaluationHostChecks`); the session, the service, the backend's
registration and repl-api's contract over a pure driver in the package's
`lake test`, with the jobs' release of every slot
(`ReplLeanEditorTest.slotChecks`: no slot held once a session ends, and
none released twice, through settling, a failed input, a reload, and an
interrupt or a stop in the middle of a job); and repl-api's contract, the
evaluations, an `EditorM` input that gives up or breaks off
(`ReplLeanEditorTest.Linked.endingChecks`) and a reload under a session on
the real elaborator in its linked test (`ReplLeanEditorTest.Linked`). The fixture
`packages/repl-lean-editor/tests/headless/editor-environment` shows a REPL
buffer of `lean-editor` under the real Vim scheme: `#eval fromConfig + 2`
sees its config's declaration and gives `42`, and an `EditorM` term reads
the focused buffer's name, the REPL's own.

## The Lean project backend (phase 9)

The backend `lean-project` (`packages/repl-lean-project/`) runs
[leanprover-community/repl](https://github.com/leanprover-community/repl)
in a Lake project: `repl lean-project` opens its REPL, its child is `lake
env repl` in the directory of the nearest lakefile, and each input is one
of the repl's commands, its answer shown as phases 2 to 4 show every
backend's items.

### Where it runs

The backend is registered `startsIn := .directory`, so `repl` starts its
session in the focused buffer's workspace root, from the core's workspace
table, else the directory of the buffer's file (`packages/repl/Repl.lean`,
`contextFor`). From there `ReplLeanProject/Lakefile.lean` tries, for that
directory and then each one above it up to `/`, nearest first,
`lakefile.lean` and then `lakefile.toml` (Lake reads `lakefile.lean` when
both are there), asking the file service for each one's stamp, so a
directory named so counts as absent. The child runs in the first one's
directory. None found refuses the start, naming the directory it began in;
a context that is not a directory is refused too.

A project whose lakefiles sit below its repository's root (this
repository's `lean/` and `packages/*`) finds none from a buffer inside it,
since the search starts at the workspace root (owner question Q1, option
A, the default).

### The wire format

`ReplLeanProject/Protocol.lean`, pure, over the core's JSON reader
(`Editor.Json`): a default package that imported `Lean` would put it into
every config's base ([lean-runtime.md](lean-runtime.md), "The config base
of a set"), so `Lean.Json` is not used.

- **A command** is `{"cmd": <text>}`, or `{"cmd": <text>, "env": <n>}`,
  written compact on one line, then a blank line, which ends it. A command
  with no `env` starts from a fresh environment; only such a command may
  `import`.
- **An answer** is printed as `Json.pretty`, possibly several lines and never
  a blank one, then a blank line. The framer joins the lines before a
  blank line into one block, across deliveries.
- **A reply** is `{"env": n, "messages": [...]}`, or the repl's refusal
  `{"message": text}`. `sorries` is ignored, since Lean's own `declaration
  uses 'sorry'` warning is among the messages; a message with no `pos` is
  read at 1:0. Anything else is an error item quoting the block's first 200
  characters.
- **Mapping**: an `info` message is an output item, a `warning` or an
  `error` a diagnostic at its line and column.

### The session

`ReplLeanProject/Session.lean`, pure, held by the package's Lean service
`repl-lean-project` (`ReplLeanProject/Service.lean`), as phase 8's are.

- **The probe.** Every new child is first written the empty command, with
  no `env`; its answer (`{"env": 0}`) says the child is ready. An input sent
  before then waits in the session, its turn already started, so the REPL
  buffer opens at once and a slow `lake` holds no one.
- **All or nothing per input.** The session keeps the env of its last
  successful input and sends it with the next command, none for the first.
  An answer with an error ends its turn failed and keeps the env before
  it, so the next input does not see the failed one's declarations.
- **A failed start.** A child that cannot be started, or that ends before it
  answers the probe, ends the session with one error item, before any turn
  or in the turn in flight: `lean-project: lake env repl did not start in
  <dir>: <how it ended; the tail of its standard error>. Add the repl
  (leanprover-community/repl, at the tag of this project's Lean toolchain)
  to the requires of <dir>'s lakefile and build it; nothing is installed or
  fetched for you.` A child that ends after it was ready ends the session
  with `lean-project: the repl in <dir> ended: …`, an error item in the
  turn in flight, or between turns the session's end alone. Neither
  restarts.

### The child and its reset

`ReplLeanProject/Child.lean`. The repl has no interrupt request, and a
child of the process service is killed only by its job ending
([concurrency.md](concurrency.md), "A pump that owns its child, ended by
its key"). So each child is owned by one job, `repl-lean-project-child
<session> <epoch> <dir>`, started by the command `repl-lean-project-start`
under the session's key:

- the job asks the service to `begin` its epoch, and ends, starting nothing,
  once the session has ended or moved on; otherwise it starts `lake env
  repl` through `Process.start`, so under the process environment sources
  and with `lake` the project's toolchain's, writes the probe, and loops:
  take an input's command from the service, write it, read its block, tell
  the service. A take answered `done` ends the job, and the runner kills
  its child.
- **An interrupt** with a turn in flight is a reset: the turn's last item
  is the note `the environment was reset: a new lake env repl was started
  in <dir>, so earlier definitions and imports are gone`, the turn ends
  interrupted, the epoch goes up and the env is dropped, and the order job
  posts the start of the next epoch's child. That start, under the same
  key, cancels the old job, which kills the old child; the next input goes
  to the new one, with no `env`.
- **A stop** ends a turn in flight interrupted, then the session, and the
  order job posts `repl-lean-project-kill <session>`, which cancels the job
  of the key. Nothing starts after it: a `begin` of any epoch answers
  `done`.

### Known limits

- **Imports only in a session's first input**, the repl's rule: a later
  `import` is the repl's error, shown as a diagnostic. After an interrupt
  the first input may import again.
- **Output that is not an answer**, such as an `IO` action of `#eval`
  printing to standard output, breaks a block: the turn fails with the
  block quoted and the session goes on, and the next answer may be
  misaligned. `lake`'s own lines go to standard error, which is read only
  for a failure's words.
- **An `import` of a module that is not built** is answered with an env and
  no message by the repl at the pinned tag, so an `#eval` after it reports
  an unknown identifier rather than the missing module.
- **A line longer than 16 MiB** ends the child (`lineTooLong`) and the
  session with its words.
- **A session whose REPL job died without a stop** keeps its child's job
  parked on its take until the editor quits; `repl` stops every session it
  closes.

### The real repl

No check in the gate runs a real repl: it is neither shipped with the
toolchain nor in the tree, so a check would have to fetch it, which the
gate must not (owner question Q2, option A, the default). The stepped
fixture's child plays replies a real `lake env repl` printed, and the
linked checks' children replies of the same shape
(`ReplLeanProjectTest/Support/Replies.lean`). They were made, and are made
again on a bump of the Lean pin with the repl's tag for it, so:

- **The toolchain and the repl**: the pin, `lean/lean-toolchain`
  (`leanprover/lean4:v4.35.0`), and leanprover-community/repl at the tag
  of the same name, `v4.35.0` (commit `58bdde1f`).
- **The project**: the fixture's `project/` files
  (`packages/repl-lean-project/tests/headless/project-eval/project/`)
  copied to a directory made with `mktemp -d`, its `lean-toolchain`
  written from the pin, and there `lake update`, `lake build` (which builds
  `Fixture`, the lakefile's default target) and `lake build repl`.
- **The run**: `lake env repl` in that directory, written the probe
  `{"cmd":""}`, then `{"cmd":"import Fixture"}`, then `{"cmd":"#eval
  foo","env":1}`, each followed by a blank line: exactly the bytes the
  backend writes (`ReplLeanProject.Protocol.command`). It printed `{"env":
  0}`, `{"env": 1}`, and an answer of env 2 whose one message is an `info`
  at 1:0 whose data is `42`, each followed by a blank line; those are
  `probeReply`, `importReply` and `evalFooReply`, byte for byte.
- **Where `lake env` finds the repl**: on the `PATH` it gives the child,
  which puts each dependency's `.lake/build/bin` first, so the command is
  `lake env repl` as it stands (risk R1 needed no fallback).
- **A project with no repl**: `lake env repl` writes `could not execute
  external process 'repl'` to its standard error and exits with status
  255, which `exitsAtOnce` plays.

### Where it is pinned

The wire format, the lakefile search, the session's rules, the service and
the registration in the package's `lake test`
(`ReplLeanProjectTest.protocolChecks`, `lakefileChecks`, `sessionChecks`,
`serviceChecks`, `packageChecks`); repl-api's contract over the scripted
repl (`ReplLeanProjectTest.Linked.contractChecks`), where a session's child
starts, the env carried from input to input, an error as a diagnostic and
a project with no repl (`backendChecks`), the reset and the stop
(`childChecks`), and a ready child that exits, or whose read or write
fails, partway through a turn, ending the session lost in words built from
how it ended and its standard error's tail (`lostChecks`), in its linked
test, on stepped stages over the file and process fakes. The fixture
`packages/repl-lean-project/tests/headless/project-eval` opens a file of a
fixture project, `:repl lean-project` in it, sends `import Fixture` with
`:repl-send` and `#eval foo` with `RET`, and shows `42` as output under
`> #eval foo`; it is stepped only, since a session's long poll keeps a
real host from settling.

## Send to the REPL (phase 10)

A source buffer feeds a REPL as Emacs's send-region commands feed an
inferior process. The commands are `repl`'s (`packages/repl/Repl/Send.lean`),
not a backend's: each takes its text, finds the REPL that serves the buffer
from the backends' data, and hands the text to its session as an input,
drawn in the transcript and recorded in the backend's history as a typed
input is.

### The commands and their keys

| Command | Key | Text |
|---|---|---|
| `repl-send-region` | localleader `r` | the view's selection, when it is a region: what each range covers, a line break between two (a block's rows) |
| `repl-send-line` | localleader `l` | the head's row, without its line break |
| `repl-send-declaration` | localleader `d` | the top-level declaration at the head |

The keys are the minor mode `repl-source`'s locals (`SPC m r`, `SPC m l`,
`SPC m d` under Vim), so every input scheme reaches them. The hook
`repl-source` at `files-api`'s `FilesApi.Opened` adds the mode to a buffer
whose file's language a registered backend serves: the hook reads the
registrations, and names no language. Each command is an ex command too,
so it runs by name in any buffer. The text is trimmed, and a blank one is
refused `<command>: nothing to send`, routing nothing.

A selection is a region when its shape is `line` or `block`, or one of its
ranges has distinct ends (`Source.isRegion`); otherwise
`repl-send-region: no region`.

### The routing rule

A registration says which source buffers it serves (`Registration.serves`,
a `ReplApi.Place`): those whose language is its `language` and which lie
under the config directory (`.configDirectory`), or in or below a directory
that holds one of some marker files (`.marked markers`). With `none`, the
default, it serves none: acp's chat, whose language is `markdown`, is never
sent a Markdown file. `lean-editor` serves `.configDirectory` and
`lean-project` `.marked Lakefile.names`, the names its own start searches
for, so routing and the session's start read one list.

The sending command (`Repl/Route.lean`, pure, and `Send.route`):

1. reads the source: the buffer's language (`Buffer.language`, else
   `languageOf` of its file), its file's directory, and the config
   directory, `EditorState.packageSet.config`, none when empty;
2. takes the candidates: the registered backends that serve some place in
   the buffer's language, sorted stably by `Place.precedence`, the config
   directory first, so registration order holds within one precedence;
3. finds each candidate's context with `contextFor`, as `repl` does (the
   editor; the workspace's root; or a directory backend's workspace root,
   else the file's directory), and hands it, or its refusal, to the rule in
   the source (`Route.Source.contexts`);
4. plans (`Route.plan`): a buffer that visits no file is served by none,
   since a place is a place of files; a candidate whose context
   `contextFor` refused is skipped, since no session of it can be opened from the buffer; a
   `configDirectory` candidate is chosen at once, with its context, when
   the file's directory is under the config directory (`Workspace.holds`),
   and no marker is searched; every `marked` candidate left becomes a row of
   a search, with the paths a marker may be at from its context's directory
   (the file's for a session in the editor) up to `/`, nearest first, each
   marker in order (repl-api's `Place.markerPaths`, the one walk, which
   `Lakefile.find` searches too); with neither, no REPL
   serves the buffer.

**The precedence rule.** A config directory is itself a Lake package with a
generated lakefile ([`lean-runtime.md`](lean-runtime.md), "A config
directory is a small Lake package"), so a config file lies under a
lakefile too. The config directory comes first, and a match there is
decided without a search, so a config file's text goes to `lean-editor`,
against the running editor, never to `lean-project`.

**The search runs in a job.** A file's stamp is a job's question
(`Process.firstStamped`, `JobM`), and a command may not wait, so a search
starts the job `repl-route`, whose arguments are the sending command, its
view, the buffer's name, the text, the send's ticket and the rows
(`Route.Job`). It finishes with the delivery to the first row a marker is
found for, or with `<command>: no REPL serves <buffer>`. A start of the job
that is refused is said as `<command>: <refusal>`.

**Sends keep their order.** Jobs run in parallel
([`concurrency.md`](concurrency.md)), so two searches may finish in either
order. Each send that is chosen or searched for takes a ticket in the
order the commands ran (`Route.Order`, in the unscoped store
`repl-send-order`), and is settled under it with where it came to: at once
when chosen, when its job finishes when searched. Only the run of settled
sends at the front is finished, oldest first, so `def foo` sent before
`#eval foo` reaches the REPL first though the second's search finished
first. A send waits for every earlier one, to whichever REPL; a search job
that never posts (its owner `repl` unloaded, or cancelled as the host
ends) holds the sends after it.

A buffer no backend serves, of another language, of none, or with no file,
says `<command>: no REPL serves <buffer>` at once, and nothing changes.

### The delivery

- **A live session**: the latest REPL of the backend and context whose
  session has not ended, a starting one included, takes the text
  (`Record.deliver`): on a starting record it is queued, as an open
  request's first input is, and sent once the session starts; on an open one
  it is a send of the text (`Record.send`), queued mid-turn, resuming a
  paused queue. No landing is made, since no REPL view sent it.
- **None running**: a REPL is opened with no prompt (`openNew`, which
  `repl-open` uses too), the text its first input, and the echo area says
  `<command>: started <buffer>`.
- **Shown** either way by the display rules for the sending command, without
  the focus: the cursor stays in the source. A window already showing the
  REPL is reused and keeps its cursor; a new one has its cursor at the
  region's start, so it follows the output.

### The declaration at point

The rule is `Declaration.choose` (`Repl/Source.lean`, pure): of the text
objects query's captures round the head, asked of the syntax tree port as
evil's objects ask (`SyntaxTree.capturesOf`), the rows named
`declaration.outer` whose range holds the head's byte, and of those the
outermost, so a nested capture can never shrink it. A refusal of the port
(no tree, no query, not parsed yet) is no declaration:
`repl-send-declaration: no declaration at point`. The command uses no
backend.

Lean's `textobjects.scm` (`packages/languages/grammars/queries/lean/`) is
the repository's own and holds the one pattern
`(module (declaration) @declaration.outer)`: the grammar's `declaration`
node (a `def`, `theorem`, `abbrev`, `instance`, `structure`, `inductive`,
`example`, `axiom` or `opaque`) as a direct child of the root. `namespace`,
`section` and `end` are flat siblings in the vendored grammar, so a
declaration inside a namespace is still one. A command (`#eval`, `#check`)
is no declaration: send it with the line command (owner question 3's
default; more patterns can be added to the query later). A doc comment is
an extra in the grammar, outside the node, so it is not sent. A
declaration that ends in a layout block, a `where` helper's alternatives
or a `structure`'s fields, holds the line breaks after it up to the next
root row, which the send trims. evil's syntax-tree objects read none of
this name, so `a f` in a Lean buffer finds nothing still.

### Known limits

- A one-cell `v` selection, inclusive with equal ends, reads as no region:
  send the line instead.
- A config directory reached through a symlink is compared by the path
  `packageSet.config` holds, not resolved.
- A file opened before a backend serving its language is registered (by
  config, say) gets no `repl-source` keys; the commands still run by name.
- A lakefile below the workspace root is not found, as phase 9's start
  does not find it: the search starts at the workspace root.
- The routing reads one language name: a backend serves the buffers whose
  language is its `language` exactly.

### Where it is pinned

The rule over hand-made registrations, the precedence, the job's
arguments and the send order's release (`Route.Order`) in
`ReplTest.routeChecks`; the region and the declaration rule
in `ReplTest.sourceChecks`; the delivery's transition in
`ReplTest.recordChecks` (`Record.deliver`); the mode, its keys, the
registrations, the declaration's text at three heads and none on a
separator, and the command's send (`Declaration.send`) handing exactly the
declaration at the primary range's head to a stub delivery, whatever the
anchor, over the syntax model's JSON grammar on the editor's models, in
`ReplTest.sendModeChecks`; the place each backend serves
in `ReplApiTest.backendChecks` (`Place.precedence`, the field's default,
and the marked place's walk, `Place.markerPaths`, which the route and
`lean-project`'s `Lakefile.candidates` both call),
`ReplLeanEditorTest.packageChecks` and `ReplLeanProjectTest.packageChecks`;
Lean's query over the real grammar in `ContractTest.syntaxFixtureChecks`,
over `tests/syntax/lean/Declarations.lean`; and the commands end to end on
a stepped stage over repl-api's fake, with two fake backends shaped like
the real ones and the syntax model's JSON grammar standing in for Lean's,
in `ReplTest.Linked.sendChecks`: a region, no declaration at point, the
two places, the config directory's lakefile, a buffer no backend serves and
a Lean file under no lakefile, a send with none running, a blank line
(`nothing to send`) and a collapsed cursor (`no region`) changing nothing,
a block over two rows sent as its rows joined by a line break, and two sends
whose searches finish in the opposite order (the file fake holds the
first's stamp until the second has been delivered) reaching the REPL in
the order they were sent. The
declaration's text is not checked on the stepped stage: its fake syntax
service learns a fresh snapshot's text but not its document, so a capture
of a snapshot taken after the attach is refused `notAttached` there
(rdm task `fake-syntax-service-snapshot-documents`), so the plan's
stepped declaration case is replaced by the model check of
`Declaration.send`; `route`, which it hands to, is the line's and the
region's and is checked on the stepped stage through them. `repl-open`'s behaviour through `openNew` is
held by `ReplTest.Linked.openContractChecks`.

## Ownership

The input region, the prompt history, the turn movement and the follow
rule are `repl`'s. `acp`'s agent chat moved onto them when it became a
backend (phase 6), and phase 7 deleted acp's own copies (owner decision,
2026-12-05; "What moved from acp, and where it is pinned").

## Settled rules (defaults, 2026-12-06)

Phase 2 left these to be settled with the owner. It ran unattended, so
each is a default chosen from the owner's dogfood report
(rdm:task/agent-conversation-line-keys-and-reading-scroll) and the keymap
conventions; the owner may revise any of them.

1. **Turn keys**: `C-n` and `C-p` under the Vim scheme, hand-tuned keys of
   the mode, the owner's own reading of the report; the localleader's `t`
   and `T` in every scheme, free in acp's locals. Normal and visual state
   bind neither `C-n` nor `C-p`, and insert state's stay. `]]` and `[[` are
   rejected: they are Vim's section motions, so tuning them would shadow a
   scheme binding.
2. **Where a send lands**: the turn's input row at the send, its row the
   view's top; then the first line of the output, held while it streams,
   so a reply is read from the top.
3. **Only a send from the input area lands.** One made from the transcript
   leaves that view where it is: its reader has chosen their place.
4. **Following resumes** as soon as the cursor is back in the input area,
   by the return key, `G`, a click or a history walk; only the input area
   follows. At a turn's end a landed view that shows the whole reply goes
   back to the region, and a long reply stays put.
5. **Back to the input**: `repl-goto-input` on the localleader's `i`, and
   `RET` outside the input area.
6. **A second view of the buffer keeps its own rule**: only the sending
   view lands.
7. **History**: per backend, across sessions and restarts, oldest first,
   consecutive duplicates collapsed, at most 1000; on `P` and `N`, acp's
   keys, so phase 6 changes no key. `M-p` and `M-n` wait for an
   Emacs-style scheme, which none ships.
8. **Layout words**: the marker `> `, comint's and ielm's prompt; a sent
   input echoed `> ` and its text; `-- interrupted`, `-- failed: <words>`,
   `-- session ended: <how>` and `-- session restarted`; a diagnostic
   `<line>:<column>: <text>`.
9. **Refusals**: a send mid-turn is no longer refused: phase 3's queue
   replaced `repl-send: a turn is in flight` (rule 11); `repl-clear`
   mid-turn is refused; `repl-restart` stops and starts afresh in the same
   buffer.
10. **A turn that will get no more events is closed, not dropped**: its
    input row stays, ended `-- failed: not taken` for a refused input and
    `-- failed: the session ended` for a session that ended before the
    turn did, so the transcript shows what was sent and what became of it.
11. **The send queue** (2026-12-06, phase 3): Q1 to Q9 of "The send
    queue" above: queued mid-turn and shown, sent in order, paused by an
    interrupt on the command, resumed by any send (an empty one among
    them), cleared by `C-c Q` and by a restart, which says so, paused by a
    refused input and by the session's end, and kept by `repl-clear`.
12. **Completion at point** (2026-12-06, phase 3): C1 to C4 of "Completion
    at point" above: region only, triggers from the backend's
    registration over a static set of ASCII punctuation, the mapping of a
    candidate, and asked once a session.
13. **Rich output** (2026-12-06, phase 4): R2 to R5 and R8 of "Rich
    output" above: an item keyed `<id>#<n>` with its folds scoped by it,
    `append` and `replace` on the last item of their id, Markdown rendered
    with no kind face under it and its source shown when its parse is
    refused, links resolved in the session's directory with `file:` links
    opened in the editor, and a kept view kept on its text through a write
    above it.

## How the Vim behaviour is checked

- **The REPL's own rules** are pinned in `repl`'s tests: the mode's keys
  under the Vim scheme's name (`ReplTest.modeChecks`, under `vimNamed`: `C-n`
  and `C-p` reach the turn commands, `j` and `k` a stand-in for Vim's line
  motions, since the mode fills no item role), and a selection kept across
  writes on the stepped stage (`ReplTest.Linked.replChecks`).
- **The scheme's rules** are pinned in evil's: that `j` and `k` move a line
  where no mode fills the item roles (`EvilTest.vimStateChecks`), and that
  `v`, its motions and `y` select and yank in a read-only buffer
  (`EvilTest.evilSelectionChecks`).
- **The real Vim scheme over a REPL buffer** is run by the fixture
  `tests/packages/repl-fakes/tests/headless/vim-transcript`, on the fixture
  set's harness, stepped, with every real package of the set around it,
  `repl` and `evil` among them. The fixture package `repl-fakes`
  (`tests/packages/repl-fakes/`) registers repl-api's two fake backends
  (`ReplApiTest.twoBackends`) and a job that releases a fake session's
  next beat (`repl-fake-step`), and its fixture support hands the harness
  repl-api's fake service, made afresh for each run (`Fake.fresh`), whose
  `fake-lean` streams a row a step. The fixture opens `fake-lean`'s REPL
  and sends an input; while its reply streams, `k` and `j` in the
  transcript move one line each, `C-p` goes to the turn's input row and
  `C-n` says there is none after it, `v` and `j` select across two rows,
  the selection keeps both ends through a streamed write, and `y` yanks
  the selected text, which `p` puts in the input region; after the turn
  ends, `v`, `j` and `l` select again and `y` and `p` show what was
  yanked. `:bd` then closes the buffer, so the fake holds no request at
  the end. It is stepped only: through the CLI there is no fake service.

## Where each later phase plugs in

- **Phase 2** (built) added the events' command-argument codec to
  `repl-api` (`ReplApi/Arguments.lean`) and the REPL buffer, above.
- **Phase 3** (built) added the send queue, which keeps to one input a
  turn, and the at-point completion source over `Query.complete`, above.
- **Phase 4** (built) renders Markdown and rich content and writes the
  buffer item by item, above.
- **Phase 5** (built) makes `acp` a backend: its sessions in a package's
  Lean service, its items as rich content drawn by the chat's view, and
  its permission requests answered from the REPL.
- **Phase 6** (built) adds the open request, the start's buffer and tag,
  the backend's minor mode applied and its `urlCommand`, and moves the
  agent chat onto the REPL, resume included (above).
- **Phase 7** (built) deleted acp's old conversation buffer, its mode, job
  and posts, and its copies of the rules phase 4 lifted (above).
- **Phase 8** (built) is the Lean editor backend, over the core's
  evaluation port (above).
- **Phase 9** (built) is the Lean project backend, a project's Lean
  environment through leanprover-community/repl (above).
- **Phase 10** (built) is send-to-REPL from a source buffer: the registration's
  `serves`, the routing rule and the three send commands (above).

## Open questions

- A backend whose session is a child that one job holds needs a service to
  take orders from other jobs, since the core gives a job no inbox.
  Answered in phase 5: a package brings a Lean service
  (`Package.leanServices`), as `acp` does for its backend; phases 8 and 9
  can do the same.
- **Per-buffer at-point triggers in the core.** The at-point source `repl`
  declares every ASCII punctuation character and filters by the buffer's
  backend (rule 12), so a backend trigger outside ASCII punctuation is
  asked only by a key, and any punctuation typed in a REPL buffer asks once.
  Letting a source's triggers depend on the buffer would end both; it is a
  core change, out of phase 3's scope.
- **A guard on a backend's URLs.** acp asks before opening a URL an agent
  wrote (`References.guarded`, `agent-open-url`); `repl` followed an
  `https` link through the core's `link-follow` alone (R5). Answered in
  phase 6: a backend names the command its URLs run
  (`Registration.urlCommand`), and acp names `agent-open-url`.
