# Language servers

How the editor talks to language servers: a session per server and root,
its documents, its diagnostics and its hovers. The client is generic:
servers are named per language, and Lean's (`lake serve`) is the first. Each
phase of the lsp-diagnostics-runner roadmap adds its "as built" section
here, as [agent-hosting.md](agent-hosting.md) holds the agents roadmap's:
the `lsp` crate and its JSON-RPC loop (phase 4), sessions from Lean with
document sync and position conversion (phase 5), and showing diagnostics,
navigation and hover (phases 6 to 8).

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
`next`, `send`, `hover` and `end`. A session is one long-lived job that
owns the server's child ([concurrency.md](concurrency.md), "A long-lived job
owns a handed-over child").

| Request | What it does | Its reply |
|---|---|---|
| `start child root language` | Hands over a child the job opened with `Content-Length` framing (`Job.start` opens it with `stdout := .contentLength`). Answered once the implementation has sent `initialize`, had its answer and sent `initialized` | `Started`: the session's number, its encoding and its sync |
| `next session` | A long poll for the session's next events, at least one. A second `next` while one is pending is refused at its start; one after the session's last event is refused | `Batch` |
| `send session notice` | A document's `open` (path, version, text), `change` (path, a greater version, changes), `save` or `close`. An open of a document already open, a change, save or close of one not open, and a change whose version is not greater are refused | `Sent`, once the notice is on its way |
| `hover session path position` | Asks what is at a position of an open document; its answer comes later, as an event | `Asked`, the hover's number, at once |
| `end session` | The implementation sends `shutdown`, has its answer and sends `exit`. The session's last event is `ended .shutDown` | `Ended`, once `exit` is on its way |

A request naming a session the service does not hold, or one that has
ended, is refused. `initialize`, `initialized`, `shutdown` and `exit` are
the implementation's, behind `start` and `end`. A change is the document's
whole text or an edit of a range (`Change`); the session's sync
(`Sync.full` or `incremental`, from the server's `textDocumentSync`; a
server that offers none is taken as `full`) says which the server takes.

### The events, the state and its fold

A session produces four kinds of event (`LspApi/Event.lean`):

- `diagnostics path version encoding items`: a document's diagnostics at
  the server's version (`none` when it gave none), which replace the
  document's previous set whole; an empty set clears it;
- `hover request encoding contents range`: the answer to the hover of that
  number, its contents markdown (the implementation flattens the server's
  markup into it), and empty when the server had no information;
- `state progress`: `checking` (some open document's check is in progress)
  or `checked` (every open document's check has finished);
- `ended why`: the session's end, always its last event.

A session's state (`SessionState`, `LspApi/State.lean`) is `starting`,
`checking`, `checked` or `stopped why`, the words phase 6's mode line shows
(`SessionState.name`). It is one fold over the events
(`SessionState.after`): a progress event sets `checking` or `checked`, the
end gives `stopped why`, and diagnostics and hovers leave it. A session is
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
points is phase 5's ([text-and-display.md](text-and-display.md),
"Positions").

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

- asking a hover withdraws every earlier hover of the same session that is
  still outstanding;
- closing a document withdraws every outstanding request of that document
  (its hovers, in this roadmap).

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
file-system test and the `lake serve` entry are phase 5's.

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
the server's, a crash. `Fake.log` records every request the fake is handed,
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
since no criterion needs the stepped host (phase 5 adds both); no
`Arguments` module (events as command arguments, phase 5); no store and no
`$/lean/fileProgress` vocabulary, which stays in the crate (phase 4).

## The lsp crate, as built (lsp-diagnostics-runner phase 4)

The package `lsp` (`packages/lsp/`) implements `lsp-api`'s service `lsp`
over a language server's JSON-RPC, parallel to `acp`
([agent-hosting.md](agent-hosting.md), "The ACP client, as built"). Its
crate `lsp-service` (`packages/lsp/rust/`) ships as a library of its own,
`liblsp_service.dylib` (`.so` off macOS), which the package-set build stages
beside every editor it links and the glue (`ffi/glue.c`) asks the core to
load when the editor starts ([packages.md](packages.md), "A package's
library, staged and loaded, as built"). Its lakefile builds the library
with Cargo alone (`editorLibrary`); acp's second form, a library already
built in the package's `lib/`, exists for `install --agents`, which does not
install `lsp`, so it is left out until a phase installs it. The package is
opt-in like `lsp-api`: the default set leaves both out, and the fixture set
requires `lsp` after `lsp-api`. Consumers import `lsp-api` alone, and the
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
`hover.contentFormat` markdown then plain text, `window.workDoneProgress`,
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

Interface 1 (`src/ffi.rs`, mirrored by the glue's `lsp_table` and
`LSP_INTERFACE`): `start`, `next`, `open`, `change`, `save`, `close`,
`hover`, `end`, `take`, `withdraw`, `flush` and `free`. A version past the
protocol's `i32`, or a line or character past its `u32`, is refused at the
start of the call. A change's list crosses as text, one change a line
(`whole` with its text, or `edit` with its range's four numbers and its
text), which `Lsp.Codec.changesText` writes and `changes_of` reads. A reply
crosses as one text (`src/reply.rs`): `started`, `sent`, `asked`, `ended`,
`refused`, or a batch, one event a line (`diagnostics`, `hover`, `state`,
and `stopped`, `lsp-api`'s `ended` event, named apart so it never reads as
the end's reply). The same golden lines are literals in `reply.rs`'s tests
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
(`close`) and a crash (`crash`).

### The contract and the wiring check

The linked test (`LspTest/Linked.lean`) runs, besides the library's load,
`lsp-api`'s contract on the library (`LspTest/Linked/Lsp/Real/Contract.lean`,
`.contract`), each of its ten properties on a scripted server, a POSIX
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
