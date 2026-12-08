import ReplApiTest.Linked.Contract
import ReplLeanProject.Session
import ReplLeanProjectTest.Check
import ReplLeanProjectTest.Linked.Support.Stage
import ReplLeanProjectTest.Support.Replies

/-!
# Linked tests: `ReplLeanProject/Backend.lean`, over a scripted repl

The backend `lean-project` through jobs on a host stepped on the check's
thread over the file and process fakes
(`ReplLeanProjectTest/Linked/Support/Stage.lean`), its children the
scripted repl (`ReplLeanProjectTest/Support/Replies.lean`). A check runs as
a job of its own package's over the backend by name, saying what it saw in
the echo area, and reads what the process fake recorded; every session a
check starts has ended before its job ends. None is of the wiring set: the
fakes run on the check's own thread.

- **AC1** (repl-mode phase 9; `contractChecks`): each property of
  repl-api's contract (`ReplApiTest.Contract.properties`) holds of the
  backend, one check a property, each on a stage of its own. The process
  fake is held while the property's job runs and let go once it waits, so
  the interruptible input's turn is in flight when the interrupt comes.
- **AC2** (`backendChecks`): a session started in
  `/work/p/src` and one started in `/work/p` each start one child,
  `lake env repl` in `/work/p`, the directory of the project's lakefile;
  one started in `/work/q`, under no lakefile, is refused naming `/work/q`
  and starts none.
- **AC3**: `def x := 2`, answered with env 1, then `#eval x`: the command
  written after the probe carries no env, the one after it carries env 1,
  and the second turn holds the output `2`.
- **AC4**: an answer whose message is an error at line 2, column 9 is a
  diagnostic at 2:9 with its text, and the turn ends failed.
- **AC5**: where `lake env repl` cannot be started, and where it exits at
  once as it does in a project with no repl, the session's events are one
  error item naming `/work/p` and saying to add the repl, then its end,
  failed, before any turn.
-/

namespace ReplLeanProjectTest.Linked

open Editor
open Editor.Test.Linked
open ReplLeanProjectTest.Replies

/-- A session's events from its start in `directory` to its end, which it
reaches by itself, in words. -/
def endedAlone (backend : ReplApi.Backend) (directory : String := project) : JobM String := do
  let session ← started backend directory
  return described (← takeUntil backend session fun event => event matches .ended _)

/-- Starts a session in `directory`, answers one input in a turn, stops it,
and says the input's turn. -/
def oneTurnIn (directory : String) (backend : ReplApi.Backend) : JobM String := do
  let session ← started backend directory
  let turn ← turnOf backend session "#eval 1"
  discard <| stopped backend session
  return described turn

/-- The contract's scenario on the stage. -/
def scenario : ReplApiTest.Contract.Scenario :=
  { context := .directory project, inputs := ("#eval 1", "def x := 2"), interruptible := "#eval x"
    query := .complete "#ev" 3 }

/-- The child the contract's sessions start: it answers the probe and four
commands. -/
def contractChild : Process.StreamScript :=
  answering project
    #[probeReply, messageReply 1 "info" 1 0 "1", envReply 2, messageReply 3 "info" 1 0 "2",
      envReply 4]

/-- The checks of repl-api's contract over the backend `lean-project`. -/
def contractChecks (context : HostContext) : List Check :=
  ReplApiTest.Contract.properties.map fun property =>
    { name := s!"repl-mode phase 9 AC1: lean-project over a scripted repl: {property.name}"
      run := do
        withProjectStage context
            [(checkName, fun backend => do
                let (held, saw) ←
                  property.holds (ReplApiTest.Contract.Driver.ofBackend backend fun _ => pure ())
                      scenario
                return s!"held {held}: {saw}")]
            #[contractChild] fun session fakes => do
            let echo ← ranHeld session fakes checkName
            saw (echo.startsWith s!"{checkName}: held true") echo }

/-- The checks of the backend over a scripted repl. -/
def backendChecks (context : HostContext) : List Check :=
  let child := answering project #[probeReply, messageReply 1 "info" 1 0 "1"]
  [{  name :=
        "repl-mode phase 9 AC2: a session started below the project's root, and one started at it, each start lake env repl in the directory of its lakefile"
      run := do
        let below ←
          onProject context #[child] (oneTurnIn projectSource) fun fakes echo => do
              saw
                  (echo == s!"{checkName}: started; output 1; completed" &&
                    (← startedCommands fakes) == #[ReplLeanProject.command project])
                  s!"{echo} {repr (← startedCommands fakes)}"
        let atRoot ←
          onProject context #[child] (oneTurnIn project) fun fakes echo => do
              saw
                  (echo == s!"{checkName}: started; output 1; completed" &&
                    (← startedCommands fakes) == #[ReplLeanProject.command project])
                  s!"{echo} {repr (← startedCommands fakes)}"
        return below && atRoot },
    { name :=
        "repl-mode phase 9 AC2: a session started under no lakefile is refused naming its directory, and starts nothing"
      run :=
        onProject context #[child] (oneTurnIn bare) fun fakes echo => do
          saw
              (echo ==
                  s!"{checkName}: failed the start was refused: refused: {ReplLeanProject.Lakefile.noLakefile bare}" &&
                (← startedCommands fakes).isEmpty)
              echo },
    { name :=
        "repl-mode phase 9 AC3: a def is usable by a later input: the command after the probe carries no env, the next carries the env its answer gave, and its turn holds the output"
      run :=
        onProject context
          #[answering project #[probeReply, envReply 1, messageReply 2 "info" 1 0 "2"]]
          (fun backend => turnsOf backend ["def x := 2", "#eval x"]) fun fakes echo => do
          let written ← writes fakes
          saw
              (echo == s!"{checkName}: started; completed | started; output 2; completed" &&
                written ==
                  #[ReplLeanProject.Protocol.probe, "{\"cmd\":\"def x := 2\"}\n\n",
                    "{\"cmd\":\"#eval x\",\"env\":1}\n\n"])
              s!"{echo} {written}" },
    { name :=
        "repl-mode phase 9 AC4: an answer whose message is an error at line 2, column 9 is a diagnostic there with its text, and the turn ends failed"
      run :=
        onProject context
          #[answering project #[probeReply, messageReply 1 "error" 2 9 "Unknown identifier `y`"]]
          (fun backend => turnsOf backend ["def a := 1\ndef b := y"]) fun _ echo =>
          saw (echo == s!"{checkName}: started; diagnostic 2:9 Unknown identifier `y`; failed")
            echo },
    { name :=
        "repl-mode phase 9 AC5: where lake env repl cannot be started, the session's events are one error item naming the project and saying to add the repl, then its end"
      run :=
        onProject context #[] endedAlone fun _ echo => do
          let words :=
            ReplLeanProject.didNotStart project
              (ProcessError.notFound
                  s!"cannot start `lake` in {project}: the model has no script for it").describe
          saw (echo == s!"{checkName}: error {words}; ended failed") echo },
    { name :=
        "repl-mode phase 9 AC5: where lake env repl exits at once, as in a project with no repl, the session's events are one error item naming the project, saying to add the repl and quoting lake, then its end"
      run :=
        onProject context #[exitsAtOnce project] endedAlone fun _ echo => do
          let words :=
            ReplLeanProject.didNotStart project
              s!"it exited with status 255; its standard error ended: {noRepl}"
          saw (echo == s!"{checkName}: error {words}; ended failed") echo }]

end ReplLeanProjectTest.Linked
