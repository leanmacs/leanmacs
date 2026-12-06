import Editor.Store
import Repl.Landing
import Repl.Transcript
import ReplApi.Arguments

/-!
# A REPL's record

What the REPL keeps of each of its buffers (docs/design/repl.md, "The REPL
buffer"), pure: the REPL's number, its buffer, its backend's name and the
context its sessions start in; its session's number while one is started;
where the session is (`Phase`: starting, open, or ended and how); where its
turn is (`TurnState`: idle, an input on its way, or a turn in flight);
whether a restart waits for the session's end; the transcript, the
session's status fields, and the landings of its sends
(`Repl/Landing.lean`).

- **A session's end** (`Record.ended`) notes `session ended: <how>`, unless
  the session already said its end, closes every turn not yet ended
  (`Transcript.close`, `failed: the session ended`), and forgets the
  session, the turn and the landings.
- **An order's reply** (`Record.ordered`): an accepted input puts the
  waiting turn in flight. A refused input of the record's own session
  closes its turn `failed: not taken`, notes `<command>: <refusal>` and
  takes the turn back to idle; one of an earlier session, whose turns its
  end has closed already, is only noted, so the current session's turn is
  left alone. Any other refusal is noted.
- **A session's events** (`Record.apply`, `Record.applyBatch`) reach the
  transcript (`Transcript.apply`), and move the record: a turn's start
  puts the turn in flight and its end idles it; a status replaces each
  field of the record's status of its name in place and appends a field
  of a new name (`mergeFields`); the session's end ends the phase in its
  words (`Ending.words`) and idles the turn.
- **A start** (`Record.started`) opens a starting record with its
  session's number; a record that is no longer starting ignores it.
- **A restart** (`Record.restarted`) starts afresh in the same record:
  starting, idle, no session, no landing and no restart waiting, the
  transcript noted `session restarted`. `repl-restart` restarts an ended
  record at once, and an open one once its session's end arrives.
- **A send** (`Record.send`) is refused, in this order, while the session
  is starting (`the session is not started yet`), once it has ended
  (`the session has ended`), and while an input waits for its turn or a
  turn is in flight (`a turn is in flight`); accepted, the input is
  written as a turn waiting for its start and the turn is `pending`.
- **A clear** (`Record.clear`) empties the transcript and drops the
  landings, refused while a turn waits or is in flight.
- **A send's landing** (`Record.land`) replaces its view's, and a turn has
  ended once its ending is written or the session has ended
  (`Record.turnEnded`), which is what a landing's step is told.

`Repl.lean` reads a record, calls one of these and writes the result.

The records are kept in the unscoped store `repl-sessions` (`store`), so
they survive a reload of config, and are not kept across a restart, where
their buffers are gone too. A record is written as command arguments with
repl-api's codec (`ReplApi/Arguments.lean`), its transcript's items among
them, their rich content through the core's (`Editor.RichText.toArguments`),
and kept in the store as those arguments mapped one to one to a `Value`
(`Record.encode`), so no second codec of an item, or of rich content, is
written.

Pinned by `ReplTest.recordChecks`.
-/

namespace Repl

open ReplApi
open ReplApi.Arguments
open Editor (Argument Store Value)

/-- Where a REPL's session is. -/
inductive Phase where
  /-- Its start is on its way. -/
  | starting
  /-- It is open: it takes input. -/
  | «open»
  /-- It has ended, as `how` says. -/
  | ended (how : String)
  deriving DecidableEq, Repr, Inhabited

/-- Where a REPL's turn is. -/
inductive TurnState where
  /-- No input is on its way and no turn is in flight. -/
  | idle
  /-- An input was sent and the backend has not yet taken it. -/
  | pending
  /-- The backend took the input, and the turn has not ended. -/
  | inFlight
  deriving DecidableEq, Repr, Inhabited

/-- What the REPL keeps of one of its buffers (the module docs). -/
structure Record where
  /-- The REPL's number. -/
  number : Nat
  /-- Its buffer's number. -/
  buffer : Nat
  /-- Its backend's name. -/
  backend : String
  /-- What its sessions are started in. -/
  context : Context
  /-- The backend's number for its session, once started. -/
  session : Option Nat := none
  /-- Where its session is. -/
  phase : Phase := .starting
  /-- Where its turn is. -/
  turn : TurnState := .idle
  /-- Whether a restart waits for the session's end to start a fresh one. -/
  restarting : Bool := false
  /-- What its buffer shows above the marker. -/
  transcript : Transcript := {}
  /-- Its session's status fields, each the latest of its name. -/
  status : Array Field := #[]
  /-- The landings of its sends, one a view at most. -/
  landings : Array Landing := #[]
  deriving DecidableEq, Repr, Inhabited

/-- `record` once its session has ended, as `how` says (the module docs). -/
def Record.ended (record : Record) (how : String) : Record :=
  let record :=
    match record.phase with
    | .ended _ => record
    | _ =>
      { record with
        transcript := record.transcript.note s!"session ended: {how}", phase := .ended how }
  { record with
    turn := .idle, session := none, landings := #[]
    transcript := record.transcript.close Transcript.sessionEndedWords }

/-- `record` with the reply `reply` of its session `session` to the order
`order`, sent by the command `sender`, applied (the module docs). -/
def Record.ordered (record : Record) (session : Nat) (sender : String) (order : Order)
    (reply : Except Refusal Unit) : Record :=
  match order, reply with
  | .input _, .ok () =>
    if record.turn == .pending then { record with turn := .inFlight } else record
  | .input _, .error refusal =>
    if record.session == some session then
      { record with
        turn := .idle
        transcript :=
          (record.transcript.close Transcript.notTakenWords).note s!"{sender}: {refusal.describe}" }
    else { record with transcript := record.transcript.note s!"{sender}: {refusal.describe}" }
  | _, .error refusal =>
    { record with transcript := record.transcript.note s!"{sender}: {refusal.describe}" }
  | _, .ok () => record

/-- `fields` with each of `changed` in place of the one of its name, or
after them. -/
def mergeFields (fields changed : Array Field) : Array Field :=
  changed.foldl
    (fun held field =>
      if held.any (·.name == field.name) then
        held.map fun old => if old.name == field.name then field else old
      else held.push field)
    fields

/-- `record` with its session's event `event` applied (the module docs). -/
def Record.apply (record : Record) (event : Event) : Record :=
  let record := { record with transcript := record.transcript.apply event }
  match event with
  | .turnStarted => { record with turn := .inFlight }
  | .turnEnded _ => { record with turn := .idle }
  | .status fields => { record with status := mergeFields record.status fields }
  | .ended how =>
    { record with
      phase := .ended (Ending.words how), turn := .idle }
  | _ => record

/-- `record` with every event of `batch` applied, in order. -/
def Record.applyBatch (record : Record) (batch : Batch) : Record :=
  batch.events.foldl Record.apply record

/-- `record` once its session `session` has started (the module docs). -/
def Record.started (record : Record) (session : Nat) : Record :=
  match record.phase with
  | .starting =>
    { record with
      session := some session, phase := .open }
  | _ => record

/-- `record` restarted (the module docs). -/
def Record.restarted (record : Record) : Record :=
  { record with
    phase := .starting, turn := .idle, session := none, restarting := false, landings := #[]
    transcript := record.transcript.note "session restarted" }

/-- Why a send or a clear is refused. -/
inductive Refused where
  /-- The session's start is on its way. -/
  | notStarted
  /-- The session has ended. -/
  | ended
  /-- An input waits for its turn's start, or a turn is in flight. -/
  | inFlight
  deriving DecidableEq, Repr, Inhabited

/-- What a refusal says after the command's name. -/
def Refused.words : Refused → String
  | .notStarted => "the session is not started yet"
  | .ended => "the session has ended"
  | .inFlight => "a turn is in flight"

/-- `record` with the input `text` sent, or why not (the module docs). -/
def Record.send (record : Record) (text : String) : Except Refused Record :=
  match record.phase with
  | .starting => .error .notStarted
  | .ended _ => .error .ended
  | .open =>
    if record.turn != .idle then .error .inFlight
    else
      .ok
        { record with
          transcript := record.transcript.send text, turn := .pending }

/-- `record` with its transcript emptied and its landings dropped, or why
not (the module docs). -/
def Record.clear (record : Record) : Except Refused Record :=
  if record.turn != .idle then .error .inFlight
  else
    .ok
      { record with
        transcript := record.transcript.clear, landings := #[] }

/-- `record` with `landing` in place of its view's landing. -/
def Record.land (record : Record) (landing : Landing) : Record :=
  { record with landings := (record.landings.filter (·.view != landing.view)).push landing }

/-- Whether `record`'s turn `turn` has ended: its ending is written, or the
session has ended. -/
def Record.turnEnded (record : Record) (turn : Nat) : Bool :=
  (record.transcript.turns[turn]?.any (·.ending.isSome)) || record.phase matches .ended _

/-- An optional number: `false`, or `true` and the number. -/
private def optionalNat : Option Nat → List Argument
  | none => [.bool false]
  | some value => [.bool true, .nat value]

/-- An optional number off the front of `arguments`, and the rest. -/
private def optionalNat? : List Argument → Option (Option Nat × List Argument)
  | .bool false :: rest => some (none, rest)
  | .bool true :: .nat value :: rest => some (some value, rest)
  | _ => none

/-- A phase as arguments: its word, and an end's words. -/
def Phase.toArguments : Phase → List Argument
  | .starting => [.str "starting"]
  | .open => [.str "open"]
  | .ended how => [.str "ended", .str how]

/-- A phase off the front of `arguments`, and the rest. -/
def Phase.take? : List Argument → Option (Phase × List Argument)
  | .str "starting" :: rest => some (.starting, rest)
  | .str "open" :: rest => some (.open, rest)
  | .str "ended" :: .str how :: rest => some (.ended how, rest)
  | _ => none

/-- A turn's state as arguments: its word. -/
def TurnState.toArguments : TurnState → List Argument
  | .idle => [.str "idle"]
  | .pending => [.str "pending"]
  | .inFlight => [.str "inFlight"]

/-- A turn's state off the front of `arguments`, and the rest. -/
def TurnState.take? : List Argument → Option (TurnState × List Argument)
  | .str "idle" :: rest => some (.idle, rest)
  | .str "pending" :: rest => some (.pending, rest)
  | .str "inFlight" :: rest => some (.inFlight, rest)
  | _ => none

/-- A turn as arguments: its input, whether it started, its items, then its
ending, if any. -/
def Turn.toArguments (turn : Turn) : List Argument :=
  [.str turn.input, .bool turn.started] ++ array Item.toArguments turn.items ++
    match turn.ending with
    | none => [.bool false]
    | some ending => .bool true :: ending.toArguments

/-- A turn off the front of `arguments`, and the rest. -/
def Turn.take? : List Argument → Option (Turn × List Argument)
  | .str input :: .bool started :: rest => do
    let (items, rest) ← array? Item.take? rest
    match rest with
    | .bool false :: rest =>
      return ({ input, started, items }, rest)
    | .bool true :: rest =>
      let (ending, rest) ← TurnEnding.take? rest
      return ({ input, started, items, ending := some ending }, rest)
    | _ =>
      none
  | _ => none

/-- A block as arguments: its kind's word, then its fields. -/
def Block.toArguments : Block → List Argument
  | .opening items => .str "opening" :: array Item.toArguments items
  | .turn held => .str "turn" :: held.toArguments
  | .note text => [.str "note", .str text]

/-- A block off the front of `arguments`, and the rest. -/
def Block.take? : List Argument → Option (Block × List Argument)
  | .str "opening" :: rest => do
    let (items, rest) ← array? Item.take? rest
    return (.opening items, rest)
  | .str "turn" :: rest => do
    let (held, rest) ← Turn.take? rest
    return (.turn held, rest)
  | .str "note" :: .str text :: rest => some (.note text, rest)
  | _ => none

/-- A landing as arguments: its view, its turn, where it placed the cursor
and its stage's word. -/
def Landing.toArguments (landing : Landing) : List Argument :=
  [.nat landing.view, .nat landing.turn, .nat landing.placed,
    .str
      (match landing.stage with
      | .awaiting => "awaiting"
      | .landed => "landed")]

/-- A landing off the front of `arguments`, and the rest. -/
def Landing.take? : List Argument → Option (Landing × List Argument)
  | .nat view :: .nat turn :: .nat placed :: .str "awaiting" :: rest =>
    some ({ view, turn, placed, stage := .awaiting }, rest)
  | .nat view :: .nat turn :: .nat placed :: .str "landed" :: rest =>
    some ({ view, turn, placed, stage := .landed }, rest)
  | _ => none

/-- A record as arguments: its fields in order, each array counted. -/
def Record.toArguments (record : Record) : List Argument :=
  [.nat record.number, .nat record.buffer, .str record.backend] ++ record.context.toArguments ++
    optionalNat record.session ++
    record.phase.toArguments ++
    record.turn.toArguments ++
    [.bool record.restarting] ++
    array Block.toArguments record.transcript.blocks ++
    Field.arrayToArguments record.status ++
    array Landing.toArguments record.landings

/-- A record off the front of `arguments`, and the rest. -/
def Record.take? : List Argument → Option (Record × List Argument)
  | .nat number :: .nat buffer :: .str backend :: rest => do
    let (context, rest) ← Context.take? rest
    let (session, rest) ← optionalNat? rest
    let (phase, rest) ← Phase.take? rest
    let (turn, rest) ← TurnState.take? rest
    let .bool restarting :: rest := rest | none
    let (blocks, rest) ← array? Block.take? rest
    let (status, rest) ← array? Field.take? rest
    let (landings, rest) ← array? Landing.take? rest
    return ({
          number, buffer, backend, context, session, phase, turn, restarting
          transcript := { blocks }, status, landings },
        rest)
  | _ => none

/-- The record `arguments` are, wholly. -/
def Record.ofArguments? (arguments : List Argument) : Option Record :=
  whole Record.take? arguments

/-- An argument as a tree: each kind as the tree of its kind. -/
def argumentValue : Argument → Value
  | .nat value => .nat value
  | .int value => .int value
  | .str value => .str value
  | .bool value => .bool value

/-- The argument a tree stands for, if it is one `argumentValue` makes. -/
def valueArgument? : Value → Option Argument
  | .nat value => some (.nat value)
  | .int value => some (.int value)
  | .str value => some (.str value)
  | .bool value => some (.bool value)
  | _ => none

/-- A record as a tree: its arguments, each mapped to a tree (the module
docs). -/
def Record.encode (record : Record) : Value :=
  .list (record.toArguments.map argumentValue)

/-- The record a tree stands for, if any. -/
def Record.decode : Value → Option Record
  | .list values => do
    Record.ofArguments? (← values.mapM valueArgument?)
  | _ => none

/-- Every REPL's record, in the unscoped store `repl-sessions`, not kept
across a restart (the module docs). -/
def store : Store (Array Record) :=
  { name := "repl-sessions", version := 1, initial := #[]
    encode := fun all => .list (all.toList.map Record.encode)
    decode := fun
      | .list items => items.toArray.mapM Record.decode
      | _ => none }

end Repl
