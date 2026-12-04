import Editor.Api
import Editor.Command.Call
import Editor.Completion.Later
import Editor.Extension
import Editor.Reconciler
import Editor.Vocabulary
import FilesApi
import Lsp.Completion.Listed
import Lsp.Diagnostics.Listed
import Lsp.Diagnostics.Motions
import Lsp.Diagnostics.Segments
import Lsp.Diagnostics.Shown
import Lsp.Float
import Lsp.Hover.Shown
import Lsp.Lean
import Lsp.Positions
import Lsp.Reported
import Lsp.Session.Locals
import Lsp.Session.Store
import Lsp.Session.Sync
import LspApi.Job

/-!
# Language sessions

The editor side of the language sessions the package `lsp` runs
(`docs/design/language-servers.md`, "Sessions from Lean, as built"),
written over the editor API and `lsp-api` alone: the service is reached
through `LspApi.Job`, by its name, so this module imports nothing of the
crate's binding (`Lsp.Real`), and `lsp`'s tests run it with no Rust. Every
rule of how a session's record moves is pure (`Lsp/Session/State.lean`,
`Follow.lean`, `Sync.lean`); this module reads the editor and the text
port, carries the rules out, and keeps the record in the unscoped store
(`Lsp/Session/Store.lean`).

## Following buffers

The package's reconciler (`Editor.Reconciler`, named `lsp`) runs after each
publish. It returns at once when nothing is followed and no shown buffer
has a language a server is registered for. Otherwise it reads each buffer's
facts and carries out the plan of the publish (`Session.plan`): the closes
first, each sending the document's close and, for a started session's last,
the end; then the finds, each a job `lsp-root` (keyed `lsp-root <buffer>`)
that looks, off the editor thread, for the nearest directory holding one of
the server's root markers and finishes by attaching the buffer to the
session of that root and its language (`rootedCommand`), making the session
if there is none, or remembering the buffer as unrooted; then the changes,
one version each.

## The jobs

- **`lsp-session`** (`sessionJob`, registered over `LspApi.Server` so its
  work sees the registered servers), keyed `lsp-session <language> <root>`
  (`sessionKey`) and started with the language, the root and the run:
  chooses the server, starts it (`LspApi.Job.start`), posts `lsp-started`
  with the run and what the service answered, then loops on `next`,
  posting each batch once (`lsp-events`) and then waiting `batchPause` on
  the job clock, as `acp`'s session does. It ends with the command that
  takes in how the run ended (`endedCommand`): the batch's `ended`, a
  refusal of the start, or a refusal of `next`, read as `failed`. Its end
  ends its child. A restart is a new job of the same key, which the ended
  command starts, or `lsp-restart`.
- **`lsp-send`** (`sendJob`), not keyed, since a key would cancel a send in
  flight: hands the session the orders it was given, in order, and ends
  with the command that drops what it sent, starts the next send and hands
  on each hover it asked with the hover's number (`sentCommand`). One runs
  at a time for a session, so versions reach the service in order, a
  hover is asked after every change before it, and a close goes before the
  end.
- **`lsp-root`** (`rootJob`), above.
- **`lsp-complete`** (`Completion.jobName`), the completion source `lsp`'s
  job, registered over `Completion.handing`: it hands its order to the
  editor thread, as the command `hand` ("Completion at point" below).

## The commands

- **`lsp-started`**: the session started: each document is opened at
  version 1 with its text now, a snapshot taken of it.
- **`lsp-events`**: a batch: the run's progress folded, a `checked`
  resetting the crash count, and each document's diagnostics converted
  against the snapshot of the version the server reported against, or the
  last sent when it gave none, and kept as the buffer's value
  `lsp-diagnostics` (`Lsp/Reported.lean`). Versions older than the one
  reported are released. Each hover's answer is handed on ("Hover").
- **`lsp-sessions`** (an ex name too): says every session in the echo area,
  `lsp-sessions: <language> <root> <state> (<n> buffer[s])`, joined by
  `; `, or `lsp-sessions: none`.
- **`lsp-restart`** (an ex name too): restarts the focused buffer's
  session, in any phase, its crash count 0, by a new run of the same key,
  which cancels the old one and ends its child; every document is opened
  again when the new run starts. With no session following the buffer, it
  says `lsp-restart: no language server for this buffer`.
- **`lsp-hover`** (`K` in normal state): the hover at the cursor ("Hover"
  below).

Each post and each job's command names its run, and one of an older run is
ignored. Whenever a session's state changes, and when a buffer joins, each
of its buffers gets the value `lsp-session` (`Lsp/Session/Locals.lean`).

## Diagnostics shown

Each report is also drawn, in the same command, as the buffer's layer of
owner `lsp` (`Diagnostics.Shown.layerFor`), which the core carries to the
revision each view shows; the reconciler's clear takes it away with the
report. The value before the scene `lsp` (`Diagnostics.Shown.settle`)
echoes the diagnostic under the cursor and closes a stale float;
`diagnostic-show` floats every diagnostic at the cursor (`Lsp/Float.lean`),
which `lsp-float-close`, the float's mode's `quit` and `<Escape>` in normal
state close; and the segments `diagnostics` and `language-server` give the
mode line the counts and the state (`Lsp/Diagnostics/Segments.lean`).
`docs/design/language-servers.md`, "Diagnostics shown, as built", says
the rules.

## Getting to diagnostics

`diagnostic-next`, `diagnostic-previous`, `diagnostic-next-error` and
`diagnostic-previous-error` are motions to a diagnostic, jumps, registered
at the vocabulary's point and bound to `] d`, `[ d`, `] e` and `[ e` with
`bindMotion`, so the input scheme composes them with a count and an
operator (`Lsp/Diagnostics/Motions.lean`; `Editor/Vocabulary.lean`, "A
motion may be contributed"); `diagnostics-list` (the ex name
`diagnostics`) lists the workspace's diagnostics in `*diagnostics*`, whose
mode's `activate` runs `diagnostics-visit` (`Lsp/Diagnostics/Listed.lean`).
Each report regenerates an open list in its own command
(`Diagnostics.Listed.regenerate`), and so does the reconciler once a
buffer left its session. `docs/design/language-servers.md`, "Getting to
diagnostics, as built", says the rules.

## Hover

`lsp-hover` (`hoverCommand`) takes the focused window's buffer and the
head of its primary range. With no session following the buffer it says
`lsp-hover: no language server for this buffer`; before its session
started, `lsp-hover: the <language> server is <state>`. Otherwise it syncs
the document first, as a save does, reads the cursor's position against
the snapshot of the version just sent, in the session's encoding, keeps
the hover pending with a fresh ticket (`Lsp/Hover.lean`) and queues the
order `hover`, so `lsp-send` asks it after every change before it. A
document not opened yet says so, and a position the text port refuses
says `lsp-hover: refused: <words>`. `lsp-send`'s end hands each hover it
asked, by its ticket and number, to `Hover.Shown.asked`, and `lsp-events`
hands each hover event to `Hover.Shown.answered`
(`Lsp/Hover/Shown.lean`), which float the answer beside the cursor
(`Lsp/Float.lean`), say `lsp-hover: no information`, or drop it when the
cursor moved. `docs/design/language-servers.md`, "The type under the
cursor, as built", says the rules.

## Completion at point

The package defines the at-point source `lsp` and has the mode `code` ask
it (`useAtPointIn`), so every buffer with a language asks it before the
global `words`, and it answers none where no started session follows the
buffer (`Lsp/Completion/Listed.lean`). Its region is completed from the
source `lsp`, whose job `lsp-complete` hands its order to the editor thread
(`hand`): with the session at point still at the order's generation, the
buffer's document is synced, the cursor's position and the session's own
region, from its start up to the cursor, read against the snapshot just
sent, the ask kept with a fresh ticket (`Lsp/Completion.lean`)
and the order `complete` queued, so `lsp-send` asks it after every change
before it. With no started session holding the document, or a position the
text port refuses, the source is answered with nothing. `lsp-events` hands
each completion event to `Completion.Listed.answered` and each resolve
event to `Completion.Listed.resolved`; a refused send and the session's end
answer a completion still asked with nothing (`Completion.Listed.unanswered`).
After each publish the reconciler asks a resolve of the item of the session
at point's chosen candidate when lsp listed it with no documentation
(`resolveChosen`). `docs/design/language-servers.md`, "Completions at
point, as built", says the rules.

## A save

The package registers a `FilesApi.Saved` value, `lsp`: a saved buffer's
document is synced first, then its save is sent.

## Quit

Nothing is sent at quit: the host cancels every job when its loop ends, so
each session's child ends with its job, and the server is sent no
`shutdown` and no `exit` (rdm task `lsp-shutdown-at-quit`).
-/

namespace Lsp.Session

open Editor
open LspApi

/-- The name of the job that runs a session. -/
def sessionJob : String :=
  "lsp-session"

/-- The name of the job that hands a session its orders. -/
def sendJob : String :=
  "lsp-send"

/-- The name of the job that finds a buffer's root. -/
def rootJob : String :=
  "lsp-root"

/-- The name of the command the session job posts its started session to. -/
def startedName : String :=
  "lsp-started"

/-- The name of the command the session job posts each batch to. -/
def eventsName : String :=
  "lsp-events"

/-- The name of the command that says every session. -/
def sessionsName : String :=
  "lsp-sessions"

/-- The name of the command that restarts the focused buffer's session. -/
def restartName : String :=
  "lsp-restart"

/-- The name of the package's reconciler and of its `Saved` value. -/
def valueName : String :=
  "lsp"

/-- How long the session job waits after posting a batch before it takes the
next, in milliseconds: so it takes at most once a pause. -/
def batchPause : Nat :=
  50

/-- The most batches a session takes: more than any session lives for. -/
def takeLimit : Nat :=
  1000000000

/-- The key the session job of `key` runs under. -/
def sessionKey (key : Key) : String :=
  s!"{sessionJob} {key.language} {key.root}"

/-- The key the root job of the buffer `buffer` runs under. -/
def rootKey (buffer : Nat) : String :=
  s!"{rootJob} {buffer}"

/-! ## The store, the snapshots and the values published -/

/-- Everything followed, in the unscoped store. -/
def followed : EditorM Followed := do
  return (← editorState).workspaces.getUnscoped store

/-- Keeps `now` in the store, unless it is `was`, what the store held. -/
def keep (was now : Followed) : EditorM Unit := do
  if was != now then
    Workspace.setUnscoped store now

/-- Releases the snapshots of `snapshots`, by index: one already released is
passed over. -/
def releaseAll (snapshots : Array Nat) : EditorM Unit := do
  for index in snapshots do
    try
      ((SnapshotId.mk index).release : EditorM Unit)
    catch _ =>
      pure ()

/-- Writes `record`'s state (`Record.status`) as the value `lsp-session` of
each of its buffers that does not hold it already. -/
def publishStatus (record : Record) : EditorM Unit := do
  let value := record.status.encode
  let state ← editorState
  for document in record.documents do
    if state.value? ⟨document.buffer⟩ Status.localName != some value then
      discard <| BufferId.setValue ⟨document.buffer⟩ Status.localName value

/-- What `startJob`'s refusal says, after the package's name. -/
def refused (refusal : JobRefusal) : EditorM Unit :=
  message s!"{valueName}: {refusal.describe}"

/-! ## The jobs and the commands they hand the loop -/

/-- The arguments `lsp-send` is started with: the session's key, its run, the
service's number for it, and the orders. -/
def sendArguments (key : Key) (run session : Nat) (orders : Array Order) : List Argument :=
  [.str key.language, .str key.root, .nat run, .nat session] ++ Order.listArguments orders

/-- Hands `record`'s queued orders to a new `lsp-send`, unless a send is in
flight, it has not started, or nothing is queued: `record` after it. -/
def flush (record : Record) : EditorM Record := do
  let some (sending, session, orders) := record.toSend | return record
  match ← startJob sendJob (sendArguments record.key record.run session orders) with
  | .ok () =>
    return sending
  | .error refusal =>
    refused refusal
    return record

/-- Starts the session job of `record`'s run. -/
def startSession (record : Record) : EditorM Unit := do
  match
    ←
      startJob sessionJob [.str record.key.language, .str record.key.root, .nat record.run] (key :=
          some (sessionKey record.key)) with
  | .ok () =>
    pure ()
  | .error refusal =>
    refused refusal

/-- `record` with the buffer `buffer`'s document opened (`Record.opened`), its
text read now and a snapshot taken of it. -/
def openDocument (record : Record) (buffer : Nat) : EditorM Record := do
  let some held := (← editorState).buffer? ⟨buffer⟩ | return record
  let revision ← held.text.revision
  let snapshot ← held.text.snapshot
  return record.opened buffer revision snapshot.index (← held.text.read)

/-- The incremental changes of the text `text` since `document`'s last
version, in `encoding` (`Sync.incremental`): the patch since its revision,
each edit's old points read over the rows of the last version's snapshot
and its new span's text read now. The whole text when the patch is refused,
as a forgotten log is, or the last version's snapshot is not there. -/
def incrementalChanges (text : TextId) (document : Document) (encoding : Encoding) :
    EditorM (Array LspApi.Change) := do
  let whole : EditorM (Array LspApi.Change) := do
    return Sync.full (← text.read)
  let some last := document.sent.back? | whole
  let old : SnapshotId := ⟨last.snapshot⟩
  let read : EditorM (Option (Array LspApi.Change)) := do
    let patch ← text.changesSince document.revision
    let mut rows : Array (Nat × String) := #[]
    let mut edits : Array (Edit × String) := #[]
    for edit in patch.edits do
      for row in [edit.old.startPoint.row, edit.old.stopPoint.row] do
        unless rows.any (·.1 == row) do
          rows := rows.push (row, ← old.rowContent row)
      edits := edits.push (edit, ← text.slice edit.new.start edit.new.stop)
    let rowAt (row : Nat) : String := ((rows.find? (·.1 == row)).map (·.2)).getD ""
    return some (Sync.incremental encoding rowAt edits)
  match
    ←
      (try
          read
        catch _ =>
          pure none) with
  | some changes =>
    return changes
  | none =>
    whole

/-- `record` with the buffer `buffer`'s document changed to its text now, at
the next version, when its text moved since the last (`Record.changed`):
incrementally or whole, as the session's sync says. -/
def changeDocument (record : Record) (buffer : Nat) : EditorM Record := do
  let some started := record.started? | return record
  let some document := record.document? buffer | return record
  if !document.opened then
    return record
  let some held := (← editorState).buffer? ⟨buffer⟩ | return record
  let revision ← held.text.revision
  if revision == document.revision then
    return record
  let changes ←
    match started.sync with
    | .full =>
      pure (Sync.full (← held.text.read))
    | .incremental =>
      incrementalChanges held.text document started.encoding
  let snapshot ← held.text.snapshot
  let (record, released) := record.changed buffer revision snapshot.index changes
  releaseAll released
  return record

/-- `record` after the diagnostics of the document at `path`, at the
server's `version`, their positions in `encoding`: converted against the
snapshot of that version, or of the last sent with none, kept as the
buffer's `lsp-diagnostics` and drawn as its layer (`Diagnostics.Shown.layerFor`,
"Diagnostics shown" in the module docs); the versions older than it
released. A report of a version no longer held, or one the text port
refuses, is dropped. -/
def reportDiagnostics (record : Record) (path : String) (version : Option Nat) (encoding : Encoding)
    (items : Array Diagnostic) : EditorM Record := do
  let some document := record.documents.find? (·.path == path) | return record
  let some (chosen, kept, released) := document.reported version | return record
  let snapshot : SnapshotId := ⟨chosen.snapshot⟩
  let convert : EditorM (Array Reported.Item) :=
    items.mapM fun item => do
      let start ← Positions.offsetOf snapshot encoding item.range.start
      let stop ← Positions.offsetOf snapshot encoding item.range.stop
      return {
          start, stop := max start stop, severity := item.severity, message := item.message
          source := item.source, code := item.code }
  let some converted ←
    (try
        (some <$> convert)
      catch _ =>
        pure none) | return record
  let reported : Reported := { revision := chosen.revision, items := converted }
  let some layer ←
    (try
        (some <$> (Diagnostics.Shown.layerFor snapshot reported : EditorM Buffer.Layer))
      catch _ =>
        pure none) | return record
  discard <| BufferId.setValue ⟨document.buffer⟩ Reported.localName reported.encode
  discard <| BufferId.setLayer ⟨document.buffer⟩ Diagnostics.owner (some layer)
  releaseAll released
  Diagnostics.Listed.regenerate
  return record.put kept

/-- The command a finished session job hands the loop (the module docs): how
the run `run` of `key`'s session ended, taken in (`Record.ended`). -/
def endedCommand (key : Key) (run : Nat) (ending : Ending) : EditorM Unit := do
  Completion.Listed.unanswered key run
  let was ← followed
  let some record := was.session? key | return
  let (record, outcome, released) := record.ended run ending
  releaseAll released
  match outcome with
  | .nothing =>
    pure ()
  | .drop =>
    keep was (was.drop key)
  | .restart =>
    keep was (was.put record)
    startSession record
    publishStatus record
  | .stop words =>
    keep was (was.put record)
    message s!"lsp: the {key.language} server for {key.root} stopped: {words}"
    publishStatus record

/-- The `ended` event of `batch`, if it holds one. -/
def endOf (batch : Batch) : Option Stop :=
  batch.events.findSome? fun event =>
    match event with
    | .ended why => some why
    | _ => none

/-- The session job (the module docs): starts the session of the language in
its arguments, chosen among `servers`, in its root; posts it, and posts each
batch, waiting `batchPause` on the job clock after each but the last. -/
def sessionWork (servers : Array Server) (arguments : List Argument) : Work := fun _ => do
  let [.str language, .str root, .nat run] := arguments
    | throw s!"{sessionJob}: its arguments are not a language, a root and a run"
  let key : Key := { language, root }
  let named : List Argument := [.str language, .str root, .nat run]
  let some server := Server.choose servers language
    | return endedCommand key run (.child s!"no server is registered for {language}")
  match ← LspApi.Job.start server root with
  | .error (.child error) =>
    return endedCommand key run (.child error.describe)
  | .error refusal =>
    return endedCommand key run (.service refusal.describe)
  | .ok started =>
    post { command := startedName, arguments := named ++ started.toArguments }
    for _ in [0:takeLimit] do
      match ← LspApi.Job.next started.session with
      | .error refusal =>
        return endedCommand key run (.stop (.failed refusal.describe))
      | .ok batch =>
        post { command := eventsName, arguments := named ++ batch.toArguments }
        if let some why := endOf batch then
          return endedCommand key run (.stop why)
        sleep batchPause
    return endedCommand key run (.stop (.failed s!"no end after {takeLimit} batches"))

/-- The command a finished `lsp-send` hands the loop: of the run `run` of
`key`'s session, the `count` orders sent dropped, or with none, a refusal,
the whole outbox (`Record.sent`); then the next send started; then each
hover it asked, a ticket and the hover's number of `asked`, handed to the
hover's side (`Hover.Shown.asked`). A refusal answers a completion still
asked with nothing (`Completion.Listed.unanswered`): its order was dropped
with the outbox. -/
def sentCommand (key : Key) (run : Nat) (count : Option Nat) (asked : Array (Nat × Nat)) :
    EditorM Unit := do
  let was ← followed
  let some record := was.session? key | return
  if record.run != run then
    return
  keep was (was.put (← flush (record.sent count)))
  if count.isNone then
    Completion.Listed.unanswered key run
  Hover.Shown.asked key run asked

/-- `lsp-send`: hands its session its orders, in order, and finishes with how
many went, or with none when one was refused, and the hovers it asked
before, each by its ticket and the hover's number. -/
def sendWork (arguments : List Argument) : Work := fun _ => do
  let .str language :: .str root :: .nat run :: .nat session :: rest := arguments
    | throw s!"{sendJob}: its arguments are not a session's key, run and number and its orders"
  let some orders := Order.list? rest | throw s!"{sendJob}: its arguments hold no orders"
  let key : Key := { language, root }
  let mut count := 0
  let mut asked : Array (Nat × Nat) := #[]
  for order in orders do
    let (sent, hovered) ←
      match order with
      | .notice notice =>
        pure ((← LspApi.Job.send session notice).toOption.isSome, none)
      | .hover ticket path position =>
        match ← LspApi.Job.hover session path position with
        | .ok answer =>
          pure (true, some (ticket, answer.request))
        | .error _ =>
          pure (false, none)
      | .complete ticket path position =>
        pure ((← LspApi.Job.complete session ticket path position).toOption.isSome, none)
      | .resolve ticket completion index =>
        pure ((← LspApi.Job.resolve session ticket completion index).toOption.isSome, none)
      | .end =>
        pure ((← LspApi.Job.end session).toOption.isSome, none)
    if !sent then
      return sentCommand key run none asked
    if let some pair := hovered then
      asked := asked.push pair
    count := count + 1
  return sentCommand key run (some count) asked

/-- `lsp-started`: the session started, each document opened. -/
def startedCommand (call : Call) : EditorM Unit := do
  let .str language :: .str root :: .nat run :: rest := call.arguments | return
  let some started := Started.ofArguments? rest | return
  let was ← followed
  let some record := was.session? { language, root } | return
  unless record.run == run && record.phase == .starting do
    return
  let mut opened :=
    { record with
      phase := .started started, progress := .initial }
  for document in record.documents do
    opened ← openDocument opened document.buffer
  let flushed ← flush opened
  keep was (was.put flushed)
  publishStatus flushed

/-- `lsp-events`: a batch of the session's run, taken in. -/
def eventsCommand (call : Call) : EditorM Unit := do
  let .str language :: .str root :: .nat run :: rest := call.arguments | return
  let some batch := Batch.ofArguments? rest | return
  let was ← followed
  let some record := was.session? { language, root } | return
  if record.run != run then
    return
  let mut record := record
  let mut hovers : Array (Nat × String) := #[]
  let mut answers : Array LspApi.Event := #[]
  for event in batch.events do
    record := record.afterEvent event
    if let .diagnostics path version encoding items := event then
      record ← reportDiagnostics record path version encoding items
    if let .hover request _ contents _ := event then
      hovers := hovers.push (request, contents)
    if event matches .completion .. || event matches .resolved .. then
      answers := answers.push event
  keep was (was.put record)
  publishStatus record
  for (request, contents) in hovers do
    Hover.Shown.answered { language, root } run request contents
  for event in answers do
    match event with
    | .completion ticket encoding answer =>
      Completion.Listed.answered { language, root } run ticket encoding answer
    | .resolved ticket documentation =>
      Completion.Listed.resolved { language, root } run ticket documentation
    | _ =>
      pure ()

/-! ## Following buffers -/

/-- `followed` with the buffer of `pending` attached to the session of `key`:
the session made, and its job started, if there is none. -/
def attach (followed : Followed) (key : Key) (pending : Pending) : EditorM Followed := do
  match followed.session? key with
  | none =>
    let (record, _) := ({ key } : Record).attach pending.buffer pending.path
    startSession record
    publishStatus record
    return followed.put record
  | some record =>
    let (record, now) := record.attach pending.buffer pending.path
    let record ←
      if now then
        openDocument record pending.buffer
      else
        pure record
    let record ← flush record
    publishStatus record
    return followed.put record

/-- The command a finished `lsp-root` hands the loop: the root of the buffer
of `pending`, if it has one, taken in. An answer for a buffer gone, or whose
path or language changed since, is dropped. -/
def rootedCommand (pending : Pending) (root : Option String) : EditorM Unit := do
  let was ← followed
  let followed := { was with finding := was.finding.filter (· != pending) }
  let some held := (← editorState).buffer? ⟨pending.buffer⟩ | keep was followed
  let still :=
    (held.file.map (·.path.toString)) == some pending.path && held.language == some pending.language
  if !still then
    keep was followed
    return
  match root with
  | none =>
    keep was { followed with unrooted := followed.unrooted.push pending }
  | some root =>
    keep was (← attach followed { language := pending.language, root } pending)

/-- The arguments `lsp-root` is started with: the buffer, its path and its
language, then the root's markers after their count. -/
def rootArguments (pending : Pending) (markers : Array String) : List Argument :=
  [.nat pending.buffer, .str pending.path, .str pending.language, .nat markers.size] ++
    markers.toList.map .str

/-- `lsp-root`: the nearest directory of the file that holds one of the
markers, each directory's markers asked in order, or none. -/
def rootWork (arguments : List Argument) : Work := fun _ => do
  let .nat buffer :: .str path :: .str language :: .nat _ :: rest := arguments
    | throw s!"{rootJob}: its arguments are not a buffer, a path, a language and markers"
  let markers :=
    rest.filterMap fun argument =>
      match argument with
      | .str marker => some marker
      | _ => none
  let candidates : Array (String × System.FilePath) :=
    (RootRule.candidates path).toArray.flatMap fun (directory : String) =>
      markers.toArray.map fun (marker : String) =>
        let file := if directory.endsWith "/" then directory ++ marker else s!"{directory}/{marker}"
        ((directory, System.FilePath.mk file) : String × System.FilePath)
  let found ← Process.firstStamped (candidates.map (·.2))
  let root := found.bind fun file => (candidates.find? (·.2 == file)).map (·.1)
  return rootedCommand { buffer, path, language } root

/-- The resolve of the session at point's chosen candidate, asked when lsp
listed it with no documentation, it was not resolved yet and no resolve is
pending (`Completion.Delivered.toResolve`; the module docs, "Completion at
point"): kept pending with a fresh ticket and queued in its session's
outbox. -/
def resolveChosen : EditorM Unit := do
  let state ← editorState
  let some session := state.atPoint | return
  let was ← Completion.Listed.kept
  let some delivered := was.delivered | return
  if delivered.view != session.view.index then
    return
  let candidates := session.candidates
  let some (index, position) := candidates.chosenOrigin? | return
  let some asking := candidates.asking[index]? | return
  if
      index != delivered.index || asking.generation != delivered.generation ||
        asking.source != Completion.sourceName then
    return
  let some candidate := asking.answered[position]? | return
  let some item := delivered.toResolve position candidate.documentation.isSome | return
  let now ← followed
  let some record := now.session? delivered.key | return
  if record.run != delivered.run || record.started?.isNone then
    return
  let ticket := was.next
  Workspace.setUnscoped Completion.store
      { was with
        next := ticket + 1, delivered := some (delivered.asking ticket position) }
  keep now (now.put (← flush (record.queue (.resolve ticket delivered.ticket item))))

/-- The package's reconciler (the module docs): the plan of the publish
carried out, then the resolve of the chosen candidate asked
(`resolveChosen`). -/
def reconcile : EditorM Unit := do
  let state ← editorState
  let was ← followed
  let servers ← Extension.values Server
  let served (language : String) : Bool := (Server.choose servers language).isSome
  let shownServed :=
    state.windows.any fun window => ((state.buffer? window.buffer).bind (·.language)).any served
  if was.isEmpty && !shownServed then
    return
  let held (buffer : Nat) : Bool :=
    was.sessions.any fun record => record.documents.any (·.buffer == buffer)
  let mut facts : Array Facts := #[]
  for index in [0:state.buffers.size] do
    let some buffer := state.buffer? ⟨index⟩ | continue
    let revision ←
      if held index then
        buffer.text.revision
      else
        pure 0
    facts :=
      facts.push
        { buffer := index, path := buffer.file.map (·.path.toString), language := buffer.language
          shown := state.windows.any (·.buffer == ⟨index⟩), revision }
  let plan := Session.plan was facts served
  let mut now := plan.followed
  let mut left := false
  for (key, buffer) in plan.closes do
    let some record := now.session? key | continue
    let (record, closed, released) := record.close buffer
    releaseAll released
    if (state.buffer? ⟨buffer⟩).isSome then
      discard <| BufferId.setValue ⟨buffer⟩ Status.localName .null
      discard <| BufferId.setValue ⟨buffer⟩ Reported.localName .null
      discard <| BufferId.setLayer ⟨buffer⟩ Diagnostics.owner none
    left := true
    match closed with
    | .kept | .ending =>
      now := now.put (← flush record)
    | .cancel =>
      cancelJob (sessionKey key)
      now := now.drop key
    | .drop =>
      now := now.drop key
  if left then
    Diagnostics.Listed.regenerate
  for pending in plan.finds do
    let markers := ((Server.choose servers pending.language).map (·.root.markers)).getD #[]
    match
      ← startJob rootJob (rootArguments pending markers) (key := some (rootKey pending.buffer)) with
    | .ok () =>
      now := { now with finding := now.finding.push pending }
    | .error refusal =>
      refused refusal
  for (key, buffer) in plan.changes do
    let some record := now.session? key | continue
    now := now.put (← flush (← changeDocument record buffer))
  keep was now
  for record in now.sessions do
    publishStatus record
  resolveChosen

/-- What a save does (the module docs): the saved buffer's document synced,
then its save sent. -/
def saved (id : BufferId) : EditorM Unit := do
  let was ← followed
  let some record := was.sessions.find? (·.documents.any (·.buffer == id.index)) | return
  let record ← changeDocument record id.index
  keep was (was.put (← flush (record.saved id.index)))

/-- `record`, synced, with the hover at the cursor of `target`'s window
queued and kept pending (`Lsp/Hover.lean`), its position read against the
snapshot of the last version sent, in `started`'s encoding; or as it was,
with why not said. -/
def hoverOrder (record : Record) (started : Started) (target : Target) : EditorM Record := do
  let buffer := target.window.buffer.index
  let notOpened : EditorM Record := do
    message s!"{Hover.commandName}: the {record.key.language} server has not opened this buffer yet"
    return record
  let some document := record.document? buffer | notOpened
  let some last := document.sent.back? | notOpened
  let some source ← Float.sourceOf target.window.id | return record
  let position ←
    try
      (some <$> (Positions.positionOf ⟨last.snapshot⟩ started.encoding source.offset : EditorM _))
    catch error =>
      message s!"{Hover.commandName}: refused: {error.describe}"
      pure none
  let some position := position | return record
  let ticket := (← Hover.Shown.kept).next
  Workspace.setUnscoped Hover.store
      { next := ticket + 1
        pending :=
          some
            { ticket, key := record.key, run := record.run, view := target.window.id.index, buffer
              offset := source.offset, revision := source.revision } }
  return record.queue (.hover ticket document.path position)

/-- `lsp-hover` (the module docs, "Hover"): the hover at the cursor of the
focused window asked of its buffer's session, after its document is
synced, and kept pending (`Lsp/Hover.lean`); or why it is not. -/
def hoverCommand (call : Call) : EditorM Unit := do
  let target := call.target
  let buffer := target.window.buffer.index
  let was ← followed
  let some record := was.sessions.find? (·.documents.any (·.buffer == buffer))
    | message s!"{Hover.commandName}: no language server for this buffer"
  let some started := record.started?
    | message s!"{Hover.commandName}: the {record.key.language} server is {record.stateName}"
  let synced ← changeDocument record buffer
  let record ← hoverOrder synced started target
  keep was (was.put (← flush record))

/-- `record`, synced, with the completion of `order` at the cursor of the
session at point queued and kept asked (`Lsp/Completion.lean`). The
session's region and the cursor are read by `Completion.Listed.now?`, as
the answer's verdict reads them, and the cursor's position and the region,
from the session's start up to the cursor, are read against the snapshot of
the last version sent, in `started`'s encoding. None when no session is at
point, the document is not opened or the text port refuses a read. -/
def completeOrder (record : Record) (started : Started) (order : Editor.Completion.Order) :
    EditorM (Option Record) := do
  let some now ← Completion.Listed.now? | return none
  let some document := record.document? now.buffer | return none
  let some last := document.sent.back? | return none
  let some text := ((← editorState).buffer? ⟨now.buffer⟩).map (·.text) | return none
  try
    let lineStart ← text.motion .lineStart now.cursor
    let before ← text.slice lineStart now.cursor
    let position ← (Positions.positionOf ⟨last.snapshot⟩ started.encoding now.cursor : EditorM _)
    let start ← (Positions.positionOf ⟨last.snapshot⟩ started.encoding now.start : EditorM _)
    let was ← Completion.Listed.kept
    let ticket := was.next
    Workspace.setUnscoped Completion.store
        { was with
          next := ticket + 1
          asked :=
            some
              { ticket, key := record.key, run := record.run, view := now.view, buffer := now.buffer
                start := now.start, cursor := now.cursor, index := order.index
                generation := order.generation, region := { start, stop := position }, before } }
    return some (record.queue (.complete ticket document.path position))
  catch _ =>
    return none

/-- The command the job `lsp-complete` ends with (the module docs,
"Completion at point"): with the session at point open in the order's view
and its source at the order's generation, the completion asked of the
session following its buffer, after its document is synced; the source
answered with nothing when no started session holds the document or the
ask cannot be made; nothing done for a session closed or asked again. -/
def hand (order : Editor.Completion.Order) : EditorM Unit := do
  let state ← editorState
  let some session := state.atPoint | return
  if session.view != order.view then
    return
  let some asking := session.candidates.asking[order.index]? | return
  if asking.generation != order.generation then
    return
  let nothing : EditorM Unit :=
    EditorState.ask (.sourceAnswered order.view order.index order.generation false)
  let buffer := session.buffer.index
  let was ← followed
  let some record := was.sessions.find? (·.documents.any (·.buffer == buffer)) | nothing
  let some started := record.started? | nothing
  let synced ← changeDocument record buffer
  match ← completeOrder synced started order with
  | some queued =>
    keep was (was.put (← flush queued))
  | none =>
    keep was (was.put (← flush synced))
    nothing

/-- One session as `lsp-sessions` says it. -/
def sessionLine (record : Record) : String :=
  let count := record.documents.size
  s!"{record.key.language} {record.key.root} {record.stateName} ({count} buffer{if count == 1 then "" else "s"})"

/-- `lsp-sessions` (the module docs). -/
def sessionsCommand (_ : Call) : EditorM Unit := do
  let all := (← followed).sessions
  if all.isEmpty then
    message s!"{sessionsName}: none"
  else
    message s!"{sessionsName}: {"; ".intercalate (all.toList.map sessionLine)}"

/-- `lsp-restart` (the module docs): a new run of the focused buffer's
session, whatever its phase, its crash count 0 (`Record.restartAsked`),
started under the session's key, which cancels the run in progress and
ends its child; or, with no session following the buffer, says so. -/
def restartCommand (call : Call) : EditorM Unit := do
  let buffer := call.target.window.buffer.index
  let was ← followed
  let some record := was.sessions.find? (·.documents.any (·.buffer == buffer))
    | message s!"{restartName}: no language server for this buffer"
  let (fresh, released) := record.restartAsked
  releaseAll released
  keep was (was.put fresh)
  startSession fresh
  publishStatus fresh
  message s!"{restartName}: restarting the {record.key.language} server for {record.key.root}"

end Lsp.Session

namespace Lsp

open Editor
open Lsp.Session

/-- What the package `lsp` registers (the module docs): Lean's server at
`LspApi.Server`, the reconciler at `Editor.Reconciler`, the value before the
scene at `Editor.BeforeScene`, the save hook at `FilesApi.Saved`, the three
jobs, the session job's two commands, `lsp-sessions` with its ex name,
`lsp-restart` with its ex name,
`diagnostic-show`, the float's mode and `lsp-float-close`, with
`<Escape>` in normal state; the four motions to a diagnostic at
`Editor.Vocabulary.Motion`, with `] d`, `[ d`, `] e` and `[ e` bound to
them as motions; `diagnostics-list` with its ex
name `diagnostics`, `diagnostics-visit` and the list's mode; the mode
line's two segments; `lsp-hover`, with `K` in normal state; and the
at-point source `lsp`, asked in the mode `code`, the completion source
`lsp` and its job `lsp-complete`. -/
def setup : SetupM Unit := do
  Extension.add leanServer
  Extension.add ({ name := valueName, reconcile } : Reconciler)
  Extension.add Diagnostics.Shown.beforeScene
  Extension.add ({ name := valueName, saved } : FilesApi.Saved)
  Extension.workJob LspApi.Server sessionJob sessionWork (restarted := true)
  workJob sendJob sendWork (restarted := true)
  workJob rootJob rootWork (restarted := true)
  commandWith startedName startedCommand
  commandWith eventsName eventsCommand
  commandWith sessionsName sessionsCommand
  exCommand sessionsName sessionsName
  commandWith Session.restartName Session.restartCommand
  exCommand Session.restartName Session.restartName
  commandWith Diagnostics.Shown.showName Diagnostics.Shown.showCommand
  commandWith Float.closeName Float.closeCommand
  defineMode Float.floatMode
  bindKey "<Escape>" Float.closeName (states := [{ name := "normal" }]) (desc := "close the float")
  Extension.add Diagnostics.Motions.next
  Extension.add Diagnostics.Motions.previous
  Extension.add Diagnostics.Motions.nextError
  Extension.add Diagnostics.Motions.previousError
  bindMotion "] d" Diagnostics.Motions.nextName (desc := "Next diagnostic")
  bindMotion "[ d" Diagnostics.Motions.previousName (desc := "Previous diagnostic")
  bindMotion "] e" Diagnostics.Motions.nextErrorName (desc := "Next error")
  bindMotion "[ e" Diagnostics.Motions.previousErrorName (desc := "Previous error")
  commandWith Diagnostics.Listed.listName Diagnostics.Listed.listCommand
  exCommand Diagnostics.Listed.exName Diagnostics.Listed.listName
  commandWith Diagnostics.Listed.visitName Diagnostics.Listed.visitCommand
  defineMode Diagnostics.Listed.listMode
  defineSegment Diagnostics.diagnosticsSegment.name Diagnostics.diagnosticsSegment.fields
  defineSegment Diagnostics.serverSegment.name Diagnostics.serverSegment.fields
  commandWith Hover.commandName hoverCommand
  bindKey "K" Hover.commandName (states := [{ name := "normal" }]) (desc := "Show hover")
  defineAtPoint Completion.Listed.atPoint
  useAtPointIn "code" Completion.atPointName
  defineSource Completion.source
  workJob Completion.jobName (Editor.Completion.handing hand)

end Lsp
