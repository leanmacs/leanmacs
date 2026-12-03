import Editor.RealHost
import Editor.Test.Linked.Jobs
import Editor.Test.Linked.Services
import Lsp.Real
import LspApiTest.Contract
import LspTest.Check
import LspTest.ScriptedServer

/-!
# Linked tests: `lsp-api`'s contract on lsp's library

The contract of the service `lsp` (`LspApiTest/Contract.lean`) against
lsp's library, loaded from where the build staged it and reached only
through the glue's table, as the runner's package service
(`Lsp.Real.service`), over the linked test kit's table of waits and its
completion pump (`Editor.Test.Linked.Services.start`), the same queue and
pump the editor runs. Each property's canonical server is the scripted
server (`LspTest.ScriptedServer`), opened as a streaming child through the
real process port as `LspApi.Job.start` opens one, its input piped, its
standard output framed as `Content-Length` messages and each stream
bounded at `LspApi.messageBound`, and handed to the library by its number,
which takes it over through the package runtime; each property's child is
ended at its end, whatever state its session is in. So the fake the
package's driver holds to the contract and the library cannot drift apart,
and every one of the fourteen properties, the model's replay among them, runs
on the crate's real threads.

It runs the contract against the real library, outside the rule of the
wiring set (`docs/dev-practices/real-thread-checks.md`).
-/

/-- This module is of the wiring set (`Editor/RealHost.lean`). -/
def wiringSet.LspTest.Linked.Lsp.Real.Contract : Editor.WiringSet :=
  .contract "lsp-api's service lsp, on lsp's library"

namespace LspTest.Linked

open Editor

/-- Opens the scripted server in `directory` as a streaming child through
`services`' real process port, as `LspApi.Job.start` opens a server, and
gives its number once it is open. -/
def openedServer (services : Editor.Test.Linked.Services) (directory : System.FilePath) : IO Nat :=
  do
  let request :=
    ProcessRequest.start (ScriptedServer.command directory.toString)
      { input := true, stdout := .contentLength, bound := LspApi.messageBound }
  let (child, wait) ← services.completions.register
  services.jobs.processes.start child request
  -- Waited for on the wait itself; the kit's patience is a hang guard.
  unless (← Job.awaitWithin Editor.Test.Linked.patience wait.result?) == some (some .completed) do
    throw (IO.userError "the scripted server's start did not complete")
  match ← services.jobs.processes.take child request with
  | .ok _ =>
    return child.toNat
  | .error refusal =>
    throw (IO.userError s!"the scripted server was refused: {repr refusal}")

/-- The crate as the contract's rig, over `services`, each canonical server
opened in `directory`. -/
def realRig (services : Editor.Test.Linked.Services) (directory : System.FilePath) :
    LspApiTest.Contract.Rig :=
  { name := "the lsp crate", service := Lsp.Real.service, completions := services.completions
    patience := Editor.Test.Linked.patience
    opened := openedServer services directory
    release := fun child => services.jobs.processes.cancel child.toUInt64 }

/-- The check of the crate: every property of the contract, each on a
scripted server of its own, in a temporary directory removed once the
process service has reaped them. -/
def contractChecks (services : Editor.Test.Linked.Services) : List Check :=
  [{  name :=
        s!"the lsp crate holds the {LspApiTest.Contract.properties.length} properties of lsp-api's service lsp, each on a scripted server of its own"
      run :=
        Editor.Test.Linked.withFiles services.jobs (targets := [.processes]) fun directory => do
          let failing ← LspApiTest.Contract.failures (realRig services directory)
          saw failing.isEmpty s!"{failing}" }]

end LspTest.Linked
