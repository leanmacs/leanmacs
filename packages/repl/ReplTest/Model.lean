import ReplTest.Check
import ReplTest.Repl
import ReplTest.Repl.Complete
import ReplTest.Repl.Complete.Listed
import ReplTest.Repl.Generated.Follow
import ReplTest.Repl.History
import ReplTest.Repl.Input
import ReplTest.Repl.Landing
import ReplTest.Repl.Navigate
import ReplTest.Repl.Record
import ReplTest.Repl.Redraw
import ReplTest.Repl.Render
import ReplTest.Repl.Rendered
import ReplTest.Repl.Route
import ReplTest.Repl.Send
import ReplTest.Repl.Source
import ReplTest.Repl.Transcript

/-!
# The test driver of the package `repl`

`lake test` builds and runs this (`mise run lean-test`, through
`tools/package-set.sh test`). It links no glue and no Rust archive. It only
imports the test modules and runs their checks:

- `inputChecks`: the input region's pure rules (`Repl/Input.lean`);
- `historyChecks`: a backend's history of sent inputs and the walk through
  it (`Repl/History.lean`), its store's codec among them;
- `transcriptChecks`: the transcript through the beats of repl-api's fake
  scripts (`Repl/Transcript.lean`);
- `renderChecks`: how a transcript is drawn (`Repl/Render.lean`);
- `redrawChecks`: a REPL buffer redrawn item by item, its writes, its
  record of extents, where the positions a command reads come from
  (`layoutFor`) and its store's codec (`Repl/Redraw.lean`);
- `renderedChecks`: a REPL's Markdown items rendered, extended chunk by
  chunk and kept by item, on the stepped loop over the editor's models
  (`Repl/Rendered.lean`);
- `navigateChecks`: moving between turns (`Repl/Navigate.lean`);
- `followChecks`: where a REPL buffer's views go around a write
  (`Repl/Generated/Follow.lean`);
- `landingChecks`: where a send lands the sending view's cursor
  (`Repl/Landing.lean`);
- `recordChecks`: a REPL's record through its arguments and its store,
  and each transition of it (`Repl/Record.lean`);
- `completeChecks`: completion at point's pure rules: the backend's answer
  mapped to candidates, the static triggers, where the source answers and
  the ask job's arguments (`Repl/Complete.lean`);
- `listedChecks`: the at-point source `repl` on the editor's models, held
  to the core's at-point contract (`Repl/Complete/Listed.lean`);
- `modeChecks`: the mode `repl`, its keys under the Vim scheme's name and
  the test scheme, and what the package registers (`Repl.lean`,
  `Repl/Compiled.lean`);
- `routeChecks`: where a send from a source buffer goes, and its search
  job's arguments (`Repl/Route.lean`);
- `sourceChecks`: the region and the declaration at point a send takes
  (`Repl/Source.lean`);
- `sendModeChecks`: the mode `repl-source`, its keys under the Vim
  scheme's name, and the send commands' registrations (`Repl/Send.lean`).

The buffer itself runs on a stepped stage over repl-api's fake in the
package's linked test (`ReplTest/Linked.lean`).
-/

/-- Every check of the test driver, in the order they run. -/
def ReplTest.checks : List ReplTest.Check :=
  ReplTest.inputChecks ++ ReplTest.historyChecks ++ ReplTest.transcriptChecks ++
    ReplTest.renderChecks ++
    ReplTest.redrawChecks ++
    ReplTest.renderedChecks ++
    ReplTest.navigateChecks ++
    ReplTest.followChecks ++
    ReplTest.landingChecks ++
    ReplTest.recordChecks ++
    ReplTest.completeChecks ++
    ReplTest.listedChecks ++
    ReplTest.modeChecks ++
    ReplTest.routeChecks ++
    ReplTest.sourceChecks ++
    ReplTest.sendModeChecks

/-- Runs the checks and prints each that failed; the exit status is 1 when
one did. -/
def main : IO UInt32 := do
  let failed ← ReplTest.failures ReplTest.checks
  for name in failed do
    IO.eprintln s!"FAILED: {name}"
  if failed.isEmpty then
    IO.println s!"repl-test: {ReplTest.checks.length} checks passed"
    return 0
  else
    return 1
