import AgentsApiTest.AgentsApi
import AgentsApiTest.AgentsApi.Arguments
import AgentsApiTest.AgentsApi.Policy
import AgentsApiTest.AgentsApi.Sessions
import AgentsApiTest.AgentsApi.Start
import AgentsApiTest.AgentsApi.Table
import AgentsApiTest.AgentsApi.View
import AgentsApiTest.AgentsApiTest.Contract
import AgentsApiTest.AgentsApiTest.Fake
import AgentsApiTest.AgentsApiTest.Protocol
import AgentsApiTest.Check

/-!
# The test driver of the package `agents-api`

`lake test` builds and runs this (`mise run lean-test`, through
`tools/package-set.sh test`). It links no glue and no Rust archive. It only
imports the test modules and runs their checks:

- `protocolChecks`: the protocol's model (`AgentsApiTest/Protocol.lean`),
  each rule of `step` and what `replay` says of a broken trace. The
  theorems over every reachable state are built, not run
  (`AgentsApiTest/Protocol/Theorems.lean`);
- `agentsApiChecks`: the interface library (`AgentsApi.lean`): the service's
  request vocabulary read back as it was written and a malformed request
  refused, the agent registration point a choice by name, an agent's
  command, and a refusal's words;
- `argumentsChecks`: a session's values as command arguments
  (`AgentsApi/Arguments.lean`), each read back as it was written, and a
  malformed list read as none;
- `startRequestChecks`: the start request (`AgentsApi/Start.lean`), read
  back as it was written, a typed `agent-start`'s arguments read as no
  request, its default agent, its refusals' words, `agent-start`'s, and
  the workspaces a session may start in (`startableWorkspaces`);
- `viewChecks`: the extension point `ConversationView`
  (`AgentsApi/View.lean`), a choice by name, a tool call's line count of
  ten unless a view names another (`outputLines`), and the reader's row
  rule (`lines`, `terminated`, `rowCount`);
- `policyChecks`: the extension point `PermissionPolicy`
  (`AgentsApi/Policy.lean`): the default asks, a decision by kind or by id
  chooses an offered option or asks, and the point is a choice by name.
  The theorems that no policy answers with an option the request did not
  offer are built, not run (`AgentsApiTest/AgentsApi/Policy/Theorems.lean`);
- `tableChecks`: the agent table (`AgentsApi/Table.lean`): the reducer's
  attention and activity on a table of events, the list's order, the
  minted id, the display name, a record across a restart and the table's
  tree. The theorems that activity never feeds attention are built, not
  run (`AgentsApiTest/AgentsApi/Table/Theorems.lean`);
- `sessionsChecks`: the lookup of the sessions that work on an item
  (`AgentsApi/Sessions.lean`), run as the loop runs it on the editor's
  models from a state of two projects: every project's matching records,
  each project's in table order, the projects in the editor's order;
- `fakeChecks`: the fake of the service (`AgentsApiTest/Fake.lean`) at the
  runner's port: what each request answers and when a `next` completes;
- `contractBiteChecks`: three flawed fakes, each refused by the contract on
  the property it breaks;
- `contractFailures`: the contract (`AgentsApiTest/Contract.lean`) against
  the fake.
-/

/-- Every check of the test driver, in the order they run. -/
def AgentsApiTest.checks : List AgentsApiTest.Check :=
  AgentsApiTest.protocolChecks ++ AgentsApiTest.agentsApiChecks ++ AgentsApiTest.argumentsChecks ++
    AgentsApiTest.startRequestChecks ++
    AgentsApiTest.viewChecks ++
    AgentsApiTest.policyChecks ++
    AgentsApiTest.tableChecks ++
    AgentsApiTest.sessionsChecks ++
    AgentsApiTest.fakeChecks ++
    AgentsApiTest.contractBiteChecks

/-- Runs the checks, and prints each that failed; the exit status is 1 when
one did. -/
def main : IO UInt32 := do
  let failed :=
    (← AgentsApiTest.failures AgentsApiTest.checks) ++ (← AgentsApiTest.contractFailures)
  for name in failed do
    IO.eprintln s!"FAILED: {name}"
  if failed.isEmpty then
    IO.println
        s!"agents-api-test: {AgentsApiTest.checks.length} checks passed, and {AgentsApiTest.Contract.properties.length} properties of the service agents hold of its fake"
    return 0
  else
    return 1
