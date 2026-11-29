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
`lean` (`LeanInput.method`), and nothing else: no command and no segment.
The default set requires it last, so `lean` is the latest method
registered and `toggle-input-method` turns it on with no config. Config
adds to it and overrides its entries with `inputMethodAbbrev`.
-/

namespace LeanInput

open Editor

/-- The package `lean-input`: the method `lean`. -/
def package : Package :=
  { name := "lean-input"
    setup := Extension.add method }

end LeanInput
