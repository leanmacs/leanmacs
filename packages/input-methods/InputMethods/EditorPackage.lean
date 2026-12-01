import InputMethods.Compiled

/-!
# The entry module of the Lake package `input-methods`

The package-set build reads `packages` from this module, named by the
convention `<P>.EditorPackage` (`docs/design/packages.md`, "A package's
entry module"), and writes it into the root of every set that holds this
Lake package, after the core's. It is also a module of that set's config
base, so config can name what this package and its interface declare
(`InputMethodsApi.Method`, to register a method): it imports
`InputMethods.Compiled`, which imports the rest of the library.
-/

namespace InputMethods.EditorPackage

/-- The packages of the Lake package `input-methods`, in the order a host
registers them: the one, `input-methods`. -/
def packages : Array Editor.Package :=
  #[InputMethods.package]

end InputMethods.EditorPackage
