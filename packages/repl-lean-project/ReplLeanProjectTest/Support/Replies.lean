import Editor.Process.Model
import ReplLeanProject.Child

/-!
# Tests' support: a scripted repl

A child of the process model (`Editor/Process/Model.lean`) that speaks the
repl's wire format, for the linked checks and the fixture's setup
(`ReplLeanProjectTest/FixtureSupport.lean`), which both start it as
`ReplLeanProject.command`:

- **`answering`** reads each command, its line and the blank line that ends
  it, and writes the next of its replies, each a block and its blank line,
  then waits for its input to close. The model has no step that reads a
  line and drops it, so it reads a command by echoing it to its standard
  error (`awaitCommand`), which the job that owns the child keeps only as
  the tail of a failure's words.
- **The recorded replies** (`probeReply`, `importReply`, `evalFooReply`)
  are, byte for byte, what a real `lake env repl` printed for the probe,
  `import Fixture` and `#eval foo` in a project whose `Fixture` defines
  `foo := 42` (docs/design/repl.md, "The real repl"); the others are written
  in their shape.
- **`exitsAtOnce`** is `lake env repl` in a project with no repl: `lake`'s
  words on standard error, as the real one printed them, and status 255.
-/

namespace ReplLeanProjectTest.Replies

open Editor

/-- The steps that read one command: its line and the blank line after it,
each echoed to standard error. -/
def awaitCommand : Array Process.Step :=
  #[.echoLine .err, .echoLine .err]

/-- A repl in `directory` that answers each command it reads with the next of
`replies`, then waits for its input to close. -/
def answering (directory : String) (replies : Array String) : Process.StreamScript :=
  { command := ReplLeanProject.command directory
    steps :=
      (replies.flatMap fun reply => awaitCommand.push (.write .out reply.toUTF8)).push
        .awaitClosed }

/-- The repl's answer to the probe, as recorded. -/
def probeReply : String :=
  "{\"env\": 0}\n\n"

/-- The repl's answer to `import Fixture`, as recorded. -/
def importReply : String :=
  "{\"env\": 1}\n\n"

/-- The repl's answer to `#eval foo` on the environment of `import
Fixture`, as recorded. -/
def evalFooReply : String :=
  "{\"messages\":\n [{\"severity\": \"info\",\n   \"pos\": {\"line\": 1, \"column\": 0},\n   \"endPos\": {\"line\": 1, \"column\": 5},\n   \"data\": \"42\"}],\n \"env\": 2}\n\n"

/-- An answer with no messages, of the environment `env`. -/
def envReply (env : Nat) : String :=
  s!"\{\"env\": {env}}\n\n"

/-- An answer of the environment `env` holding one message of `severity` at
`line` and `column`, saying `data`. -/
def messageReply (env : Nat) (severity : String) (line column : Nat) (data : String) : String :=
  s!"\{\"messages\":\n [\{\"severity\": \"{severity}\",\n   \"pos\": \{\"line\": {line}, \"column\": {column}},\n   \"data\": \"{data}\"}],\n \"env\": {env}}\n\n"

/-- What `lake env repl` writes to its standard error in a project with no
repl, as recorded. -/
def noRepl : String :=
  "could not execute external process 'repl'"

/-- `lake env repl` in `directory`, a project with no repl: it writes
`noRepl` to its standard error and exits with status 255. -/
def exitsAtOnce (directory : String) : Process.StreamScript :=
  { command := ReplLeanProject.command directory, steps := #[.write .err (noRepl ++ "\n").toUTF8]
    exit := .code 255 }

end ReplLeanProjectTest.Replies
