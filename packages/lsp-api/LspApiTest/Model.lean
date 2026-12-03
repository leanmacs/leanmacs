import LspApiTest.Check
import LspApiTest.LspApi
import LspApiTest.LspApi.Arguments
import LspApiTest.LspApi.Completion
import LspApiTest.LspApiTest.Contract
import LspApiTest.LspApiTest.Fake
import LspApiTest.LspApiTest.Protocol

/-!
# The test driver of the package `lsp-api`

`lake test` builds and runs this (`mise run lean-test`, through
`tools/package-set.sh test`). It links no glue and no Rust archive. It only
imports the test modules and runs their checks:

- `protocolChecks`: the protocol's model (`LspApiTest/Protocol.lean`),
  each rule of `step` and what `replay` says of a broken trace. The
  theorems over every reachable state are built, not run
  (`LspApiTest/Protocol/Theorems.lean`);
- `lspApiChecks`: the interface library (`LspApi.lean`): the service's
  request vocabulary read back as it was written and a malformed request
  refused, the server registration point a choice by language, a server's
  command and its root's candidates, a session's state and its words, and
  a stop's and a refusal's words;
- `argumentsChecks`: a session's values as command arguments
  (`LspApi/Arguments.lean`), each read back as it was written, a batch of a
  thousand events among them, and a truncated list, one with something
  after the value and an unknown kind read as none;
- `completionChecks`: a completion's items as candidates
  (`LspApi/Completion.lean`): every `CompletionItemKind` a kind with a
  distinct, non-empty word; the identifier before the cursor in each
  encoding; the region an item replaces, its edit's range or that
  identifier; and the candidate each shape of range gives, or none;
- `fakeChecks`: the fake of the service (`LspApiTest/Fake.lean`) at the
  runner's port: what each request answers, when a `next` completes, the
  withdrawals, the server's own moves, when it holds nothing, and its
  record of every request;
- `contractBiteChecks`: four flawed fakes, each refused by the contract on
  the property it breaks;
- `contractFailures`: the contract (`LspApiTest/Contract.lean`) against
  the fake.
-/

/-- Every check of the test driver, in the order they run. -/
def LspApiTest.checks : List LspApiTest.Check :=
  LspApiTest.protocolChecks ++ LspApiTest.lspApiChecks ++ LspApiTest.argumentsChecks ++
    LspApiTest.completionChecks ++
    LspApiTest.fakeChecks ++
    LspApiTest.contractBiteChecks

/-- Runs the checks, and prints each that failed; the exit status is 1 when
one did. -/
def main : IO UInt32 := do
  let failed := (← LspApiTest.failures LspApiTest.checks) ++ (← LspApiTest.contractFailures)
  for name in failed do
    IO.eprintln s!"FAILED: {name}"
  if failed.isEmpty then
    IO.println
        s!"lsp-api-test: {LspApiTest.checks.length} checks passed, and {LspApiTest.Contract.properties.length} properties of the service lsp hold of its fake"
    return 0
  else
    return 1
