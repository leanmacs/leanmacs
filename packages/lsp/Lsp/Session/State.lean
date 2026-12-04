import LspApi.Arguments
import LspApi.State

/-!
# A language session's record, pure

What the package `lsp` keeps of each session it runs
(`docs/design/language-servers.md`, "Sessions from Lean, as built"), and
every rule of how a session's record moves, as pure functions the editor
side (`Lsp/Session.lean`) calls and the model tests hold
(`LspTest.sessionStateChecks`).

## A session

- **Its key** is its language and its root (`Key`): one session per
  (root, language), one job run at a time, keyed `lsp-session <language>
  <root>` (`Lsp.Session.sessionKey`).
- **Its run** counts its job's runs, from 1. A restart is a new run, and
  every post and command names its run, so one of an older run is
  ignored.
- **Its phase** (`Phase`): `starting` until its job posts that the session
  started, `started` with what the service answered, `ending` once its end
  is queued, and `stopped` for good after too many crashes, with what is
  said of why.
- **Its progress** is `lsp-api`'s fold of the run's events
  (`SessionState.after`), from `starting` at each run.
- **Its documents** (`Document`), one a buffer it follows: the last
  version it was sent, 0 until it is opened, the revision of the buffer's
  text then, and each version sent and not yet passed by a report, with
  its revision and a snapshot of the text then (`Sent`), oldest first, at
  most `sentBound`.
- **Its outbox** (`Order`): the notices, the hovers asked (each by the
  ticket `Lsp/Hover.lean` keeps for it), the completions and resolves asked
  (each by the ticket `Lsp/Completion.lean` keeps for it) and the end not
  yet handed to the
  sender, and whether a send is in flight. One send at a time hands its
  orders over in order (`toSend`, `sent`), so versions reach the service in
  order, and a close goes before the end.

## Restarts

- **What counts as a crash**: every end but `shutDown` (`lsp-api`'s
  `Stop`), and a refusal of the service at start (`Ending.service`).
- **What stops at once**: a refusal of the server's child, a program not
  found or not allowed (`Ending.child`), since running it again cannot help.
- **The count** is of crashes in a row; a `checked` progress resets it.
- **A crash that leaves the count under `crashLimit`** starts a new run.
  The third in a row stops the session: so a server runs at most three
  times in a row without reaching `checked`, the phase body's "restarted at
  most 3 times in a row" read with the first run counted. Why is said once,
  by the end that stops it (`Outcome.stop`): no run follows a stop, and an
  end that reaches a stopped session is ignored.
- **A stopped session stays stopped** until `lsp-restart`: it keeps its
  documents, sends nothing, and never says its reason again. Closing its
  last buffer drops it.
- **An end while `ending`**, of any kind, drops the record, or starts a
  fresh run, with a crash count of 0, for the buffers attached since.
- **By hand**: `lsp-restart` makes a new run of any session
  (`restartAsked`), its crash count 0, a stopped one included; the keyed
  start ends the old run's job, and its child with it.

## Closing

The last document closed in a started session queues its close and then
the end, and the session is `ending`. Before the session started, the last
close cancels its job, which ends its child, and drops the record.
-/

namespace Lsp.Session

open LspApi

/-- The most crashes in a row a session takes: the one that reaches it stops
the session. -/
def crashLimit : Nat :=
  3

/-- The most versions of a document kept for a report to be read against:
past it the oldest is released, and a report of it is dropped. -/
def sentBound : Nat :=
  32

/-- Which session: its language and its root. -/
structure Key where
  /-- The editor's name of the language. -/
  language : String
  /-- The root directory, absolute. -/
  root : String
  deriving DecidableEq, Repr, Inhabited

/-- A version of a document that was sent: the revision of the buffer's text
it was made of, and a snapshot of that text, by its index. -/
structure Sent where
  /-- The version. -/
  version : Nat
  /-- The revision of the buffer's text it is. -/
  revision : Nat
  /-- The index of the snapshot of the text at that revision. -/
  snapshot : Nat
  deriving DecidableEq, Repr, Inhabited

/-- A buffer a session follows. -/
structure Document where
  /-- The buffer's index. -/
  buffer : Nat
  /-- The path of its file, absolute: the document's name to the server. -/
  path : String
  /-- The last version it was sent; 0 until it is opened. -/
  version : Nat := 0
  /-- The revision of the buffer's text at the last version. -/
  revision : Nat := 0
  /-- Each version sent and not yet passed by a report, oldest first. -/
  sent : Array Sent := #[]
  deriving DecidableEq, Repr, Inhabited

/-- Whether the document has been opened in its session. -/
def Document.opened (document : Document) : Bool :=
  document.version > 0

/-- The snapshots a document holds, by index. -/
def Document.snapshots (document : Document) : Array Nat :=
  document.sent.map (·.snapshot)

/-- One thing the sender hands a session. -/
inductive Order where
  /-- A document's notice. -/
  | notice (notice : Notice)
  /-- A hover of the document `path` at `position`, by the ticket lsp keeps
  for it (`Lsp/Hover.lean`): the sender asks it and hands the ticket back
  with the hover's number. -/
  | hover (ticket : Nat) (path : String) (position : Position)
  /-- A completion of the document `path` at `position`, by the ticket lsp
  keeps for it (`Lsp/Completion.lean`), which its answer event carries
  back. -/
  | complete (ticket : Nat) (path : String) (position : Position)
  /-- A resolve of the item `index` of the completion answered with the
  ticket `completion`, by the ticket lsp keeps for it, which its answer
  event carries back. -/
  | resolve (ticket : Nat) (completion : Nat) (index : Nat)
  /-- The session's end. -/
  | «end»
  deriving DecidableEq, Repr, Inhabited

/-- Where a session is. -/
inductive Phase where
  /-- Its job runs, and has not said the session started. -/
  | starting
  /-- It started, as the service answered. -/
  | started (started : Started)
  /-- Its end is queued, after what it started as, and its job has not
  ended. -/
  | ending (started : Started)
  /-- It stopped for good, for the words given. -/
  | stopped (words : String)
  deriving DecidableEq, Repr, Inhabited

/-- How a session's run ended, as its job says. -/
inductive Ending where
  /-- The session ended, as its last event says, or its `next` was refused
  (read as `failed`). -/
  | stop (why : Stop)
  /-- The server's child could not be started, for the words given. -/
  | child (words : String)
  /-- The service refused the session's start, for the words given. -/
  | service (words : String)
  deriving DecidableEq, Repr, Inhabited

/-- What a session's end comes to. -/
inductive Outcome where
  /-- Nothing: an end of an older run, or of a session stopped. -/
  | nothing
  /-- The record is dropped. -/
  | drop
  /-- A new run starts. -/
  | restart
  /-- The session stopped for good, for the words given, which are said in
  the echo area. -/
  | stop (words : String)
  deriving DecidableEq, Repr, Inhabited

/-- What closing a document comes to for its session. -/
inductive Closed where
  /-- The session goes on. -/
  | kept
  /-- Its last document closed in a started session: its end is queued. -/
  | ending
  /-- Its last document closed before it started: its job is cancelled, and
  the record dropped. -/
  | cancel
  /-- Its last document closed in a stopped session: the record is
  dropped. -/
  | drop
  deriving DecidableEq, Repr, Inhabited

/-- What the package keeps of one session. -/
structure Record where
  /-- Which session. -/
  key : Key
  /-- Its job's run, from 1. -/
  run : Nat := 1
  /-- Where it is. -/
  phase : Phase := .starting
  /-- The fold of the run's events. -/
  progress : SessionState := .initial
  /-- Its crashes in a row. -/
  crashes : Nat := 0
  /-- The buffers it follows. -/
  documents : Array Document := #[]
  /-- The orders not yet handed over, oldest first. -/
  outbox : Array Order := #[]
  /-- Whether a send is in flight. -/
  sending : Bool := false
  deriving DecidableEq, Repr, Inhabited

namespace Record

/-- The state's word, as the mode line shows it: `stopped` once stopped for
good, and the run's progress otherwise. -/
def stateName (record : Record) : String :=
  match record.phase with
  | .stopped _ => "stopped"
  | _ => record.progress.name

/-- Why it stopped, once it stopped for good. -/
def words? (record : Record) : Option String :=
  match record.phase with
  | .stopped words => some words
  | _ => none

/-- What the service answered its start, once it started. -/
def started? (record : Record) : Option Started :=
  match record.phase with
  | .started started => some started
  | _ => none

/-- The document of the buffer `buffer`, if it follows it. -/
def document? (record : Record) (buffer : Nat) : Option Document :=
  record.documents.find? (·.buffer == buffer)

/-- `record` with `document` in place of the one of its buffer. -/
def put (record : Record) (document : Document) : Record :=
  { record with
    documents :=
      record.documents.map fun held => if held.buffer == document.buffer then document else held }

/-- `record` with `order` queued, when it started; a session in any other
phase queues nothing, so a stopped one sends nothing. -/
def queue (record : Record) (order : Order) : Record :=
  match record.phase with
  | .started _ => { record with outbox := record.outbox.push order }
  | _ => record

/-- `record` after the event `event` of its run: its progress folded, and its
crash count reset by `checked`. -/
def afterEvent (record : Record) (event : Event) : Record :=
  let record := { record with progress := record.progress.after event }
  if event == .state .checked then { record with crashes := 0 } else record

/-- `record` after the batch `batch` of its run. -/
def afterBatch (record : Record) (batch : Batch) : Record :=
  batch.events.foldl afterEvent record

/-- The orders to hand a new send, with the session's number, and `record`
with its send in flight: none while one is, before the session started or
once it stopped, or with nothing queued. A session that is ending still
sends what was queued before its end. -/
def toSend (record : Record) : Option (Record × Nat × Array Order) :=
  let send (started : Started) :=
    if record.sending || record.outbox.isEmpty then none
    else some ({ record with sending := true }, started.session, record.outbox)
  match record.phase with
  | .started started => send started
  | .ending started => send started
  | _ => none

/-- `record` once its send finished: with `some count`, the `count` orders it
handed over dropped; with `none`, a refusal, its whole outbox dropped, since
the session has ended and a restart opens every document again. -/
def sent (record : Record) (count : Option Nat) : Record :=
  match count with
  | some count =>
    { record with
      sending := false, outbox := record.outbox.extract count record.outbox.size }
  | none =>
    { record with
      sending := false, outbox := #[] }

/-- The snapshots every document of `record` holds. -/
def snapshots (record : Record) : Array Nat :=
  record.documents.flatMap (·.snapshots)

/-- `record` as a new run: starting, its progress `starting`, its documents
not opened and holding no version, nothing queued, no send in flight; and
the snapshots its documents held, to release. -/
def restarted (record : Record) : Record × Array Nat :=
  ({ record with
      run := record.run + 1, phase := .starting, progress := .initial, outbox := #[]
      sending := false
      documents :=
        record.documents.map fun document =>
          { document with
            version := 0, revision := 0, sent := #[] } },
    record.snapshots)

/-- `record` as a new run asked for by `lsp-restart`, whatever its phase:
`restarted`, its crash count 0; and the snapshots to release. -/
def restartAsked (record : Record) : Record × Array Nat :=
  let (fresh, released) := record.restarted
  ({ fresh with crashes := 0 }, released)

/-- What the end `ending` of the run `run` comes to (the module docs):
`record` after it, the outcome, and the snapshots to release. -/
def ended (record : Record) (run : Nat) (ending : Ending) : Record × Outcome × Array Nat :=
  if run != record.run then (record, .nothing, #[])
  else
    match record.phase with
    | .stopped _ => (record, .nothing, #[])
    | .ending _ =>
      if record.documents.isEmpty then (record, .drop, record.snapshots)
      else
        let (fresh, released) := record.restarted
        ({ fresh with crashes := 0 }, .restart, released)
    | _ =>
      let stop (words : String) : Record × Outcome × Array Nat :=
        ({ record with
            phase := .stopped words, outbox := #[], sending := false
            documents := record.documents.map fun document => { document with sent := #[] } },
          .stop words, record.snapshots)
      match ending with
      | .child words => stop words
      | .stop .shutDown =>
        -- An end the client did not ask for, with no crash in it: a new run
        -- for the documents it follows, its count as it was.
        if record.documents.isEmpty then (record, .drop, record.snapshots)
        else
          let (fresh, released) := record.restarted
          (fresh, .restart, released)
      | crash =>
        let words :=
          match crash with
          | .stop why => why.describe
          | .service words => words
          | .child words => words
        let crashes := record.crashes + 1
        if crashes ≥ crashLimit then stop words
        else
          let (fresh, released) := { record with crashes }.restarted
          (fresh, .restart, released)

/-- `record` following the buffer `buffer` of the file `path`, and whether
to open it now: it is opened at once in a started session, and waits for
the start otherwise. -/
def attach (record : Record) (buffer : Nat) (path : String) : Record × Bool :=
  let record := { record with documents := record.documents.push { buffer, path } }
  match record.phase with
  | .started _ => (record, true)
  | _ => (record, false)

/-- `record` with the buffer `buffer`'s document opened, at version 1, with
`text`, the buffer's text at `revision`, of which `snapshot` is a snapshot,
its open queued. -/
def opened (record : Record) (buffer revision snapshot : Nat) (text : String) : Record :=
  match record.document? buffer with
  | none => record
  | some document =>
    (record.put
          { document with
            version := 1, revision, sent := #[{ version := 1, revision, snapshot }] }).queue
      (.notice (.open document.path 1 text))

/-- `record` with the buffer `buffer`'s document changed by `changes` to the
next version, its text now at `revision`, of which `snapshot` is a snapshot,
its change queued; and the snapshots past the bound, to release. -/
def changed (record : Record) (buffer revision snapshot : Nat) (changes : Array Change) :
    Record × Array Nat :=
  match record.document? buffer with
  | none => (record, #[])
  | some document =>
    let version := document.version + 1
    let sent := document.sent.push { version, revision, snapshot }
    let over := sent.size - sentBound
    let document :=
      { document with
        version, revision, sent := sent.extract over sent.size }
    ((record.put document).queue (.notice (.change document.path version changes)),
      (sent.extract 0 over).map (·.snapshot))

/-- `record` with the buffer `buffer`'s save queued. -/
def saved (record : Record) (buffer : Nat) : Record :=
  match record.document? buffer with
  | none => record
  | some document =>
    if document.opened then record.queue (.notice (.save document.path)) else record

/-- `record` no longer following the buffer `buffer` (the module docs): its
close queued when it was opened, and the end too when it was the last of a
started session; what that comes to; and the snapshots it held, to
release. -/
def close (record : Record) (buffer : Nat) : Record × Closed × Array Nat :=
  match record.document? buffer with
  | none => (record, .kept, #[])
  | some document =>
    let record := { record with documents := record.documents.filter (·.buffer != buffer) }
    let record := if document.opened then record.queue (.notice (.close document.path)) else record
    let released := document.snapshots
    if !record.documents.isEmpty then (record, .kept, released)
    else
      match record.phase with
      | .started started => ({ record.queue .end with phase := .ending started }, .ending, released)
      | .starting => (record, .cancel, released)
      | .ending _ => (record, .kept, released)
      | .stopped _ => (record, .drop, released)

end Record

/-- The version of a document a report of `version` is read against, among
those `document` holds: that version, or with none the last sent. With it,
the document with every older version dropped, and their snapshots, to
release. None when that version is no longer held. -/
def Document.reported (document : Document) (version : Option Nat) :
    Option (Sent × Document × Array Nat) := do
  let index ←
    match version with
    | some version =>
      document.sent.findIdx? (·.version == version)
    | none =>
      if document.sent.isEmpty then
        none
      else
        some (document.sent.size - 1)
  let chosen ← document.sent[index]?
  return (chosen, { document with sent := document.sent.extract index document.sent.size },
      (document.sent.extract 0 index).map (·.snapshot))

/-- An order as arguments: `notice` and the notice (`Arguments.notice`),
`hover` or `complete` and its ticket, path, line and character, `resolve`
and its ticket, completion and index, or `end`. -/
def Order.toArguments : Order → List Editor.Argument
  | .notice held => .str "notice" :: Arguments.notice held
  | .hover ticket path position =>
    [.str "hover", .nat ticket, .str path, .nat position.line, .nat position.character]
  | .complete ticket path position =>
    [.str "complete", .nat ticket, .str path, .nat position.line, .nat position.character]
  | .resolve ticket completion index => [.str "resolve", .nat ticket, .nat completion, .nat index]
  | .end => [.str "end"]

/-- An order off the front of `arguments`, and the rest. -/
def Order.take? : List Editor.Argument → Option (Order × List Editor.Argument)
  | .str "notice" :: rest => do
    let (held, rest) ← Arguments.notice? rest
    return (.notice held, rest)
  | .str "hover" :: .nat ticket :: .str path :: .nat line :: .nat character :: rest =>
    some (.hover ticket path { line, character }, rest)
  | .str "complete" :: .nat ticket :: .str path :: .nat line :: .nat character :: rest =>
    some (.complete ticket path { line, character }, rest)
  | .str "resolve" :: .nat ticket :: .nat completion :: .nat index :: rest =>
    some (.resolve ticket completion index, rest)
  | .str "end" :: rest => some (.end, rest)
  | _ => none

/-- Orders as arguments: their count, then each. -/
def Order.listArguments (orders : Array Order) : List Editor.Argument :=
  .nat orders.size :: orders.toList.flatMap Order.toArguments

/-- The orders `arguments` are, wholly (`listArguments`). -/
def Order.list? : List Editor.Argument → Option (Array Order)
  | .nat count :: rest => Arguments.whole (Arguments.many Order.take? count · #[]) rest
  | _ => none

end Lsp.Session
