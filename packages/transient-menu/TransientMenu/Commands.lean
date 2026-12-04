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
(`TransientApi.recomputeName`), the six the open menu's keys run, and a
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
  nothing opens. It closes a float a transient left open and takes the
  values it opens with from the origin's scope ("The record"): those the
  name's last suffix ran with there, else those saved as its default there,
  else the provider's initial values (`Provided.initial`), which are none
  for a transient with no provider. The first of the two remembered
  entries the scope holds for the name wins whole, filtered by
  `restoredFor`: the values of infixes the transient no longer declares
  are dropped (`Chosen.keptFor`), and so is a choice's value its computed
  candidates do not offer, a choice with none included; an option's value
  and a switch are kept. An entry the filter empties opens with nothing
  set, and does not fall through to the next. The filter reads the
  candidates computed at the opening, so a provider that offers a choice's
  candidates only once its read lands drops a remembered value of it. It
  writes the computed menu (`Menu.render`) and its spans (`Menu.draw`) into the transient's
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
  `transient-suffix` with its index, the quit keys
  (`TransientApi.quitKeys`) `transient-quit`, the save keys
  (`TransientApi.saveKeys`, `C-x C-s`) `transient-save` and the help keys
  (`TransientApi.helpKeys`, `?`) `transient-help`. The menu draws none of
  them. Any other key is said by the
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
  otherwise the values chosen, every one, those of rows that do not apply
  included, are remembered as the name's last run in the origin's scope,
  the float is closed, which drops the
  capture with its view, the origin is focused, and the suffix's command
  runs there (`runCommand`) with the values chosen of the infixes that
  apply as its call's arguments (`Chosen.handed`, `Chosen.callArguments`); a command of no registered name is said,
  `<command>: no such command`. It is one command, so a refusal rolls it
  back to the open menu.

  A stay-open suffix (`Suffix.stayOpen`) remembers the values as the name's
  last run as any suffix does, but leaves the record, the float and the
  focus alone: the core's focus rule closes a transient float the focus
  leaves ("The focus rule", `Editor/State.lean`), so its command runs in the
  origin by its call's target, while the menu keeps the focus. A command of
  no registered name is said as above, and the menu stays. Then it acts on
  what the command left in the record: another menu open (the command
  opened another transient, which closed this float) or none, nothing; this
  menu with its float gone (the command moved the focus), the record's
  menu dropped; this menu with its float alive, the menu marked stale
  under a prompt the command asked, otherwise computed again in its origin
  and redrawn as `transient-recompute` does, values kept (`Chosen.keptFor`)
  and the float re-placed when its height changed; and then the provider's
  refresh is run again (`Transient.refreshIn`), so a provider whose rows
  come from a slow read shows the command's effect once the read lands. A
  command that gives up or throws rolls the whole of `transient-suffix`
  back, as for any suffix: the menu open as it was, nothing remembered.

  A stay-open command that reads the focused window rather than its call's
  target sees the menu, and one that asks a prompt asks it from the menu,
  its answer's continuation run with the menu as its target. A suffix that
  needs either should not be stay-open.
- **`transient-quit`**: the float is closed and the origin focused, nothing
  runs, and nothing is remembered: the values from before the menu opened
  stay, or those the last suffix run, stay-open included, remembered.
- **`transient-save`**: the values chosen, every one, are saved as the
  name's default in the origin's scope, and the name's last run there is
  removed, so they are what it opens with next until a suffix runs again;
  it says `transient-save: saved the values of <name> as its default`, and
  the menu stays open, focused and captured, as drawn.
- **`transient-help`**: turns the menu's help mode on, or off when it is on
  (`Open.help`), and lays the menu out again (`relaid`) with each drawn
  row's long description as a line under it (`Menu.draw`, "Help lines"):
  the float re-placed at the new height from the same origin, focused and
  captured, when the number of lines changed, and redrawn in place
  otherwise, help on or off either way. Help stays as it is through a value
  changed, a recompute, one held under a prompt, and a stay-open suffix;
  every opening starts with it off. Over a transient none of whose rows
  has a long description it says
  `transient-help: <name> describes no row further` and changes nothing.

Each but `transient-open` and `transient-recompute` acts only on the menu
open in the window it is called in, on the transient as computed, and says
`<name>: no transient is open` otherwise.

## The record

What the commands keep for the session (`Record`), in an unscoped store
with no codec (`recordStore`): each transient's buffer (`buffers`), and the
menu open (`open?`): its name, its origin, its float, its buffer, the
values chosen so far, whether its groups are side by side, the transient as
computed (`Transient.encode`), whether a recompute waits on a prompt and
whether help is shown (`Open.help`). They hold buffer and view numbers,
which mean nothing in a new process.

The values transients open with (`Remembered`) are in a store of their own,
`transient-menu-remembered` (`rememberedStore`): per name, the values its
last suffix ran with (`lastRun`) and those saved as its default (`saved`).
It is kept per project, the project of the origin's buffer's workspace
(`scopeOf`), so every worktree of one codebase shares its values, and in
the unscoped store for an origin outside any workspace or gone. It is kept
across a restart: the package registers its codec
(`Store.keptAcrossRestart`), which keeps a value whole. A tree it cannot
decode, or one written at another version, resets the cell to nothing
remembered under the install rule (`StoreDeclaration.meet`), said in the
restore's report, and the transient opens with its provider's values.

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

/-- The name of the command a save key runs. -/
def saveName : String :=
  "transient-save"

/-- The name of the command a help key runs. -/
def helpName : String :=
  "transient-help"

/-- The most candidates a choice that leaves it to the implementation
(`Infix.Pick.auto`) may have to cycle on its key: one with more is read with
completion ("The commands", in the module docs). -/
def cycleLimit : Nat :=
  3

/-- The menu open: the transient's name, the window it was opened from,
its float, its buffer, the values chosen so far, its layout, the transient
as computed, whether a recompute waits on a prompt, and whether help is
shown. -/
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
  /-- Whether the rows' long descriptions are shown (`transient-help`). -/
  help : Bool := false
  deriving DecidableEq, Repr

/-- What the commands keep for the session ("The record", in the module
docs). -/
structure Record where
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
    [("buffers",
        .list
          (record.buffers.toList.map fun (name, buffer) => .list [.str name, .nat buffer.index])),
      ("open",
        match record.open? with
        | none => .null
        | some opened =>
          .list
            [.str opened.name, .nat opened.origin.index, .nat opened.float.index,
              .nat opened.buffer.index, strings opened.chosen.arguments, .bool opened.columns,
              opened.transient.encode, .bool opened.stale, .bool opened.help])]

/-- The record a tree stands for; `none` for a tree no record makes. -/
def decode? : Value → Option Record
  | .record [("buffers", .list buffers), ("open", opened)] => do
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
            .bool stale, .bool help] =>
        do
          let arguments ← stringsOf chosen
          let transient ← Transient.decode? transient
          pure <|
              some
                { name, origin := ⟨origin⟩, float := ⟨float⟩, buffer := ⟨buffer⟩
                  chosen := { arguments }, columns, transient, stale, help }
      | _ =>
        none
    return { buffers, open? }
  | _ => none

end Record

/-- The store of the record: unscoped, with no codec, so it is kept for the
session alone. -/
def recordStore : Store Record :=
  { name := "transient-menu", version := 8, initial := {}, encode := Record.encode
    decode := Record.decode? }

/-- The values transients open with, by name, in one scope ("The record",
in the module docs): those each transient's last suffix ran with
(`lastRun`) and those saved as its default (`saved`). -/
structure Remembered where
  /-- The values each transient's last suffix ran with, by name. -/
  lastRun : Array (String × Array String) := #[]
  /-- The values saved as each transient's default, by name. -/
  saved : Array (String × Array String) := #[]
  deriving DecidableEq, Repr

namespace Remembered

/-- The tree of `entries`, each a name and its arguments. -/
def entries (entries : Array (String × Array String)) : Value :=
  .list (entries.toList.map fun (name, arguments) => .list [.str name, Record.strings arguments])

/-- The entries a tree stands for; `none` for a tree no entries make. -/
def entriesOf : Value → Option (Array (String × Array String))
  | .list items =>
    items.toArray.mapM fun
      | .list [.str name, arguments] => (Record.stringsOf arguments).map (name, ·)
      | _ => none
  | _ => none

/-- `remembered` as a tree. -/
def encode (remembered : Remembered) : Value :=
  .record [("lastRun", entries remembered.lastRun), ("saved", entries remembered.saved)]

/-- The remembered values a tree stands for; `none` for any other tree, so
nothing is half-decoded. -/
def decode? : Value → Option Remembered
  | .record [("lastRun", lastRun), ("saved", saved)] => do
    return { lastRun := ← entriesOf lastRun, saved := ← entriesOf saved }
  | _ => none

end Remembered

/-- The store of the remembered values: kept per project, in the unscoped
store outside any workspace, and across a restart through the codec the
package registers ("The record", in the module docs). -/
def rememberedStore : Store Remembered :=
  { name := "transient-menu-remembered", version := 1, initial := {}
    encode := Remembered.encode, decode := Remembered.decode? }

/-- The scope of the buffer `buffer`'s remembered values: its project, or
`none` outside any workspace. -/
def scopeOf (state : EditorState) (buffer : BufferId) : Option Project.Identity :=
  (state.workspaceOf? buffer).map (·.2.identity)

/-- The remembered values of the scope `scope` in `state`: its project's,
or the unscoped store's. -/
def rememberedOf (state : EditorState) : Option Project.Identity → Remembered
  | some identity => state.workspaces.getOfProject rememberedStore identity
  | none => state.workspaces.getUnscoped rememberedStore

/-- Writes `remembered` as the remembered values of the scope `scope`. A
project's write is not refused: the scope was read from the table. -/
def keepRemembered (scope : Option Project.Identity) (remembered : Remembered) : EditorM Unit :=
  match scope with
  | some identity => discard <| Project.set rememberedStore identity remembered
  | none => Workspace.setUnscoped rememberedStore remembered

/-- The scope of the origin of the menu `origin`: its buffer's, or `none`
when the window is gone. -/
def originScope (origin : ViewId) : EditorM (Option Project.Identity) := do
  match ← origin.target with
  | .ok target =>
    return scopeOf (← editorState) target.window.buffer
  | .error _ =>
    return none

/-- Remembered values `chosen` as `t` opens with them ("The commands", in
the module docs): the values of infixes `t` no longer declares dropped, as
`Chosen.keptFor` drops them, and a choice's value its candidates do not
offer, a choice with none included; a switch and an option's value, of any
text, kept. -/
def restoredFor (chosen : Chosen) (t : Transient) : Chosen :=
  Chosen.ofSlots
    ((chosen.slots t).mapIdx fun i slot =>
      match t.infixes[i]? with
      | some declared =>
        let offered (argument : String) : Bool :=
          declared.candidates.contains (argument.drop declared.argument.length).toString
        if declared.kind == .choice && !(slot.map offered).getD true then none else slot
      | none => none)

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
side by side when `columns` says and its help lines when `help` does, and
sets its spans: a buffer's spans are its owner's and no edit moves them, so
each write sets them again. -/
def write (t : Transient) (chosen : Chosen) (columns help : Bool) (buffer : BufferId) :
    EditorM Unit := do
  let .ok text ← buffer.text | return
  let drawn := draw t chosen columns help
  buffer.writing do
      text.replaceRange 0 (← text.byteLength) drawn.text
  discard <| buffer.setSpans drawn.spans

/-- Writes the menu of `t` with `chosen` into the buffer `buffer`, its groups
side by side when `columns` says and its help lines when `help` does, its
cursor at its start in `float`. -/
def redraw (t : Transient) (chosen : Chosen) (columns help : Bool) (buffer : BufferId)
    (float : ViewId) : EditorM Unit := do
  write t chosen columns help buffer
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

/-- Writes the menu of `t` with `chosen` into `buffer`, with its help lines
when `help` says, its groups side by side when the display lays those lines
across the frame unwrapped, else stacked; whether they are side by side. -/
def layOut (t : Transient) (chosen : Chosen) (help : Bool) (buffer : BufferId) : EditorM Bool := do
  write t chosen true help buffer
  let columns ← buffer.fitsAtBottom
  unless columns do
    write t chosen false help buffer
  return columns

/-- Captures the keys of `float` for `t`, labelled with its name: each
infix's runs `transient-infix` with its index, each suffix's
`transient-suffix` with its index, the quit keys `transient-quit`, the
save keys `transient-save` and the help keys `transient-help`. -/
def captureKeys (float : ViewId) (t : Transient) : EditorM (Except CaptureRefusal Unit) := do
  let named (command : String) (index : Nat) : Invocation := { command, arguments := [.nat index] }
  let infixes :=
    t.infixes.toList.zipIdx.map fun (declared, index) => (declared.key, named infixName index)
  let suffixes :=
    t.suffixes.toList.zipIdx.map fun (suffix, index) => (suffix.key, named suffixName index)
  let quits := quitKeys.map fun key => (key, ({ command := quitName } : Invocation))
  let saves := saveKeys.map fun key => (key, ({ command := saveName } : Invocation))
  let helps := helpKeys.map fun key => (key, ({ command := helpName } : Invocation))
  float.capture t.name (infixes ++ suffixes ++ quits ++ saves ++ helps)

/-- Places the menu of `t`, named `name`, with `chosen` from `origin`, its
help lines when `help` says: writes it into `buffer`, chooses its layout,
floats the buffer at the bottom edge as tall as the menu, focused, redraws
it there and captures its keys. The menu open, or what refused it. -/
def place (name : String) (t : Transient) (chosen : Chosen) (origin : ViewId) (buffer : BufferId)
    (help : Bool := false) : EditorM (Except String Open) := do
  let columns ← layOut t chosen help buffer
  match
    ←
      BufferId.float buffer (.bottom (rowCount t chosen columns help)) (pinned := false) (focus :=
          true) with
  | .error refusal =>
    return .error refusal.describe
  | .ok float =>
    redraw t chosen columns help buffer float
    match ← captureKeys float t with
    | .error refusal =>
      giveUp s!"{refusal.describe}"
    | .ok () =>
      return .ok { name, origin, float, buffer, chosen, columns, transient := t, help }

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
  let state ← editorState
  let remembered := rememberedOf state (scopeOf state target.window.buffer)
  let chosen : Chosen :=
    match lookup remembered.lastRun name <|> lookup remembered.saved name with
    | some arguments => restoredFor { arguments } provided.transient
    | none => provided.initial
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

/-- Lays the menu open, `opened`, out again as `t` with `chosen`, its help
lines when `help` says, `opened`'s by default ("The commands", in the
module docs): its layout chosen again, redrawn in place and its keys
captured again while its number of lines is unchanged, and its float placed
again from the same origin, focused, when it changed. Either way the menu
kept holds `help`. A refusal to place it is said as `said` and the menu
dropped. -/
def relaid (record : Record) (opened : Open) (t : Transient) (chosen : Chosen) (said : String)
    (help : Bool := opened.help) : EditorM Unit := do
  let columns ← layOut t chosen help opened.buffer
  if
      rowCount t chosen columns help ==
        rowCount opened.transient opened.chosen opened.columns opened.help then
    redraw t chosen columns help opened.buffer opened.float
    match ← captureKeys opened.float t with
    | .error refusal =>
      giveUp s!"{refusal.describe}"
    | .ok () =>
      keep
          { record with
            open? :=
              some
                { opened with
                  transient := t, chosen, columns, stale := false, help } }
  else
    -- The core cannot resize a float: it is closed and the buffer floated
    -- again, as tall as the new menu.
    discard <| opened.float.close
    match ← place opened.name t chosen opened.origin opened.buffer help with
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
    redraw t chosen opened.columns opened.help opened.buffer opened.float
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

/-- What follows a stay-open suffix of the menu `opened`, its command run in
`target`, its origin ("The commands", in the module docs): nothing when the
command closed the menu or opened another; the record dropped when the
menu's float is gone; otherwise the menu marked stale under a prompt, or
computed again in its origin and redrawn, and then its provider's refresh
run. -/
def stayed (opened : Open) (target : Target) : EditorM Unit := do
  let after ← record
  let some now := after.open? | return
  if now.float != opened.float then
    return
  if (← now.float.target).toOption.isNone then
    keep { after with open? := none }
    return
  if (← editorState).prompt.isSome then
    keep { after with open? := some { now with stale := true } }
  else
    recomputeOpen after now
  now.transient.refreshIn { target, arguments := [.str now.name] }

/-- `transient-suffix` ("The commands", in the module docs). -/
def suffixCommand (call : Call) : EditorM Unit := do
  let some (record, opened, t) ← openIn suffixName call | return
  let some index := indexOf call | return
  let some suffix := t.suffixes[index]? | return
  unless t.suffixApplies opened.chosen index do
    message s!"{suffixName}: {suffix.description} does not apply"
    return
  let scope ← originScope opened.origin
  let remembered := rememberedOf (← editorState) scope
  keepRemembered scope
      { remembered with lastRun := kept remembered.lastRun opened.name opened.chosen.arguments }
  unless suffix.stayOpen do
    keep { record with open? := none }
    discard <| opened.float.close
    discard <| opened.origin.focus
  let .ok target ← opened.origin.target | return
  unless
    ←
      runCommand suffix.command
          { target, arguments := (opened.chosen.handed t).callArguments, report := call.report } do
    message s!"{suffix.command}: no such command"
  if suffix.stayOpen then
    stayed opened target

/-- `transient-quit` ("The commands", in the module docs). -/
def quitCommand (call : Call) : EditorM Unit := do
  let some (record, opened, _) ← openIn quitName call | return
  keep { record with open? := none }
  discard <| opened.float.close
  discard <| opened.origin.focus

/-- `transient-help` ("The commands", in the module docs). -/
def helpCommand (call : Call) : EditorM Unit := do
  let some (record, opened, t) ← openIn helpName call | return
  if t.infixes.all (·.help.isNone) && t.suffixes.all (·.help.isNone) then
    message s!"{helpName}: {opened.name} describes no row further"
    return
  relaid record opened t opened.chosen helpName (help := !opened.help)

/-- `transient-save` ("The commands", in the module docs). -/
def saveCommand (call : Call) : EditorM Unit := do
  let some (_, opened, _) ← openIn saveName call | return
  let scope ← originScope opened.origin
  let remembered := rememberedOf (← editorState) scope
  keepRemembered scope
      { lastRun := remembered.lastRun.filter (·.1 != opened.name)
        saved := kept remembered.saved opened.name opened.chosen.arguments }
  message s!"{saveName}: saved the values of {opened.name} as its default"

end TransientMenu
