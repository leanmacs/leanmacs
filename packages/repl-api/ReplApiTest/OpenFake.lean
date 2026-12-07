import BuffersApi
import Editor.Api
import Editor.Command.Call
import Editor.Extension
import Editor.Package
import Editor.Setup
import Editor.Store
import ReplApi.Arguments
import ReplApi.Backend
import ReplApi.Open

/-!
# The open fake: a model of the REPL taking an open request

A package, published for other packages' tests, that registers the REPL's
commands another package runs (`repl-open` and every name of
`ReplApi.runNames`), in place of the REPL's, so a backend package that opens
REPL buffers with `ReplApi.open` and runs the REPL's commands as aliases is
tested with no REPL in its set. It is the model of the open request: the
open contract (`ReplApiTest/Linked/OpenContract.lean`) holds it and the
REPL to the same properties.

- **`repl-open`** reads an open request (`Open.ofArguments?`) and keeps it
  (`requests`); anything else is refused, `OpenRefusal.notARequest`. It
  refuses as the REPL does, an unknown backend and a workspace context
  with no workspace at its root (`ReplApi.openingWorkspace`), each answered
  and said with `ReplApi.answerOpen`, and opens nothing. Otherwise it makes a
  buffer named as asked (`freeName`; `*repl: <backend>*` with no name), in
  the context's workspace, with the backend's minor mode, shown where the
  display rules say for the request's opener when `visit` and otherwise
  shown nowhere, starts the job `repl-open-fake-session`, and answers the
  request with that buffer (`ReplApi.answerOpen`), as the REPL answers. It
  draws nothing in the buffer.
- **The session job** starts the backend's session with the request's
  context, resume and tag and the buffer it made (`Start.buffer`), posts
  that it started, then loops on `next`, posting each batch, until the
  session's end or a refusal. The first input, if the request gives one, is
  queued at the open and ordered once the start has answered, never before
  and once.
- **`repl-send <text>`** in an opened buffer orders `text` as an input when
  the buffer's session is idle; mid-turn it is queued, as the REPL's send
  queues it, and ordered once after the turn ends (`Opened.advance`). With
  no text it says so, sending nothing: the fake has no input region.
- **`repl-interrupt`** orders an interrupt of the buffer's session.
- **The rest of `ReplApi.runNames`** (`repl-activate`, `repl-previous-input`,
  `repl-next-input`, `repl-next-turn`, `repl-previous-turn`) do nothing
  but be kept: the fake has no input region, history or turns to move
  through.
- **Closing an opened buffer** (`BuffersApi.Closing`) orders the stop,
  cancels the session job and drops the buffer's record.

Each order is handed to the backend by the job `repl-open-fake-order`. The
fake keeps, in unscoped stores, each request it took (`requests`), each
session's events, by buffer (`events`), each order it gave, by buffer
(`orders`), and each run of a command of `ReplApi.runNames`, with the
buffer it ran in and its arguments (`runs`), oldest first, so a backend's
test sees exactly which of the REPL's commands its aliases ran. What it
decides of a buffer's sends is pure (`Opened`), pinned by
`ReplApiTest.openFakeChecks`.
-/

namespace ReplApiTest.OpenFake

open Editor
open ReplApi
open ReplApi.Arguments

/-! ## The bookkeeping, pure -/

/-- What the fake keeps of one buffer it opened. -/
structure Opened where
  /-- The buffer's number. -/
  buffer : Nat
  /-- The request it was opened by. -/
  request : Open
  /-- The backend's number for its session, once started. -/
  session : Option Nat := none
  /-- Whether an input was ordered whose turn has not ended. -/
  busy : Bool := false
  /-- The inputs waiting for the turn in flight to end, oldest first. -/
  queued : Array String := #[]
  /-- Whether its session has ended. -/
  ended : Bool := false
  deriving DecidableEq, Repr, Inhabited

namespace Opened

/-- A buffer just opened by `request` as the buffer `buffer`: its first
input, if any, queued until the session starts. -/
def opening (buffer : Nat) (request : Open) : Opened :=
  { buffer, request, queued := request.input.toArray }

/-- `opened` with its oldest queued input ordered, and that input, when its
session is started and idle and has not ended; otherwise `opened` and
nothing. -/
def advance (opened : Opened) : Opened × Option String :=
  if opened.session.isNone || opened.busy || opened.ended then (opened, none)
  else
    match opened.queued[0]? with
    | some text =>
      ({ opened with
          queued := opened.queued.extract 1, busy := true },
        some text)
    | none => (opened, none)

/-- `opened` once its session `session` has started, advanced. -/
def started (opened : Opened) (session : Nat) : Opened × Option String :=
  advance { opened with session := some session }

/-- `opened` with `text` sent, advanced: ordered now when idle, queued
otherwise; refused, in words, once its session has ended. -/
def send (opened : Opened) (text : String) : Except String (Opened × Option String) :=
  if opened.ended then .error "the session has ended"
  else .ok (advance { opened with queued := opened.queued.push text })

/-- `opened` with `event` applied: a turn's end or the session's end idles
it. -/
def apply (opened : Opened) (event : ReplApi.Event) : Opened :=
  match event with
  | .turnEnded _ => { opened with busy := false }
  | .ended _ =>
    { opened with
      busy := false, ended := true }
  | _ => opened

/-- `opened` with `events` applied, then advanced. -/
def applied (opened : Opened) (events : Array ReplApi.Event) : Opened × Option String :=
  advance (events.foldl apply opened)

/-- `opened` once the reply to its order `order` came back: a refused input
idles it. -/
def ordered (opened : Opened) (order : Order) (taken : Bool) : Opened :=
  match order, taken with
  | .input _, false => { opened with busy := false }
  | _, _ => opened

/-- `opened` once its session has ended, however. -/
def endedNow (opened : Opened) : Opened :=
  { opened with
    busy := false, ended := true }

end Opened

/-! ## The stores -/

/-- An argument as a stored value. -/
def argumentValue : Argument → Value
  | .nat value => .nat value
  | .int value => .int value
  | .str value => .str value
  | .bool value => .bool value

/-- The argument a stored value stands for. -/
def valueArgument? : Value → Option Argument
  | .nat value => some (.nat value)
  | .int value => some (.int value)
  | .str value => some (.str value)
  | .bool value => some (.bool value)
  | _ => none

/-- A store of an array of values each written as arguments: `write` and
`read?` their codec, whole. -/
def argumentsStore {α : Type} (name : String) (write : α → List Argument)
    (read? : List Argument → Option α) : Store (Array α) :=
  { name, version := 1, initial := #[]
    encode := fun all => .list (all.toList.map fun item => .list ((write item).map argumentValue))
    decode := fun
      | .list items =>
        items.toArray.mapM fun
          | .list values => do
            read? (← values.mapM valueArgument?)
          | _ => none
      | _ => none }

/-- A buffer's record as arguments. -/
def Opened.toArguments (opened : Opened) : List Argument :=
  [.nat opened.buffer] ++ opened.request.toArguments ++
    (match opened.session with
    | none => [.bool false]
    | some session => [.bool true, .nat session]) ++
    [.bool opened.busy, .bool opened.ended] ++
    array (fun text => [.str text]) opened.queued

/-- A buffer's record read back, wholly. -/
def Opened.ofArguments? : List Argument → Option Opened
  | .nat buffer :: rest => do
    let (request, rest) ← Open.take? rest
    let (session, rest) ←
      match rest with
      | .bool false :: rest =>
        some (none, rest)
      | .bool true :: .nat session :: rest =>
        some (some session, rest)
      | _ =>
        none
    let .bool busy :: .bool ended :: rest := rest | none
    let (queued, rest) ←
      array?
          (fun
            | .str text :: rest => some (text, rest)
            | _ => none)
          rest
    if rest.isEmpty then
      some { buffer, request, session, busy, queued, ended }
    else
      none
  | _ => none

/-- Each buffer the fake opened and has not seen closed. -/
def openedStore : Store (Array Opened) :=
  argumentsStore "repl-api-open-fake" Opened.toArguments Opened.ofArguments?

/-- Each request the fake took, oldest first. -/
def requestStore : Store (Array Open) :=
  argumentsStore "repl-api-open-fake-requests" Open.toArguments Open.ofArguments?

/-- Each event a session sent, with its buffer, oldest first. -/
def eventStore : Store (Array (Nat × ReplApi.Event)) :=
  argumentsStore "repl-api-open-fake-events"
    (fun (buffer, event) => .nat buffer :: event.toArguments) fun
    | .nat buffer :: rest => (whole Event.take? rest).map (buffer, ·)
    | _ => none

/-- Each order the fake gave, with its buffer, oldest first. -/
def orderStore : Store (Array (Nat × Order)) :=
  argumentsStore "repl-api-open-fake-orders"
    (fun (buffer, order) => .nat buffer :: order.toArguments) fun
    | .nat buffer :: rest => (Order.ofArguments? rest).map (buffer, ·)
    | _ => none

/-- Each run of a command of `ReplApi.runNames`: the buffer it ran in, its
name and its arguments, oldest first. -/
def runStore : Store (Array (Nat × String × List Argument)) :=
  argumentsStore "repl-api-open-fake-runs"
    (fun (buffer, name, arguments) => .nat buffer :: .str name :: arguments) fun
    | .nat buffer :: .str name :: arguments => some (buffer, name, arguments)
    | _ => none

/-- Each request the fake took, oldest first. -/
def requests : EditorM (Array Open) := do
  return (← editorState).workspaces.getUnscoped requestStore

/-- Each event a session sent, with its buffer, oldest first. -/
def events : EditorM (Array (Nat × ReplApi.Event)) := do
  return (← editorState).workspaces.getUnscoped eventStore

/-- Each order the fake gave, with its buffer, oldest first. -/
def orders : EditorM (Array (Nat × Order)) := do
  return (← editorState).workspaces.getUnscoped orderStore

/-- Each run of a command of `ReplApi.runNames`, with the buffer it ran in
and its arguments, oldest first. -/
def runs : EditorM (Array (Nat × String × List Argument)) := do
  return (← editorState).workspaces.getUnscoped runStore

/-- Keeps the run of the command `name` with `call`. -/
def keepRun (name : String) (call : Call) : EditorM Unit := do
  let held := (← editorState).workspaces.getUnscoped runStore
  Workspace.setUnscoped runStore (held.push (call.target.window.buffer.index, name, call.arguments))

/-- The record of the buffer `buffer`, if the fake opened it. -/
def opened? (buffer : Nat) : EditorM (Option Opened) := do
  return ((← editorState).workspaces.getUnscoped openedStore).find? (·.buffer == buffer)

/-- Keeps `opened` in place of its buffer's. -/
def save (opened : Opened) : EditorM Unit := do
  let all := (← editorState).workspaces.getUnscoped openedStore
  Workspace.setUnscoped openedStore (all.filter (·.buffer != opened.buffer) |>.push opened)

/-! ## The jobs and their commands -/

/-- The session job. -/
def sessionJob : String :=
  "repl-open-fake-session"

/-- The order job. -/
def orderJob : String :=
  "repl-open-fake-order"

/-- The command the session job posts its start with. -/
def startedName : String :=
  "repl-open-fake-started"

/-- The command the session job posts each batch with. -/
def eventsName : String :=
  "repl-open-fake-events"

/-- The most batches a session takes. -/
def takeLimit : Nat :=
  1000000000

/-- The key of the session job of the buffer `buffer`. -/
def sessionKey (buffer : Nat) : String :=
  s!"{sessionJob} {buffer}"

/-- Starts the order job with `order` for `opened`'s session, and keeps the
order; nothing before the session has started. -/
def dispatch (opened : Opened) (order : Order) : EditorM Unit := do
  let some session := opened.session | return
  let held := (← editorState).workspaces.getUnscoped orderStore
  Workspace.setUnscoped orderStore (held.push (opened.buffer, order))
  discard <|
      startJob orderJob
        ([.nat opened.buffer, .str opened.request.backend, .nat session] ++ order.toArguments)

/-- Keeps `opened` and orders the input it gives to order now, if any. -/
def settle (result : Opened × Option String) : EditorM Unit := do
  let (opened, now) := result
  save opened
  if let some text := now then
    dispatch opened (.input text)

/-- The command the order job finishes with: the reply applied. -/
def orderedCommand (buffer : Nat) (order : Order) (taken : Bool) : EditorM Unit := do
  let some opened ← opened? buffer | return
  settle (opened.ordered order taken).advance

/-- The command the session job finishes with: the session ended. -/
def endedCommand (buffer : Nat) : EditorM Unit := do
  let some opened ← opened? buffer | return
  save opened.endedNow

/-- The session job (the module docs). -/
def sessionWork (backends : Array Backend) (arguments : List Argument) : Work := fun _ => do
  let .nat buffer :: .str name :: rest := arguments
    | throw s!"{sessionJob}: its arguments are not a buffer, a backend and a start"
  let some (context, rest) := Context.take? rest | throw s!"{sessionJob}: no context"
  let some (resume, rest) := optionalString? rest | throw s!"{sessionJob}: no resume"
  let some (tag, []) := optionalString? rest | throw s!"{sessionJob}: no tag"
  let some backend := Backend.choose backends name | return endedCommand buffer
  match ← backend.start { context, resume, tag, buffer := some buffer } with
  | .error _ =>
    return endedCommand buffer
  | .ok started =>
    post { command := startedName, arguments := [.nat buffer, .nat started.session] }
    for _ in [0:takeLimit] do
      match ← backend.next started.session with
      | .error _ =>
        return endedCommand buffer
      | .ok batch =>
        post { command := eventsName, arguments := .nat buffer :: batch.toArguments }
        if batch.events.any (· matches .ended _) then
          return endedCommand buffer
    return endedCommand buffer

/-- The order job: hands the session its order and finishes with whether it
was taken. -/
def orderWork (backends : Array Backend) (arguments : List Argument) : Work := fun _ => do
  let .nat buffer :: .str name :: .nat session :: rest := arguments
    | throw s!"{orderJob}: its arguments are not a buffer, a backend, a session and an order"
  let some order := Order.ofArguments? rest | throw s!"{orderJob}: no order"
  let some backend := Backend.choose backends name | return orderedCommand buffer order false
  let reply ← backend.order session order
  return orderedCommand buffer order (reply matches .ok _)

/-- `repl-open-fake-started <buffer> <session>`. -/
def startedCommand (call : Call) : EditorM Unit := do
  let [.nat buffer, .nat session] := call.arguments | return
  let some opened ← opened? buffer | return
  settle (opened.started session)

/-- `repl-open-fake-events <buffer> <batch>`: the batch kept and applied. -/
def eventsCommand (call : Call) : EditorM Unit := do
  let .nat buffer :: rest := call.arguments | return
  let some batch := Batch.ofArguments? rest | return
  let held := (← editorState).workspaces.getUnscoped eventStore
  Workspace.setUnscoped eventStore (held ++ batch.events.map (buffer, ·))
  let some opened ← opened? buffer | return
  settle (opened.applied batch.events)

/-! ## The commands -/

/-- Keeps `request` among those the fake took. -/
def keep (request : Open) : EditorM Unit := do
  let held := (← editorState).workspaces.getUnscoped requestStore
  Workspace.setUnscoped requestStore (held.push request)

/-- The fake's `repl-open` (the module docs). -/
def openCommand (call : Call) : EditorM Unit := do
  let some request := Open.ofArguments? call.arguments | answerOpen (.error .notARequest)
  keep request
  let some backend ←
    Backend.named request.backend | answerOpen (.error (.noBackend request.backend))
  let workspace ←
    match ← openingWorkspace request.context with
    | .ok workspace =>
      pure workspace
    | .error refusal =>
      answerOpen (.error refusal)
      return
  let name := (← editorState).freeName (request.name.getD s!"*repl: {backend.name}*")
  let .ok id ← createBuffer name "" | answerOpen (.error .notMade)
  if let some workspace := workspace then
    Workspace.setBufferWorkspace id workspace.location
  if let some mode := backend.minorMode then
    discard <| id.addMinorMode mode
  save (Opened.opening id.index request)
  match
    ←
      startJob sessionJob
          ([.nat id.index, .str backend.name] ++ request.context.toArguments ++
            optionalString request.resume ++
            optionalString request.tag)
          (key := some (sessionKey id.index)) with
  | .error refusal =>
    message s!"{openName}: {refusal.describe}"
  | .ok () =>
    pure ()
  if request.visit then
    discard <| id.display call.target.window.id request.opener
  answerOpen (.ok id)

/-- The fake's `repl-send <text>` (the module docs). -/
def sendCommand (call : Call) : EditorM Unit := do
  keepRun sendName call
  let some opened ←
    opened?
        call.target.window.buffer.index | message s!"{sendName}: {call.target.buffer.name} is not a REPL buffer"
  let text :=
    match call.arguments with
    | .str text :: _ => text.trimAscii.toString
    | _ => ""
  if text.isEmpty then
    message s!"{sendName}: the open fake sends only a text"
    return
  match opened.send text with
  | .ok result =>
    settle result
  | .error words =>
    message s!"{sendName}: {words}"

/-- The fake's `repl-interrupt`: orders an interrupt of the buffer's
session. -/
def interruptCommand (call : Call) : EditorM Unit := do
  keepRun interruptName call
  let some opened ←
    opened?
        call.target.window.buffer.index | message s!"{interruptName}: {call.target.buffer.name} is not a REPL buffer"
  dispatch opened .interrupt

/-- What closing a buffer does: an opened buffer's session is ordered to
stop, its session job cancelled and its record dropped. -/
def closing (id : BufferId) : EditorM Unit := do
  let some opened ← opened? id.index | return
  unless opened.ended do
    dispatch opened .stop
  cancelJob (sessionKey id.index)
  let all := (← editorState).workspaces.getUnscoped openedStore
  Workspace.setUnscoped openedStore (all.filter (·.buffer != id.index))

/-- The open fake as a package (the module docs). -/
def package : Package :=
  { name := "repl-api-open-fake"
    setup := do
      commandWith openName openCommand
      commandWith sendName sendCommand
      commandWith interruptName interruptCommand
      for name in runNames do
        unless name == sendName || name == interruptName do
          commandWith name (keepRun name)
      commandWith startedName startedCommand
      commandWith eventsName eventsCommand
      Extension.workJob ReplApi.Backend sessionJob sessionWork
      Extension.workJob ReplApi.Backend orderJob orderWork
      Extension.add ({ name := "repl-api-open-fake", closing } : BuffersApi.Closing) }

end ReplApiTest.OpenFake
