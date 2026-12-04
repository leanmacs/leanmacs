import KillRingTest.Check
import KillRingTest.KillRing
import KillRingTest.KillRing.Compiled

/-!
# The test driver of the package `kill-ring`

`lake test` builds and runs this (`mise run lean-test`, through
`tools/package-set.sh test`). It links no glue and no Rust archive. It only
imports the test modules and runs their checks.

Each test module mirrors the module it tests: the checks of `KillRing.lean`
are in `KillRingTest/KillRing.lean`, and those of `KillRing/Compiled.lean`
in `KillRingTest/KillRing/Compiled.lean`.

- `killRingChecks`: the kill commands on the kit's editing driver;
- `yankChecks`: `yank` and `yank-pop` on the same driver;
- `clipboardChecks`: the kill commands' clipboard sync on the same driver,
  over its clipboard model;
- `killRingPackageChecks`: the `Package` value against the contract check
  of `kill-ring-api`, each of the contract's checks one check here, and
  what else it registers.
-/

/-- Every check of the test driver, in the order they run. -/
def KillRingTest.checks : List KillRingTest.Check :=
  KillRingTest.killRingChecks ++ KillRingTest.yankChecks ++ KillRingTest.clipboardChecks ++
    KillRingTest.killRingPackageChecks

/-- Runs the checks and prints each that failed; the exit status is 1 when
one did. -/
def main : IO UInt32 := do
  let failed ← KillRingTest.failures KillRingTest.checks
  for name in failed do
    IO.eprintln s!"FAILED: {name}"
  if failed.isEmpty then
    IO.println s!"kill-ring-test: {KillRingTest.checks.length} checks passed"
    return 0
  else
    return 1
