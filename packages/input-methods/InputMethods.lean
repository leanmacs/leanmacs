import Editor.Api
import Editor.Command.Call
import Editor.Extension
import Editor.InputMethod
import Editor.InputMethod.Composing
import Editor.Mode
import Editor.ModeLine
import InputMethods.Quail
import InputMethodsApi

/-!
# The input methods' commands and segment

What the package `input-methods` registers (`InputMethods/Compiled.lean`),
under the names the interface package `input-methods-api` declares:

- **`input-method-key`** (`keyCommand`), which the loop runs for each key
  routed to the buffer's input method (`Editor/InputMethod.lean`): a thin
  adapter over the pure engine (`InputMethods/Quail.lean`). It resolves
  the method its call's one argument names over the values registered at
  `InputMethodsApi.Method` (`Method.resolve`), decodes what it is composing
  in the view, makes one call to `Quail.feed`, and hands the answer to the
  loop (`InputMethod.compose`). The argument is the core's: the loop names
  the buffer's method, the one it read to route the key
  (`InputMethod.active?`, `Loop.composeKey`), so which method a key goes to
  is decided once, in the core, and the command reads no buffer of its
  own. A method that resolves to nothing, or a call that names none, hands
  the key on with nothing composed.
- **`toggle-input-method`** (`toggle`), Emacs's `toggle-input-method`: it
  turns on in the buffer the method the table chooses for it
  (`InputMethodsApi.Activation.chosen`), else, as Emacs's
  `default-input-method`, the latest method registered
  (`Method.latest?`), saying `input method <name> on`, or turns the
  buffer's method off, saying `input method <name> off`. With no method to
  turn on it gives up with `no input method is registered`. Turning off while composing drops the
  composition with nothing committed: the publish drops it once the
  buffer's method is off (`Loop.composingKept`). No key is bound to it; it
  is reached by name.
- **The value at `Mode.Entered`** (`entered`), which the loop runs each
  time a mode becomes a buffer's major mode (`Editor/Mode.lean`): it
  decides the buffer's method (`activate`) by the table at
  `InputMethodsApi.Activation` (`Activation.decide`), and writes it only
  while the buffer has no value under `InputMethod.bufferLocal`, never set.
  A value already there, a toggle's or an earlier decision's, wins until
  the buffer is closed, and a decision of none writes nothing, so a later
  mode entry can still decide. It says nothing in the echo area. A prompt
  takes the asking buffer's value when it opens (the core's
  `EditorState.openPrompt`), so a prompt opened from a buffer whose method
  is on composes with it, and the toggle in the prompt writes the
  minibuffer's buffer alone.
- **The segment `input-method`** (`segment`), which the default mode line
  lists before `major-mode` (`ModeLine.Order.standard`): the short name of
  the buffer's method in `mode-line.secondary`, and no field while none is
  on.

Pinned by `InputMethodsTest.inputMethodsChecks`.
-/

namespace InputMethods

open Editor

/-- What the toggle gives up with when no method is registered. -/
def noMethod : String :=
  "no input method is registered"

/-- The engine's state of what the method composes in `view`, if it
composes there: nothing pending otherwise. -/
def composingIn (state : EditorState) (view : ViewId) : Quail.State :=
  match state.composing with
  | some composing =>
    if composing.view == view then (Quail.State.decode? composing.state).getD {} else {}
  | none => {}

/-- The command the loop runs for a key routed to the buffer's input method
(`input-method-key`, "The input methods' commands and segment", in the
module docs). -/
def keyCommand (call : Call) : EditorM Unit := do
  let key := call.keys.headD { logical := .unidentified }
  let methods ← Extension.values InputMethodsApi.Method
  let method :=
    match call.arguments with
    | [.str name] => InputMethodsApi.Method.resolve methods name
    | _ => none
  let some method := method | InputMethod.compose { state := none, handOn := true }
  let composing := composingIn (← editorState) call.target.window.id
  InputMethod.compose (Quail.feed (Quail.Table.of method) composing key)

/-- Decides the input method of `buffer`, whose major mode was just set, by
the table, and turns it on there, saying nothing; a buffer that has a value
under `InputMethod.bufferLocal` already, on or off, is left as it is
("The input methods' commands and segment", in the module docs). -/
def activate (buffer : BufferId) : EditorM Unit := do
  let some held := (← editorState).buffer? buffer | return
  if held.locals.any (·.1 == InputMethod.bufferLocal) then
    return
  let decided :=
    InputMethodsApi.Activation.decide (← Extension.values InputMethodsApi.Activation)
      (← Extension.values InputMethodsApi.Method) (.of held) none
  if let some active := decided then
    discard <| buffer.setValue InputMethod.bufferLocal active.encode

/-- What the package runs each time a mode becomes a buffer's major mode:
`activate`. -/
def entered : Mode.Entered :=
  { name := "input-methods", run := activate }

/-- `toggle-input-method` ("The input methods' commands and segment", in the
module docs). -/
def toggle (call : Call) : EditorM Unit := do
  let buffer := call.target.window.buffer
  match InputMethod.active? call.target.buffer with
  | some active =>
    discard <| buffer.setValue InputMethod.bufferLocal .null
    message s!"input method {active.name} off"
  | none =>
    let methods ← Extension.values InputMethodsApi.Method
    let chosen :=
      (InputMethodsApi.Activation.chosen (← Extension.values InputMethodsApi.Activation)
            (.of call.target.buffer)).bind
        (InputMethodsApi.Method.resolve methods)
    let some method := chosen <|> InputMethodsApi.Method.latest? methods
      | giveUp noMethod
    let active : InputMethod.Active := { name := method.name, short := method.short }
    discard <| buffer.setValue InputMethod.bufferLocal active.encode
    message s!"input method {method.name} on"

/-- The mode line's `input-method` segment: the short name of the buffer's
input method while one is on, and nothing otherwise. -/
def segment : Segment where
  name := "input-method"
  fields context :=
    match InputMethod.active? context.buffer with
    | some active => #[ModeLine.field active.short ModeLine.secondaryFace]
    | none => #[]

end InputMethods
