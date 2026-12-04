import KillRing.Compiled

/-!
# The entry module of the Lake package `kill-ring`

The package-set build reads `packages` from this module, named by the
convention `<P>.EditorPackage` (`docs/design/packages.md`, "A package's
entry module"), and writes it into the root of every set that holds this
Lake package, after the core's. It is also a module of that set's config
base, so config can name what this package and its interface declare: it
imports `KillRing.Compiled`, which imports the rest of the library.
-/

namespace KillRing.EditorPackage

/-- The packages of the Lake package `kill-ring`, in the order a host
registers them: the one, `kill-ring`. -/
def packages : Array Editor.Package :=
  #[Editor.KillCommands.package]

end KillRing.EditorPackage
