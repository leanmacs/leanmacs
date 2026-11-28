import Editor.Package
import Lsp.Real

/-!
# The packages of the Lake package `lsp`

One, `lsp`, which brings the service `lsp` (`lsp-api`'s, over the crate,
`Lsp.Real.service`), which the program's edge hands the job runner
(`Package.services`, `Headless.shipped`). It registers nothing at any
point: the session job, the servers and the commands that use the service
are a later phase's. A consumer reaches the service through `lsp-api`'s job
wrappers (`LspApi.Job`), by the service's name, and never imports this
package.

The module imports the Rust-backed binding, `Lsp.Real`, so that the editor
of a set that holds this package links the binding and the package's glue,
and loads the crate's library when it starts.
-/

namespace Lsp

/-- The package `lsp`. -/
def package : Editor.Package :=
  { name := "lsp", setup := pure (), services := #[Real.service] }

/-- The packages of the Lake package `lsp`: `lsp`. -/
def packages : Array Editor.Package :=
  #[package]

end Lsp
