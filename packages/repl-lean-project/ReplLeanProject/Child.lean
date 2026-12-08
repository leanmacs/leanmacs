import Editor.Api
import Editor.Invocation
import Editor.Job
import ReplLeanProject.Protocol
import ReplLeanProject.Service

/-!
# The job that owns a session's child

The repl of a session of the backend `lean-project` runs as a streaming
child of the process service (`Process.start`, `Editor/Process.lean`),
owned by one job, `repl-lean-project-child <session> <epoch> <directory>`,
one job per child (docs/design/repl.md, "The Lean project backend";
docs/design/concurrency.md, "A pump that owns its child, ended by its
key"):

- **The command `repl-lean-project-start <session> <epoch> <directory>`**
  starts the job under the session's key (`keyOf`), so a start of the next
  epoch, an interrupt's restart, cancels the job of the one before it, and
  the runner kills that job's child. The command
  `repl-lean-project-kill <session>` cancels the job of that key: a stop's
  kill. A child is never killed any other way, since a child does not
  outlive its job and there is no kill request (`Editor/Process.lean`).
- **The job** asks the service to `begin` its epoch, and ends, starting
  nothing, when it answers none: the session ended, or a later epoch is
  under way. Otherwise it starts `lake env repl` in the directory
  (`command`), with its standard input a pipe and the bound of a line
  `lineBound`, under the process environment sources, so `lake` is the
  project's (`Process.start`); writes the probe (`Protocol.probe`) and reads
  its answer, which tells the service the child is `ready`; then loops:
  `take`, write the command it hands, read the block that answers it, tell
  the service it was `answered`; a `take` answered `done` ends the job, and
  the runner kills its child.
- **A child that fails** is told the service (`failed`), with how it ended:
  a start the process service refused, in its words; a write refused, or a
  read that ended before a block, with how the child ended
  (`Process.End`) and the tail of its standard error (`Protocol.Tail`).
  Then the job ends.
- **Reading** goes through the framer (`Protocol.Framer`): a delivery's
  standard output lines are fed to it, its standard error lines to the
  tail, and each block it answers is one answer. Nothing reads the child
  while the job waits on `take`: the repl writes only answers.
-/

namespace ReplLeanProject

open Editor

/-- The name of the job that owns a session's child. -/
def childJob : String :=
  "repl-lean-project-child"

/-- The name of the command that starts it. -/
def startName : String :=
  "repl-lean-project-start"

/-- The name of the command that cancels it. -/
def killName : String :=
  "repl-lean-project-kill"

/-- The key the job of `session`'s child runs under. -/
def keyOf (session : Nat) : String :=
  s!"repl-lean-project {session}"

/-- The command a session's child runs, in `directory`: `lake env repl`. -/
def command (directory : String) : Process.Command :=
  { program := "lake", arguments := #["env", "repl"], directory }

/-- The bound of a line of the child's output, in bytes: 16 MiB, which a
line longer than ends the child (`lineTooLong`). -/
def lineBound : Nat :=
  16 * 1024 * 1024

/-- The post that starts the child of `epoch` of `session` in `directory`. -/
def startInvocation (session epoch : Nat) (directory : String) : Invocation :=
  { command := startName, arguments := [.nat session, .nat epoch, .str directory] }

/-- The post that kills `session`'s child. -/
def killInvocation (session : Nat) : Invocation :=
  { command := killName, arguments := [.nat session] }

/-- The command `repl-lean-project-start`: starts the job of the child its
arguments name, under the session's key. -/
def startCommand (call : Call) : EditorM Unit :=
  match call.arguments with
  | [.nat session, .nat _, .str _] =>
    discard <| startJob childJob call.arguments (key := some (keyOf session))
  | _ => pure ()

/-- The command `repl-lean-project-kill`: cancels the job of its session's
child. -/
def killCommand (call : Call) : EditorM Unit :=
  match call.arguments with
  | [.nat session] => cancelJob (keyOf session)
  | _ => pure ()

/-- The lines of `frames`, as text. -/
def linesOf : Process.Frames → Array String
  | .lines lines => lines.map fun line => (String.fromUTF8? line).getD ""
  | .bytes _ => #[]

/-- How a child ended, in words. -/
def endWords : Process.End → String
  | .exited (.code code) => s!"it exited with status {code}"
  | .exited (.signal signal) => s!"it was ended by signal {signal}"
  | .lineTooLong .out bound => s!"a line of its standard output was longer than {bound} bytes"
  | .lineTooLong .err bound => s!"a line of its standard error was longer than {bound} bytes"
  | .failed detail => s!"reading it failed: {detail}"

/-- What the job holds of its child's output between reads. -/
structure Reader where
  /-- The lines of a block not yet ended. -/
  framer : Protocol.Framer := {}
  /-- The blocks read and not yet answered, oldest first. -/
  blocks : Array String := #[]
  /-- The last lines of its standard error. -/
  tail : Protocol.Tail := {}
  /-- How it ended, once its last delivery was read. -/
  ended : Option String := none
  deriving Inhabited

/-- The words a child's failure is told with: `how`, then its standard
error's tail. -/
def Reader.words (reader : Reader) (how : String) : String :=
  s!"{how}; {reader.tail.text}"

/-- Reads `child` to its next block: the block and the reader after it, or
the words of how the child ended first. -/
def readBlock (child : Process.Id) (reader : Reader) : JobM (Except String (String × Reader)) := do
  let mut reader := reader
  repeat
    if let some block := reader.blocks[0]? then
      return .ok (block, { reader with blocks := reader.blocks.extract 1 reader.blocks.size })
    if let some how := reader.ended then
      return .error (reader.words how)
    match ← Process.read child with
    | .error error =>
      return .error (reader.words error.describe)
    | .ok delivery =>
      let (blocks, framer) := reader.framer.feed (linesOf delivery.stdout)
      reader :=
        { reader with
          framer, blocks := reader.blocks ++ blocks,
          tail := reader.tail.push (linesOf delivery.stderr)
          ended := delivery.ended.map endWords }
  return .error (reader.words "it ended")

/-- Writes `text` to `child` and reads the block that answers it: the block
and the reader after it, or the words of how the child ended. A write the
child refused reads on to its end, for how it ended. -/
def exchange (child : Process.Id) (text : String) (reader : Reader) :
    JobM (Except String (String × Reader)) := do
  match ← Process.write child text.toUTF8 with
  | .ok () =>
    readBlock child reader
  | .error error =>
    let mut reader := reader
    repeat
      if let some how := reader.ended then
        return .error (reader.words how)
      match ← Process.read child with
      | .error _ =>
        return .error (reader.words error.describe)
      | .ok delivery =>
        reader :=
          { reader with
            tail := reader.tail.push (linesOf delivery.stderr),
            ended := delivery.ended.map endWords }
    return .error (reader.words error.describe)

/-- The job of the child of `epoch` of `session` (the module docs). -/
def pump (session epoch : Nat) : JobM Unit := do
  let .ok (some directory) ← Ask.begin session epoch | return
  let fail (words : String) : JobM Unit := discard <| Ask.done (.failed session epoch words)
  match ← Process.start (command directory) { input := true, bound := lineBound } with
  | .error error =>
    fail error.describe
  | .ok child =>
    match ← exchange child Protocol.probe {} with
    | .error words =>
      fail words
    | .ok (_, reader) =>
      discard <| Ask.done (.ready session epoch)
      let mut reader := reader
      repeat
        match ← Ask.take session epoch with
        | .ok (.command line) =>
          match ← exchange child line reader with
          | .error words =>
            fail words
            return
          | .ok (block, after) =>
            reader := after
            discard <| Ask.done (.answered session epoch block)
        | _ =>
          return

/-- The job's work from its arguments. -/
def pumpWork : List Argument → JobM Unit
  | [.nat session, .nat epoch, .str _] => pump session epoch
  | _ => pure ()

end ReplLeanProject
