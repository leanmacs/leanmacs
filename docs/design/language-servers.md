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
same contract on the `lsp` crate over a scripted server.

What the phase leaves out: no linked test and no fixture support module,
since no criterion needs the stepped host (phase 5 adds both); no
`Arguments` module (events as command arguments, phase 5); no store and no
`$/lean/fileProgress` vocabulary, which stays in the crate (phase 4).
