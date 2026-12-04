# Language servers

How the editor talks to language servers: a session per server and root,
its documents, its diagnostics, its hovers and its completions. The client is generic:
servers are named per language, and Lean's (`lake serve`) is the first. Each
phase of the lsp-diagnostics-runner roadmap adds its "as built" section
here, as [agent-hosting.md](agent-hosting.md) holds the agents roadmap's:
the `lsp` crate and its JSON-RPC loop (phase 4), sessions from Lean with
document sync and position conversion (phase 5), and showing diagnostics,
navigation and hover (phases 6 to 8). Phase 4 of the completion-at-cursor
roadmap adds completion at point from the server, the last section.

## The language session interface, as built (lsp-diagnostics-runner phase 3)

The interface package `lsp-api` (`packages/lsp-api/`,
`keywords = ["editor-interface"]`) is the seam between a language server and
the editor, parallel to `agents-api` ([agent-hosting.md](agent-hosting.md),
"The ACP client, as built"). It holds no behaviour and registers nothing.
Its implementation, the package `lsp`, comes in phase 4; the Lean session
that consumes it, in phase 5. Each is built and tested against this
package's fake.

It is opt-in: the default set (`packages/lakefile.toml`) does not require
it, as it does not require the agents packages, since `lsp` ships a package
library and the app's bundle stages none yet. The fixture set
(`tests/packages/lakefile.toml`) requires it, so every package step builds
and tests it. Its lakefile requires the core alone, so it builds with no
implementation package in its workspace.

### The port and its requests

A running job reaches a language session through one package service, `lsp`
(`LspApi.serviceName`), in this package's vocabulary
(`LspApi/Request.lean`). A request is plain `Argument`s
(`Request.toPackage`, read back with `Request.ofPackage?`), and each reply
is a type of this package's that derives `TypeName`, so no other service's
reply passes for one. The typed wrappers are `LspApi/Job.lean`'s `start`,
`next`, `send`, `hover`, `complete`, `resolve` and `end`. A session is one long-lived job that
owns the server's child ([concurrency.md](concurrency.md), "A long-lived job
owns a handed-over child").

| Request | What it does | Its reply |
|---|---|---|
| `start child root language` | Hands over a child the job opened with `Content-Length` framing (`Job.start` opens it with `stdout := .contentLength`). Answered once the implementation has sent `initialize`, had its answer and sent `initialized` | `Started`: the session's number, its encoding and its sync |
| `next session` | A long poll for the session's next events, at least one. A second `next` while one is pending is refused at its start; one after the session's last event is refused | `Batch` |
| `send session notice` | A document's `open` (path, version, text), `change` (path, a greater version, changes), `save` or `close`. An open of a document already open, a change, save or close of one not open, and a change whose version is not greater are refused | `Sent`, once the notice is on its way |
| `hover session path position` | Asks what is at a position of an open document; its answer comes later, as an event | `Asked`, the hover's number, at once |
| `complete session ticket path position` | Asks what may be completed at a position of an open document; its answer comes later, as an event carrying `ticket`, the caller's | `Asked`, the request's number, at once |
| `resolve session ticket completion item` | Asks for the item `item` (from 0) of the completion `completion`'s answer, the last one handed over, with its documentation; its answer comes later, as an event carrying `ticket`. Refused at its start when no completion's answer was handed over, the ticket is not that one's, or the item is past its items | `Asked`, the request's number, at once |
| `end session` | The implementation sends `shutdown`, has its answer and sends `exit`. The session's last event is `ended .shutDown` | `Ended`, once `exit` is on its way |

A request naming a session the service does not hold, or one that has
ended, is refused. `initialize`, `initialized`, `shutdown` and `exit` are
the implementation's, behind `start` and `end`. A change is the document's
whole text or an edit of a range (`Change`); the session's sync
(`Sync.full` or `incremental`, from the server's `textDocumentSync`; a
server that offers none is taken as `full`) says which the server takes.

### The events, the state and its fold

A session produces six kinds of event (`LspApi/Event.lean`):

- `diagnostics path version encoding items`: a document's diagnostics at
  the server's version (`none` when it gave none), which replace the
  document's previous set whole; an empty set clears it;
- `hover request encoding contents range`: the answer to the hover of that
  number, its contents markdown (the implementation flattens the server's
  markup into it), and empty when the server had no information;
- `completion ticket encoding answer`: the answer to the completion of that
  ticket (`LspApi/Completion.lean`'s `Answer`): whether it is incomplete,
  and its items in the server's order, each its label, its kind
  (`Completion.Kind`, the protocol's 25), its detail, its documentation
  (markdown or plain), the text it inserts (its edit's new text, else its
  insert text, else its label) and the range its edit replaces, if it gave
  one; empty when the server had nothing or answered with an error;
- `resolved ticket documentation`: the answer to the resolve of that ticket,
  the item's documentation, none when it gave none;
- `state progress`: `checking` (some open document's check is in progress)
  or `checked` (every open document's check has finished);
- `ended why`: the session's end, always its last event.

A session's state (`SessionState`, `LspApi/State.lean`) is `starting`,
`checking`, `checked` or `stopped why`, the words phase 6's mode line shows
(`SessionState.name`). It is one fold over the events
(`SessionState.after`): a progress event sets `checking` or `checked`, the
end gives `stopped why`, and diagnostics, hovers, completions and resolves leave it. A session is
`starting` (`SessionState.initial`) from its start until its first
progress. An implementation cannot post `stopped`: a progress event carries
only `checking` or `checked`.

Why a session stopped (`Stop`) is `shutDown` (the client's `end`),
`exited code`, `signalled signal`, `messageTooLong`, `failed words` or
`protocolError words`, each said in words (`Stop.describe`). Every case but
`shutDown` is a crash.

### Positions, documents and diagnostics

Positions cross as the server gave them (`LspApi/Position.lean`): a
zero-based line and character, counted in the session's encoding,
`Encoding.utf8` or `utf16`. The implementation offers UTF-8 first and never
UTF-32. Every event that holds a position carries its encoding, so a
consumer converts an event with nothing else in hand. `Started.encoding` is
the negotiated encoding, which the client sends its own positions in: a
hover's position and an edit's range. Converting them to the editor's
points is phase 5's ("Sessions from Lean, as built", below;
[text-and-display.md](text-and-display.md), "Positions").

A document is named by its absolute path, and the implementation converts
it to and from a `file:` URI; a server's notification about any other URI is
no event. The session's language is each document's language id, so the
editor's name of a language is also the protocol's (`lean` is both).

A diagnostic (`Diagnostic`) has a range, a severity (`error`, `warning`,
`information` or `hint`, the protocol's four), a message, and the server's
source and code when it gave them, its code as text. One the server sent
with no severity is an `error`, as most clients read it. Related
information and tags are not carried.

### Which requests are withdrawn, and when an event reaches Lean

Two rules withdraw requests:

- asking a hover, a completion or a resolve withdraws every earlier request
  of the same kind of the same session that is still outstanding
  (`Kind.like`, `LspApiTest/Protocol.lean`);
- closing a document withdraws every outstanding request of that document:
  its hovers, completions and resolves.

The implementation sends `$/cancelRequest` for each withdrawn request and
drops its answer. An event reaches Lean when a `next` takes it, so an
answer, or a closed document's diagnostics, that the implementation has
received and Lean has not yet taken is dropped too: an implementation that
queues events applies the model's `respond` and `publish` steps when it
hands them over. That makes the third theorem below a statement about what
Lean sees, and keeps the contract deterministic on the fake and on a real
crate alike.

### The server registration point and the bound

`LspApi.Server` (`LspApi/Server.lean`) is a choice by language
([extension-points.md](extension-points.md), "A hook, or a choice"): its
`language`, `program`, `arguments`, `environment` and `root`, read by
`Server.named language` (the pure choice `Server.choose`), so config's
entry, registered after a package's, replaces it, and config can add a
language. A root rule (`RootRule`) is a list of markers: a file's root is
the nearest ancestor directory holding one of them, and a file under none
gets no session. `RootRule.candidates` lists the directories to test,
nearest first, and `Server.command` runs the server in the root; the
file-system test and the `lake serve` entry are phase 5's ("Sessions from
Lean, as built", below).

A session's streams are bounded at sixteen mebibytes
(`LspApi.messageBound`), as `AgentsApi.lineBound` is: a message past it ends
the session `ended .messageTooLong`. Standard error stays line-framed, and
the implementation drops it.

### The model and its three theorems

The protocol as the client keeps it on the wire is a pure state machine in
the test library (`LspApiTest/Protocol.lean`): the connection's stage, the
client's outstanding requests (withdrawn ones marked), each
`$/cancelRequest` sent, the documents open, the document of each event
handed to Lean, the server's requests asked, pending, answered and
abandoned, and whether the connection has ended. `State.step` is the one
transition function, over the actions `request`, `respond`, `notify`,
`publish`, `ask`, `answer` and `close`; `replay` checks a trace against it.
`protocolChecks` pins its rules one at a time, and each withdrawal, a
close's and a hover's, over two open documents as well as one.

`LspApiTest/Protocol/Theorems.lean` proves three theorems, the first two
through `Reachable` and one invariant (`Inv`, by `inv_init` and
`inv_step`), the third from any state:

- `respond_answers_exactly_one`: no request is outstanding twice; a
  response the model takes answers the one outstanding request it names,
  takes it out, and hands nothing to Lean when that request was withdrawn;
  and a response to a request that is not outstanding is refused.
- `server_request_answered_exactly_once`: every request of the server's is
  answered at most once in every state (none answered twice, none pending
  answered, each answered asked), and exactly once in a session the client
  ends with `exit`, which is refused while one is pending. It claims no
  more: when the connection ends with one pending, the server having
  crashed, nobody is left to answer it, and the model records it as
  abandoned, never answered.
- `no_event_after_close`: after a document's `didClose`, whatever steps
  follow, none of them its `didOpen`, none of the events handed to Lean is
  of it.

Each is followed by a `#guard_msgs in #print axioms` block admitting only
`propext`, `Classical.choice` and `Quot.sound`, so `sorryAx` or a new axiom
fails the build, as a `sorry`'s warning does under `warningAsError`.
`LspApiTest` is a default target of the package, so the package step `lake
-d ../packages/lsp-api build --wfail` (`mise run lean`) checks them.

### The fake and the contract

The fake (`LspApiTest/Fake.lean`) is a `PackageService` named `lsp` over a
scripted server in memory (`Fake.Script`; `canonical` plays the contract's
scenario). Each session's bookkeeping is a `Protocol.State`, and every
request and every server move goes through `Protocol.State.step`, so the
fake keeps the theorems' rules by construction. The server's moves wait in
an outbox until a `next` takes them, when they go through the model in
order, so a withdrawn hover's answer or a closed document's diagnostics is
dropped even when the server sent it before the withdrawal. A request of
the server's is answered at once. Once a session's end is decided, by an
`end` or by the server's exit, its server's moves are dropped, and a `next`
after its `ended` is handed over is refused, so no event follows `ended`.
`Fake.serverSends` plays an unprompted move: a late publish, a request of
the server's, a crash. `Fake.exits` plays a server that exits at once, as a
child whose death the service sees before Lean takes another event: every
later request of the session is refused while its `ended` waits for a
`next`, so a check reaches a refused send before the session's end is
taken. `Fake.log` records every request the fake is handed,
`next` included, with the model state it arrived in and the thread that
handed it; `Fake.packageFake` and `Fake.fresh` hand it to a stepped stage
for phase 5's checks.

The contract (`LspApiTest/Contract.lean`) is ten properties over the port,
each recording what it observed as a model trace that must replay
(`withSession`): the start's encoding and sync; an open's events in order;
a change's version; a hover's number; the second hover's withdrawal of the
first; a close's; the refusals; the end; a withdrawn `next`; and the whole
scenario. The test driver `lsp-api-test` (`lake -d ../packages/lsp-api test
--wfail`, `mise run lean-test`) runs the contract on a fresh fake for each
property (`contractFailures`) and three flawed fakes (`Fake.Flaws`), each
refused on the property it breaks (`contractBiteChecks`). Phase 4 runs the
same contract on the `lsp` crate over a scripted server ("The lsp crate, as
built", below).

What the phase leaves out: no linked test and no fixture support module,
since no criterion needs the stepped host; no `Arguments` module (events as
command arguments). Phase 5 adds the fixture support and the `Arguments`
module, and `lsp`'s linked test holds the stepped checks over the fake
("Sessions from Lean, as built", below). No store and no
`$/lean/fileProgress` vocabulary, which stays in the crate (phase 4).

## The lsp crate, as built (lsp-diagnostics-runner phase 4)

The package `lsp` (`packages/lsp/`) implements `lsp-api`'s service `lsp`
over a language server's JSON-RPC, parallel to `acp`
([agent-hosting.md](agent-hosting.md), "The ACP client, as built"). Its
crate `lsp-service` (`packages/lsp/rust/`) ships as a library of its own,
`liblsp_service.dylib` (`.so` off macOS), which the package-set build stages
beside every editor it links and the glue (`ffi/glue.c`) asks the core to
load when the editor starts ([packages.md](packages.md), "A package's
library, staged and loaded, as built"). Its lakefile's `editorLibrary` has
acp's two forms ([packages.md](packages.md), "acp, ported, as built"): the
library already built in the package's `lib/` for a set outside the
repository, a user's, and the crate's `cdylib` built by Cargo otherwise,
the checkout's own sets among them even with `lib/` present
(`lspLibraryForm`, `lspInRepository`, copies of acp's, since one lakefile
cannot import another's definitions). `mise run install` builds the
library from the checkout with the developer's Cargo into
`packages/lsp/lib/` and adds `lsp-api` and `lsp` to a user's config, ahead
of `editor-core`, so the installed app's `:reload` runs no Cargo and its
editor has `diagnostic-show`, `diagnostics-list`, the motions to a
diagnostic and `K`'s hover. The package is opt-in like `lsp-api`: the
default set leaves both out, and the fixture set requires `lsp` after
`lsp-api`. Consumers import `lsp-api` alone, and the
package registers nothing but its service.

Why the stream is parsed in Rust is [rust-library.md](rust-library.md)'s,
"Open questions": typed parsing with `serde_json` and `lsp-types`, and the
filtering below before anything crosses to Lean.

### The session, sans IO, and its threads

LSP has no SDK, so the JSON-RPC loop is the crate's own, and it is a state
machine (`src/session.rs`): it is handed Lean's orders, the server's message
bodies and the child's end, and answers what to write, which of Lean's
requests are ready and which events Lean may see. It holds no thread, no
channel and no clock, so its tests (`src/session/tests.rs`) drive it on the
test's thread. The service (`Lsp`, `src/lib.rs`, acp's `Acp` shape) holds
each session under its one lock, beside the requests by id, the long-poll
`next`, `take`, `cancel` and `flush`. The real connector (`Threads<S>`)
takes the child over through the package runtime and starts two threads a
session, joined at a later start as acp's are ([rust-library.md](rust-library.md),
"Threads"): `lsp-pull`, which hands each `Content-Length` body to the
session and drops standard error, and `lsp-write`, the child's one writer,
which frames each message (`Content-Length: <n>\r\n\r\n<body>`, one
`ChildStreams::write` a message) in the order the session queued them under
the lock. No async runtime and no `futures`.

### Ids, the exchange and the endings

The client numbers its requests 0, 1, 2, …, `initialize` first, so a
hover's number in `Asked` is its JSON-RPC id and `shutdown` takes the next
id after every hover's, as the contract's trace assumes. The outstanding
table (`jsonrpc::Outstanding`) maps an id to what it asks and whether it was
withdrawn; a withdrawn entry stays until its response comes, which is then
dropped, and a response to an id not outstanding is dropped with no event.
A server's request id is kept as the JSON value it came as (a number, or a
string such as Lean's `register_lean_watcher`), and the reply echoes it.

- `start` writes `initialize` and completes `started` once its result is
  read and `initialized` is queued.
- `open`, `change`, `save` and `close` complete `sent` once `lsp-write`
  has written them, so a large `didOpen` is backpressure on the job that
  sent it; a write refused completes refused with the platform's words. A
  save carries no text, though Lean asks `includeText`, since `lsp-api`'s
  carries none.
- `hover` completes `asked` at once.
- `end` writes `shutdown`, then `exit` on its response, and completes once
  `exit` is written; every order after it is refused.

The session's last event says how it ended: after `exit`, `shutDown` when
the server exited 0 and `exited` with its status otherwise; before it, the
child's end as it came (`exited`, `signalled`, `messageTooLong`, a
standard-error line too long or a failed read as `failed`, and a pull
cancelled by the job as `failed "the child was ended by its job"`). A start
or an end still waiting is refused, saying the session ended first.

### Encoding, sync and the client's capabilities

The client offers `general.positionEncodings = ["utf-8", "utf-16"]`. An
answer of `utf-8` is `utf8`; `utf-16`, or none (Lean 4.35's), is `utf16`;
any other, never offered, refuses the start and ends the session as a
protocol error. Sync is `incremental` only when the server says `2`, as a
number or as its options' `change`; otherwise `full`, and an edit sent to a
full session is refused, as the crate keeps no text to convert it. The
other capabilities, pinned by every fixture's `initialize` line
(`src/capabilities.rs`): `textDocument.synchronization` without dynamic
registration and with `didSave`, `publishDiagnostics.versionSupport`,
`hover.contentFormat` markdown then plain text,
`completion.completionItem` with `documentationFormat` markdown then plain
text and `resolveSupport` of `documentation`, and no snippets and no
insert-or-replace edits, so an item's text is plain and its edit one range,
`window.workDoneProgress`,
and `workspace.configuration` and `workspace.workspaceFolders`. Nothing
under `lean`, so Lean's server keeps its incremental and silent diagnostics
off and every `publishDiagnostics` replaces a document's set whole, which
is `lsp-api`'s meaning of a `diagnostics` event.

### The server's requests

Answered in the crate, at once, from the pull, with the minimal valid
reply: `workspace/configuration` an array of `null`, one an item;
`client/registerCapability` and `window/workDoneProgress/create` `null`;
any other request the error `MethodNotFound` (-32601), Lean's
`workspace/inlayHint/refresh` and `workspace/semanticTokens/refresh` among
them. Each is answered once, so none is pending at a crash, and none once
`exit` is on its way. A notification the crate does not use is dropped.

### Filtering before Lean

An event reaches Lean when a `next` takes it, so each rule reaches the
events still queued as well as one arriving (`src/queue.rs`), which keeps
phase 3's withdrawal rule:

- a document's diagnostics replace any of the same document still queued,
  whatever their versions;
- diagnostics of a document not open, and of a URI that is no file's, are
  no event; a close removes its document's queued diagnostics;
- a hover withdraws every live hover of the session, and a close every live
  hover of its document: a hover is live until its answer is handed to
  Lean, so one whose answer is queued and not yet taken is withdrawn too, as
  the protocol's model keeps it. Each gets its `$/cancelRequest`, before the
  new hover or the `didClose`; its queued answer is removed, and its
  response, when it comes, is dropped by its id. A live hover answered with
  an error is an answer with empty contents and no range;
- a completion withdraws every live completion, a resolve every live
  resolve, and a close every live completion and resolve of its document,
  as for hovers; a live one answered with an error is a completion with no
  item, or a resolve with no documentation. Once a `next` hands a
  completion's answer to Lean its items, kept as the JSON they came as, are
  the session's resolvable items, until a later completion's are handed
  over or their document is closed; a resolve sends the item unchanged,
  Lean's `data` with it;
- a completion's items are read from a `CompletionList` or an array of
  items, each documentation a `MarkupContent` or a string, which is plain
  text (`src/convert.rs`);
- a hover's contents are flattened to markdown (a `MarkupContent`'s value,
  a marked string, a language string as a fenced block, an array's items
  joined by a blank line), `null` empty;
- a diagnostic with no severity is an error, and its code is text
  (`src/convert.rs`).

A `next` takes every event its session holds when it is taken. Should the
rules have removed every event that readied it, it answers the session's
state as it stands, so a batch is never empty.

### Progress, and Lean's entry

The session's state is posted only when it changes: `checking` while a
`$/progress` work-done token is open or the language's entry says an open
document's check is in progress, `checked` otherwise, computed after each
notification, open and close once the session has started. The generic
loop asks the language's entry (`src/entry.rs`) about every notification it
does not know; `lean` gets Lean's (`src/lean.rs`), any other language the
generic one, which knows nothing. Lean's reads `$/lean/fileProgress`: a
document is in progress while its `processing` holds an entry of kind 1 (or
none), finished when it is empty or holds only `fatalError` entries, and a
just-opened document is in progress until its first notice, so the first
state after an open is `checking`. So a run of Lean's progress notices gives
`checking` and then `checked`, and no event of its own. No method of Lean's
extension is named outside `src/lean.rs`, which review holds.

### URIs and protocol errors

A document's path becomes `file://` and the path, each byte outside the
unreserved set and `/` percent-encoded; a `file:` URI with an empty or
`localhost` authority reads back as its path, percent-decoded, absolute and
UTF-8, and any other URI as none (`src/uri.rs`, our own code over
`lsp_types::Uri`, `fluent-uri`'s, reached through `lsp-types` alone). A body
that is not JSON-RPC 2.0 ends the session at once as `protocolError`, with
words naming what was wrong: the crate then writes nothing and refuses
every order, and drops what else the child delivers until it ends, so it
never blocks, and posts no second end. A well-formed message whose params
do not read as its method's is dropped.

### The C table and its text

Interface 2 (`src/ffi.rs`, mirrored by the glue's `lsp_table` and
`LSP_INTERFACE`): `start`, `next`, `open`, `change`, `save`, `close`,
`hover`, `complete`, `resolve`, `end`, `take`, `withdraw`, `flush` and
`free`. Completion at point raised it from 1, adding `complete` (request,
session, ticket, path, line, character) and `resolve` (request, session,
ticket, completion, index). A version past the
protocol's `i32`, or a line or character past its `u32`, is refused at the
start of the call. A change's list crosses as text, one change a line
(`whole` with its text, or `edit` with its range's four numbers and its
text), which `Lsp.Codec.changesText` writes and `changes_of` reads. A reply
crosses as one text (`src/reply.rs`): `started`, `sent`, `asked`, `ended`,
`refused`, or a batch, one event a line (`diagnostics`, `hover`,
`completion`, its items as repeated `item.` fields as a diagnostics line
holds its items, `resolved`, `state`, and `stopped`, `lsp-api`'s `ended`
event, named apart so it never reads as the end's reply). A hover's line
names its number `request=`, a completion's and a resolve's their ticket
`ticket=`. The same golden lines are literals in `reply.rs`'s tests
and in `LspTest/Lsp/Codec.lean`. No `lsp-types` type crosses the table or
the events, which the root `deny.toml` holds: `lsp-types`'s one wrapper is
`lsp-service`, and `fluent-uri`'s is `lsp-types`. The crate's own
`deny.toml` allows only its tree, run by `mise run deny`.

### The fixtures

`rust/tests/replay.rs` replays each hand-written transcript
(`rust/tests/fixtures/<name>.jsonl`) through the real service on the
test's thread, over a connector whose writes land in a vector: Lean's
orders, each message the crate must write, compared as JSON whole, the
server's bodies and its exit. The produced replies are compared whole with
`<name>.events`. The fixtures' shapes are `lake serve` 4.35.0's as a local
probe saw them on 2026-11-28, with placeholder values, and no recording is
committed (their README). They cover Lean's open with its progress and its
superseded empty diagnostics (`lean-open`), superseded diagnostics across
two documents (`superseded`), Lean's and the protocol's progress
(`progress`), every kind of server request (`server-requests`), the
exchange's order (`exchange`), a second hover before the first is answered
(`hover`) and after its answer is queued (`hover-queued`), a close
(`close`) and a crash (`crash`). Completion at point added a completion
answered with Lean's items (`completion`), a second completion before the
first is answered (`completion-withdrawn`), a resolve of an item of an
answer taken (`resolve`), and a completion outstanding at its document's
close (`close-completion`), in the shapes the 2026-12-03 probe of `lake
serve` saw: a `CompletionList` whose items hold only a label, a kind and
`data`, and a resolve that adds the detail and markdown documentation.

### The contract and the wiring check

The linked test (`LspTest/Linked.lean`) runs, besides the library's load,
`lsp-api`'s contract on the library (`LspTest/Linked/Lsp/Real/Contract.lean`,
`.contract`), each of its fourteen properties on a scripted server, a POSIX
`sh` script run as `/bin/sh -c` that plays the canonical scenario over
`Content-Length` framing and exits 3 on anything out of order, a wrong reply
to its own requests among it (`LspTest/ScriptedServer.lean`); and the wiring
check on the real `lake serve` (`LspTest/Linked/Lsp/Real/LakeServe.lean`,
`.wiring`): a session job, through `lsp-api`'s wrappers and the package
services the edge builds from lsp's packages, starts the toolchain's own
`lake serve` (`<sysroot>/bin/lake`) on a copy of the fixture project
`packages/lsp/tests/lake-project/` in a temporary directory, since `lake
serve` writes `lake-manifest.json` and `.lake/` into the project it serves,
opens `Main.lean` with one type error, and sees its diagnostics event hold
that error at line 0, then ends the session, `shutDown`. `Lsp/Real.lean`'s
module docs name where such checks go.

## Sessions from Lean, as built (lsp-diagnostics-runner phase 5)

The package `lsp` is the language-session feature, as `acp` is the agents
feature ([agent-hosting.md](agent-hosting.md), "Sessions and the
conversation, as built"): its Lean side follows the buffers, runs one
session per root and language, syncs their documents, converts the
server's positions, restarts a crashed server and publishes each session's
state as data. It is written over the editor API and `lsp-api` alone
(`packages/lsp/Lsp/Session.lean`, with every rule pure in
`Lsp/Session/State.lean`, `Follow.lean` and `Sync.lean`), so it imports
nothing of the crate's binding, `lsp-test` runs it with no Rust, and the
shipped entry is present exactly where an implementation of the service
is. `lsp` stays opt-in. `lsp-api` gains only its arguments codec
(`LspApi/Arguments.lean`: an event, a batch, a started session, a stop and
a list of notices as a job's `Argument`s) and its fixture support
(`LspApiTest/FixtureSupport.lean`, the fake over the canonical script); it
registers nothing.

### Which server, and which buffers

Lean's server is the package's registration at `LspApi.Server`
(`Lsp/Lean.lean`, `Lsp.leanServer`): `lake serve`, rooted at the nearest
directory holding `lakefile.toml` or `lakefile.lean`. `lake` is looked up
on the child's `PATH`, so elan's proxy runs the toolchain the project
pins. Config replaces it with a `lean` entry of its own and adds a
language with an entry of a new name, since the latest registration wins.

The loop's core hook `Editor.Reconciler` (`lean/Editor/Reconciler.lean`;
[extension-points.md](extension-points.md), "A hook, or a choice") tells
the package after each publish what is shown, edited and gone: no other
point does, `FilesApi.Opened` fires before a buffer is shown and for
buffers a restore never shows, and polling from a job would publish a scene
many times a second while idle. The package's reconciler, `lsp`, returns
at once when nothing is followed and no shown buffer has a language with a
server. Otherwise it plans the publish:

- a buffer is followed once it is shown, has a file and a language, and a
  server is registered for its language; it is then synced while it is
  open, shown or not;
- its root is found off the editor thread, by the job `lsp-root` (keyed by
  the buffer), as the first of the root rule's candidates holding a marker,
  nearest first (`Process.firstStamped`); its answer attaches the buffer to
  the session of that root and language, making the session if there is
  none, and an answer for a buffer gone, or whose path or language changed
  since, is dropped;
- a file under no root is remembered as unrooted, so it is not asked again
  at each publish, and gets no session;
- a buffer closed, or whose path or language changed, closes its document;
  the last two are then found again.

What is followed lives in an unscoped store, `lsp-sessions`
(`Lsp/Session/Store.lean`), as `acp`'s conversations do: it survives a
reload of config, not a restart, after which the shown buffers are followed
again.

### A session is a job run, and a restart a new run

One session per (root, language) is one run of the job `lsp-session`,
registered over `LspApi.Server` and keyed `lsp-session <language> <root>`:
it chooses the server, starts it (`LspApi.Job.start`), posts `lsp-started`
with the run and what the service answered, then loops on `next`, posting
each batch once (`lsp-events`) and sleeping `batchPause`, 50 ms on the job
clock, as `acp`'s session does; it ends with the command that takes in how
the run ended: the batch's `ended`, a refusal of the start, or a refusal of
`next`, read as `failed`. Its end ends its child
([concurrency.md](concurrency.md), "A long-lived job owns a handed-over
child"), and every post and command names its run, so one of an older run
is ignored. A restart is a new job of the same key, started by that
command, or by `lsp-restart`: the old job has ended, so its child has too,
whatever the crash was, phase 4's `protocolError` among them.

Notices go out from one job at a time, `lsp-send`, as `acp`'s audit log is
written: it hands the session the orders it was given in order, each
notice or the session's end, and finishes with the command that drops what
it sent and hands what was queued since to a new `lsp-send`. So versions
reach the service in order, and a close always goes before the end. It is
not keyed, since a key would cancel a send in flight. A refusal, as of a
session that has ended, drops the run's queue: the restart opens every
document again.

- **Start.** The first buffer attached makes the session and starts its
  job; a buffer attached before `lsp-started` waits, and `lsp-started`
  opens each at version 1 with its text then, a snapshot taken of it. A
  buffer attached later to a started session is opened there.
- **Last close.** In a started session the queue gets the document's close,
  then the end, and the session is ending; the `ended .shutDown` that
  follows drops the record. A buffer attached while ending waits, and a
  fresh run starts for it once the end is seen, its crash count 0. Before
  the session started, the last close cancels its job, which ends its
  child, and drops the record.
- **Restarts.** Every end but `shutDown` is a crash, and so is a refusal of
  the service at start; a refusal of the child (the program not found, or
  not allowed) stops the session at once, since running it again cannot
  help. The count is of crashes in a row, and a `checked` progress sets it
  to 0. A crash that leaves it under three starts a new run; the third
  stops the session, `stopped`, and the echo area says `lsp: the
  <language> server for <root> stopped: <why>` once. So a server runs at
  most three times in a row without reaching `checked`: the phase's "at
  most 3 times in a row" read with the first run counted. A stopped
  session stays stopped until `lsp-restart`: it keeps its documents, sends nothing and never
  says why again; a newly shown buffer of its root and language joins it as
  stopped, and closing its last buffer drops it, so a later show starts
  afresh.
- **By hand.** `lsp-restart` (an ex name too) restarts the focused
  buffer's session whatever its state: a new run of its job, its crash
  count 0, started under the session's key, which cancels the run in
  progress, so its child ends with it, and every post and command of the
  old run is ignored by its run; every document is opened again at version
  1 when the new run starts. A stopped session leaves `stopped` this way,
  and its diagnostics stay until the new run reports. A buffer that no
  session follows (no server, no root, or its root still being found)
  gets `lsp-restart: no language server for this buffer`. Otherwise the
  echo area says `lsp-restart: restarting the <language> server for
  <root>`.
- **Quit.** Nothing is sent: the host cancels every job when its loop
  ends, so each session's child ends, with no `shutdown` and no `exit`.
  The quit rule (`EditorState.leaves`) waits only for saves, and making it
  wait for package work is a core change to the quit rule out of
  proportion here (rdm task `lsp-shutdown-at-quit`).

### Document sync from the edit log

Each document keeps the last version it was sent and each version sent and
not yet passed by a report, with its revision and a snapshot of the text
then, at most 32: past that the oldest is released, and a report of a
version no longer kept is dropped. At each publish, a started session's
opened document whose buffer's text moved past its last version's revision
gets one change at the next version, so one step of edits gives exactly one
version more:

- **incremental**: the patch since the last revision (`TextId.changesSince`),
  each edit an edit of its old span, its points, which count bytes,
  converted to the session's encoding over the rows of the last version's
  snapshot, with the new span's text; the edits last first, since the
  protocol applies a list of changes in sequence and the patch's edits do
  not overlap, so each range read in the old text stays valid. A refused
  patch, as a forgotten log is, sends the whole text instead;
- **full**: the whole text.

A save (`FilesApi.Saved`, the package's value `lsp`) first syncs the
document, then queues its save. The close comes from the reconciler when
the buffer is gone, not from `BuffersApi.Closing`, so every way a buffer
leaves is covered.

### Positions, and the diagnostics kept

A server's position is converted against the snapshot of the revision it
was reported against (`Lsp/Positions.lean`): the line's row read, its
character converted to a byte column by the core's pure `Editor.Text.Columns`,
which clamps as the protocol says, and the point's offset asked in bytes. A
UTF-8 position needs only its line's own bytes; a line past the last row is
the text's end ([text-and-display.md](text-and-display.md), "Positions").
A diagnostics event is converted against the snapshot of its version, or
the last sent when the server gave none, and kept as the buffer's value
`lsp-diagnostics` (`Lsp/Reported.lean`): the revision its byte offsets are
in and each item's span, severity, message, source and code, replacing the
last whole. The versions older than the one reported are released then.
Phase 6 builds its store on it and carries it to the revision shown
("Diagnostics shown, as built", below). Hover events are handed to the
hover's side ("The type under the cursor, as built", below).

### The state, published as data

A session's state is `lsp-api`'s fold over its run's events, `starting`
again at each run, or `stopped` once stopped for good. Whenever it changes,
and when a buffer joins, each of the session's buffers gets the value
`lsp-session` (`Lsp/Session/Locals.lean`): its language, its root, the
state's word and, once stopped, why. Phase 6's mode-line segment
`language-server` reads it from the buffer's locals, as version control's
review segment does ("Diagnostics shown, as built", below). The ex command
`lsp-sessions` says every session in the echo area,
`lsp-sessions: <language> <root> <state> (<n> buffer[s])`; the second ex
command, `lsp-restart`, restarts the focused buffer's session ("By hand",
above).

### Where it is pinned

The pure rules by `lsp-test` (`LspTest/Lsp/…`), `lsp-restart`'s new run
among them (`LspTest.sessionStateChecks`), the core's hook and columns
by `model-test` (`ModelTest.reconcilerChecks`, `ModelTest.textColumnsChecks`);
the sessions on the stepped host over `lsp-api`'s fake and the process fake,
`lsp-restart` among them,
by the linked test's plain group (`LspTest/Linked/Lsp/Session.lean`, over
`LspTest/Linked/Support/Stage.lean`); and the language-to-server table read
from config by the fixture `packages/lsp/tests/headless/server-table/`,
whose config registers `taplo lsp stdio` for TOML, run stepped by the
fixture set's harness over `lsp-api`'s and `lsp`'s fixture supports.

## Diagnostics shown, as built (lsp-diagnostics-runner phase 6)

A session's diagnostics are drawn where they are: an underline in a face
of their severity, one gutter mark a row, the one under the cursor in the
echo area, all of them at the cursor in a float on demand, and the
buffer's counts and session state in the mode line. Boards 1 and 2 of the
sketch (https://claude.ai/artifact/HdvsHL6XdQpZzgYvi7jQBD) show the look;
the message in the echo area is its option C, as Emacs's flymake shows it.
No Rust changed: the underline styles `curly` and `dotted` already crossed
the FFI.

### The store, and the layer drawn from it

The per-buffer store is phase 5's `lsp-diagnostics`, keyed by the revision
the server reported against and replaced whole by each publish; no second
copy of the messages is kept. In the same command as the store, the
session sets the buffer's **layer** of owner `lsp`
(`Lsp.Diagnostics.owner`, at priority 10, `Lsp.Diagnostics.priority`):
spans and gutter marks at the reported revision, which the core carries to
each view's revision through the edit log
([text-and-display.md](text-and-display.md), "Decorations", as built). So
after an edit the underline and the mark stay on their text until the
server's next publish replaces them, and a forgotten log draws none until
then. A reconciler's change would show only at the next scene, which after
an edit may not come until the next key, so the carry is the core's, at
the scene. The layer is set at a document's first report, even an empty
one (Lean's first is empty), and taken away when the buffer leaves its
session, when the store is cleared; so the text does not move sideways as
diagnostics come and go. A stopped or restarting session's diagnostics
stay until a publish replaces them or the buffer leaves its session; the
mode line's `stopped` says they are old.

The echo, `diagnostic-show` and phase 7's motions ("Getting to diagnostics,
as built") carry the store's items
to the buffer's revision themselves (`Lsp.Diagnostics.carried`, over
`TextId.changesSince`), by the core's rule (`Layer.carryRange`), so they
and the layer agree. An item whose bytes were all deleted is dropped, and
a refused patch leaves none.

### Faces, a line, and its mark

- **Faces, not colours.** `diagnostic-error` is a curly red underline,
  `diagnostic-warning` a curly orange one, `diagnostic-info` a dotted green
  one and `diagnostic-hint` a dotted faint one, the compile mode's colours
  by severity. Each sets its underline alone: a Lean error's range often
  covers a whole term or `by` block, and a foreground would replace the
  syntax colours under it. Every shipped theme gets them through the shared
  mapping.
- **The marks' faces.** A mark in an underline-only face would be an
  underlined letter in the gutter's ink, so the gutter's letters, the mode
  line's counts and the float's headers are drawn in three faces of their
  own, `diagnostic-mark.error`, `.warning` and `.info`, bold in red, orange
  and green; a hint's header takes information's. "In its most severe
  diagnostic's face" is read as that severity's mark face.
- **A diagnostic's line** is the row of its start, as Neovim's sign line
  and flymake's fringe line: a multi-line error marks only its first row,
  while its underline covers all of it. The gutter, the echo's fallback
  and `diagnostic-show`'s use this rule (`Editor.Layer.rowOf`,
  `Echo.onRow`): a row holds the offsets from its start up to the next
  row's, and the last row those up to the end of the text, so an empty
  item at the end of a text with no trailing newline is on its last row.
- **The layer** (`Lsp.Diagnostics.layerOf`, of each item placed against the
  reported snapshot, `Shown.layerFor`): every item's span, ordered hint,
  information, warning, error, so a more severe span is drawn over a less
  severe one; and one mark for each row holding the start of an item that
  is not a hint, its row's most severe item's letter, `E`, `W` or `i`, in
  that severity's mark face, from the row's first start to the furthest
  stop of its items, cut at the row's end. A row of hints alone has no
  mark: a hint is drawn by its dotted underline alone. The marks are listed
  errors first, so of two rows joined the `E` is kept.
- **Empty ranges.** An item whose range is empty (a parse error at the end
  of input) has no underline, since an empty decoration is not drawn; it
  still has its mark, is at the cursor when the cursor is at its offset,
  and is counted.
- **The gutter is shared** with version control by a fixed priority, a
  constant of each owner the core compares: a diagnostic's mark wins its
  row, and a version-control mark over rows 1 to 4 with an `E` on row 2 is
  drawn on rows 1 and 3 to 4 ([version-control.md](version-control.md),
  "Gutter marks").

### The echo area

A hook the core runs before the scene (`Editor.BeforeScene`,
[extension-points.md](extension-points.md), "A hook, or a choice") carries
the echo out, so it is in the scene of the step that moved the cursor;
`lsp` registers one value, `lsp` (`Lsp.Diagnostics.Shown.settle`), which
returns at once when the focused buffer has no report, no float is open and
the echo keeps nothing.

- **Which diagnostic** (`Echo.atCursor`), of the items carried to the
  buffer's revision: those whose range holds the cursor (`start ≤ c <
  stop`, or `c = start` for an empty one), else those whose start is on the
  cursor's row; the most severe, then the first reported.
- **What text** (`Echo.text`): `<severity>: <first line>`, the severity's
  word `error`, `warning`, `information` or `hint`, and ` (+N lines)` for a
  message of `N` more lines, ` (+1 line)` for one, trailing empty lines not
  counted. So a four-line message shows `(+3 lines)`.
- **When** (`Echo.decide`, over what the unscoped store `lsp-echo` keeps:
  the text lsp put there, the cursor last seen and the text last wanted). A
  step moved when the focused window's cursor (its view, buffer, offset and
  revision) is not the one seen, or the text wanted is not the one last
  wanted, so a new publish under a still cursor counts. A message the
  step's command put in the echo area wins: it is kept, the cursor is seen,
  and the diagnostic is shown after the next move. Otherwise a move shows
  the wanted text, or clears lsp's own text when none is wanted, and no one
  else's. A step that moved nothing changes nothing, so a clear that did
  not move the cursor is not undone. While a prompt is open nothing
  changes.

### `diagnostic-show` and its float

`diagnostic-show` (`SPC c d` in the default config, `config/default/Config/Leader.lean`)
floats every diagnostic at the cursor in full: those that hold it, else
every one on its row, the most severe first (`Show.atCursorAll`). Each is a
header line, its severity's word in its mark face, then every line of its
message verbatim, a blank line between two (`Show.floatText`). With none
the echo says `diagnostic-show: no diagnostic here`; without `lsp`, which
is opt-in, the key says `diagnostic-show: no such command`.

The float (`Lsp/Float.lean`, which the hover opens with a hover's text,
"The type under the cursor, as built") is the read-only buffer `*lsp-float*`, opened beside the cursor's
offset (`Floating.At.position`), transient and unfocused, so the focus stays
in the source window. It is 60 percent wide and tall enough for its lines
and a row more, 5 to 50 percent of the tiled area (`Float.share`); it cannot
scroll while unfocused, so a long line that wraps may cut its last rows.
What was opened is kept in the unscoped store `lsp-float`, and the source
buffer gets the minor mode `lsp-float`. It closes when the source window's
cursor moves, its text changes or the window shows another buffer
(`Float.stale`, checked by the value before the scene), when its view is
gone (the core closed it for its focus or its anchor), on `q` (the mode's
`quit` role) and on `Esc` (`lsp` binds `<Escape>` in normal state to
`lsp-float-close`, Doom's `doom/escape`, which closes popups; with no float
open it does what any invocation does, clearing the echo area). Closing
closes the view, removes the buffer and the mode, and drops what was kept.

### The mode line

Two segments, contributed as data (`Lsp/Diagnostics/Segments.lean`) and
named by the core's default order after the pending keys
([packages/mode-line/README.md](../../packages/mode-line/README.md)):

- **`diagnostics`**: in a buffer with a report, `E <n>`, `W <n>` and
  `i <n>`, the errors, warnings and information as reported, each in its
  mark face, shown at 0 so the row keeps its shape. Hints are not counted.
- **`language-server`**: in a buffer with a session, `<language> <state>`
  (`lean checking`) in `mode-line.secondary`, the state `starting`,
  `checking`, `checked` or `stopped`. A stopped session's reason is said in
  the echo area (phase 5), not here.

Without `lsp` both are left out of the default order, and nothing is said.

### Out of scope

Navigation and the diagnostics list (phase 7, "Getting to diagnostics, as
built") and hover (phase 8, "The type under the cursor, as built", which
reuses `Lsp.Float`); diagnostics in excerpt and review buffers, since an
excerpt buffer's sources' spans do not include their layers; related
information, tags and code actions; a message's markdown; and a float that
can be focused and scrolled.

### Where it is pinned

The pure rules by `lsp-test` (`LspTest/Lsp/Diagnostics.lean`,
`Diagnostics/Echo.lean`, `Show.lean`, `Segments.lean`,
`LspTest/Lsp/Float.lean`, and what the setup registers,
`LspTest/Lsp/Session.lean`); the core's layers and hook by `model-test`
(`ModelTest.layerChecks`, `ModelTest.beforeSceneChecks`); the faces by
`ModelTest.faceVocabularyChecks` and `ShippedThemesTest.shippedThemesChecks`;
the criteria on the stepped host over `lsp-api`'s fake by the linked test's
plain group `LspTest/Linked/Lsp/Diagnostics.lean`; an `#eval`'s value as
information on its line, drawn as `diagnostic-info` with an `i`, by the
wiring check on the real `lake serve` (`LspTest/Linked/Lsp/Real/LakeServe.lean`,
over `tests/lake-project/Eval.lean`); and `SPC c d` by
`ConfigTest.defaultConfigChecks`.

## Getting to diagnostics, as built (lsp-diagnostics-runner phase 7)

With several files open, or errors off screen, the diagnostics shown
(phase 6) need a way to get to them: four motions, `]d`, `[d`, `]e` and
`[e`, and a list, `:diagnostics`. Board 4 of the sketch
(https://claude.ai/artifact/HdvsHL6XdQpZzgYvi7jQBD) shows the list. No
Rust changed.

### The motions, contributed from `setup`

`lsp` contributes its motions as data, as it contributes a reconciler:
the core's vocabulary motion type, `Editor.Vocabulary.Motion`, is an
extension point, a choice by name, and a `setup` binds keys to a motion of
its own with `bindMotion` ([keymaps-and-modes.md](keymaps-and-modes.md),
"Vocabulary", "Registering a motion from `setup`, as built"). So `lsp`
imports nothing of evil, and the scheme composes them: under the Vim
scheme `] d` holds where typing is not text, takes a count (`3]d`), is a
waiting operator's target (`d]d`, `c]e`), moves in the visual states, and
`.` repeats it. Evil's move and operate commands read the point when they
run, so the motions hold from the next key after a reload.

`Lsp.setup` registers `diagnostic-next`, `diagnostic-previous`,
`diagnostic-next-error` and `diagnostic-previous-error`
(`packages/lsp/Lsp/Diagnostics/Motions.lean`) and binds `] d`, `[ d`,
`] e` and `[ e` to them, described `Next diagnostic`, `Previous
diagnostic`, `Next error` and `Previous error`, in no states. `]` and `[`
begin no binding of evil's tables, and `i ]`, `a ]` are text objects after
`i` and `a`, which the active keymaps do not begin, so nothing is
shadowed. Each motion is **exclusive and a jump**: in Vim a mapping that
moves the cursor in operator-pending mode is a charwise exclusive motion,
and Neovim's `]d` is in the jump list. The motion records nothing itself:
evil's move records the jump when it did not fail, and gives back the
previous-context mark when the cursor ends where it started
(`Jumps.checkPrevious`).

### Where a motion goes

Each target reads the buffer's report carried to now (`Shown.reportOf`,
`carriedNow`) and the rule its caller rests the cursor by
(`Vocabulary.From.rest`), and decides by pure rules
(`packages/lsp/Lsp/Diagnostics/Navigate.lean`):

- **The stops** are the starts of the items kept, every severity for `d`
  and errors alone for `e`, each landed where a cursor on it rests by that
  rule (`Vocabulary.rested`, the rule evil rests a cursor by, which is the
  core's: [keymaps-and-modes.md](keymaps-and-modes.md), "Where a cursor
  rests"), sorted by where they rest and each place once, with the least
  start there: the order is by start whatever the report's, and two
  diagnostics starting at one offset, or resting on one cell, are one
  stop.
- **Next** is the first stop resting strictly after the cursor, else the
  first, wrapped; **previous** the last resting strictly before it, else
  the last, wrapped. So on a start `]d` goes to the next one; inside a
  diagnostic `]d` goes to the next start and `[d` to its own, as Neovim's
  `goto_prev` does; and on the only diagnostic's start `]d` wraps to it.
- **A count** takes that many steps, each from the last, wrapped if any
  wrapped (`stepBy`): `3]d` is three stops on, and a count past the end
  wraps, as Neovim's `vim.diagnostic.jump { count }` does.
- **Nothing to go to** (no report, no items, or no error for `]e`): the
  motion fails where it is and says `diagnostic-next: no diagnostics` (or
  `no errors`), under its name; nothing moves, and a waiting operator is
  cancelled.
- **Landing.** In normal state a diagnostic that starts on the line break
  of a row with content, or at the text's end, is landed on the cell the
  cursor rests on: the one before the line break, or the text's last cell
  (the empty last line of a text ending in two line feeds). The cursor is
  compared with where it rests on each stop, not with the stop's start,
  so the next `]d` from that cell goes on, or wraps when it is the only
  one, and a parse error at the end of input is reachable. Neovim compares
  a diagnostic's column clamped to its line the same way. An operator is
  handed the stop's start (`taken`), so `d]d` takes up to the real start,
  the line break included. Under an exclusive cursor (insert state, the
  stepped stage's `test-move`) every start is where it rests.

### The wrap message

A motion that went past an end hands back `diagnostics hit BOTTOM,
continuing at TOP` or `diagnostics hit TOP, continuing at BOTTOM` (`errors`
for `]e` and `[e`), Vim's search wording with what was searched, as
`To.said`; evil's move says it. To the echo (phase 6, `Echo.decide`) it is
the command's own message, so it holds for that step, and the landed
diagnostic is echoed from the next move. A step that does not wrap says
nothing, so the echo shows the diagnostic landed on in the same scene.

### `:diagnostics` and its buffer

`diagnostics-list` (the ex name `diagnostics`, `SPC c x` in the default
config) lists into one generated, read-only `*diagnostics*` buffer of the
major mode `diagnostics-list` (`packages/lsp/Lsp/Diagnostics/Listing.lean`
for the rules, `Listed.lean` for the buffer):

- **The scope.** From a buffer with a workspace, every open buffer with a
  report whose workspace is that one; from one with none, every open
  buffer with a report; from `*diagnostics*` itself, its own scope.
- **Groups**, one a buffer, ordered by the header's path: the path
  relative to the scope's root when under it, else whole, then ` · <n>
  diagnostic(s)`; a blank line between groups.
- **Entries**, each carried to now and ordered by line, then column, then
  most severe first, then as reported: two spaces, the severity word
  padded to `information`'s width in its mark face, `<line>:<col>` (both
  from 1, the column in characters), and the message's first line. Hints
  are listed. With nothing to list the text is `no diagnostics`.
- **The buffer** is found by the number kept in the unscoped store
  `lsp-diagnostics-list` (version 1, with its scope and where each entry
  is), never by its name, and shown where the display rules say for the
  opener `diagnostics-list`, else docked at the bottom edge, focused, as
  Vim's `:copen`.
- **RET** (the mode's `activate`, `diagnostics-visit`) visits the entry's
  file at its line and column through `files-api`, recording a jump, in
  the window compile's rule chooses: the asking one unless it shows the
  list, then the first other that is not the minibuffer's, else a split.
  Followable spans (rdm:phase/rich-text-display/phase-3-followable-spans)
  have not landed here, so it uses the compile mode's location mechanism.
  On a row with no entry, a header or a blank, it says `diagnostics-visit:
  no diagnostic on this line`; run from another buffer, `diagnostics-visit:
  <name> is not the diagnostics buffer`; with no files implementation,
  `diagnostics-visit: no files implementation`. Each moves nothing. The
  mode's `refresh` is `diagnostics-list`.
- **Regeneration.** Each report regenerates an open list in its own
  command (`Listed.regenerate`, at the end of `reportDiagnostics`), and so
  does the reconciler once a buffer left its session: the text, the spans
  and where the entries are, with the kept scope, each view keeping its
  row; nothing is shown and the focus is not moved.

### Where it is pinned

The pure rules by `lsp-test`: `LspTest.navigateChecks` (the stops, next,
previous, the count, the wrap, where a start rests under each rule and
what is said), `LspTest.motionsChecks` (`diagnostic-next` run on a buffer
under normal state's rule: the cursor to the cell a line-break or end
start rests on, an operator up to the start),
`LspTest.listingChecks` (the groups, entries, scope and what is kept) and
`LspTest.setupChecks` (the four motions at the point, exclusive jumps, the
four motion bindings, `diagnostics-list`, its ex name, `diagnostics-visit`
and the mode's roles). The extension point and the binding by
`model-test` (`ModelTest.vocabularyChecks`, `setupChecks`,
`registryChecks`, `schemeChecks`) and what evil makes of a contributed
motion by `evil-test` (`EvilTest.vimGrammarChecks`,
`EvilTest.evilContributedChecks`). The criteria on the stepped host over
`lsp-api`'s fake by the linked test's plain group
`LspTest/Linked/Lsp/Navigation.lean`
(`LspTest.Linked.diagnosticsNavigationChecks`), where the stage, which has
no evil, runs a motion from the store with `test-move` in place of evil's
move, and with `test-move-normal` as evil's normal state rests a cursor
(two presses past a diagnostic on a line break); the checks there also
cover RET's three refusals and the list regenerated once a buffer leaves
its session. No single check types `]d` under the Vim scheme with lsp's own
motion, since lsp's tests cannot load evil and evil's cannot load lsp: the
criterion is shown in the three pieces that meet at the point and the
binding. `SPC c x` by `ConfigTest.defaultConfigChecks`.

## The type under the cursor, as built (lsp-diagnostics-runner phase 8)

`K` in normal state asks the language server what is at the cursor
(`textDocument/hover`) and floats its answer beside the cursor, in the
float phase 6 built. It is Vim's keyword lookup, as in Neovim's LSP
defaults and Doom's `K`. The phase adds no Rust and no interface change:
the request, its `Asked` number, the answer event, the withdrawal of
earlier hovers and the flattening of `MarkupContent` and `MarkedString` to
markdown were already built ("The port and its requests", "Which requests
are withdrawn, and when an event reaches Lean", and the crate's `convert.rs`).
The answer's range and the encoding its event carries are not used: the
float is anchored at the cursor, and no position of the answer is read.

### The request, after a sync

`lsp-hover` (`Lsp/Session.lean`, `hoverCommand`) takes the focused
window's buffer and the head of its primary range.

- With no session following the buffer it says `lsp-hover: no language
  server for this buffer`; before the session started, `lsp-hover: the
  <language> server is <state>`, the state as the mode line shows it.
- Otherwise it syncs the document first (`changeDocument`), as a save does,
  then reads the cursor's position against the snapshot of the version just
  sent, which is at the buffer's revision, in the session's encoding
  (`Positions.positionOf`). A document not opened yet says `lsp-hover: the
  <language> server has not opened this buffer yet`, and a position the
  text port refuses `lsp-hover: refused: <words>`.
- It keeps the hover pending with a fresh ticket and queues the order
  `hover <ticket> <path> <line> <character>` (`Order.hover`,
  `Lsp/Session/State.lean`), which the store `lsp-sessions` carries through
  the same codec as every order. `lsp-send` asks it in turn
  (`LspApi.Job.hover`), so the server has the `didChange` of every edit
  before it and the position is in the version the server holds; a job of
  its own could overtake a change in flight. Its end hands each ticket back
  with the hover's number (`sentCommand`).

`lsp` binds `K` in normal state to `lsp-hover` in its setup. `lsp` is
opt-in, so without it `K` stays unbound in normal state.

### The stale rule

The protocol's request cannot carry the buffer's revision, so lsp keeps it
(`Lsp/Hover.lean`): the unscoped store `lsp-hover` holds the next ticket and
the hover pending, with its session's key and run, the window's view, the
buffer, the cursor's offset and the revision then. Each `K` replaces it.

`lsp-send`'s end, which tells the number, and `lsp-events`, which brings the
answer, are two jobs' commands, and either may be delivered first:

- **The number** (`Pending.asked`): one of another ticket changes nothing.
  Otherwise it is kept, an early answer of that number is taken, and the
  other early answers are dropped.
- **The answer** (`Pending.answered`): one of another session's key or run
  changes nothing. Once the number is known, the answer of that number is
  taken and any other dropped, a withdrawn hover's; before it, the answer
  is kept early, at most the last four.

A matched answer (`verdict`) is dropped, saying nothing even when empty,
when its window no longer shows the same buffer, cursor and revision: the
cursor moved, the text changed, the window shows another buffer or is gone.
Otherwise an empty float text says `lsp-hover: no information`, and any
other is floated (`Lsp/Hover/Shown.lean`, `Float.open`). The pending hover
is cleared in every case. Both commands are delivered, so the loop does not
clear the echo, and phase 6's echo keeps a message that is not its own
until the next move.

### The float's text

The answer's markdown with its code fences drawn in the code face and the
rest as written, by the core's rule (`Editor.Markdown.Fenced.floatText`,
`lean/Editor/Markdown/Fenced.lean`), which a session at point's
documentation float shares (completion-at-cursor phase 5), so the two
floats render a server's markdown alike:

- **Fences** are CommonMark's: up to three spaces, then at least three
  backticks or tildes and an info string, which is ignored; closed by up
  to three spaces and at least as many of the same character, alone. An
  unclosed fence runs to the end.
- **Lines.** The fence lines are dropped. Each line inside is kept and
  spanned in `text.code-block` from its start to before its line break, in
  bytes; an empty line has no span. Everything else is kept as written,
  `***` and `**` included. Blank lines at the start and the end are
  dropped; a text that is then empty is the empty answer.

Lean's hover is a fenced signature, a `***` rule, the docstring and the
module it is imported from, so the float shows the signature in the code
face and the rest as written. `text.code-block` is the core's face for a
code block, in the monospace family over a raised background, which
rendered markdown draws fences in too, so the two agree when the hover
float takes up rendered markdown. That waits: rendered markdown needs a
parse of the syntax tree port and a rich-text write the float does not
make.

### The float and what closes it

Phase 6's float, unchanged ("`diagnostic-show` and its float"): opening it
closes any float already open, so `K` replaces a `diagnostic-show` float
and a second `K` re-asks. It closes on the next cursor move, an edit, `q`
and `Esc`.

### Out of scope

Rendered markdown in the hover float; the answer's range; a focusable,
scrollable hover float, as Neovim's second `K` gives; hover in excerpt and
review buffers; `textDocument/signatureHelp` and go-to-definition.

### Where it is pinned

The pure rules by `lsp-test`: `LspTest.hoverChecks` (the float's text, the
two delivery orders, the early answers' bound, the verdict and the store),
`LspTest.sessionStateChecks` and `LspTest.storeChecks` (the order `hover`
written and read back), and `LspTest.setupChecks` (`lsp-hover` and `K` in
normal state). The criteria on the stepped host over `lsp-api`'s fake by
the linked test's plain group `LspTest/Linked/Lsp/Hover.lean`
(`LspTest.Linked.hoverShownChecks`): `K` floats a Lean-shaped answer with
its signature in `text.code-block` beside the cursor, asked at the
cursor's UTF-16 position; an empty answer says `no information`; a move, an
edit and the quit role close the float; and an answer after a move opens
nothing. The real server by the wiring check on `lake serve`
(`LspTest/Linked/Lsp/Real/LakeServe.lean`, over
`tests/lake-project/Hover.lean`), end to end: a host stepped on the check's
thread over the same stage, whose jobs run on the real file service,
timers, process service and lsp's library (`withLakeHost`), opens the
file, waits for its session to be checked, presses `K` on `Array.foldl`,
and the float opens beside the cursor holding its signature, in
`text.code-block`.

## Completions at point, as built (completion-at-cursor phase 4)

The language server answers completion at point: in a buffer a started
session follows, `foldl` after `Array.fo` is listed from the server with
its kind, its type and, once chosen, its documentation. The request, its
answer and the resolve cross `lsp-api` as data ("The port and its
requests"); the core's completion answers them on the editor thread
([keymaps-and-modes.md](keymaps-and-modes.md), "Completion at point").

### The at-point source and its region

`lsp` defines the at-point source `lsp` (`Lsp/Completion/Listed.lean`,
`atPoint`), triggered by `.`, and has the mode `code`, every buffer with a
language's major mode, ask it before the global `words`. It answers none
unless a started session follows the buffer and has opened its document;
otherwise its region is the identifier before the cursor
(`LspApi.Completion.identifierBytes`: letters, digits, `_`, `'`, `!`, `?`
and every non-ASCII character that is not whitespace, never a `.`), so
after `Array.fo` it is `fo` and after `Array.` the empty region at the
cursor, completed from the completion source `lsp`, of the category `lsp`.
It reads nothing but the store `lsp-sessions` and the buffer's text, and
is held to the at-point sources' contract.

### The ask, on the editor thread

The source `lsp` answers later, from the job `lsp-complete`
(`Completion.handing`, `Editor/Completion/Later.lean`), registered with
`workJob`: the job only hands its order to the editor thread, where
`hand` (`Lsp/Session.lean`) runs. With the session at point still open in
the order's view and its source at the order's generation, it syncs the
buffer's document (`changeDocument`), reads the cursor's position and the
session's region, from the start the session holds up to the cursor,
against the snapshot just sent, in the session's encoding, keeps the ask
with a fresh ticket in the unscoped store `lsp-completion`, version 1
(`Lsp/Completion.lean`, `Asked`), and queues the order `complete <ticket>
<path> <line> <character>` (`Order.complete`), so `lsp-send` asks it after
every change before it, as a hover is. The region is the session's, never
worked out again from the text: a re-ask after a character no identifier
holds was typed into it (`-`, say, while a candidate still matches) asks
over the region the session holds, and the verdict below reads the same
region (`Completion.Listed.now?`). With no started session holding the
document, or a position the text port refuses, the source is answered with
nothing; so is a completion still asked when its send is refused or its
session ends (`Completion.Listed.unanswered`). A new ask replaces the one
kept: the service withdraws the earlier request anyway.

### What an answer comes to

`lsp-events` hands each completion event of the ticket kept to
`Completion.Listed.answered`; one of another ticket, session key or run is
dropped. The verdict (`Completion.verdict`) lists it only while the session
at point it was asked for is open in the same view on the same buffer, its
region starts where it did, and the cursor is at the region's end, so text
typed into the region keeps it and the core matches the answer against
what is typed; a cursor moved inside the region, an edit before it, or
another buffer drops it, and the source is answered with nothing.

A listed answer's items become candidates (`LspApi.Completion.Item.candidate`),
each with its label when it differs from its text, its kind's word
(`Kind.word`, the protocol's 25 kinds, lowercase and hyphenated), its
detail as its annotation and its documentation, markdown or plain
(`Candidate.documentation`). An item replaces its edit's range, or the
identifier before the cursor when it has none (`Item.replaces`), and its
candidate's text is what the region must hold: the item's text, the
region's text up to a range that starts inside it then the item's text, or
the item's text less what a range that starts before the region replaces
there. A range that spans lines or ends elsewhere than the cursor gives no
candidate. The candidates are added to the session at point, and the source
is answered (`sourceAnswered`) with the answer's incomplete flag: the source
is asked again with no pause (`Reask.whileIncomplete 0`) as the text
changes while the last answer was incomplete, and never after a complete
one. The answer kept (`Delivered`) holds the item each candidate came from.

### The resolve

Lean's server sends an item's detail and documentation only in its answer
to `completionItem/resolve`. After each publish the reconciler
(`resolveChosen`) looks at the session at point's chosen candidate: when
lsp listed it, it has no documentation, it was not resolved before and no
resolve is pending, it syncs nothing and queues the order `resolve
<ticket> <completion> <item>` (`Delivered.toResolve`), the item that
candidate came from. The resolved event of that ticket documents the
candidate in the answer and in the listing, keeping the choice
(`documentCandidate`, by the source's index and generation and the
candidate's position, so a stale one changes nothing). A candidate is
resolved at most once. The documentation, a listed one or a resolved one,
is shown in a float beside the session's list (completion-at-cursor phase
5, [keymaps-and-modes.md](keymaps-and-modes.md), "Completion at point"),
rendered by the rule hover's float uses ("The float's text"); a resolved
one is drawn at the publish after its event.

### Out of scope

Snippets and insert-or-replace edits (the client offers neither); an item's
additional edits and commands; the detail a resolve adds, which is not
carried; signature help; a resolve of anything but documentation.

### Where it is pinned

The mapping by `lsp-api`'s `LspApiTest.completionChecks` (every kind has a
word, an edit range is the region it replaces, no edit range means the
identifier before the cursor, counted in the session's encoding), the
withdrawals by `protocolChecks` and the theorems, and the service by the
contract's four properties of completion and resolve, on the fake and on
the crate over the scripted server. The crate by its fixtures
(`completion`, `completion-withdrawn`, `resolve`, `close-completion`) and
its unit tests. The pure rules by `lsp-test`: `LspTest.completionChecks`
(the verdict, the candidates, the resolve's bookkeeping and the store),
`LspTest.listedChecks` (the at-point contract on `lsp`, its region and where
it answers none), `sessionStateChecks` (the orders written and read back),
`codecChecks` (the golden lines) and `setupChecks` (the registrations).
The core's half by `ModelTest.reaskChecks`, `laterChecks`,
`completionJobChecks` and `atPointStateChecks`. On the stepped host over
`lsp-api`'s fake by `LspTest/Linked/Lsp/Completion.lean`
(`LspTest.Linked.completionShownChecks`): the items listed with their
kinds, annotations and documentation; an answer after the cursor moved
inside the region listing nothing, where the same steps with no move list
it; `.` asking by itself; an incomplete answer asked again as `l` is typed
and a complete one not; a resolve asked once for a candidate with no
documentation and never for one with it; and the chosen candidate's
documentation, listed or resolved, in a float beside the list. The real
server by the wiring check on `lake serve`
(`LspTest/Linked/Lsp/Real/LakeServe.lean`, over
`tests/lake-project/Complete.lean`): `at-point-complete` after `Array.fo`
lists `foldl` with a kind, and `foldl` once chosen gets its documentation
through the resolve and shows it in a float beside the list.
