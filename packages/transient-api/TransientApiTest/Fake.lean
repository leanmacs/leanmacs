import Editor.Api
import Editor.Command.Call
import Editor.Extension
import Editor.Package
import Editor.Store
import TransientApi

/-!
# The fake of `transient-api`

A hand-written implementation of the interface that opens no float
(`fake`, a package named `transient-fake`): a consumer's tests use it in
place of any implementation, so they import no implementation package.
Consumers rely on a transient's arguments reaching its suffix, on its
closing, and on where the suffix runs, never on how it is drawn, so the
fake keeps exactly those (`TransientApiTest.contractChecks`, which it
passes):

- **`transient-open`** (`TransientApi.openName`), handed a transient's name,
  reads the transient at the point (`Extension.named`) and captures the
  keys of the window it is called in, the origin (`ViewId.capture`): each
  switch's key toggles it (`transient-fake-toggle`), each option's asks
  for its value through the prompt (`transient-fake-ask`, its answer taken
  by `transient-fake-set`), each suffix's runs it (`transient-fake-run`),
  and the quit keys close it (`transient-fake-quit`). For a name nobody
  registered it says `transient-open: no transient named <name>`.
- **The values chosen** are kept in an unscoped store, `transient-fake`,
  with no codec, from one key to the next, and start empty at each open:
  the fake remembers nothing between openings.
- **A suffix** releases the capture and runs its command (`runCommand`) in
  the origin, with the arguments chosen (`Chosen.callArguments`); a quit
  key releases the capture and runs nothing.

Its commands' names are its own: nothing outside a test reaches them.
-/

namespace TransientApiTest

open Editor
open TransientApi

/-- What the fake keeps of the transient open: its name, the window it was
opened from, and the arguments chosen. -/
structure Opened where
  /-- The transient's name. -/
  name : String
  /-- The window it was opened from, whose keys it captures. -/
  origin : ViewId
  /-- The arguments chosen. -/
  chosen : Chosen
  deriving DecidableEq, Repr

/-- The fake's store: the transient open, if one is. -/
def fakeStore : Store (Option Opened) :=
  { name := "transient-fake", version := 1, initial := none
    encode := fun
      | none => .null
      | some opened =>
        .record
          [("name", .str opened.name), ("origin", .nat opened.origin.index),
            ("chosen", .list (opened.chosen.arguments.toList.map Value.str))]
    decode := fun
      | .null => some none
      | .record [("name", .str name), ("origin", .nat origin), ("chosen", .list items)] =>
        (items.mapM fun (item : Value) =>
              match item with
              | .str text => some text
              | _ => none).map
          fun (arguments : List String) =>
          some { name, origin := ⟨origin⟩, chosen := { arguments := arguments.toArray } }
      | _ => none }

/-- The name of the fake's command that toggles a switch. -/
def fakeToggleName : String :=
  "transient-fake-toggle"

/-- The name of the fake's command that asks for an option's value. -/
def fakeAskName : String :=
  "transient-fake-ask"

/-- The name of the fake's command that takes an option's value. -/
def fakeSetName : String :=
  "transient-fake-set"

/-- The name of the fake's command that runs a suffix. -/
def fakeRunName : String :=
  "transient-fake-run"

/-- The name of the fake's command that closes the transient. -/
def fakeQuitName : String :=
  "transient-fake-quit"

/-- The transient open and its value at the point, when the call's first
two arguments name it and an index: the name and the index. -/
def openedFor (call : Call) : EditorM (Option (Opened × Transient × Nat)) := do
  let some opened := (← editorState).workspaces.getUnscoped fakeStore | return none
  let (name, index) ←
    match call.arguments with
    | [.str name, .nat index] =>
      pure (name, index)
    | [.str _, .str name, .nat index] =>
      pure (name, index)
    | _ =>
      return none
  if name != opened.name then
    return none
  let some t ← Extension.named Transient (·.name) name | return none
  return some (opened, t, index)

/-- `transient-open`: captures the origin's keys for the transient named by
the first argument (the module docs). -/
def fakeOpen (call : Call) : EditorM Unit := do
  let name :=
    match call.arguments with
    | .str name :: _ => name
    | _ => ""
  let some t ←
    Extension.named Transient (·.name) name | message s!"{openName}: no transient named {name}"
  let named (command : String) (index : Nat) : Invocation :=
    { command, arguments := [.str name, .nat index] }
  let infixes :=
    t.infixes.toList.zipIdx.map fun (declared, index) =>
      match declared.kind with
      | .switch => (declared.key, named fakeToggleName index)
      | .option => (declared.key, named fakeAskName index)
  let suffixes :=
    t.suffixes.toList.zipIdx.map fun (suffix, index) => (suffix.key, named fakeRunName index)
  let quits := quitKeys.map fun key => (key, ({ command := fakeQuitName } : Invocation))
  let origin := call.target.window.id
  match ← origin.capture name (infixes ++ suffixes ++ quits) with
  | .ok () =>
    Workspace.setUnscoped fakeStore (some { name, origin, chosen := {} })
  | .error refusal =>
    message s!"{openName}: {refusal.describe}"

/-- `transient-fake-toggle`, with the transient's name and a switch's index:
toggles it. -/
def fakeToggle (call : Call) : EditorM Unit := do
  let some (opened, t, index) ← openedFor call | return
  Workspace.setUnscoped fakeStore (some { opened with chosen := opened.chosen.toggle t index })

/-- `transient-fake-ask`, with the transient's name and an option's index:
asks for its value, with `transient-fake-set` as the continuation. -/
def fakeAsk (call : Call) : EditorM Unit := do
  let some (opened, t, index) ← openedFor call | return
  let some declared := t.infixes[index]? | return
  discard <|
      prompt s!"{declared.description}: "
        { command := fakeSetName, arguments := [.str opened.name, .nat index] }
        ((opened.chosen.value? t index).getD "")

/-- `transient-fake-set`, with the answer, the transient's name and an
option's index: sets its value. -/
def fakeSet (call : Call) : EditorM Unit := do
  let some (opened, t, index) ← openedFor call | return
  let .str answer :: _ := call.arguments | return
  Workspace.setUnscoped fakeStore (some { opened with chosen := opened.chosen.set t index answer })

/-- `transient-fake-run`, with the transient's name and a suffix's index:
releases the capture and runs the suffix's command in the origin, with what
`handed` makes of the arguments chosen: `Chosen.callArguments` for the
fake. -/
def fakeRunWith (handed : Chosen → List Argument) (call : Call) : EditorM Unit := do
  let some (opened, t, index) ← openedFor call | return
  let some suffix := t.suffixes[index]? | return
  releaseCapture
  Workspace.setUnscoped fakeStore none
  let .ok target ← opened.origin.target | return
  unless
    ←
      runCommand suffix.command
          { target, arguments := handed opened.chosen, report := call.report } do
    message s!"{suffix.command}: no such command"

/-- `transient-fake-quit`: releases the capture and runs nothing. -/
def fakeQuit (_ : Call) : EditorM Unit := do
  releaseCapture
  Workspace.setUnscoped fakeStore none

/-- A package named `name` that registers `transient-open` and the five
commands its capture binds, its suffixes handed what `handed` makes of the
arguments chosen. -/
def fakeWith (name : String) (handed : Chosen → List Argument) : Package :=
  { name
    setup := do
      commandWith openName fakeOpen
      commandWith fakeToggleName fakeToggle
      commandWith fakeAskName fakeAsk
      commandWith fakeSetName fakeSet
      commandWith fakeRunName (fakeRunWith handed)
      commandWith fakeQuitName fakeQuit }

/-- The fake: a package named `transient-fake` whose suffixes are handed
the arguments chosen. -/
def fake : Package :=
  fakeWith "transient-fake" Chosen.callArguments

end TransientApiTest
