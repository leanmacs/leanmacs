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
  reads the transient at the point (`Extension.named`), computes it in the
  window it is called in, the origin (`Transient.computeIn`), and captures
  that window's keys for the computed transient (`ViewId.capture`): each
  switch's key toggles it (`transient-fake-toggle`), each choice's that
  cycles moves it to its next candidate (`transient-fake-cycle`), each
  option's and other choice's asks for its value through the prompt
  (`transient-fake-ask`, its answer taken by `transient-fake-set`), each suffix's runs it (`transient-fake-run`),
  and the quit keys close it (`transient-fake-quit`). It then runs the
  provider's refresh (`Transient.refreshIn`). For a name nobody registered
  it says `transient-open: no transient named <name>`, and for a provider
  that is not registered, or computes a malformed transient,
  `transient-open: <problem>`, capturing nothing.
- **`transient-recompute`** (`TransientApi.recomputeName`), handed a
  transient's name: when that transient is open, it computes it again in
  the origin, captures the origin's keys for it again, and keeps the values
  chosen that it still declares (`Chosen.keptFor`); a malformed result is
  said, `transient-recompute: <problem>`, and the transient open is kept as
  it was. Otherwise it does nothing and says nothing. It recomputes at
  once, even under a prompt.
- **The values chosen** are kept, with the computed transient, in an
  unscoped store, `transient-fake`, from one key to the next, and start at
  the provider's initial values (`Provided.initial`), or empty, at each
  open: the fake remembers nothing between openings. It binds no save key
  (`TransientApi.saveKeys`) and no help key (`TransientApi.helpKeys`),
  which the core says as not bound in the transient: saving, like
  remembering, and help are each implementation's. A
  consumer's test reads the transient open with `openedTransient?`.
- **A suffix** releases the capture and runs its command (`runCommand`) in
  the origin, with the arguments chosen of the infixes that apply
  (`Chosen.handed`); a quit key releases the capture and runs nothing.
- **A stay-open suffix** (`Suffix.stayOpen`) releases nothing and keeps
  the store, and runs its command in the origin as any suffix does. Then,
  when the store still holds the same transient from the same origin, it
  computes it again there, as `transient-recompute` does, and runs its
  provider's refresh; otherwise the command opened another transient, or
  closed this one, and the store is left as the command left it. The fake
  captures the origin's keys, not a float's, so a command that moves the
  focus goes unnoticed: the capture stays on the origin.
- **A row that does not apply** (`Transient.infixApplies`,
  `Transient.suffixApplies`) keeps its key bound: the key says
  `<command>: <description> does not apply` and changes nothing, the
  capture held (pinned by `TransientApiTest.transientApiChecks`). Its value
  stays chosen, and is handed again once the row applies.
- **Words for a value** are not drawn, since the fake draws nothing: an
  option is asked with its value, labelled or not, and handed on as
  `--option=<value>`.
- **Choices and candidates.** A choice cycles when `Infix.cycles` says so
  with the fake's own limit (`fakeCycleLimit`, 3), through
  `Chosen.cycle`; otherwise it is asked for, as an option is. An option or
  choice with candidates is asked with them as the prompt's source
  (`Infix.sources`). An answer a choice does not offer is said,
  `transient-fake-set: <answer> is not one of <description>'s values`, and
  changes nothing; a choice with no candidates is said,
  `<command>: <description> has no values to choose from`, and changes
  nothing.

Its commands' names are its own: nothing outside a test reaches them.
-/

namespace TransientApiTest

open Editor
open TransientApi

/-- What the fake keeps of the transient open: its name, the window it was
opened from, the arguments chosen and the transient as computed. -/
structure Opened where
  /-- The transient's name. -/
  name : String
  /-- The window it was opened from, whose keys it captures. -/
  origin : ViewId
  /-- The arguments chosen. -/
  chosen : Chosen
  /-- The transient as its provider computed it, or as declared. -/
  transient : Transient
  deriving DecidableEq, Repr

/-- The fake's store: the transient open, if one is. -/
def fakeStore : Store (Option Opened) :=
  { name := "transient-fake", version := 6, initial := none
    encode := fun
      | none => .null
      | some opened =>
        .record
          [("name", .str opened.name), ("origin", .nat opened.origin.index),
            ("chosen", .list (opened.chosen.arguments.toList.map Value.str)),
            ("transient", opened.transient.encode)]
    decode := fun
      | .null => some none
      |
      .record
          [("name", .str name), ("origin", .nat origin), ("chosen", .list items),
            ("transient", transient)] =>
        do
        let arguments ←
          items.mapM fun (item : Value) =>
              match item with
              | .str text => some text
              | _ => none
        let transient ← Transient.decode? transient
        return some
            { name, origin := ⟨origin⟩, chosen := { arguments := arguments.toArray }, transient }
      | _ => none }

/-- The transient open in `state` under the fake, as computed: for a
consumer's test of what its provider computed. -/
def openedTransient? (state : EditorState) : Option Transient :=
  (state.workspaces.getUnscoped fakeStore).map (·.transient)

/-- The name of the fake's command that toggles a switch. -/
def fakeToggleName : String :=
  "transient-fake-toggle"

/-- The name of the fake's command that moves a choice to its next
candidate. -/
def fakeCycleName : String :=
  "transient-fake-cycle"

/-- The most candidates a choice that leaves it to the implementation
(`Infix.Pick.auto`) may have for the fake to cycle it: one with more is
asked for with completion. -/
def fakeCycleLimit : Nat :=
  3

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

/-- The transient open and the transient it computed, when the call's first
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
  return some (opened, opened.transient, index)

/-- Captures the keys of `origin` for `t`, computed (the module docs). -/
def fakeCapture (origin : ViewId) (t : Transient) : EditorM (Except CaptureRefusal Unit) := do
  let named (command : String) (index : Nat) : Invocation :=
    { command, arguments := [.str t.name, .nat index] }
  let infixes :=
    t.infixes.toList.zipIdx.map fun (declared, index) =>
      if declared.kind == .switch then (declared.key, named fakeToggleName index)
      else
        if declared.cycles fakeCycleLimit then (declared.key, named fakeCycleName index)
        else (declared.key, named fakeAskName index)
  let suffixes :=
    t.suffixes.toList.zipIdx.map fun (suffix, index) => (suffix.key, named fakeRunName index)
  let quits := quitKeys.map fun key => (key, ({ command := fakeQuitName } : Invocation))
  origin.capture t.name (infixes ++ suffixes ++ quits)

/-- `transient-open`: computes the transient named by the first argument in
the origin, captures the origin's keys for it and runs its provider's
refresh (the module docs). -/
def fakeOpen (call : Call) : EditorM Unit := do
  let name :=
    match call.arguments with
    | .str name :: _ => name
    | _ => ""
  let some declared ←
    Extension.named Transient (·.name) name | message s!"{openName}: no transient named {name}"
  let provided ←
    match ← declared.computeIn call with
    | .ok provided =>
      pure provided
    | .error problem =>
      message s!"{openName}: {problem}"
      return
  let origin := call.target.window.id
  match ← fakeCapture origin provided.transient with
  | .ok () =>
    Workspace.setUnscoped fakeStore
        (some { name, origin, chosen := provided.initial, transient := provided.transient })
    declared.refreshIn call
  | .error refusal =>
    message s!"{openName}: {refusal.describe}"

/-- Computes the transient open, `opened`, again in its origin, captures the
origin's keys for it again and keeps the values it still declares; a
malformed result is said as `transient-recompute` (the module docs). -/
def fakeRecomputeOpened (opened : Opened) : EditorM Unit := do
  let some declared ← Extension.named Transient (·.name) opened.name | return
  let .ok target ← opened.origin.target | return
  let provided ←
    match ← declared.computeIn { target, arguments := [.str opened.name] } with
    | .ok provided =>
      pure provided
    | .error problem =>
      message s!"{recomputeName}: {problem}"
      return
  if let .ok ()← fakeCapture opened.origin provided.transient then
    Workspace.setUnscoped fakeStore
        (some
          { opened with
            chosen := opened.chosen.keptFor provided.transient
            transient := provided.transient })

/-- `transient-recompute`, with a transient's name: when it is open, computes
it again in the origin, captures the origin's keys for it again and keeps
the values it still declares; a malformed result is said (the module
docs). -/
def fakeRecompute (call : Call) : EditorM Unit := do
  let some opened := (← editorState).workspaces.getUnscoped fakeStore | return
  let .str name :: _ := call.arguments | return
  if name != opened.name then
    return
  fakeRecomputeOpened opened

/-- Whether the infix `index` of `t` applies with `chosen`; when it does
not, says so as `command` (the module docs). -/
def fakeApplies (command : String) (t : Transient) (chosen : Chosen) (index : Nat) : EditorM Bool :=
  do
  if t.infixApplies chosen index then
    return true
  if let some declared := t.infixes[index]? then
    message s!"{command}: {declared.description} does not apply"
  return false

/-- `transient-fake-toggle`, with the transient's name and a switch's index:
toggles it; a switch that does not apply is said and unchanged. -/
def fakeToggle (call : Call) : EditorM Unit := do
  let some (opened, t, index) ← openedFor call | return
  unless ← fakeApplies fakeToggleName t opened.chosen index do
    return
  Workspace.setUnscoped fakeStore (some { opened with chosen := opened.chosen.toggle t index })

/-- `transient-fake-cycle`, with the transient's name and a choice's index:
moves it to its next candidate (`Chosen.cycle`); a choice with no
candidates, or one that does not apply, is said and unchanged. -/
def fakeCycle (call : Call) : EditorM Unit := do
  let some (opened, t, index) ← openedFor call | return
  unless ← fakeApplies fakeCycleName t opened.chosen index do
    return
  let some declared := t.infixes[index]? | return
  if declared.candidates.isEmpty then
    message s!"{fakeCycleName}: {declared.description} has no values to choose from"
    return
  Workspace.setUnscoped fakeStore (some { opened with chosen := opened.chosen.cycle t index })

/-- `transient-fake-ask`, with the transient's name and an option's or a
choice's index: asks for its value, completing from its candidates
(`Infix.sources`), with `transient-fake-set` as the continuation; a choice
with no candidates, or an infix that does not apply, is said and not asked
for. -/
def fakeAsk (call : Call) : EditorM Unit := do
  let some (opened, t, index) ← openedFor call | return
  unless ← fakeApplies fakeAskName t opened.chosen index do
    return
  let some declared := t.infixes[index]? | return
  if declared.kind == .choice && declared.candidates.isEmpty then
    message s!"{fakeAskName}: {declared.description} has no values to choose from"
    return
  discard <|
      prompt s!"{declared.description}: "
        { command := fakeSetName, arguments := [.str opened.name, .nat index] }
        ((opened.chosen.value? t index).getD "") (sources := declared.sources)

/-- `transient-fake-set`, with the answer, the transient's name and an
option's or a choice's index: sets its value; an answer a choice does not
offer (`Infix.accepts`) is said and changes nothing. -/
def fakeSet (call : Call) : EditorM Unit := do
  let some (opened, t, index) ← openedFor call | return
  let .str answer :: _ := call.arguments | return
  let some declared := t.infixes[index]? | return
  unless declared.accepts answer do
    message s!"{fakeSetName}: {answer} is not one of {declared.description}'s values"
    return
  Workspace.setUnscoped fakeStore (some { opened with chosen := opened.chosen.set t index answer })

/-- `transient-fake-run`, with the transient's name and a suffix's index:
releases the capture and runs the suffix's command in the origin, with what
`handed` makes of the transient and the arguments chosen: those of the
infixes that apply (`Chosen.handed`) for the fake. A stay-open suffix
(`Suffix.stayOpen`) releases nothing and keeps the transient, runs its
command in the origin, and then, when the same transient is still open from
the same origin, computes it again there and runs its provider's refresh. A
suffix that does not apply is said and runs nothing, the capture held. -/
def fakeRunWith (handed : Transient → Chosen → List Argument) (call : Call) : EditorM Unit := do
  let some (opened, t, index) ← openedFor call | return
  let some suffix := t.suffixes[index]? | return
  unless t.suffixApplies opened.chosen index do
    message s!"{fakeRunName}: {suffix.description} does not apply"
    return
  unless suffix.stayOpen do
    releaseCapture
    Workspace.setUnscoped fakeStore none
  let .ok target ← opened.origin.target | return
  unless
    ←
      runCommand suffix.command
          { target, arguments := handed t opened.chosen, report := call.report } do
    message s!"{suffix.command}: no such command"
  if suffix.stayOpen then
    let some after := (← editorState).workspaces.getUnscoped fakeStore | return
    if after.name != opened.name || after.origin != opened.origin then
      return
    fakeRecomputeOpened after
    let some declared ← Extension.named Transient (·.name) opened.name | return
    declared.refreshIn { target, arguments := [.str opened.name] }

/-- `transient-fake-quit`: releases the capture and runs nothing. -/
def fakeQuit (_ : Call) : EditorM Unit := do
  releaseCapture
  Workspace.setUnscoped fakeStore none

/-- A package named `name` that registers `transient-open`,
`transient-recompute` and the six commands its capture binds, its suffixes
handed what `handed` makes of the transient and the arguments chosen. -/
def fakeWith (name : String) (handed : Transient → Chosen → List Argument) : Package :=
  { name
    setup := do
      commandWith openName fakeOpen
      commandWith recomputeName fakeRecompute
      commandWith fakeToggleName fakeToggle
      commandWith fakeCycleName fakeCycle
      commandWith fakeAskName fakeAsk
      commandWith fakeSetName fakeSet
      commandWith fakeRunName (fakeRunWith handed)
      commandWith fakeQuitName fakeQuit }

/-- The fake: a package named `transient-fake` whose suffixes are handed
the arguments chosen of the infixes that apply. -/
def fake : Package :=
  fakeWith "transient-fake" fun t chosen => (chosen.handed t).callArguments

end TransientApiTest
