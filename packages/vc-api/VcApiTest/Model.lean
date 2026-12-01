import VcApiTest.Check
import VcApiTest.VcApi
import VcApiTest.VcApiTest.Contract
import VcApiTest.VcApiTest.Fake

/-!
# The test driver of the package `vc-api`

`lake test` builds and runs this (`mise run lean-test`, through
`tools/package-set.sh test`). It links no glue and no Rust archive. It only
imports the test modules and runs their checks and the contract's failure
list, which were the core's (`ModelTest.<name>`) while the interface was
staged in the core, with their sentences as they were. The tests of
`VcApi.lean` are in `VcApiTest/VcApi.lean`, and those of the published test
support, `VcApiTest/Fake.lean` and `VcApiTest/Contract.lean`, in
`VcApiTest/VcApiTest/`:

- `versionControlModelChecks`: the model of a repository, the fake of the
  interface library `vc-api` (`VcApiTest/Fake.lean`): its status of each
  state, how it pairs renames, and what its writes do, a discard's among
  them: where a discarded hunk is found, nearest its row in git's order,
  and what discarding files and untracked files does; and each kind of
  commit with its switches and author, a message cleaned as git cleans it,
  the refusals in git's order, and a commit's full message; and the
  remotes: the status's upstream, its remote and branch, and divergence, a remote-tracking name
  and `@{upstream}` resolved, the remotes, a log range, and what a fetch, a
  pull and a push do in each case of their order; and the branches: each
  local branch with its upstream and the remotes, and what a checkout, a
  create, a rename, a delete and a set upstream do in each case of their
  order, a forced delete removing an unmerged branch and its upstream; and
  the stashes: the commits a save makes, over `HEAD`'s commit unfrozen, and
  their files, the `WIP` and `On` messages, white space folded and
  detached, each scope's index and working tree, untracked files saved and
  dropped, each refusal of a save and of an apply in git's order, a mixed
  path's index-only save among them, `stashAt` and a stale ref, a pop, an
  apply and a drop, and a stash's log and change read through its base;
- `vcApiChecks`: the interface library `vc-api` (`VcApi.lean`): a commit's
  dashed target and malformed author, a fetch's, a push's and a log
  range's dashed names, and each branch write's, refused before anything
  runs, and a branch not fully merged said; an index-only stash with
  untracked files refused, a dashed message not, and a stale stash said;
  its hunk
  helpers, a hunk located to discard with its context from the working
  file and partial hunks that change only the selected lines when staged,
  unstaged or discarded on the model, or are none; the backend
  point is a choice by the name `git`, so a consumer connects through the
  latest backend of that name, config's after a package's, never through
  one of another name, and with no `git` backend has no connection; its names are the core's
  gutter jobs and the default order's `review`; the fake's backend answers
  from the model; and its registration check holds of a package that
  registers the backend `git`, the gutter jobs and the segment, and fails
  one that leaves any of them out;
- `versionControlContractReportChecks`: what a property of the
  version-control contract says when it does not hold: the hook refusal,
  over a model whose hook prints something else, says the commit's exit
  and whole message and both reads of `a.txt` (`Property.seen`), and a
  property is named with what it saw, or by its name alone
  (`Property.failure`);
- `versionControlContractFailures`: the version-control contract
  (`VcApiTest/Contract.lean`) against the model, each failure with what its
  property saw.
-/

/-- Every check of the test driver, in the order they run. -/
def VcApiTest.checks : List VcApiTest.Check :=
  VcApiTest.versionControlModelChecks ++ VcApiTest.vcApiChecks ++
    VcApiTest.versionControlContractReportChecks

/-- Runs the checks and the contract's failure list, and prints each that
failed; the exit status is 1 when one did. -/
def main : IO UInt32 := do
  let failed :=
    (← VcApiTest.failures VcApiTest.checks) ++ (← VcApiTest.versionControlContractFailures)
  for name in failed do
    IO.eprintln s!"FAILED: {name}"
  if failed.isEmpty then
    IO.println
        s!"vc-api-test: {VcApiTest.checks.length} checks passed, and {Editor.VersionControlContract.properties.length} properties of the version-control interface hold of its model"
    return 0
  else
    return 1
