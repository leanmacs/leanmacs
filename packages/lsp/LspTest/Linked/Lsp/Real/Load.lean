import Editor.PackageLibrary
import Lsp.Real
import LspTest.Check

/-!
# Linked tests: loading lsp's library

The glue's load of lsp's library (`Lsp.Real.loadLibraryFrom`) over the
core's real loader and package runtime (`editor_ffi_package_load`), each
status and the two numbers beside it read back through the core's
`Editor.PackageLibrary.LoadRefusal.of?`:

- the library the build staged beside this executable, found through the
  core's edge (`Editor.PackageLibrary.staged "lsp" "lsp"`, from
  `LspTest-Linked.libraries`), which `Lsp.Real`'s initialiser loaded before
  `main`, loads again for the glue's interface (`Lsp.Real.interface`): the
  core finds `editor_package_init` and the declaration
  `package! { interface 1; … }` exported in the built library, and its init
  answers 0;
- the same library, loaded for another interface than its glue's
  (`Lsp.Real.loadLibraryExpecting`), is refused with both versions, and the
  initialiser's body throws the sentence naming lsp, the library's version
  and the glue's.

The other refusals (a missing path, a file that is no library, a library
with no init, no declaration or a newer runtime) are the core's loader's,
pinned by echo's `EchoTest.Linked.echoLoadChecks` over the same loader and by
`editor-ffi`'s `tests/package_load.rs`.

It starts no thread and uses no service: a plain group.
-/

namespace LspTest.Linked

/-- What `load` threw, if it threw. -/
private def thrownOf (load : IO Unit) : IO (Option String) := do
  try
    load
    pure none
  catch error =>
    pure (some (toString error))

/-- The checks of the load of lsp's library through its glue. -/
def lspLoadChecks : List Check :=
  [{  name :=
        "lsp's library the build staged beside this executable loads again through the glue: the core finds its editor_package_init and its declaration, and its init answers 0"
      run := do
        let library ← Editor.PackageLibrary.staged "lsp" "lsp"
        let (status, first, second) ← Lsp.Real.loadLibraryFrom library (← Lsp.Real.interface)
        let refusal := Editor.PackageLibrary.LoadRefusal.of? status first second
        saw (refusal == none) s!"{repr refusal} for {library}" },
    { name :=
        "lsp's staged library, loaded for another interface than its glue's, is refused naming lsp, its version and the glue's, and the initialiser's body throws that sentence"
      run := do
        let library ← Editor.PackageLibrary.staged "lsp" "lsp"
        let glue ← Lsp.Real.interface
        let other := glue + 1
        let thrown ← thrownOf (Lsp.Real.loadLibraryExpecting library other)
        let refusal := Editor.PackageLibrary.LoadRefusal.otherInterface glue.toNat other.toNat
        saw (thrown == some (refusal.describe "lsp" library)) s!"{repr thrown}" }]

end LspTest.Linked
