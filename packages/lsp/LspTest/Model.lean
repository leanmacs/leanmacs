import LspTest.Lsp.Codec
import LspTest.Lsp.Completion
import LspTest.Lsp.Completion.Listed
import LspTest.Lsp.Diagnostics
import LspTest.Lsp.Diagnostics.Echo
import LspTest.Lsp.Diagnostics.Listing
import LspTest.Lsp.Diagnostics.Motions
import LspTest.Lsp.Diagnostics.Navigate
import LspTest.Lsp.Diagnostics.Segments
import LspTest.Lsp.Diagnostics.Show
import LspTest.Lsp.Float
import LspTest.Lsp.Hover
import LspTest.Lsp.Lean
import LspTest.Lsp.Positions
import LspTest.Lsp.Reported
import LspTest.Lsp.Service
import LspTest.Lsp.Session
import LspTest.Lsp.Session.Follow
import LspTest.Lsp.Session.State
import LspTest.Lsp.Session.Store
import LspTest.Lsp.Session.Sync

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
  (`Lsp/Service.lean`);
- `leanChecks`: the shipped server, Lean's `lake serve`, registered by the
  package's setup and replaced by a later registration of `lean`
  (`Lsp/Lean.lean`);
- `sessionStateChecks`: a session's record, pure (`Lsp/Session/State.lean`):
  the fold, the crash count and its reset, the stop said once, the ends,
  the restart asked for, the closes, the outbox and its sender, a report's version, and the bound;
- `followChecks`: the plan of a publish (`Lsp/Session/Follow.lean`): finds,
  closes and changes;
- `syncChecks`: a document's changes from the edit log, on the text model
  (`Lsp/Session/Sync.lean`);
- `positionsChecks`: a server's positions as offsets of a snapshot, on the
  text model (`Lsp/Positions.lean`);
- `storeChecks`: the store's tree and a session's status, read back
  (`Lsp/Session/Store.lean`, `Lsp/Session/Locals.lean`);
- `reportedChecks`: a document's report as a buffer value, read back
  (`Lsp/Reported.lean`);
- `diagnosticsChecks`: a report drawn as a layer, one mark a row in its
  most severe item's letter and mark face, its spans hint to error, the
  carry of items through a patch, and the counts (`Lsp/Diagnostics.lean`);
- `echoChecks`: the diagnostic under the cursor, what the echo area says of
  it and when, and what the echo keeps (`Lsp/Diagnostics/Echo.lean`);
- `showChecks`: what `diagnostic-show` floats and the float's text
  (`Lsp/Diagnostics/Show.lean`);
- `segmentsChecks`: the mode line's counts and session state
  (`Lsp/Diagnostics/Segments.lean`);
- `navigateChecks`: where the motions `]d`, `[d`, `]e` and `[e` go, a
  count of stops, where a cursor rests on each, the wrap and what is said
  (`Lsp/Diagnostics/Navigate.lean`);
- `motionsChecks`: `diagnostic-next` run on a buffer under normal state's
  resting rule, where it leads a cursor and an operator
  (`Lsp/Diagnostics/Motions.lean`);
- `listingChecks`: what `:diagnostics` lists, where its entries are, which
  buffers a scope takes and what is kept (`Lsp/Diagnostics/Listing.lean`);
- `floatChecks`: when the float is stale, its share, and what is kept of it
  (`Lsp/Float.lean`);
- `hoverChecks`: a Lean hover's float, its signature's fence in
  `text.code-block` by the core's rule (`Markdown.Fenced.floatText`), an answer matched to its hover in either order, what
  a matched answer comes to, and what is kept (`Lsp/Hover.lean`);
- `completionChecks`: the verdict on a completion's answer, its items as
  candidates with the item each came from, the resolve of a delivered
  candidate, and what is kept (`Lsp/Completion.lean`);
- `listedChecks`: the at-point source `lsp` held to the at-point sources'
  contract, the region it answers, and where it answers none
  (`Lsp/Completion/Listed.lean`);
- `setupChecks`: what the setup registers for the diagnostics shown, for
  getting to them, for the hover and for completion at point
  (`Lsp/Session.lean`).

The service over the real crate, with `lsp-api`'s contract, the library on
the real `lake serve`, and the sessions on the stepped host over `lsp-api`'s
fake, are the linked test's (`LspTest/Linked.lean`).
-/

/-- Every check of the test driver, in the order they run. -/
def LspTest.checks : List LspTest.Check :=
  LspTest.codecChecks ++ LspTest.serviceChecks ++ LspTest.leanChecks ++
    LspTest.sessionStateChecks ++
    LspTest.followChecks ++
    LspTest.syncChecks ++
    LspTest.positionsChecks ++
    LspTest.storeChecks ++
    LspTest.reportedChecks ++
    LspTest.diagnosticsChecks ++
    LspTest.echoChecks ++
    LspTest.showChecks ++
    LspTest.segmentsChecks ++
    LspTest.navigateChecks ++
    LspTest.motionsChecks ++
    LspTest.listingChecks ++
    LspTest.floatChecks ++
    LspTest.hoverChecks ++
    LspTest.completionChecks ++
    LspTest.listedChecks ++
    LspTest.setupChecks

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
