import Repl.Compiled

/-!
# The entry module of the Lake package `repl`

The package-set build reads `packages` from this module, named by the
convention `<P>.EditorPackage` (`docs/design/packages.md`, "A package's
entry module"), and writes it into the root of every set that holds this
Lake package, after the core's. It is also a module of that set's config
base, so config can name what this package and its interface declare: it
imports `Repl.Compiled`, which imports the rest of the library.
-/

namespace Repl.EditorPackage

/-- The packages of the Lake package `repl`, in the order a host registers
them: the one, `repl`. -/
def packages : Array Editor.Package :=
  #[Repl.package]

end Repl.EditorPackage
