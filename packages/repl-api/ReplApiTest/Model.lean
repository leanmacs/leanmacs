import ReplApiTest.Check
import ReplApiTest.ReplApi.Arguments
import ReplApiTest.ReplApi.Backend
import ReplApiTest.ReplApi.Item
import ReplApiTest.ReplApi.Layout
import ReplApiTest.ReplApi.Open
import ReplApiTest.ReplApi.Session
import ReplApiTest.ReplApiTest.Contract
import ReplApiTest.ReplApiTest.Fake
import ReplApiTest.ReplApiTest.Fake.Service
import ReplApiTest.ReplApiTest.OpenFake
import ReplApiTest.ReplApiTest.Protocol

/-!
# The test driver of the package `repl-api`

`lake test` builds and runs this (`mise run lean-test`, through
`tools/package-set.sh test`). It links no glue and no Rust archive. It only
imports the test modules and runs their checks:

- `protocolChecks`: the protocol's model (`ReplApiTest/Protocol.lean`),
  hand-written traces that replay and others each refused for the rule it
  breaks;
- `itemChecks`: an item's content (`ReplApi/Item.lean`), appended to as a
  stream when plain or Markdown and never when rich, and an item of rich
  content equal only to itself;
- `sessionChecks`: a session's vocabulary (`ReplApi/Session.lean`), the
  kind of each context and the words of each refusal;
- `argumentsChecks`: a session's values as command arguments
  (`ReplApi/Arguments.lean`), every event of a batch, rich content with
  every part, a start's answer, each context, each order and a status's
  fields read back as themselves, and a truncated list, an unknown kind and
  an argument left over read as none;
- `backendChecks`: the backend point (`ReplApi/Backend.lean`), a test
  package's two fake backends registered from its `setup` and listed with
  their names, languages and minor modes, the choice by name, config's
  backend of a package's name, and the pure listing and choice;
- `layoutChecks`: the fold-key layout (`ReplApi/Layout.lean`), keys read
  back as their item's id, occurrence and inner key, and an unscoped key
  as none;
- `openChecks`: the open request (`ReplApi/Open.lean`), its codec, its
  refusals' words, and `ReplApi.open` with no REPL registered;
- `fakeChecks`: the fake backend's pure state machine
  (`ReplApiTest/Fake.lean`): beats, an interrupt, a stop, a resume, a
  completion, an unknown session and the rich script's item;
- `serviceChecks`: the fake's package service
  (`ReplApiTest/Fake/Service.lean`) at the runner's port: its requests'
  codec and when a `next` completes;
- `openFakeChecks`: the open fake's bookkeeping of a buffer
  (`ReplApiTest/OpenFake.lean`), its first input, its sends idle and
  mid-turn, and its record's codec;
- `contractChecks`: the contract (`ReplApiTest/Contract.lean`) on the
  fake's pure model, holding of every script that keeps the protocol and
  failing each flawed one on its rule.

The same properties run in jobs over the fake's service in the package's
linked test (`ReplApiTest/Linked.lean`).
-/

/-- Every check of the test driver, in the order they run. -/
def ReplApiTest.checks : List ReplApiTest.Check :=
  ReplApiTest.protocolChecks ++ ReplApiTest.itemChecks ++ ReplApiTest.sessionChecks ++
    ReplApiTest.argumentsChecks ++
    ReplApiTest.backendChecks ++
    ReplApiTest.layoutChecks ++
    ReplApiTest.openChecks ++
    ReplApiTest.fakeChecks ++
    ReplApiTest.serviceChecks ++
    ReplApiTest.openFakeChecks ++
    ReplApiTest.contractChecks

/-- Runs the checks and prints each that failed; the exit status is 1 when
one did. -/
def main : IO UInt32 := do
  let failed ← ReplApiTest.failures ReplApiTest.checks
  for name in failed do
    IO.eprintln s!"FAILED: {name}"
  if failed.isEmpty then
    IO.println s!"repl-api-test: {ReplApiTest.checks.length} checks passed"
    return 0
  else
    return 1
