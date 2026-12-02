import Editor.InputScheme.Test
import Editor.Invocation
import Editor.RealHost
import Editor.Test.Linked.Rig
import Editor.Test.Linked.Trees
import Workspace.Compiled
import Workspace.RememberedDisk
import WorkspaceTest.Check
import WorkspaceTest.Remembered.Contract

/-!
# Linked tests: `Workspace/RememberedDisk.lean`

The tests of `Workspace/RememberedDisk.lean`: `rememberedStoreContractChecks`,
the remembered projects' store's contract
(`WorkspaceTest/Remembered/Contract.lean`) against the real adapter, its
load and save jobs and their commands, over the library's file service and
text store, a check for each property, each in a temporary directory of its
own, removed only once the services have worked what was handed to them
(`withFlushedBase`). The linked test's root, `WorkspaceTest/Linked.lean`,
runs them; its module doc says what each shows.

It runs a port's contract against its real adapter, outside the rule of the
wiring set (`docs/dev-practices/real-thread-checks.md`): it declares
`.contract` because its root hands it the real services.
-/

/-- This module is of the wiring set (`Editor/RealHost.lean`). -/
def wiringSet.WorkspaceTest.Linked.Workspace.Remembered : Editor.WiringSet :=
  .contract "Workspace.RememberedContract against the real file service and text store"

namespace WorkspaceTest.Linked

open Editor
open Editor.Test.Linked

/-- The name of the command that reads the store afresh. -/
def rememberedReadName : String :=
  "remembered-read"

/-- The name of the command that writes the document its argument's text
holds. -/
def rememberedWriteName : String :=
  "remembered-write"

/-- The store's jobs, as the workspace package registers them. -/
def rememberedJobs : Array Config.JobRegistration :=
  Workspace.package.registered.jobs.filter fun job =>
    job.name == Workspace.RememberedDisk.loadJob || job.name == Workspace.RememberedDisk.saveJob

/-- The keys of the store's runs: none bound; a read afresh
(`ensureRead`, from a store not read), and a write of a read store holding
the document its argument is the text of (`writeNow`); the store's jobs
registered. -/
def rememberedKeys : Loop.Keys TestScheme.scheme :=
  { command? := fun name =>
      if name == rememberedReadName then
        some fun _ => do
          Workspace.Remembered.setKept {}
          discard <| Workspace.RememberedDisk.ensureRead none
          return none
      else
        if name == rememberedWriteName then
          some fun call => do
            let .str text :: _ := call.arguments | return none
            if let .ok document := Workspace.Remembered.Document.read text.toUTF8 then
              Workspace.Remembered.setKept { disk := .read, document }
              Workspace.RememberedDisk.writeNow
            return none
        else none
    registered := { jobs := fun name => rememberedJobs.any (·.name == name) } }

/-- What the real adapter answers for `property` over `rig`, with the state
directory under `base`: each read's answer, in order, and the file left;
`none` when a step was refused or a job did not end. -/
def rememberedByAdapter (rig : ProjectRig) (base : System.FilePath)
    (property : Workspace.RememberedContract.Property) :
    IO (Option (Array (Option Workspace.Remembered.Document) × Option ByteArray)) := do
  let state := Workspace.RememberedContract.stateDirectory base
  let path := Workspace.Remembered.storeFile state
  if property.directory then
    IO.FS.createDirAll state
  if let some bytes := property.start then
    IO.FS.createDirAll state
    IO.FS.writeBinFile path bytes
  let begin : EditorM (Loop TestScheme.scheme) := do
    let loop ← Loop.start TestScheme.scheme ⟨640, 480⟩
    return { loop with state := loop.state.hostedBy base none (some state) }
  let (started, texts) ← begin.runReal (RealTexts.over rig.published) rig.display
  let .ok loop := started | return none
  let mut loop := loop
  let mut texts := texts
  let mut answers : Array (Option Workspace.Remembered.Document) := #[]
  for op in property.operations do
    let invocation : Invocation :=
      match op with
      | .read => { command := rememberedReadName }
      | .write document => { command := rememberedWriteName, arguments := [.str document.render] }
    let some (settled, after) ←
      runSettledFrom rig loop texts [invocation] rememberedKeys rememberedJobs | return none
    loop := settled
    texts := after
    if let .read := op then
      let kept := Workspace.Remembered.keptOf loop.state
      answers := answers.push (if kept.disk == .read then some kept.document else none)
  let final ←
    if ← path.pathExists then
      some <$> IO.FS.readBinFile path
    else
      pure none
  return some (answers, final)

/-- The remembered projects' store's contract properties
(`WorkspaceTest/Remembered/Contract.lean`) against the real adapter over the
library's file service and text store, a check each, in the contract's
order, each in a temporary directory of its own. -/
def rememberedStoreContractChecks (services : Job.Services) : List Check :=
  Workspace.RememberedContract.properties.map fun property =>
    { name := s!"the remembered projects' store over the file service: {property.name}"
      run :=
        withFlushedBase services fun base => do
          let rig ← ProjectRig.over services
          return (← rememberedByAdapter rig base property) ==
              some (property.answers, property.final) }

end WorkspaceTest.Linked
