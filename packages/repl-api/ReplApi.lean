import ReplApi.Backend
import ReplApi.Layout
import ReplApi.Open

/-!
# repl-api: the REPL's backend port

The interface package between the REPL buffer and the backends that
evaluate its input (docs/design/repl.md). It registers no behaviour. The
root imports `ReplApi.Backend`, which brings the session's vocabulary
(`ReplApi/Session.lean`), its events (`ReplApi/Event.lean`) and its items
(`ReplApi/Item.lean`); `ReplApi.Open`, the open request another package
asks the REPL for a buffer with and the names of the REPL's commands it
runs (`ReplApi/Open.lean`), which brings `ReplApi.Arguments`, which writes a
session's values as command arguments and reads them back
(`ReplApi/Arguments.lean`); and `ReplApi.Layout`, the fold keys of a REPL
buffer's items (`ReplApi/Layout.lean`).

## The split

The REPL looks and behaves the same for every backend, and each backend is
connected by a package of its own: the package `repl` is the UI (the
buffer, its keys, its history, the send queue and the rendering), this
package is the port it is written against, and each backend package (the
agent chat's `acp`, the editor's own Lean environment, a project's Lean
environment) registers at its point. Neither side imports the other, as
`shell-api` and `agents-api` sit between their UIs and their
implementations (docs/design/extension-points.md, "Three layers").

## The port

A backend is a record of `JobM` operations at the extension point
`ReplApi.Backend` (`ReplApi/Backend.lean`), keyed by the backend's number
for each session, as an `agents-api` session is:

- `start` starts a session in a context (the editor, a directory or a
  workspace), fresh or resuming an earlier one by an opaque id the backend
  gave it;
- `next` is the long poll of the session's events, a batch of at least
  one;
- `order` hands the session an input, an interrupt of the turn in flight,
  or a stop, from any job;
- `ask` answers a query, sending no event and changing nothing of the
  session.

It is `JobM` because a session is a long-lived job: the REPL runs one job
per session registered over the point (`Extension.workJob ReplApi.Backend
…`), which starts it and loops on `next`, and other jobs send it orders.
The port grows with data, never a method per question: a new action is an
`Order` variant, a new question a `Query` variant, a new output an `Event`
variant.

## The item vocabulary

A session's output is a sequence of items (`ReplApi/Item.lean`), each with
an id its backend chooses, a kind (input, output, error, result, diagnostic
at a line and column of the input, note) and content: plain text, Markdown
source, or the core's rich-text description (`Editor.RichText`) with its
face spans, folds with a placeholder and span targets, one that runs a
named command with arguments among them. An event (`ReplApi/Event.lean`)
adds an item, appends to one as a stream, or replaces one whole by its id.
The items keep these rules, the protocol's (`ReplApiTest/Protocol.lean`):

- an id is unique in its session;
- an append or a replace is only to an added item, and an append only to
  plain text or Markdown;
- an item is outside a turn only before the first turn: a resumed session
  replays its history that way;
- the session's end is its last event.

## Turns, status and end

Each input is evaluated in a turn, between `turnStarted` and `turnEnded`
(completed, interrupted, or failed), and the client sends one input a
turn. A status (`Event.status`) is named fields for the buffer's header and
mode line, each replacing the earlier field of its name. `ended` is the
session's last event.

## Resume, and the completion query

A start may name an earlier session of the same backend to resume
(`Start.resume`), by the id its start answered (`Started.resumeId`); a
backend that cannot resume it refuses it (`Refusal.cannotResume`), and a
resumed session replays its history as items before its first input. The
one query now is the completion of the input region's text at a cursor
offset (`Query.complete`): candidates with their ranges, labels and
annotations, or none from a backend that does not complete.

## Opening a REPL from another package

A backend package cannot import the REPL, an implementation package: it
asks for a buffer with `ReplApi.open`, which runs the REPL's `repl-open` by
name with an open request (`ReplApi.Open`): the backend, the context, a
resume, an opaque tag the backend's start is handed unchanged
(`Start.tag`), the buffer's name, a first input, whether it is shown and
for which opener. The REPL always makes a new buffer, and hands each start
the buffer it is shown in (`Start.buffer`). It runs the REPL's own
commands as aliases by the names this package publishes (`sendName` and
the others), and reads the folds the REPL wrote by `ReplApi.Layout`. A
backend whose items carry URLs may name the command they run instead
(`Registration.urlCommand`). Its tests use the open fake
(`ReplApiTest/OpenFake.lean`), which the open contract holds to the REPL's
behaviour (`ReplApiTest/Linked/OpenContract.lean`).

## The point

`ReplApi.Backend` is a choice by name: `Backend.named` is the latest
registered under a name, so config's backend of a package's name replaces
the package's. `Backend.registered` lists the backends, each name once, at
the place of its first registration, with the latest value of that name.
A registration may say which source buffers it serves (`Registration.serves`,
a `Place`: the config directory, or a directory holding one of some marker
files), and the REPL's send commands route a source buffer by that and the
registration's `language`, trying the config directory first
(`Place.precedence`; docs/design/repl.md, "Send to the REPL").

## Where an addition goes

| Addition | Where |
|---|---|
| A new kind of output | An `Event` variant (`ReplApi/Event.lean`), its rule in `Protocol.State.step`, and a check in `protocolChecks`; its arm in `Event.toArguments` and `Event.take?` (`ReplApi/Arguments.lean`), and a round trip in `ReplApiTest.argumentsChecks` |
| A new item kind | A `Kind` variant (`ReplApi/Item.lean`), its arm in `Kind.toArguments` and `Kind.take?` (`ReplApi/Arguments.lean`), and a round trip in `ReplApiTest.argumentsChecks` |
| A new content form | A `Content` variant, with its arm of `appendable` and `append`, and a check in `itemChecks`; its arm in `Content.toArguments` and `Content.take?` (`ReplApi/Arguments.lean`), and a round trip in `ReplApiTest.argumentsChecks` |
| A new ending of a turn or of a session | A `TurnEnding` or `Ending` variant (`ReplApi/Event.lean`), its arm in `TurnEnding.toArguments` and `TurnEnding.take?` or in `Ending.toArguments` and `Ending.take?` (`ReplApi/Arguments.lean`), and a round trip in `ReplApiTest.argumentsChecks` |
| A new context | A `Context` variant (`ReplApi/Session.lean`), its arm in `Context.toArguments` and `Context.take?` (`ReplApi/Arguments.lean`) and in the fake's request codec (`Fake.Request.contextArguments` and `Fake.Request.context?`), and a round trip in `ReplApiTest.argumentsChecks` |
| A new action | An `Order` variant (`ReplApi/Session.lean`), its arm in the fake (`Fake.State.order`), in `Order.toArguments` and `Order.take?` (`ReplApi/Arguments.lean`) and in the fake's request codec (`Fake.Request.orderArguments` and `Fake.Request.order?`), a round trip in `ReplApiTest.argumentsChecks`, and its action in the protocol |
| A new question | A `Query` variant, its `Query.Reply`, its arm in the fake and its codec, and a property of the contract |
| A new field of a start | A field of `Start` (`ReplApi/Session.lean`), with a default, its arm in the fake's request codec (`Fake.Request.toPackage` and `Fake.Request.start?`), and a round trip in `ReplApiTest.serviceChecks` |
| A new field of an open request | A field of `Open` (`ReplApi/Open.lean`), with a default, in `Open.toArguments` and `Open.take?`, a round trip in `ReplApiTest.openChecks`, the open fake's handling, and a property of the open contract |
| A new registration field | A field of `Registration` (`ReplApi/Backend.lean`), with a default, and a check in `backendChecks` |
| A new rule of the protocol | `Protocol.State.step` and a `Protocol.Rule`, a refused trace in `protocolChecks`, and, where a property must see it, a flawed script the contract fails in `contractChecks` |

The writers of `ReplApi/Arguments.lean` (`toArguments`) match every
variant, so the compiler refuses one without its arm. The readers
(`take?`) end in a catch-all `| _ => none`, so a variant without its
reader arm still compiles: only its round trip in
`ReplApiTest.argumentsChecks` catches it (and, for the fake's request
codec, whose readers end the same way, its request read back in
`ReplApiTest.serviceChecks`). Without that check, the
REPL's session job would post the new variant and the editor thread's
command would read the whole batch as none and drop it.
-/
