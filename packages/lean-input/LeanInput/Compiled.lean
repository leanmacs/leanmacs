import Editor.Extension
import Editor.Package
import InputMethodsApi
import LeanInput

/-!
# The `lean-input` package

What a host registers for Lean's abbreviation table: the package
`lean-input` (`LeanInput.package`), which the entry module
`LeanInput/EditorPackage.lean` lists. A host registers it for the owner
`lean-input` when its loop starts, before any config (the core's
`lean/Editor/Config/Packages.lean`).

Its `setup` registers one value at `InputMethodsApi.Method`, the method
`lean` (`LeanInput.method`), and one at `InputMethodsApi.Activation`, the
shipped entry of the table (`LeanInput.leanActivation`): buffers of the
language `lean` start with `lean` on, and so do the prompts opened from
them. It registers nothing else: no command and no segment. The default
set requires it last, so `lean` is the latest method registered and
`toggle-input-method` turns it on with no config in a buffer the table
says nothing of. Config adds to it and overrides its entries with
`inputMethodAbbrev`, and turns its entry off with
`noInputMethodIn (.language "lean")`.
-/

namespace LeanInput

open Editor

/-- The package `lean-input`: the method `lean`, and the table's entry
that turns it on in Lean buffers. -/
def package : Package :=
  { name := "lean-input"
    setup := Extension.add method *> Extension.add leanActivation }

end LeanInput
