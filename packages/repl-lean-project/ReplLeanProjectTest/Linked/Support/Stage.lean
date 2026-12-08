import Editor.Api
import Editor.Extension
import Editor.File.Model
import Editor.Process.Model
import Editor.Test.Linked.Host
import ReplApi.Backend
import ReplApiTest.Contract
import ReplLeanProject.Compiled
import ReplLeanProjectTest.Check

/-!
# Linked tests' support: a stage of the Lean project backend

A host stepped on the check's thread over the file and process fakes
(`withProjectStage`), with the package `repl-lean-project`, its service
among the stage's (a stepped stage makes each package's Lean service over
its fake pump), and a check package of the check's own (`checkPackage`),
whose commands each run a job over the backend `lean-project` and say what
it saw in the echo area. The file model (`files`) holds a Lake project at
`/work/p`, rooted by its `lakefile.toml`, with a directory `src` below it,
and a directory `/work/q` under no lakefile; the process model scripts the
children a check hands it, each started as `ReplLeanProject.command`.

A check runs its job on a stage and reads what it said (`ranAfter`), or
holds the process fake while the job runs and lets it go once the job
waits (`ranHeld`): every process request made while it is held waits for
that one let-go, so an input's turn is in flight when the job acts on it,
by construction. The job helpers start a session (`started`), read a turn
to its end (`turnOf`), stop a session and read to its end (`stopped`), and
say a turn's events in words (`described`); `writes` reads back every
command written to a child, in order.
-/

namespace ReplLeanProjectTest.Linked

open Editor
open Editor.Test
open Editor.Test.Linked

/-- The Lake project's directory. -/
def project : String :=
  "/work/p"

/-- A directory of the Lake project below its root. -/
def projectSource : String :=
  "/work/p/src"

/-- A directory under no lakefile. -/
def bare : String :=
  "/work/q"

/-- The file fake's model (the module docs). -/
def files : FileModel :=
  let directories : List System.FilePath := ["/", "/work", project, projectSource, bare]
  (directories.foldl FileModel.withDirectory {}).withFile (project ++ "/lakefile.toml" : String)
    .empty

/-- The backend `lean-project` among `backends`, or a failure. -/
def leanProject (backends : Array ReplApi.Backend) : JobM ReplApi.Backend := do
  match ReplApi.Backend.choose backends ReplLeanProject.backendName with
  | some backend =>
    return backend
  | none =>
    throw "no backend lean-project"

/-- A package of the check's commands: for each of `works`, a name and a job
over the backend `lean-project`, the command that starts the job, which
says `<name>: <what it returned>` in the echo area, or `<name>: failed
<why>`. -/
def checkPackage (works : List (String × (ReplApi.Backend → JobM String))) : Package :=
  { name := "test-lean-project-check"
    setup := do
      for (name, work) in works do
        Extension.workJob ReplApi.Backend name fun backends _ _ => do
            try
              let saw ← work (← leanProject backends)
              return message s!"{name}: {saw}"
            catch error =>
              return message s!"{name}: failed {error}"
        commandWith name fun _ => discard <| startJob name }

/-- Runs `check` against a host stepped on the check's thread over a stepped
stage of `context`'s elaborator with no config, with the package
`repl-lean-project` and `checkPackage works`, the file fake over `files` and
the process fake over `streams`. The check is handed the session and the
stage's fakes. -/
def withProjectStage (context : HostContext)
    (works : List (String × (ReplApi.Backend → JobM String))) (streams : Array Process.StreamScript)
    (check : Session → Stage.Fakes → IO Bool) : IO Bool := do
  let stage ←
    Stage.new context context.elaborator (memorySource [])
        { packages := #[ReplLeanProject.package, checkPackage works] }
  let stage ← stage.stepped files { streams }
  let some fakes := stage.fakes | return false
  onStage stage fun drive stage => check (Session.ofStage drive "/" stage) fakes

/-- The echo area's text, unquoted: the scene line quotes it, a line feed
written `\n` and a quote `\"`. -/
def echoed (session : Session) : IO String := do
  let quoted ← session.echo
  let inner :=
    if quoted.startsWith "\"" && quoted.endsWith "\"" && 2 ≤ quoted.length then
      ((quoted.drop 1).dropEnd 1).toString
    else quoted
  return (inner.replace "\\n" "\n").replace "\\\"" "\""

/-- Runs the check's command `name`, steps to rest, and returns what the
echo area then says. -/
def ranAfter (session : Session) (name : String) : IO String := do
  session.ask [.run name]
  session.step
  echoed session

/-- Runs the check's command `name` with the process fake held: steps to
rest, lets the fake go, steps to rest again, and returns what the echo area
then says. -/
def ranHeld (session : Session) (fakes : Stage.Fakes) (name : String) : IO String := do
  fakes.services.processes.holdCompletions
  session.ask [.run name]
  session.step
  fakes.services.processes.letGo
  session.step
  echoed session

/-- The name of the check's command and job. -/
def checkName : String :=
  "test-lean-project"

/-- Runs `work` as the check's job on a stage whose children are `streams`,
and hands `check` what it said, unquoted, with the stage's fakes. -/
def onProject (context : HostContext) (streams : Array Process.StreamScript)
    (work : ReplApi.Backend → JobM String) (check : Stage.Fakes → String → IO Bool) : IO Bool :=
  withProjectStage context [(checkName, work)] streams fun session fakes => do
    check fakes (← ranAfter session checkName)

/-- Reads `session`'s batches in a job until one holds an event `done`
accepts: every event read, or none past `ReplApiTest.Contract.readBound`
batches or a refusal. -/
def takeUntil (backend : ReplApi.Backend) (session : Nat) (done : ReplApi.Event → Bool) :
    JobM (Array ReplApi.Event) := do
  let mut events := #[]
  for _ in [0:ReplApiTest.Contract.readBound] do
    match ← backend.next session with
    | .error _ =>
      return events
    | .ok batch =>
      events := events ++ batch.events
      if batch.events.any done then
        return events
  return events

/-- Sends `session` the input `text` and reads its turn to its end. -/
def turnOf (backend : ReplApi.Backend) (session : Nat) (text : String) :
    JobM (Array ReplApi.Event) := do
  match ← backend.order session (.input text) with
  | .error refusal =>
    throw s!"the input was refused: {refusal.describe}"
  | .ok () =>
    takeUntil backend session fun event => event matches .turnEnded _

/-- Stops `session` and reads to its end. -/
def stopped (backend : ReplApi.Backend) (session : Nat) : JobM (Array ReplApi.Event) := do
  discard <| backend.order session .stop
  takeUntil backend session fun event => event matches .ended _

/-- A session of `backend` started in `directory`, or a failure. -/
def started (backend : ReplApi.Backend) (directory : String := project) : JobM Nat := do
  match ← backend.start { context := .directory directory } with
  | .ok started =>
    return started.session
  | .error refusal =>
    throw s!"the start was refused: {refusal.describe}"

/-- The text an item holds. -/
def textOf : ReplApi.Content → String
  | .plain text | .markdown text => text
  | .rich rich => rich.text

/-- An event in words: an item's kind and text, a diagnostic's place before
its text, and a turn's start and end and the session's end. -/
def describedEvent : ReplApi.Event → String
  | .add { kind := .diagnostic line column, content, .. } =>
    s!"diagnostic {line}:{column} {textOf content}"
  | .add { kind, content, .. } =>
    let word :=
      match kind with
      | .input => "input"
      | .output => "output"
      | .error => "error"
      | .result => "result"
      | .note => "note"
      | .diagnostic .. => "diagnostic"
    s!"{word} {textOf content}"
  | .append id text => s!"append {id} {text}"
  | .replace item => s!"replace {item.id}"
  | .turnStarted => "started"
  | .turnEnded .completed => "completed"
  | .turnEnded .interrupted => "interrupted"
  | .turnEnded (.failed _) => "failed"
  | .status _ => "status"
  | .ended .stopped => "ended stopped"
  | .ended (.exited code) => s!"ended exited {code}"
  | .ended (.failed _) => "ended failed"

/-- Events in words, separated by `; `. -/
def described (events : Array ReplApi.Event) : String :=
  "; ".intercalate (events.map describedEvent).toList

/-- A session's turns of `inputs`, one after the other, each in words, the
turns separated by ` | `; the session stopped after. -/
def turnsOf (backend : ReplApi.Backend) (inputs : List String) : JobM String := do
  let session ← started backend
  let mut said := #[]
  for input in inputs do
    said := said.push (described (← turnOf backend session input))
  discard <| stopped backend session
  return " | ".intercalate said.toList

/-- Every command the jobs wrote to a child, in order, as text. -/
def writes (fakes : Stage.Fakes) : IO (Array String) := do
  let state ← fakes.services.processes.state.get
  return state.started.filterMap fun
      | (_, .write _ bytes) => String.fromUTF8? bytes
      | _ => none

/-- Every command the process fake started, oldest first. -/
def startedCommands (fakes : Stage.Fakes) : IO (Array Process.Command) := do
  return (← fakes.services.processes.model).started

/-- Every command the process fake killed, oldest first. -/
def killedCommands (fakes : Stage.Fakes) : IO (Array Process.Command) := do
  return (← fakes.services.processes.model).killed

end ReplLeanProjectTest.Linked
