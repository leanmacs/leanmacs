import TransientMenuTest.Check
import TransientMenuTest.TransientMenu.Commands
import TransientMenuTest.TransientMenu.Compiled
import TransientMenuTest.TransientMenu.Menu

/-!
# The test driver of the package `transient-menu`

`lake test` builds and runs this (`mise run lean-test`, through
`tools/package-set.sh test`). It links no glue and no Rust archive, so
nothing it needs reaches the core's `rustlib` target. It only imports the
test modules and runs their checks.

Each test module mirrors the module it tests: the checks of
`TransientMenu/Menu.lean` are in `TransientMenuTest/TransientMenu/Menu.lean`,
and so on. They run on the core's test kit (`Editor.Test.…`) and on the
interface's probe and contract (`TransientApiTest`).

- `menuChecks`: the menu's text and spans, pure, hidden and inactive rows
  and help lines included;
- `commandChecks`: the commands on the loop's driver over the editor's
  models: opening at the bottom edge, as columns or stacked, toggling, asking, running a suffix, Escape, a key the
  transient does not define, remembering and reopening, and a suffix whose
  command is not registered, gives up or throws; and a transient with a
  provider: opening on the computed rows and initial values, a read landing
  that redraws and re-places the float, a recompute held under a prompt and
  run once the prompt is answered or cancelled, an option answered after a
  recompute that moved its row, a malformed recompute leaving the menu as
  it was, and remembered values beating the provider's; and choices: a
  short one cycling on its key and a long or forced one read with
  completion (the cycle limit), completion offering exactly the candidates
  with their words and refusing an answer a choice does not offer, an
  option completing from its candidates and taking other text, a choice
  with no candidates said, and a choice's value remembered; and
  conditional rows: a row shown and hidden as a value changes, the float
  re-placed, the key of a row that does not apply said, and a value on such
  a row remembered but not handed on; and the remembered values: kept per
  project, across a restart through the codec (a round trip and a
  simulated restart), a choice's value its provider no longer offers
  opened unset, and the save key storing a default that opens next when
  nothing ran since; and stay-open suffixes: run in the origin, the menu
  kept and recomputed from the state the command left, its refresh run
  again, rolled back when the command fails, dropped when it moves the
  focus; and the help key: showing and hiding the long descriptions, the
  float re-placed, help kept through a value change and a stay-open suffix
  and off at the next opening;
- `compiledChecks`: the `Package` value, its codec included, and `transient-api`'s contract over
  it, each of the contract's checks one check here.
-/

/-- Every check of the test driver, in the order they run. -/
def TransientMenuTest.checks : List TransientMenuTest.Check :=
  TransientMenuTest.menuChecks ++ TransientMenuTest.commandChecks ++
    TransientMenuTest.compiledChecks

/-- Runs the checks and prints each that failed; the exit status is 1 when
one did. -/
def main : IO UInt32 := do
  let failed ← TransientMenuTest.failures TransientMenuTest.checks
  for name in failed do
    IO.eprintln s!"FAILED: {name}"
  if failed.isEmpty then
    IO.println s!"transient-menu-test: {TransientMenuTest.checks.length} checks passed"
    return 0
  else
    return 1
