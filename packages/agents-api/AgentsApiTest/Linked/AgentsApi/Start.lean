import AgentsApiTest.Check
import AgentsApiTest.Linked.StartContract
import AgentsApiTest.StartFake
import Editor.Api
import Editor.Test.Linked.Host

/-!
# Linked tests: `AgentsApi/Start.lean`

The start request through the headless host stepped on the check's thread,
over `agents-api`'s fake of the service (`AgentsApiTest.Fake`):

- **The start contract on the model** (`startChecks`): the start contract
  (`AgentsApiTest/Linked/StartContract.lean`) run on the start fake
  (`AgentsApiTest/StartFake.lean`), the model of the start request that
  `acp`'s `agent-start` is held to as well.
- **The start fake keeps its requests**: a request it took is the one
  `StartFake.requests` reads back, and a refused one is not kept.
- **No implementation**: on a stage with the contract's caller and no
  `agent-start` registered, `AgentsApi.start` says `agent-start: no such
  command` and answers that nothing ran, and nothing is asked of the
  service and no child starts. It is `AgentsApi.start`'s own behaviour, so
  it is pinned here and not by the contract, whose stage always holds an
  implementation.
-/

namespace AgentsApiTest.Linked

open Editor
open Editor.Test.Linked
open AgentsApi

/-- The name of the command that says, in the echo area, the start fake's
requests: `requests: [<root> <agent> <prompt, or nothing>, …]`. -/
def requestsProbe : String :=
  "start-fake-requests"

/-- A package of the check's own that registers `requestsProbe`. -/
def requestsProbePackage : Package :=
  { name := "start-fake-probe"
    setup :=
      commandWith requestsProbe fun _ => do
        let held ← StartFake.requests
        let words :=
          held.toList.map fun request => s!"{request.root} {request.agent} {request.prompt.getD ""}"
        message s!"requests: {words}" }

/-- The checks of the start request: the contract on the start fake, the
fake's own record of its requests, and `AgentsApi.start` with no
implementation. -/
def startChecks (context : HostContext) : List Check :=
  startContractChecks context #[StartFake.package] ++
    [{  name := "the start fake keeps the request it took"
        run :=
          withStartStage context #[StartFake.package, requestsProbePackage] startRequest
            fun session _ _ => do
            inWorkspace session
            discard <| askedStart session
            session.ask [.run requestsProbe]
            let kept ← session.echo
            saw (holdsText kept s!"requests: [{startRoot} {contractAgent.name} {firstPrompt}]")
                s!"kept {kept}" },
      { name := "the start fake keeps no request it refused"
        run :=
          withStartStage context #[StartFake.package, requestsProbePackage]
            { startRequest with agent := "nobody" } fun session _ _ => do
            inWorkspace session
            discard <| askedStart session
            session.ask [.run requestsProbe]
            let kept ← session.echo
            saw (holdsText kept "requests: []") s!"kept {kept}" },
      { name :=
          "with no agent-start registered, AgentsApi.start says agent-start: no such command, answers false, and nothing starts"
        run :=
          withStartStage context #[] startRequest fun session fake fakes => do
            inWorkspace session
            let said ← askedStart session
            let answers ← answersOf session
            let requests ← requestsOf fake
            let children ← childrenStarted fakes
            saw
                (holdsText said "agent-start: no such command" &&
                  holdsText answers "answers: [false]" &&
                  requests.isEmpty &&
                  children.isEmpty)
                s!"said {said}; answers {answers}; requests {repr requests}; children {repr children}" }]

end AgentsApiTest.Linked
