import Editor.Api
import Editor.Test.Linked.Host
import ReplApi.Backend
import ReplApiTest.Contract
import ReplLeanEditor.Compiled
import ReplLeanEditorTest.Check

/-!
# Linked tests' support: a stage of the Lean editor backend

A host stepped on the check's thread over the real elaborator and the real
evaluation adapter (`Stage.evaluating`), with the package
`repl-lean-editor` and a check package of the check's own
(`checkPackage`), whose commands each run a job over the backend
`lean-editor` and say what it saw in the echo area. Its commands
`test-notes` and `test-probe-notes` make the buffer `notes.txt` and show
it focused, and say its text, and `test-gives-up` gives up. The config is a directory of the check's own (`withLeanStage`), so a check can
rewrite it and reload.

A check runs its job on a stage and reads what it said (`onLean`). The job
helpers read a turn to its end (`turnOf`), stop a session and read to its
end (`stopped`), and say a turn's events in words (`described`).
-/

namespace ReplLeanEditorTest.Linked

open Editor
open Editor.Test
open Editor.Test.Linked

/-- The name of the buffer a check makes and focuses: `notes.txt`. -/
def notes : String :=
  "notes.txt"

/-- What `notes` holds when it is made. -/
def notesText : String :=
  "first line\n"

/-- The check's command that makes the buffer `notes` holding `notesText`
and shows it in the focused view. -/
def notesName : String :=
  "test-notes"

/-- The check's command that says, in the echo area, the text of the
buffer `notes`: `notes: <text>`. -/
def notesProbe : String :=
  "test-probe-notes"

/-- The check's command that gives up, with `givesUpReason`: a registered
command an `EditorM` input can run inside itself (`runCommand`). -/
def givesUpName : String :=
  "test-gives-up"

/-- What `givesUpName` gives up with. -/
def givesUpReason : String :=
  "nothing to act on"

/-- The file fake's model: the root directory alone. -/
def files : FileModel :=
  ({} : FileModel).withDirectory "/"

/-- The config every stage starts with: a root that declares `setup` and
nothing else. -/
def plainConfig : List (String × String) :=
  [("init.lean", "def setup : Editor.SetupM Unit := pure ()")]

/-- The backend `lean-editor` among `backends`, or a failure. -/
def leanEditor (backends : Array ReplApi.Backend) : JobM ReplApi.Backend := do
  match ReplApi.Backend.choose backends ReplLeanEditor.backendName with
  | some backend =>
    return backend
  | none =>
    throw "no backend lean-editor"

/-- A package of the check's commands: `notesName` and `notesProbe`, and
for each of `works`, a name and a job over the backend `lean-editor`, the
command that starts the job, which says `<name>: <what it returned>` in the
echo area, or `<name>: failed <why>`. -/
def checkPackage (works : List (String × (ReplApi.Backend → JobM String))) : Package :=
  { name := "test-lean-editor-check"
    setup := do
      commandWith notesName fun call => do
          if let .ok id← createBuffer notes notesText then
            discard <| ViewId.show call.target.window.id id
      commandWith notesProbe fun _ => do
          let some id ← findBuffer notes | message "notes: none"
          let .ok text ← BufferId.text id | message "notes: none"
          message s!"notes: {← text.slice 0 (← text.byteLength)}"
      commandWith givesUpName fun _ => giveUp givesUpReason
      for (name, work) in works do
        Extension.workJob ReplApi.Backend name fun backends _ _ => do
            try
              let saw ← work (← leanEditor backends)
              return message s!"{name}: {saw}"
            catch error =>
              return message s!"{name}: failed {error}"
        commandWith name fun _ => discard <| startJob name }

/-- Runs `check` against a host stepped on the check's thread over a
stepped stage of `context`'s elaborator and the real evaluation adapter,
on a temporary config directory holding `config`, with the package
`repl-lean-editor` and `checkPackage works`, the file fake over `files`.
The check is handed the session; the config is reloaded first. -/
def withLeanStage (context : HostContext) (works : List (String × (ReplApi.Backend → JobM String)))
    (check : Session → IO Bool) (config : List (String × String) := plainConfig) : IO Bool :=
  IO.FS.withTempDir fun directory => do
    writeConfig directory config
    let stage ←
      Stage.new context context.elaborator (Config.Directory.source directory)
          { packages := #[ReplLeanEditor.package, checkPackage works] }
    let stage ← (← stage.evaluating).stepped files
    onStage stage fun drive stage => do
        let session := Session.ofStage drive directory stage
        session.ask [.reload]
        session.step
        check session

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

/-- The name of the check's command and job. -/
def checkName : String :=
  "test-lean-editor"

/-- Runs `work` as the check's job on a stage, and hands `check` what it
said, unquoted, with the session. -/
def onLean (context : HostContext) (work : ReplApi.Backend → JobM String)
    (check : Session → String → IO Bool) : IO Bool :=
  withLeanStage context [(checkName, work)] fun session => do
    check session (← ranAfter session checkName)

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
def stopped (backend : ReplApi.Backend) (session : Nat) : JobM Unit := do
  discard <| backend.order session .stop
  discard <| takeUntil backend session fun event => event matches .ended _

/-- A session of `backend` started in the editor, or a failure. -/
def started (backend : ReplApi.Backend) : JobM Nat := do
  match ← backend.start { context := .editor } with
  | .ok started =>
    return started.session
  | .error refusal =>
    throw s!"the start was refused: {refusal.describe}"

/-- The text an item holds. -/
def textOf : ReplApi.Content → String
  | .plain text | .markdown text => text
  | .rich rich => rich.text

/-- An event in words: an item's kind and text, a diagnostic's place
without its text, and a turn's start and end. -/
def describedEvent : ReplApi.Event → String
  | .add { kind := .diagnostic line column, .. } => s!"diagnostic {line}:{column}"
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
  | .ended _ => "ended"

/-- A turn's events in words, separated by `; `. -/
def described (events : Array ReplApi.Event) : String :=
  "; ".intercalate (events.map describedEvent).toList

/-- A session's turns of `inputs`, one after the other, each in words, the
turns separated by ` | `; the session stopped after. -/
def turnsOf (backend : ReplApi.Backend) (inputs : List String) : JobM String := do
  let session ← started backend
  let mut said := #[]
  for input in inputs do
    said := said.push (described (← turnOf backend session input))
  stopped backend session
  return " | ".intercalate said.toList

end ReplLeanEditorTest.Linked
