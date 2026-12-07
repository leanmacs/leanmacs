import ReplLeanProject.Protocol
import ReplLeanProjectTest.Check

/-!
# Tests: `ReplLeanProject/Protocol.lean`

`protocolChecks`: the repl's wire format, pure. A command is one compact
JSON line and the blank line that ends it, with an `env` only when one is
given; the framer answers whole blocks however the lines arrive; a reply
decodes to its env and messages, or to the repl's refusal, and anything
else is an error quoting it; and the tail keeps the last lines of
standard error.
-/

namespace ReplLeanProjectTest

open ReplLeanProject
open ReplLeanProject.Protocol

/-- The block the repl printed for `#eval foo` in a project defining
`foo := 42` (docs/design/repl.md, "The real repl"), without its blank
line. -/
def evalBlock : String :=
  "{\"messages\":\n [{\"severity\": \"info\",\n   \"pos\": {\"line\": 1, \"column\": 0},\n   \"endPos\": {\"line\": 1, \"column\": 5},\n   \"data\": \"42\"}],\n \"env\": 2}"

/-- Whether `decoded` is the reply `reply`. -/
def answers (decoded : Except String Reply) (reply : Reply) : Bool :=
  match decoded with
  | .ok found => found == reply
  | .error _ => false

/-- The checks of the repl's wire format. -/
def protocolChecks : List Check :=
  [{  name := "a command with no env is one compact line naming its text, then a blank line"
      run := do
        let line := command "import Fixture" none
        saw (line == "{\"cmd\":\"import Fixture\"}\n\n") line },
    { name := "a command with an env carries it after its text"
      run := do
        let line := command "#eval x" (some 1)
        saw (line == "{\"cmd\":\"#eval x\",\"env\":1}\n\n") line },
    { name := "a command's text is escaped, so its line feeds stay on its one line"
      run := do
        let line := command "def a := 1\ndef b := \"x\"" none
        saw (line == "{\"cmd\":\"def a := 1\\ndef b := \\\"x\\\"\"}\n\n") line },
    { name := "the probe is the empty command with no env"
      run := saw (probe == "{\"cmd\":\"\"}\n\n") probe },
    { name :=
        "the framer answers the lines before a blank line as one block, joined by line feeds, and keeps the rest"
      run := do
        let (blocks, framer) := Framer.feed {} #["{\"env\":", " 0}", "", "{\"env\""]
        saw (blocks == #["{\"env\":\n 0}"] && framer.pending == #["{\"env\""])
            s!"{blocks} {framer.pending}" },
    { name := "a block split across deliveries is joined, and two in one delivery are two"
      run := do
        let (first, framer) := Framer.feed {} #["{\"env\":"]
        let (second, framer) := framer.feed #[" 1}", "", "{\"env\": 2}", ""]
        saw
            (first.isEmpty && second == #["{\"env\":\n 1}", "{\"env\": 2}"] &&
              framer.pending.isEmpty)
            s!"{first} {second}" },
    { name := "a blank line with nothing before it makes no block"
      run := do
        let (blocks, _) := Framer.feed {} #["", "", "{\"env\": 0}", ""]
        saw (blocks == #["{\"env\": 0}"]) s!"{blocks}" },
    { name := "an answer with no messages decodes to its env and none"
      run := do
        let decoded := decode "{\"env\": 0}"
        saw (answers decoded (.answered 0 #[])) s!"{repr decoded}" },
    { name :=
        "an answer's messages decode in order with their severity, line, column from 0 and text, and its sorries are ignored"
      run := do
        let decoded :=
          decode
            "{\"sorries\": [{\"pos\": {\"line\": 1, \"column\": 4}, \"goal\": \"⊢ Nat\"}], \"messages\": [{\"severity\": \"warning\", \"pos\": {\"line\": 1, \"column\": 4}, \"data\": \"declaration uses 'sorry'\"}, {\"severity\": \"error\", \"pos\": {\"line\": 2, \"column\": 9}, \"endPos\": null, \"data\": \"unknown\"}], \"env\": 3}"
        saw
            (answers decoded
              (.answered 3
                #[{ severity := .warning, line := 1, column := 4,
                    text := "declaration uses 'sorry'" },
                  { severity := .error, line := 2, column := 9, text := "unknown" }]))
            s!"{repr decoded}" },
    { name := "the recorded #eval foo answer decodes to env 2 and one info message 42 at 1:0"
      run := do
        let decoded := decode evalBlock
        saw
            (answers decoded
              (.answered 2 #[{ severity := .info, line := 1, column := 0, text := "42" }]))
            s!"{repr decoded}" },
    { name := "a message with no position is read at line 1, column 0"
      run := do
        let decoded :=
          decode "{\"messages\": [{\"severity\": \"info\", \"data\": \"hi\"}], \"env\": 1}"
        saw
            (answers decoded
              (.answered 1 #[{ severity := .info, line := 1, column := 0, text := "hi" }]))
            s!"{repr decoded}" },
    { name := "the repl's refusal decodes to its message"
      run := do
        let decoded := decode "{\"message\": \"Unknown environment.\"}"
        saw (answers decoded (.refused "Unknown environment.")) s!"{repr decoded}" },
    { name :=
        "a block that is not a reply, or not JSON, is an error quoting its first 200 characters"
      run := do
        let long := String.ofList (List.replicate 300 'a')
        let notJson := decode long
        let noEnv := decode "{\"messages\": []}"
        let badSeverity :=
          decode "{\"messages\": [{\"severity\": \"loud\", \"data\": \"x\"}], \"env\": 1}"
        let quoted := String.ofList (List.replicate 200 'a')
        let quotes (decoded : Except String Reply) (text : String) : Bool :=
          match decoded with
          | .error words => (words.splitOn text).length > 1
          | .ok _ => false
        saw
            (quotes notJson quoted && !quotes notJson (quoted ++ "a") &&
              quotes noEnv "{\"messages\": []}" &&
              quotes badSeverity "loud")
            s!"{repr notJson} {repr noEnv} {repr badSeverity}" },
    { name := "the tail keeps the last 20 lines of standard error, in order"
      run := do
        let tail := (List.range 25).foldl (fun tail n => tail.push #[s!"line {n}"]) ({} : Tail)
        let text := tail.text
        saw
            (tail.lines.size == 20 && tail.lines[0]? == some "line 5" &&
              tail.lines.back? == some "line 24")
            text },
    { name := "an empty tail says no standard error was written"
      run := saw (({} : Tail).text == "it wrote nothing to its standard error") ({} : Tail).text }]

end ReplLeanProjectTest
