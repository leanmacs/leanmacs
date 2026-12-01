import LeanInput.Compiled

/-!
# The entry module of the Lake package `lean-input`

The package-set build reads `packages` from this module, named by the
convention `<P>.EditorPackage` (`docs/design/packages.md`, "A package's
entry module"), and writes it into the root of every set that holds this
Lake package, after the core's. It is also a module of that set's config
base: it imports `LeanInput.Compiled`, which imports the rest of the
library.
-/

namespace LeanInput.EditorPackage

/-- The packages of the Lake package `lean-input`, in the order a host
registers them: the one, `lean-input`. -/
def packages : Array Editor.Package :=
  #[LeanInput.package]

end LeanInput.EditorPackage
