import Editor.Package
import Editor.Setup
import InputMethods
import InputMethodsApi

/-!
# The `input-methods` package

What a host registers for the input methods the editor runs itself: the
package `input-methods` (`InputMethods.package`), which the entry module
`InputMethods/EditorPackage.lean` lists. A host registers it for the owner
`input-methods` when its loop starts, before any config (the core's
`lean/Editor/Config/Packages.lean`).

- **The commands** (`InputMethods.lean`), under the names the interface
  package `input-methods-api` declares (`InputMethodsApi.names`): the
  core's `input-method-key`, which the loop runs for a key routed to the
  buffer's method, and `toggle-input-method`.
- **The segment** `input-method`, which the default mode line lists.
- **The value at `Mode.Entered`** (`entered`), which turns the table's
  method on in a buffer when its major mode is entered.

It registers no method: a method is a value at `InputMethodsApi.Method`,
which config or another package registers.
-/

namespace InputMethods

open Editor

/-- The package `input-methods`: the key command, the toggle, the mode
line's segment and the value at `Mode.Entered` that decides a buffer's
method. -/
def package : Package :=
  { name := "input-methods"
    setup := do
      commandWith InputMethodsApi.keyName keyCommand
      commandWith InputMethodsApi.toggleName toggle
      defineSegment segment.name segment.fields
      Extension.add entered }

end InputMethods
