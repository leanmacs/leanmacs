# The REPL

Status: the backend port is built (repl-mode phase 1): the interface
package `repl-api` (`packages/repl-api/`), its fake backend and its
contract check. The REPL buffer and every backend are later phases of
rdm:roadmap/repl-mode; nothing evaluates scratch input yet.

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

## Where each later phase plugs in

- **Phase 2** adds the events' command-argument codec to `repl-api`
  (`ReplApi/Arguments.lean`, `Batch.toArguments` and `ofArguments?`, rich
  text included), which the session job needs to post batches to the
  editor, and the REPL buffer with its session job over the point.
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
- The keys of a turn in the buffer and the rule for the cursor are
  phase 2's.
