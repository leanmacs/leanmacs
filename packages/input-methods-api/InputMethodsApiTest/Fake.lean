import Editor.Api
import Editor.Command.Call
import Editor.InputMethod
import Editor.InputMethod.Composing
import Editor.Package
import Editor.Setup
import InputMethodsApi

/-!
# The fake of `input-methods-api`

What a consumer's tests use in place of any implementation, so they import
no implementation package, written over the core's API alone:

- `fake`, a package that registers a command under each name the
  interface declares: its key command composes nothing and hands every key
  on to the scheme, and its toggle flips the buffer-local value of one fixed
  method, `testMethod`, saying so;
- `table`, a package that registers `testMethod`, a small method named
  `test`, at the extension point.
-/

namespace InputMethodsApiTest

open Editor

/-- The method `table` registers: `test`, shown as `T`, whose one entry
`\to` gives `→`. -/
def testMethod : InputMethodsApi.Method :=
  { name := "test", short := "T", entries := #[{ keys := "\\to", translations := #["→"] }] }

/-- A package that registers `testMethod` at the extension point. -/
def table : Package :=
  { name := "input-methods-table"
    setup := Extension.add testMethod }

/-- The fake's toggle: it turns `testMethod` on in the call's buffer, or off
when a method is on, saying `input method <name> on` or `off`. -/
def fakeToggle (call : Call) : EditorM Unit := do
  let buffer := call.target.window.buffer
  match InputMethod.active? call.target.buffer with
  | some active =>
    discard <| buffer.setValue InputMethod.bufferLocal .null
    message s!"input method {active.name} off"
  | none =>
    let active : InputMethod.Active := { name := testMethod.name, short := testMethod.short }
    discard <| buffer.setValue InputMethod.bufferLocal active.encode
    message s!"input method {active.name} on"

/-- The fake: a command under each name the interface declares, its key
command handing every key on with nothing composed. -/
def fake : Package :=
  { name := "input-methods"
    setup := do
      commandWith InputMethodsApi.keyName fun _ =>
          InputMethod.compose { state := none, handOn := true }
      commandWith InputMethodsApi.toggleName fakeToggle }

end InputMethodsApiTest
