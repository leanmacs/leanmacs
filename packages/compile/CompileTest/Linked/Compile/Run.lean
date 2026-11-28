import Compile
import Compile.Run
import CompileTest.Check
import CompileTest.Linked.Compile
import Editor.InputScheme.Test
import Editor.Job.Fake
import Editor.Process
import Editor.Process.Model
import Editor.Test.Linked.Host
import Editor.Test.Linked.Keys

/-!
# Linked tests: `Compile/Run.lean`

The tests of `Compile/Run.lean` that need the Rust library:
`runHostChecks`, the run panel through the headless host on a stepped
stage, with the default config `mise run install` ships
(`config/default`), its child and its files the stage's fakes. The run
panel over the real process service is `runRealProcessCheck`, of the wiring
set (`CompileTest/Linked/Compile/Real.lean`). The linked test's root,
`CompileTest/Linked.lean`, runs them; its module doc says what each shows.
-/

namespace CompileTest

open Editor
open Editor.Test.Linked

/-- The directory of the default config, from the package's directory,
where the gate runs the linked test. -/
def defaultConfigDirectory : System.FilePath :=
  "../../config/default"

/-- The module a config file at `path`, below its directory, is: `init` for
the root, `Config.Leader` for `Config/Leader.lean`. -/
def moduleOfPath (path : String) : String :=
  if path == Config.rootPath then Config.rootModule
  else
    ".".intercalate ((String.ofList (path.toList.take (path.length - ".lean".length))).splitOn "/")

/-- The default config as a source, read from its directory each time it is
asked (`configFiles`), each file under its module's name. -/
def defaultConfigSource : Config.Source :=
  sourceOver do
    let files ← configFiles defaultConfigDirectory
    return files.map fun (path, text) => (moduleOfPath path, text)

/-- The line the run checks through the host run: a child that writes one
line and then waits until it is killed. -/
def runHostLine : String :=
  "printf 'r1\\n'; exec sleep 600"

/-- What the process fake of `runHostChecks` runs for `runHostLine` in
`hostDirectory`: the child writes `r1` and then pauses, so a run's first
read delivers that line alone, with no end. -/
def runHostChild : Process.StreamScript :=
  { command :=
      { program := "/bin/sh", arguments := #["-c", runHostLine], directory := hostDirectory }
    steps := #[.write .out "r1\n".toUTF8, .pause 600000] }

/-- Runs `check` against a host stepped on the check's thread over a stepped
stage (`Stage.stepped`), with the elaborator of `context` and the default
config as its config (`defaultConfigSource`), handed `context.packages` and
its working directory `hostDirectory`: its file fake holds that directory
and nothing in it, and its process fake runs `runHostChild` for
`runHostLine`. `check` is handed the session and the process fake. -/
def withRunHost (context : HostContext) (check : Session → Job.FakeProcesses → IO Bool) : IO Bool :=
  do
  let stage ←
    Stage.new context context.elaborator defaultConfigSource { packages := context.packages }
  let stage ←
    stage.stepped ((({} : FileModel).withDirectory "/").withDirectory hostDirectory)
        { streams := #[runHostChild] }
  let some fakes := stage.fakes | return false
  let stage :=
    { stage with collaborators := { stage.collaborators with workingDirectory := hostDirectory } }
  onStage stage fun drive stage => check (Session.ofStage drive "/" stage) fakes.services.processes

/-- Steps the run a command just started to its first read's line, posted
and shown, with the process fake answering at once; then holds the fake's
completions, moves the clock past the run's pause after its post
(`Compile.batchPause`) and steps again, so the run's next read is held and
the child is running, as the real one sleeping in `exec sleep 600` is. -/
def heldRun (session : Session) (processes : Job.FakeProcesses) : IO Unit := do
  session.step
  processes.letGo
  session.step
  processes.holdCompletions
  session.clock.advance Compile.batchPause
  session.step

/-- The indices in the process fake's log `log` of its starts of a streaming
child, and of its withdrawals and kills, oldest first. -/
def startsAndEnds (log : Array (Job.FakeProcesses.Order × UInt64)) : Array Nat × Array Nat :=
  (List.range log.size).foldl
    (fun (starts, ends) index =>
      let order : Option Job.FakeProcesses.Order := log[index]?.map (·.1)
      match order with
      | some (.start _ (.start ..)) => (starts.push index, ends)
      | some (.withdraw _) | some (.kill _) => (starts, ends.push index)
      | _ => (starts, ends))
    (#[], #[])

/-- The rectangle of the view a scene's view line `line` prints (`view <id>
<x>,<y> <width>x<height>: …`): its left, its top, its width and its
height. -/
def viewRect? (line : String) : Option (Nat × Nat × Nat × Nat) := do
  let parts := line.splitOn " "
  guard (parts[0]? == some "view")
  let [x, y] := (← parts[2]?).splitOn "," | none
  let [width, height] := ((← parts[3]?).replace ":" "").splitOn "x" | none
  return (← x.toNat?, ← y.toNat?, ← width.toNat?, ← height.toNat?)

/-- Whether, in the scene `lines` printed, the view whose text holds `part`
starts at the frame's left edge, is `width` wide, the frame's width, and is
below every other view: docked at the bottom edge, under the tiled
windows. -/
def dockedBelow (lines : Array String) (part : String) (width : Nat) : Bool :=
  let views := lines.filter (·.startsWith "view ")
  match views.find? (holding #[·] part) with
  | none => false
  | some docked =>
    match viewRect? docked with
    | none => false
    | some (x, y, wide, _) =>
      x == 0 && wide == width && y > 0 &&
        views.all fun line =>
          line == docked || (viewRect? line).any fun (_, top, _, height) => top + height ≤ y

/-- The checks of the run panel through the headless host, handed the
packages a set hands its editor (`context.packages`), with the default
config, on a stepped stage: the child is the stage's process fake
(`runHostChild`), and each scene is asked after the session is stepped to
rest. -/
def runHostChecks (context : HostContext) : List Check :=
  [{  name :=
        "criterion 9: with the default config, run-command runs its line into *run*, docked in a view as wide as the frame below the tiled windows; the test scheme's leader then r r, the default config's <leader> r r, reruns it, which kills the first child before the second starts and makes the header say run 2; kill-run then withdraws the second child's wait and the header says killed"
      run :=
        withRunHost context fun session processes => do
          session.ask [.reload]
          session.resize 640 480
          let reloaded ← session.output.get
          unless ← exRun session s!"{Compile.runCommandName} {runHostLine}" do
            return false
          heldRun session processes
          let first ← session.sceneLines
          let startsBefore := (startsAndEnds (← processes.log)).1.size
          session.pressKeys (TestScheme.leader ++ keysOf "r r")
          heldRun session processes
          let rerun ← session.sceneLines
          let (starts, ends) := startsAndEnds (← processes.log)
          unless ← exRun session Compile.killRunName do
            return false
          session.step
          processes.letGo
          session.step
          let killed ← session.sceneLines
          let withdrawn ← processes.withdrawn
          saw
              (holding reloaded "reload 1: installed" && holding first "r1" &&
                holding first "· run 1\\n" &&
                startsBefore == 1 &&
                starts.size == 2 &&
                (ends.find? (fun index => starts[0]?.any (· < index))).any
                  (fun index => starts[1]?.any (index < ·)) &&
                holding rerun "· run 2\\nr1\\n" &&
                withdrawn.size ≥ 2 &&
                holding killed "· killed after " &&
                holding killed "· run 2\\n" &&
                dockedBelow first "· run 1" 640)
              s!"reloaded {reloaded}; first {first}; rerun {rerun}; killed {killed}; log {starts} {ends}; withdrawn {withdrawn}" }]

end CompileTest
