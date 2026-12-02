import Editor.Invocation
import Editor.Test.Driver
import Editor.Test.Keys
import Editor.Test.Prompts
import Workspace.Remembered
import Workspace.RememberedDisk
import WorkspaceTest.Kit
import WorkspaceTest.Support.FindFile

/-!
# Model tests: support: Remembered

The driver of the checks over the remembered projects: their state
directory and file, the store's jobs beside the finder checks', the driver
made of the finder checks' with a state directory, config's roots and a
world of files, and how a check drains it, runs a command and reads what
it keeps and lists. Shared by the checks of the remembered projects and
`project-forget` (`WorkspaceTest/Workspace/Remembered.lean`) and of
`project-switch` (`WorkspaceTest/Workspace/Switch.lean`), each with its own
jobs, commands and keys; it holds no checks of its own.
-/

namespace WorkspaceTest

open Editor
open Editor.Test
open Editor.Workspace.Remembered

namespace RememberedSupport

/-- The state directory of the checks. -/
def state : System.FilePath :=
  "/state"

/-- The file the checks' remembered projects are kept in. -/
def storePath : System.FilePath :=
  storeFile state

/-- The jobs of the checks with `more`: the remembered projects' load and
save, then `more`'s, then the finder checks'. -/
def jobsWith (more : String → Option (List Argument → Work)) (name : String) :
    Option (List Argument → Work) :=
  if name == Workspace.RememberedDisk.loadJob then some Workspace.RememberedDisk.loadWork
  else
    if name == Workspace.RememberedDisk.saveJob then some Workspace.RememberedDisk.saveWork
    else (more name).orElse fun _ => FindFileTest.jobs name

/-- The driver of the checks: the finder checks' over `world`, with the jobs
`registered`, the commands `commands` and the keys `bindings`, its state
directory `directory`, config's roots `roots`, and `files` as its files when
given. -/
def driverWith (registered : String → Option (List Argument → Work))
    (commands : List (String × Dispatched)) (bindings : List (String × Invocation))
    (world : Workspace.World := workspaceWorld) (directory : Option System.FilePath := some state)
    (roots : Array Workspace.ConfigRoot := #[]) (files : Option FileModel := none) :
    Option TestDriver :=
  (FindFileTest.driver (world := world) (registered := registered) (commands := commands)
        (bindings := bindings)).map
    fun driver =>
    { driver with
      loop := { driver.loop with state := { driver.loop.state with stateDirectory := directory } }
      keys :=
        { driver.keys with registered := { driver.keys.registered with workspaceRoots := roots } }
      jobs := { driver.jobs with files := files.getD driver.jobs.files } }

/-- `driver` once every post it holds has arrived and every job it holds has
finished, but those called `but`, oldest first, with those they start. -/
def settledExcept (driver : TestDriver) (but : String := "") : TestDriver :=
  (List.range 64).foldl
    (fun driver _ =>
      match driver.posting[0]? with
      | some job => (driver.posted job.id).1
      | none =>
        match driver.pending.find? (·.name != but) with
        | some job => (driver.finish job.id).1
        | none => driver)
    driver

/-- `driver` once everything it holds is settled. -/
def drained (driver : TestDriver) : TestDriver :=
  settledExcept driver

/-- `driver` once `keys` are pressed, and drained. -/
def after (driver : TestDriver) (keys : String) : TestDriver :=
  drained (fedTo driver (presses keys)).1

/-- `driver` once `command` is invoked with `arguments`, and drained. -/
def ran (driver : TestDriver) (command : String) (arguments : List Argument := []) : TestDriver :=
  drained (driver.stepped (driver.loop.invoke driver.handed { command, arguments })).1

/-- The bytes of the store file in `driver`'s world. -/
def storeBytes (driver : TestDriver) : Option ByteArray :=
  (driver.jobs.files.file? storePath).map (·.bytes)

/-- The document the store file holds in `driver`'s world. -/
def storeOf (driver : TestDriver) : Option Document := do
  (Document.read (← storeBytes driver)).toOption

/-- What `driver` keeps of the remembered projects. -/
def kept (driver : TestDriver) : Kept :=
  keptOf driver.loop.state

/-- The texts and annotations the prompt open in `driver` lists. -/
def listed (driver : TestDriver) : Option (Array (String × Option String)) :=
  (candidatesOf driver).map (·.listed.map fun shown => (shown.text, shown.candidate.annotation))

end RememberedSupport

end WorkspaceTest
