import Lsp.Packages

/-!
# The entry module of the Lake package `lsp`

The module the package-set build reads (`docs/design/packages.md`, "The
package set and its build"). The packages are `Lsp.packages`
(`Lsp/Packages.lean`), which imports the Rust-backed binding.
-/

namespace Lsp.EditorPackage

/-- The packages of the Lake package `lsp`: `Lsp.packages`. -/
def packages : Array Editor.Package :=
  Lsp.packages

end Lsp.EditorPackage
