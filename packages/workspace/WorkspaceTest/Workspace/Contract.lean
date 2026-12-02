import Editor.Job
import Editor.Job.Model
import Editor.Process
import Editor.Process.Model
import Editor.Test.Driver
import Editor.Workspace
import Workspace.RememberedDisk
import WorkspaceTest.Finder.Contract
import WorkspaceTest.Finder.Model
import WorkspaceTest.Kit
import WorkspaceTest.Remembered.Contract

/-!
# Model tests: `WorkspaceTest/Finder/Contract.lean`

The model tests of `WorkspaceTest/Finder/Contract.lean`:
`workspaceFinderFailures` and `modeMarkerFailures`; and of
`WorkspaceTest/Remembered/Contract.lean`: `rememberedStoreFailures`. The
test driver's root,
`WorkspaceTest/Model.lean`, runs them; its module doc says what each shows.
-/

namespace WorkspaceTest

open Editor

/-- The names of the workspace finder's contract properties
(`WorkspaceTest/Finder/Contract.lean`) that do not hold of the pure model
(`World.find`), or of the real finder run on the job model of the
property's world (`World.jobModel`); and, for a property that must not ask
git, of a run that started a process. -/
def workspaceFinderFailures : IO (List String) :=
  pure <|
    (Workspace.FinderContract.properties "/").flatMap fun property =>
      let settings := property.settings "git"
      let directories := property.asked.map (·.1)
      let byModel := property.asked.map fun (directory, _) => property.world.find settings directory
      let (outcome, after) :=
        (property.answers "git").runModel (property.world.jobModel "git" directories)
      (if byModel == property.expected then []
        else [s!"the workspace finder's model: {property.name}"]) ++
        (if outcome == .finished property.expected then []
        else [s!"the workspace finder on the job model: {property.name}"]) ++
        if property.asksGit || after.processes.started.isEmpty then []
        else [s!"the workspace finder on the job model starts no process: {property.name}"]

/-- The names of the mode marker search's contract properties
(`WorkspaceTest/Finder/Contract.lean`, `Workspace.MarkerContract`) that do not
hold of the pure model (`World.presentMarkers`), or of the real search run
on the job model of the property's world (`World.jobModel`); and of a run
that started a process, which the search never does. -/
def modeMarkerFailures : IO (List String) :=
  pure <|
    (Workspace.MarkerContract.properties "/").flatMap fun property =>
      let byModel :=
        property.asked.map fun (directory, bound, _) =>
          property.world.presentMarkers property.markers directory bound
      let (outcome, after) := property.answers.runModel (property.world.jobModel "git" #[])
      (if byModel == property.expected then []
        else [s!"the mode marker search's model: {property.name}"]) ++
        (if outcome == .finished property.expected then []
        else [s!"the mode marker search on the job model: {property.name}"]) ++
        if after.processes.started.isEmpty then []
        else [s!"the mode marker search on the job model starts no process: {property.name}"]

namespace RememberedStoreTest

open Editor.Test

/-- The name of the command that reads the store afresh. -/
def readName : String :=
  "remembered-read"

/-- The name of the command that writes the document its argument's text
holds. -/
def writeName : String :=
  "remembered-write"

/-- The commands of the store's runs: a read afresh (`ensureRead`, from a
store not read), and a write of a read store holding the document its
argument is the text of (`writeNow`). -/
def commands : List (String × Dispatched) :=
  [(readName, fun _ => do
      Workspace.Remembered.setKept {}
      discard <| Workspace.RememberedDisk.ensureRead none
      return none),
    (writeName, fun call => do
      let .str text :: _ := call.arguments | return none
      if let .ok document := Workspace.Remembered.Document.read text.toUTF8 then
        Workspace.Remembered.setKept { disk := .read, document }
        Workspace.RememberedDisk.writeNow
      return none)]

/-- The jobs of the store's runs: its load and save. -/
def jobs (name : String) : Option (List Argument → Work) :=
  if name == Workspace.RememberedDisk.loadJob then some Workspace.RememberedDisk.loadWork
  else
    if name == Workspace.RememberedDisk.saveJob then some Workspace.RememberedDisk.saveWork
    else none

/-- `driver` once every post and job it holds is settled, with those they
start. -/
def drained (driver : TestDriver) : TestDriver :=
  (List.range 16).foldl
    (fun driver _ =>
      match driver.posting[0]? with
      | some job => (driver.posted job.id).1
      | none =>
        match driver.pending[0]? with
        | some job => (driver.finish job.id).1
        | none => driver)
    driver

/-- What the real adapter answers for `property` on the job model: each
read's answer, in order, and the file left; `none` when the driver could not
be made. -/
def byAdapter (property : Workspace.RememberedContract.Property) :
    Option (Array (Option Workspace.Remembered.Document) × Option ByteArray) := do
  let state := Workspace.RememberedContract.stateDirectory "/"
  let path := Workspace.Remembered.storeFile state
  let driver : TestDriver ← workspaceDriver jobs (dispatchKeys [] commands)
  let files :=
    if property.directory then driver.jobs.files.withDirectory state else driver.jobs.files
  let files := (property.start.map (files.withFile path ·)).getD files
  let driver :=
    { driver with
      loop := { driver.loop with state := { driver.loop.state with stateDirectory := some state } }
      jobs := { driver.jobs with files } }
  let ran : Array (Option Workspace.Remembered.Document) × TestDriver :=
    property.operations.foldl
      (fun ((answers, driver) : Array (Option Workspace.Remembered.Document) × TestDriver) op =>
        let invocation : Invocation :=
          match op with
          | .read => { command := readName }
          | .write document => { command := writeName, arguments := [.str document.render] }
        let driver := drained (driver.stepped (driver.loop.invoke driver.handed invocation)).1
        match op with
        | .read =>
          let kept := Workspace.Remembered.keptOf driver.loop.state
          (answers.push (if kept.disk == .read then some kept.document else none), driver)
        | .write _ => (answers, driver))
      ((#[] : Array (Option Workspace.Remembered.Document)), driver)
  return (ran.1, (ran.2.jobs.files.file? path).map (·.bytes))

end RememberedStoreTest

/-- The names of the remembered projects' store's contract properties
(`WorkspaceTest/Remembered/Contract.lean`) that do not hold of the pure
model (`RememberedModel.Store`), or of the real adapter
(`Workspace/RememberedDisk.lean`) run on the loop's driver over the job
model's files. -/
def rememberedStoreFailures : IO (List String) :=
  pure <|
    Workspace.RememberedContract.properties.flatMap fun property =>
      (if property.holdsOfModel then []
        else [s!"the remembered projects' store's model: {property.name}"]) ++
        if RememberedStoreTest.byAdapter property == some (property.answers, property.final) then []
        else [s!"the remembered projects' store on the job model: {property.name}"]

end WorkspaceTest
