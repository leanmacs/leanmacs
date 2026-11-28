import LspTest.Lsp.Codec
import LspTest.Lsp.Service

/-!
# The test driver of the package `lsp`

`lake test` builds and runs this (`mise run lean-test`, through
`tools/package-set.sh test`). It imports no module that binds the crate
(`Lsp.Real`), so it links no glue and no Rust archive. It only imports the
test modules and runs their checks:

- `codecChecks`: the crate's text read into `lsp-api`'s values, and a
  change's list written as the crate reads it (`Lsp/Codec.lean`), on the
  golden lines `rust/src/reply.rs`'s tests hold;
- `serviceChecks`: the service `lsp` over a binding written in the test
  (`Lsp/Service.lean`).

The service over the real crate, with `lsp-api`'s contract, and the
library on the real `lake serve`, are the linked test's
(`LspTest/Linked.lean`).
-/

/-- Every check of the test driver, in the order they run. -/
def LspTest.checks : List LspTest.Check :=
  LspTest.codecChecks ++ LspTest.serviceChecks

/-- Runs the checks and prints each that failed; the exit status is 1 when
one did. -/
def main : IO UInt32 := do
  let failed ← LspTest.failures LspTest.checks
  for name in failed do
    IO.eprintln s!"FAILED: {name}"
  if failed.isEmpty then
    IO.println s!"lsp-test: {LspTest.checks.length} checks passed"
    return 0
  else
    return 1
