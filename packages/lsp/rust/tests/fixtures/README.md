# Replay fixtures

The transcripts `tests/replay.rs` replays through the service, each with
the replies it must produce.

## Provenance

The `.jsonl` files are written by hand and are synthetic. Their message
shapes are those of Lean's `lake serve` 4.35.0 (`lean/lean-toolchain`) as
a local probe saw them on 2026-11-28: the `initialize` result with no
`positionEncoding` and Lean's `textDocumentSync` options; the
`client/registerCapability` request with the string id
`register_lean_watcher`; repeated, identical `$/lean/fileProgress`
notices while a document is processed, then one whose `processing` is
empty; an empty `publishDiagnostics` before the one holding the error,
whose diagnostic carries Lean's extra `fullRange`; the unasked
`workspace/inlayHint/refresh` and `workspace/semanticTokens/refresh`
requests with numeric ids; a hover answered with markdown
`MarkupContent`; `shutdown` answered `null`. No recording is in the
repository, verbatim or scrubbed. The shapes that probe did not show (a
`workspace/configuration` request, `window/workDoneProgress/create` and
`$/progress`, a request no client knows, a cancelled hover's
`RequestCancelled` error, a crash) follow the protocol's specification,
3.17.

Every value is a placeholder written for these files: the root
`/work/example`, its documents `Main.lean` (`def x : Nat := "a"`, one type
error at 0:15-0:18) and `Other.lean`, the diagnostic's message
`type mismatch`, the hover's answer `x : Nat` at 0:4-0:5, the progress
token `example-token`, and the configuration sections, log line and
request ids named `example`.

## The format

One JSON object a line, in one of these shapes:

- `{"lean": {<order>: {…}}}`: what Lean asks, as the C table's arguments:
  `start` (`root`, `language`), `open` (`path`, `version`, `text`),
  `change` (`path`, `version`, and `changes`, the change list's text as
  `Lsp.Codec.changesText` writes it), `save` and `close` (`path`), `hover`
  (`path`, `line`, `character`), `end` and `next` (no argument). With
  `"refused": true` beside it, the order must be refused at its start.
- `{"client": <message>}`: the next message the crate must have written,
  compared as a JSON value, whole. The crate's request ids are its own,
  0 for `initialize` and one more for each request after, so nothing is
  rewritten, and the `initialize` line pins the client's capabilities.
- `{"server": <message>}`: a body the scripted server sends.
- `{"exit": <status>}`: the server's end.

A `.events` file is every reply taken, in order, in the encoding
`src/reply.rs` defines and `lsp`'s Lean library decodes: `started`, each
`sent`, `asked` and `ended`, and each `next`'s batch, one line an event. A
`next` started before its events arrive completes on the first, so a
fixture puts its `next` after the lines it wants batched.

## What each file covers

- `lean-open.jsonl`: the start; the watcher's registration answered
  `null`; an open of `Main.lean` at version 1; two identical
  `$/lean/fileProgress` notices, an empty `publishDiagnostics`, an
  `inlayHint/refresh` answered `MethodNotFound`, the diagnostics with the
  error and a finished `fileProgress`, batched by one `next`; the end
  (`shutdown`, `null`, `exit`), the server's exit 0 and a last `next`. One
  diagnostics event, the error's, between `checking` and `checked`, and
  the session's end `shutDown`.
- `superseded.jsonl`: two open documents; `Main.lean`'s empty diagnostics,
  then `Other.lean`'s, then `Main.lean`'s with the error, before a `next`:
  `Other.lean`'s set and `Main.lean`'s second set alone.
- `progress.jsonl`: a run of `$/lean/fileProgress` notices with the
  diagnostics among them, batched as `checking`, the diagnostics, then
  `checked`; then a `window/workDoneProgress/create` answered `null` and a
  work-done `begin`, two `report`s and `end`, batched as `checking` then
  `checked`. No notice is an event of its own.
- `server-requests.jsonl`: `workspace/configuration` with two items
  answered `[null, null]`, `client/registerCapability` and
  `window/workDoneProgress/create` answered `null`,
  `workspace/semanticTokens/refresh` and `example/unknown` answered
  `MethodNotFound` (-32601) with their own ids, a number's and a
  string's; a log message and a telemetry event, dropped.
- `exchange.jsonl`: `initialize`, `initialized`, then the open Lean orders
  as soon as the start is taken, then `shutdown` and, after its response,
  `exit`, with nothing between.
- `hover.jsonl`: a hover (id 1), then a second before the first is
  answered: `$/cancelRequest` of 1, then the hover (id 2); the server
  answers 1 with `RequestCancelled` and 2 with markdown. One hover event,
  the second's.
- `hover-queued.jsonl`: the first hover is answered before the second is
  asked, and no `next` has taken it: the second's `$/cancelRequest` of 1,
  its request, and one hover event, the second's.
- `close.jsonl`: an open document with a hover outstanding and its
  diagnostics queued; the close writes the hover's `$/cancelRequest`, then
  `didClose`; the document's later diagnostics, the hover's answer and its
  progress are dropped. The batch holds no event of `Main.lean`, its state
  `checking` then `checked`.
- `crash.jsonl`: the server exits 1 with a hover outstanding: the last
  event is `stopped how=exited code=1`, and a later `next` is refused.

## Editing one

Edit the `.jsonl` file by hand, with placeholder values only, and run
`cargo test -p lsp-service --test replay`. When the produced lines differ,
the test prints them; read them against the fixture, and copy them into the
`.events` file once they are what the crate should produce. Treat any
change to a `.events` file on a bump of `lsp-types` or of Lean's toolchain
as a change of wire shape to review.
