import Editor.Api
import Editor.Command.Call
import Editor.Extension
import Editor.InputMethod
import Editor.InputMethod.Composing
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
- **`toggle-input-method`** (`toggle`), Emacs's `toggle-input-method` with
  `default-input-method` the latest method registered
  (`Method.latest?`): it turns that method on in the buffer, saying
  `input method <name> on`, or the buffer's method off, saying
  `input method <name> off`. With no method registered it gives up with
  `no input method is registered`. Turning off while composing drops the
  composition with nothing committed: the publish drops it once the
  buffer's method is off (`Loop.composingKept`). No key is bound to it; it
  is reached by name.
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

/-- `toggle-input-method` ("The input methods' commands and segment", in the
module docs). -/
def toggle (call : Call) : EditorM Unit := do
  let buffer := call.target.window.buffer
  match InputMethod.active? call.target.buffer with
  | some active =>
    discard <| buffer.setValue InputMethod.bufferLocal .null
    message s!"input method {active.name} off"
  | none =>
    let some method := InputMethodsApi.Method.latest? (← Extension.values InputMethodsApi.Method)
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
