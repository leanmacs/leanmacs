import Editor.Api
import Editor.BeforeScene
import Editor.Command.Call
import Editor.Extension
import Editor.Store
import TransientApi
import TransientMenu.Menu

/-!
# The transient's commands

The implementation of `transient-api`: the commands `transient-open`
(`TransientApi.openName`) and `transient-recompute`
(`TransientApi.recomputeName`), the four the open menu's keys run, and a
value before the scene (`staleScene`), over the editor API
(`Editor/Api.lean`), the core's key capture (`Editor/KeyCapture.lean`) and
the hook before each scene (`Editor/BeforeScene.lean`).

## The commands

- **`transient-open`**, handed a transient's name, reads the transient at
  the point (`Extension.named`); a name nobody registered is said,
  `transient-open: no transient named <name>`. It computes the transient in
  its origin (`Transient.computeIn`), the window it was called in, or the
  origin of the menu it was called from; a provider not registered, or a
  malformed computed transient, is said, `transient-open: <problem>`, and
  nothing opens. It closes a float a transient left open, takes the values
  remembered for the name, or else the provider's initial values
  (`Provided.initial`), or none, writes the computed menu (`Menu.render`) and its spans (`Menu.draw`) into the transient's
  own buffer, made once,
  read-only, under the first free name of `*transient: <name>*` and kept
  for the session, and opens it in a transient float docked at the bottom
  edge of the tiled area (`Floating.At.bottom`), across its full width and
  as many rows tall as the menu has lines (`Menu.rowCount`), focused; the
  window it was called in is its origin. The menu's groups are side by
  side when the display lays those lines across the float unwrapped
  (`BufferId.fitsAtBottom`), and stacked otherwise. The layout and the
  height are chosen at the opening and at each recompute: a redraw for a
  value keeps both while the same rows are drawn (`Menu.drawnRows`); a
  value that shows or hides a row lays the menu out again as a recompute
  does, re-placing the float from the same origin, focused, when its
  number of lines changed. A value set later that is wider than the frame makes its row
  wrap, and the menu's last row is then hidden until the menu is opened
  again. The float's size share is unused, so resizing it does nothing.
  It then captures the
  float's keys (`ViewId.capture`, labelled with the transient's name): each
  infix's key runs `transient-infix` with its index, each suffix's
  `transient-suffix` with its index, and the quit keys
  (`TransientApi.quitKeys`) `transient-quit`. Any other key is said by the
  core as not bound in the transient, and the menu stays. Once the menu is
  kept, it runs the provider's refresh (`Transient.refreshIn`), which may
  start a read: the menu never waits for one.
- **`transient-recompute`**, handed a transient's name, acts only when that
  transient's menu is open, and otherwise does nothing and says nothing (a
  read that lands after the menu closed). It computes the transient again in
  the origin, keeps the values chosen that it still declares
  (`Chosen.keptFor`), chooses the layout again and rewrites the menu, and
  captures the float's keys again for the new rows. When the menu's number
  of lines (`Menu.rowCount`) changed, it closes the float and floats the
  buffer again at the bottom edge, as tall as the new menu, focused, from
  the same origin: the core has no way to resize a float. A malformed
  result is said, `transient-recompute: <problem>`, and the menu stays as it
  was. While a prompt is open (one asked from the menu, which the float
  re-placed would take from under it) it only marks the menu stale
  (`Open.stale`).
- **`transient-menu-stale`**, the value before the scene (`staleScene`,
  `Editor.BeforeScene`): at each publish, once no prompt is open, it
  recomputes a stale menu as `transient-recompute` does, whether the prompt
  was answered or cancelled. So the menu is redrawn in the scene of the
  step that closed the prompt, before the answer's command runs, which
  names its option by key for that reason.
- **`transient-infix`**, with an infix's index: an infix that does not
  apply (`Transient.infixApplies`) says
  `transient-infix: <description> does not apply` and changes nothing, the
  float kept and focused and its keys captured; a switch is toggled and the
  menu redrawn; a choice with no candidates says
  `transient-infix: <description> has no values to choose from` and
  changes nothing; a choice that cycles (`Infix.cycles` with `cycleLimit`,
  3: forced, or `auto` with at most 3 candidates) moves to its next
  candidate (`Chosen.cycle`) and the menu is redrawn; any other option or
  choice asks for its value through the prompt, labelled with its
  description, holding its value and completing from its candidates
  (`Infix.sources`), with `transient-option` and the infix's key as the
  continuation. The prompt is asked from the float, which stays open
  ("Opening and closing a prompt is no move", `Editor/State.lean`),
  re-placed above the minibuffer's strip while the prompt shrinks the
  tiled area, and the focus comes back to it.
- **`transient-option`**, with the answer and the option's key: the value
  of the option or choice of that key in the transient as it is now is
  set, the empty answer unsetting it, and the menu redrawn; an answer for a
  key the transient no longer has changes nothing. An answer that lands
  after its row stopped applying (a recompute under the prompt) is still
  set: the prompt was asked while the row applied. An answer a choice does
  not offer (`Infix.accepts`) is said,
  `transient-option: <answer> is not one of <description>'s values`, and
  changes nothing; an option takes any text.
- **`transient-suffix`**, with a suffix's index: a suffix that does not
  apply (`Transient.suffixApplies`) says
  `transient-suffix: <description> does not apply` and changes nothing;
  otherwise the values chosen, every one, are remembered for the
  transient's name, the float is closed, which drops the
  capture with its view, the origin is focused, and the suffix's command
  runs there (`runCommand`) with the values chosen of the infixes that
  apply as its call's arguments (`Chosen.handed`, `Chosen.callArguments`); a command of no registered name is said,
  `<command>: no such command`. It is one command, so a refusal rolls it
  back to the open menu.
- **`transient-quit`**: the float is closed and the origin focused, nothing
  runs, and nothing is remembered: the values from before the menu opened
  stay.

Each but `transient-open` and `transient-recompute` acts only on the menu
open in the window it is called in, on the transient as computed, and says
`<name>: no transient is open` otherwise.

## The record

What the commands keep (`Record`), in an unscoped store with no codec
(`recordStore`), so for the session alone: the values chosen when each
transient's last suffix ran, those of rows that did not apply included
(`remembered`), each transient's buffer (`buffers`),
and the menu open (`open?`): its name, its origin, its float, its buffer,
the values chosen so far, whether its groups are side by side, the
transient as computed (`Transient.encode`) and whether a recompute waits on
a prompt.

Pinned by `TransientMenuTest.commandChecks` on the loop's driver, and by
the interface's contract (`TransientMenuTest.compiledChecks`).
-/

namespace TransientMenu

open Editor
open TransientApi

/-- The name of the command an infix's key runs. -/
def infixName : String :=
  "transient-infix"

/-- The name of the command an option's prompt answers. -/
def optionName : String :=
  "transient-option"

/-- The name of the command a suffix's key runs. -/
def suffixName : String :=
  "transient-suffix"

/-- The name of the command a quit key runs. -/
def quitName : String :=
  "transient-quit"

/-- The most candidates a choice that leaves it to the implementation
(`Infix.Pick.auto`) may have to cycle on its key: one with more is read with
completion ("The commands", in the module docs). -/
def cycleLimit : Nat :=
  3

/-- The menu open: the transient's name, the window it was opened from,
its float, its buffer, the values chosen so far, its layout, the transient
as computed, and whether a recompute waits on a prompt. -/
structure Open where
  /-- The transient's name. -/
  name : String
  /-- The window it was opened from. -/
  origin : ViewId
  /-- The float its menu is drawn in. -/
  float : ViewId
  /-- The buffer its menu is written in. -/
  buffer : BufferId
  /-- The values chosen so far. -/
  chosen : Chosen
  /-- Whether its groups are drawn side by side. -/
  columns : Bool := false
  /-- The transient as its provider computed it, or as declared: what is
  drawn and what its keys run. -/
  transient : Transient
  /-- Whether a recompute landed while a prompt asked from the menu was
  open, and waits for the answer. -/
  stale : Bool := false
  deriving DecidableEq, Repr

/-- What the commands keep for the session ("The record", in the module
docs). -/
structure Record where
  /-- The values each transient's last suffix ran with, by name. -/
  remembered : Array (String × Array String) := #[]
  /-- Each transient's buffer, by name. -/
  buffers : Array (String × BufferId) := #[]
  /-- The menu open, if one is. -/
  open? : Option Open := none
  deriving DecidableEq, Repr

namespace Record

/-- The strings of a tree of strings; `none` for any other tree. -/
def stringsOf : Value → Option (Array String)
  | .list items =>
    items.toArray.mapM fun
      | .str text => some text
      | _ => none
  | _ => none

/-- The tree of strings `texts`. -/
def strings (texts : Array String) : Value :=
  .list (texts.toList.map Value.str)

/-- `record` as a tree. -/
def encode (record : Record) : Value :=
  .record
    [("remembered",
        .list
          (record.remembered.toList.map fun (name, chosen) => .list [.str name, strings chosen])),
      ("buffers",
        .list
          (record.buffers.toList.map fun (name, buffer) => .list [.str name, .nat buffer.index])),
      ("open",
        match record.open? with
        | none => .null
        | some opened =>
          .list
            [.str opened.name, .nat opened.origin.index, .nat opened.float.index,
              .nat opened.buffer.index, strings opened.chosen.arguments, .bool opened.columns,
              opened.transient.encode, .bool opened.stale])]

/-- The record a tree stands for; `none` for a tree no record makes. -/
def decode? : Value → Option Record
  | .record [("remembered", .list remembered), ("buffers", .list buffers), ("open", opened)] => do
    let remembered ←
      remembered.toArray.mapM fun
          | .list [.str name, chosen] => (stringsOf chosen).map (name, ·)
          | _ => none
    let buffers ←
      buffers.toArray.mapM fun
          | .list [.str name, .nat buffer] => some (name, ⟨buffer⟩)
          | _ => none
    let open? ←
      match opened with
      | .null =>
        some none
      |
      .list
          [.str name, .nat origin, .nat float, .nat buffer, chosen, .bool columns, transient,
            .bool stale] =>
        do
          let arguments ← stringsOf chosen
          let transient ← Transient.decode? transient
          pure <|
              some
                { name, origin := ⟨origin⟩, float := ⟨float⟩, buffer := ⟨buffer⟩
                  chosen := { arguments }, columns, transient, stale }
      | _ =>
        none
    return { remembered, buffers, open? }
  | _ => none

end Record

/-- The store of the record: unscoped, with no codec, so it is kept for the
session alone. -/
def recordStore : Store Record :=
  { name := "transient-menu", version := 6, initial := {}, encode := Record.encode
    decode := Record.decode? }

/-- The record as the state holds it. -/
def record : EditorM Record :=
  return (← editorState).workspaces.getUnscoped recordStore

/-- Writes `record` as the record. -/
def keep (record : Record) : EditorM Unit :=
  Workspace.setUnscoped recordStore record

/-- The value kept under `name` in `entries`, if one is. -/
def lookup {α : Type} (entries : Array (String × α)) (name : String) : Option α :=
  (entries.find? (·.1 == name)).map (·.2)

/-- `entries` with `value` kept under `name`, in place of what was there. -/
def kept {α : Type} (entries : Array (String × α)) (name : String) (value : α) :
    Array (String × α) :=
  (entries.filter (·.1 != name)).push (name, value)

/-- Writes the menu of `t` with `chosen` into the buffer `buffer`, its groups
side by side when `columns` says, and sets its spans: a buffer's spans are
its owner's and no edit moves them, so each write sets them again. -/
def write (t : Transient) (chosen : Chosen) (columns : Bool) (buffer : BufferId) : EditorM Unit :=
  do
  let .ok text ← buffer.text | return
  let drawn := draw t chosen columns
  buffer.writing do
      text.replaceRange 0 (← text.byteLength) drawn.text
  discard <| buffer.setSpans drawn.spans

/-- Writes the menu of `t` with `chosen` into the buffer `buffer`, its groups
side by side when `columns` says, its cursor at its start in `float`. -/
def redraw (t : Transient) (chosen : Chosen) (columns : Bool) (buffer : BufferId) (float : ViewId) :
    EditorM Unit := do
  write t chosen columns buffer
  discard <| float.select { ranges := #[⟨0, 0⟩] }

/-- The menu open in the window `call` is called in, with the transient it
computed, when there is one; otherwise says that no transient is open, as
`name`. -/
def openIn (name : String) (call : Call) : EditorM (Option (Record × Open × Transient)) := do
  let record ← record
  match record.open? with
  | some opened =>
    if opened.float == call.target.window.id then
      return some (record, opened, opened.transient)
  | none =>
    pure ()
  message s!"{name}: no transient is open"
  return none

/-- Writes the menu of `t` with `chosen` into `buffer`, its groups side by
side when the display lays those lines across the frame unwrapped, else
stacked; whether they are side by side. -/
def layOut (t : Transient) (chosen : Chosen) (buffer : BufferId) : EditorM Bool := do
  write t chosen true buffer
  let columns ← buffer.fitsAtBottom
  unless columns do
    write t chosen false buffer
  return columns

/-- Captures the keys of `float` for `t`, labelled with its name: each
infix's runs `transient-infix` with its index, each suffix's
`transient-suffix` with its index, and the quit keys `transient-quit`. -/
def captureKeys (float : ViewId) (t : Transient) : EditorM (Except CaptureRefusal Unit) := do
  let named (command : String) (index : Nat) : Invocation := { command, arguments := [.nat index] }
  let infixes :=
    t.infixes.toList.zipIdx.map fun (declared, index) => (declared.key, named infixName index)
  let suffixes :=
    t.suffixes.toList.zipIdx.map fun (suffix, index) => (suffix.key, named suffixName index)
  let quits := quitKeys.map fun key => (key, ({ command := quitName } : Invocation))
  float.capture t.name (infixes ++ suffixes ++ quits)

/-- Places the menu of `t`, named `name`, with `chosen` from `origin`: writes
it into `buffer`, chooses its layout, floats the buffer at the bottom edge
as tall as the menu, focused, redraws it there and captures its keys. The
menu open, or what refused it. -/
def place (name : String) (t : Transient) (chosen : Chosen) (origin : ViewId) (buffer : BufferId) :
    EditorM (Except String Open) := do
  let columns ← layOut t chosen buffer
  match
    ←
      BufferId.float buffer (.bottom (rowCount t chosen columns)) (pinned := false) (focus :=
          true) with
  | .error refusal =>
    return .error refusal.describe
  | .ok float =>
    redraw t chosen columns buffer float
    match ← captureKeys float t with
    | .error refusal =>
      giveUp s!"{refusal.describe}"
    | .ok () =>
      return .ok { name, origin, float, buffer, chosen, columns, transient := t }

/-- The index the first argument of `call` names. -/
def indexOf (call : Call) : Option Nat :=
  match call.arguments with
  | [.nat index] => some index
  | _ => none

/-- `transient-open` ("The commands", in the module docs). -/
def openCommand (call : Call) : EditorM Unit := do
  let name :=
    match call.arguments with
    | .str name :: _ => name
    | _ => ""
  let some declared ←
    Extension.named Transient (·.name) name | message s!"{openName}: no transient named {name}"
  let record ← record
  -- A float a menu left open is closed; one opened from it opens from its
  -- origin, and is computed there.
  let mut origin := call.target.window.id
  let mut target := call.target
  if let some stale := record.open? then
    if stale.float == origin then
      origin := stale.origin
      if let .ok found← origin.target then
        target := found
  let call := { call with target }
  let provided ←
    match ← declared.computeIn call with
    | .ok provided =>
      pure provided
    | .error problem =>
      message s!"{openName}: {problem}"
      return
  if let some stale := record.open? then
    discard <| stale.float.close
  let chosen : Chosen :=
    match lookup record.remembered name with
    | some arguments => { arguments }
    | none => provided.initial
  let state ← editorState
  let buffer ←
    match (lookup record.buffers name).filter fun id => (state.buffer? id).isSome with
    | some buffer =>
      pure buffer
    | none =>
      match ← createBuffer (state.freeName s!"*transient: {name}*") with
      | .ok made =>
        discard <| made.setReadOnly true
        pure made
      | .error _ =>
        message s!"{openName}: the menu's buffer could not be made"
        return
  match ← place name provided.transient chosen origin buffer with
  | .error refusal =>
    message s!"{openName}: {refusal}"
  | .ok opened =>
    keep
        { record with
          buffers := kept record.buffers name buffer, open? := some opened }
    declared.refreshIn call

/-- Lays the menu open, `opened`, out again as `t` with `chosen` ("The
commands", in the module docs): its layout chosen again, redrawn in place
and its keys captured again while its number of lines is unchanged, and its
float placed again from the same origin, focused, when it changed. A
refusal to place it is said as `said` and the menu dropped. -/
def relaid (record : Record) (opened : Open) (t : Transient) (chosen : Chosen) (said : String) :
    EditorM Unit := do
  let columns ← layOut t chosen opened.buffer
  if rowCount t chosen columns == rowCount opened.transient opened.chosen opened.columns then
    redraw t chosen columns opened.buffer opened.float
    match ← captureKeys opened.float t with
    | .error refusal =>
      giveUp s!"{refusal.describe}"
    | .ok () =>
      keep
          { record with
            open? :=
              some
                { opened with
                  transient := t, chosen, columns, stale := false } }
  else
    -- The core cannot resize a float: it is closed and the buffer floated
    -- again, as tall as the new menu.
    discard <| opened.float.close
    match ← place opened.name t chosen opened.origin opened.buffer with
    | .error refusal =>
      keep { record with open? := none }
      discard <| opened.origin.focus
      message s!"{said}: {refusal}"
    | .ok placed =>
      keep { record with open? := some placed }

/-- Shows the menu open, `opened`, with `chosen`, a value changed ("The
commands", in the module docs): redrawn in place, its layout and height
kept, while the same rows are drawn (`Menu.drawnRows`); laid out again
(`relaid`) when the change shows or hides a row. -/
def shown (record : Record) (opened : Open) (t : Transient) (chosen : Chosen) (said : String) :
    EditorM Unit := do
  if drawnRows t chosen == drawnRows t opened.chosen then
    redraw t chosen opened.columns opened.buffer opened.float
    keep { record with open? := some { opened with chosen } }
  else
    relaid record opened t chosen said

/-- Computes the menu open, `opened`, again in its origin and redraws it
("The commands", in the module docs): the values chosen that it still
declares kept, its layout chosen again, and its float placed again from the
same origin when its number of lines changed. -/
def recomputeOpen (record : Record) (opened : Open) : EditorM Unit := do
  let settled := { record with open? := some { opened with stale := false } }
  let some declared ← Extension.named Transient (·.name) opened.name | keep settled
  let .ok target ← opened.origin.target | keep settled
  match ← declared.computeIn { target, arguments := [.str opened.name] } with
  | .error problem =>
    keep settled
    message s!"{recomputeName}: {problem}"
  | .ok provided =>
    let t := provided.transient
    relaid record opened t (opened.chosen.keptFor t) recomputeName

/-- `transient-recompute` ("The commands", in the module docs). -/
def recomputeCommand (call : Call) : EditorM Unit := do
  let record ← record
  let some opened := record.open? | return
  let .str name :: _ := call.arguments | return
  if name != opened.name then
    return
  if (← editorState).prompt.isSome then
    keep { record with open? := some { opened with stale := true } }
  else
    recomputeOpen record opened

/-- Recomputes the menu open if a recompute waits on it (`Open.stale`) and
no prompt is open ("The commands", in the module docs). -/
def recomputeStale : EditorM Unit := do
  if (← editorState).prompt.isSome then
    return
  let record ← record
  if let some opened := record.open? then
    if opened.stale then
      recomputeOpen record opened

/-- The value before the scene the package registers: `transient-menu-stale`,
which recomputes a stale menu once no prompt is open (`recomputeStale`). -/
def staleScene : BeforeScene :=
  { name := "transient-menu-stale", settle := recomputeStale }

/-- `transient-infix` ("The commands", in the module docs). -/
def infixCommand (call : Call) : EditorM Unit := do
  let some (record, opened, t) ← openIn infixName call | return
  let some index := indexOf call | return
  let some declared := t.infixes[index]? | return
  if !t.infixApplies opened.chosen index then
    message s!"{infixName}: {declared.description} does not apply"
  else if declared.kind == .switch then
    shown record opened t (opened.chosen.toggle t index) infixName
  else if declared.kind == .choice && declared.candidates.isEmpty then
    message s!"{infixName}: {declared.description} has no values to choose from"
  else if declared.cycles cycleLimit then
    shown record opened t (opened.chosen.cycle t index) infixName
  else
    discard <|
        prompt s!"{declared.description}: "
          { command := optionName, arguments := [.str declared.key] }
          ((opened.chosen.value? t index).getD "") (sources := declared.sources)

/-- `transient-option` ("The commands", in the module docs). -/
def optionCommand (call : Call) : EditorM Unit := do
  let some (record, opened, t) ← openIn optionName call | return
  let [.str answer, .str key] := call.arguments | return
  let some index := t.infixes.findIdx? (·.key == key) | return
  let some declared := t.infixes[index]? | return
  unless declared.accepts answer do
    message s!"{optionName}: {answer} is not one of {declared.description}'s values"
    return
  shown record opened t (opened.chosen.set t index answer) optionName

/-- `transient-suffix` ("The commands", in the module docs). -/
def suffixCommand (call : Call) : EditorM Unit := do
  let some (record, opened, t) ← openIn suffixName call | return
  let some index := indexOf call | return
  let some suffix := t.suffixes[index]? | return
  unless t.suffixApplies opened.chosen index do
    message s!"{suffixName}: {suffix.description} does not apply"
    return
  keep
      { record with
        remembered := kept record.remembered opened.name opened.chosen.arguments
        open? := none }
  discard <| opened.float.close
  discard <| opened.origin.focus
  let .ok target ← opened.origin.target | return
  unless
    ←
      runCommand suffix.command
          { target, arguments := (opened.chosen.handed t).callArguments, report := call.report } do
    message s!"{suffix.command}: no such command"

/-- `transient-quit` ("The commands", in the module docs). -/
def quitCommand (call : Call) : EditorM Unit := do
  let some (record, opened, _) ← openIn quitName call | return
  keep { record with open? := none }
  discard <| opened.float.close
  discard <| opened.origin.focus

end TransientMenu
