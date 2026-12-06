# The REPL

Status: the backend port is built (repl-mode phase 1): the interface
package `repl-api` (`packages/repl-api/`), its fake backend and its
contract check. The REPL buffer is built (phase 2): the default package
`repl` (`packages/repl/`), over the point, tested on the fake alone. Every
real backend is a later phase of rdm:roadmap/repl-mode; nothing evaluates
scratch input yet.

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
  agent-only keys in phase 6;
- `completionTriggers`, the characters after which the REPL asks for
  completions (phase 3 reads them).

It is an extension point declared by the interface package, not a new
setup request of the core, because extension-points.md prescribes that for
one interface with many implementations: the core names no feature, and
since features-as-packages phase 8 no `SetupRequest` constructor names
one. The registry keeps values by owner, so a package that is loaded,
replaced or dropped adds or removes its backends with no change to `repl`.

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
does. That is an open question for phases 8 and 9, below.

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
  `repl.diagnostic` and `repl.note`. Markdown is drawn as its source and
  rich content as its description's text, its parts dropped, until phase 4
  renders both. The status fields are kept and not drawn.
- **The transcript** (`Repl/Transcript.lean`) takes the session's events:
  a send adds a turn at once, so the input is shown before the backend
  takes it; `add` puts an item in the turn in flight, or, with none, among
  the opening items before a turn not yet started; `append` and `replace`
  find their item by id wherever it is.
- **A turn that will get no more events is closed.** When the backend
  refuses an input, its turn is closed `-- failed: not taken` (after the
  refusal's note); when a session ends, by its `ended` event, a refusal of
  `next` or a restart, every turn not yet ended, one waiting for its start
  or one in flight, is closed `-- failed: the session ended`. A closed turn
  keeps its input row and is never matched again: `turnStarted` takes the
  first turn neither started nor closed, and `add` the turn in flight, so a
  later session's events land in its own turn. A refusal that arrives after
  its session has ended, for an input of that session, is only noted.
- **Each change rewrites the generated part whole**, one splice, around
  which each view keeps its place or follows (below). Phase 4 replaces this
  with acp's item-by-item redraw.

### The commands and their keys

| Command | Test scheme | Vim | What it does |
|---|---|---|---|
| `repl [backend]` (ex) | none | none | Opens the REPL of a backend (above). Refused with `repl: no REPL backend is registered` and `repl: no backend named <x>`. |
| `repl-activate` (role `activate`) | `RET` | `RET` | In the input area, `repl-send`; elsewhere, `repl-goto-input`. |
| `repl-send` (ex) | `C-c s` | `SPC m s` | Sends the region, trimmed. Refused, the region kept, with `no input`, `the session is not started yet`, `the session has ended` and `a turn is in flight`. On acceptance the input is recorded in the history, its turn written and the region emptied. |
| `repl-interrupt` (ex) | `C-c c` | `SPC m c` | Orders an interrupt, or says `no turn in flight`. |
| `repl-restart` (ex) | `C-c r` | `SPC m r` | Orders a stop and starts a fresh session of the same backend and context in the same buffer once it has ended; at once when it has. |
| `repl-clear` (ex) | `C-c l` | `SPC m l` | Empties the transcript, keeping the region, the session and the history; refused mid-turn. |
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

The turns' starts are the layout's (`Repl.Render.Layout.turnStarts`): each
turn's input row's first byte, and an opening input item's. `t` goes to
the first strictly after the cursor and `T` to the last strictly before it
(`Repl/Navigate.lean`), so `T` from inside a turn goes to its own start.

### The follow and landing rules

- **Only the input area follows** (`Repl/Generated/Follow.lean`,
  `Repl/Generated.lean`). Around each write a view whose cursor is in the
  input area keeps its place against the region and has its scroll placed
  so that the transcript's newest row is shown; every other view keeps
  both ends of its selection and its top row, each at its row and column,
  the transcript's last line included. Acp's rule that a cursor on the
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
  view again.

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
`Record.clear`) and a send's landing (`Record.land`). `Repl.lean` reads
the record, calls the transition and writes the result.

## Ownership

The input region, the prompt history, the turn movement and the follow
rule are `repl`'s. `acp`'s agent chat moves onto them when it becomes a
backend (phases 6 and 7) and then deletes its own copies, which stay until
phase 7 (owner decision, 2026-12-05).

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
9. **Refusals**: a send mid-turn says `repl-send: a turn is in flight` and
   keeps the region (phase 3's queue replaces it); `repl-clear` mid-turn is
   refused; `repl-restart` stops and starts afresh in the same buffer.
10. **A turn that will get no more events is closed, not dropped**: its
    input row stays, ended `-- failed: not taken` for a refused input and
    `-- failed: the session ended` for a session that ended before the
    turn did, so the transcript shows what was sent and what became of it.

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
- **Phase 3** adds the send queue, which keeps to one input a turn, and the
  at-point completion source over `Query.complete`.
- **Phase 4** renders Markdown and rich content.
- **Phases 5 to 7** make `acp`'s agent chat a backend: its registration
  with a minor mode, its items as rich content, and resume.
- **Phases 8 and 9** are the Lean backends, the editor's environment and a
  project's.
- **Phase 10** is send-to-REPL from a source buffer.

## Open questions

- A backend whose session is a child that one job holds needs a service to
  take orders from other jobs, since the core gives a job no inbox. Phases
  8 and 9 decide how theirs do; no core change is made for it here.
