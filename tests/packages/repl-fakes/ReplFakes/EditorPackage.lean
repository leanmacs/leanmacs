import ReplFakes

/-!
# The entry module of the Lake package `repl-fakes`

The module the package-set build reads (`docs/design/packages.md`, "The
package set and its build").
-/

namespace ReplFakes.EditorPackage

/-- The packages of the Lake package `repl-fakes`, in the order a host
registers them. -/
def packages : Array Editor.Package :=
  #[ReplFakes.package]

end ReplFakes.EditorPackage
