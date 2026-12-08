import Repl.Send
import ReplTest.Linked.Support.Stage

/-!
# Linked tests: `Repl/Send.lean`

`sendChecks`: the send commands on a stepped stage over repl-api's fake
(`ReplTest/Linked/Support/Stage.lean`), each check named by the phase's
criterion it confirms. The check's package (`sendPackage`) registers two
fake backends of the language `lean` shaped like the real ones,
`fake-editor` (in the editor, serving the config directory) and
`fake-project` (in a directory, serving the directories under a lakefile),
each echoing its input; defines the language `lean` for `*.lean`, which
the kit's opener records for a file it opens; and its probes. The stage's
config directory is `/config`, which holds `init.lean` and a generated
`lakefile.toml`. The project `/work/example` holds a lakefile and
`src/Main.lean`, three rows of text.

- **A region** (criterion 1): two rows selected in `Main.lean` and sent go
  to the open `fake-project` REPL, whose transcript shows the input and its
  output; the source's text is unchanged, and the input is in the
  backend's history.
- **No declaration at point**: in a file the syntax tree answers no
  declaration for, `repl-send-declaration` sends nothing and says so. Which
  text a declaration is, and that the command hands exactly it on from the
  primary range's head, is pinned on the editor's models
  (`ReplTest.sendModeChecks`, over `Declaration.send` with a stub delivery): the stepped stage's fake syntax service
  learns a fresh snapshot's text but not its document, so a capture of a
  snapshot taken after the attach is refused `notAttached` there.
- **Two places** (criterion 3): a line of `/config/init.lean` goes to a
  `fake-editor` REPL, and one of `Main.lean` to a `fake-project` REPL in
  `/work/example`.
- **The config directory's lakefile** (criterion 4): with both open, a
  line of `/config/init.lean` reaches the `fake-editor` transcript, and the
  `fake-project` transcript and the buffers are unchanged.
- **No REPL serves it** (criterion 5): a line of `src/v.rs`, of no language
  served, and one of `Main.lean` where no lakefile is found, change no
  REPL buffer and no buffer list, and say `no REPL serves <buffer>`.
- **None running** (criterion 6): a line of `Main.lean` with no REPL open
  opens one with no prompt, the source keeping the focus, says `started`,
  and sends the line once the session has started, exactly once.
- **Send order**: two lines of `Main.lean` sent one after the other, the
  first's route search held in the file fake (`holdingDuring`) until the
  second's has finished and settled, reach the project REPL, and its
  history, in the order they were sent.
- **The keys**: opening `Main.lean` gives its buffer the minor mode
  `repl-source`, and opening `v.rs` does not.
- **Nothing to send, no region, a block**: `repl-send-line` on `Main.lean`'s
  blank last row says `nothing to send`, and `repl-send-region` with a
  collapsed cursor `no region`, each opening no REPL, changing no buffer and
  ordering nothing; a block over two rows (`test-select-block`) is sent as
  each row's part of the rectangle, a line break between them.

The root, `ReplTest/Linked.lean`, runs them.
-/

namespace ReplTest.Linked

open Editor
open Editor.Test
open Editor.Test.Linked
open ReplApi
open ReplApiTest

/-- The fake backend shaped like `lean-editor`. -/
def fakeEditor : Registration :=
  { name := "fake-editor", language := "lean", startsIn := .editor,
    serves := some .configDirectory }

/-- The fake backend shaped like `lean-project`. -/
def fakeProject : Registration :=
  { name := "fake-project", language := "lean", startsIn := .directory
    serves := some (.marked #["lakefile.lean", "lakefile.toml"]) }

/-- The config directory. -/
def configDirectory : String :=
  "/config"

/-- The config file a check sends from. -/
def initPath : String :=
  "/config/init.lean"

/-- The project's source file a check sends from. -/
def mainPath : String :=
  "/work/example/src/Main.lean"

/-- The first top-level object of `Main.lean`. -/
def firstObject : String :=
  "{\"a\": 1}"

/-- The second top-level object of `Main.lean`, which holds an array of two. -/
def secondObject : String :=
  "{\"b\": [{\"c\": 2}, {\"d\": 3}]}"

/-- The third top-level object of `Main.lean`. -/
def thirdObject : String :=
  "{\"e\": 4}"

/-- `Main.lean`'s text: a JSON array of the three objects, one a row. -/
def mainText : String :=
  "[" ++ firstObject ++ ",\n " ++ secondObject ++ ",\n " ++ thirdObject ++ "]\n"

/-- `init.lean`'s text. -/
def initText : String :=
  "[{\"x\": 1}]\n"

/-- The files of the send checks: the stage's (`files`), with `Main.lean`,
and the config directory holding `init.lean` and a generated
`lakefile.toml`; without the project's lakefile when `lakefile` is
false. -/
def sendFiles (lakefile : Bool := true) : FileModel :=
  let base : FileModel :=
    if lakefile then files
    else
      ((((({} : FileModel).withDirectory "/").withDirectory "/work").withDirectory
              root).withDirectory
          "/work/example/src" |>.withFile
        sourcePath sourceText.toUTF8)
  ((base.withFile mainPath mainText.toUTF8).withDirectory configDirectory |>.withFile initPath
      initText.toUTF8) |>.withFile
    "/config/lakefile.toml" "name = \"config\"\n".toUTF8

/-- The probe that says every REPL's buffer's name and generated part, in
the order they were opened: `transcripts: <name> = <rows>`, `; ` between
two. -/
def transcriptsProbe : String :=
  "test-probe-transcripts"

/-- The probe that says every REPL's backend and context, in the order they
were opened: `contexts: <backend> <context>`, `; ` between two. -/
def contextsProbe : String :=
  "test-probe-contexts"

/-- The probe that says the names of every buffer, in order: `buffers:
<names>`, `, ` between two. -/
def buffersProbe : String :=
  "test-probe-buffers"

/-- The probe that says the focused buffer's name and minor modes:
`focused: <name> [<minors>]`. -/
def focusedProbe : String :=
  "test-probe-focused"

/-- The probe that says the text of the buffer visiting `Main.lean`: `main:
<rows>`. -/
def mainProbe : String :=
  "test-probe-main"

/-- The check's command that sets the focused view's selection to one block
range, a rectangle from the byte its first word names, the anchor, to the
byte its second names, the head: what `C-v` and a motion leave under the
Vim scheme, which the stage does not run. -/
def blockName : String :=
  "test-select-block"

/-- What a context is in the probe's words. -/
def contextWords : Context → String
  | .editor => "editor"
  | .directory path => s!"directory {path}"
  | .workspace root => s!"workspace {root}"

/-- The check's package (the module docs). -/
def sendPackage : Package :=
  { name := "repl-send-test"
    setup := do
      Extension.add (Fake.backend fakeEditor)
      Extension.add (Fake.backend fakeProject)
      defineLanguage
          { name := "lean", patterns := [.extension "lean"]
            syntaxTree := { grammar := "json" } }
      commandWith transcriptsProbe fun _ => do
          let state ← editorState
          let mut said := #[]
          for record in ← Repl.records do
            let id : BufferId := ⟨record.buffer⟩
            let some buffer := state.buffer? id | continue
            let generated ← buffer.text.slice 0 (← id.generatedEnd buffer.text)
            said := said.push s!"{buffer.name} = {rowsText generated}"
          message s!"transcripts: {"; ".intercalate said.toList}"
      commandWith contextsProbe fun _ => do
          let said :=
            (← Repl.records).map fun record => s!"{record.backend} {contextWords record.context}"
          message s!"contexts: {"; ".intercalate said.toList}"
      commandWith buffersProbe fun _ => do
          let names := (← editorState).buffers.filterMap (·.map (·.name))
          message s!"buffers: {", ".intercalate names.toList}"
      commandWith focusedProbe fun call => do
          let minors :=
            (((← editorState).buffer? call.target.window.buffer).map (·.minors)).getD #[]
          message s!"focused: {call.target.buffer.name} {minors.toList}"
      commandWith mainProbe fun _ => do
          let some id := (← editorState).findFile mainPath | message "main: none"
          let some buffer := (← editorState).buffer? id | message "main: none"
          message s!"main: {rowsText (← buffer.text.read)}"
      commandWith blockName fun call => do
          let some [anchor, head] := (wordsOf call).mapM String.toNat? | return
          discard <| call.target.window.id.select { ranges := #[⟨anchor, head⟩], shape := .block }
      exCommand blockName blockName (takes := .text) }

/-- Runs `check` on a stage for the send checks (the module docs): the
stage's files, or those without the project's lakefile when `lakefile` is
false, the config directory `/config`, the syntax model, and the two fake
backends echoing. -/
def withSend (context : HostContext) (check : Session → Fake → IO Bool) (lakefile : Bool := true) :
    IO Bool :=
  withRepl context Fake.echo
    (fun session fake => do
      session.ask [.reload]
      check session fake)
    (extra := #[sendPackage]) (files := sendFiles lakefile) (config := configDirectory) (others :=
    #[(fakeEditor.name, Fake.echo), (fakeProject.name, Fake.echo)])

/-- Opens the file at `path` in the focused view and steps to rest. -/
def visit (session : Session) (path : String) : IO Unit := do
  session.ask [.open path]
  session.step

/-- Runs `ex` on the ex line, a command and its argument, steps to rest, and
returns what the echo area then says. -/
def echoOf (session : Session) (ex : String) : IO String :=
  echoAfter session ex

/-- The inputs the fake was ordered, oldest first. -/
def sentInputs (fake : Fake) : IO (Array String) := do
  return (← ordersOf fake).filterMap fun
      | .input text => some text
      | _ => none

/-- Puts the focused view's cursor at the byte `offset`, collapsed. -/
def cursorAt (session : Session) (offset : Nat) : IO Bool :=
  exStepped session s!"{selectName} {offset} {offset}"

/-- Sends the line at row 0 of `path` with `repl-send-line`, and steps to
rest, the search's job included. -/
def sendLineOf (session : Session) (path : String) : IO String := do
  visit session path
  discard <| cursorAt session 0
  ranAfter session Repl.Send.lineName

/-- The rows of `Main.lean`, its last, after the final line break, empty. -/
def mainRows : List String :=
  mainText.splitOn "\n"

/-- The byte the row `row` of `Main.lean` starts at. -/
def mainRowStart (row : Nat) : Nat :=
  ((mainRows.take row).map (·.utf8ByteSize + 1)).sum

/-- The row `row` of `Main.lean` as `repl-send-line` sends it: trimmed. -/
def mainLine (row : Nat) : String :=
  (mainRows.getD row "").trimAscii.toString

/-- The file fake of `session`'s stepped stage. Throws on a session with no
fakes. -/
def fakeFiles (session : Session) : IO Job.FakeFiles := do
  let some fakes := session.fakes | throw (IO.userError "the session's stage is not stepped")
  return fakes.services.files

/-- Holds the file fake's completions of every request started from now
(`Job.FakeFiles.holdCompletions`) while `held` runs, then answers those
started after it at once again, keeping the ones it held parked until
`letGo`: so a job that is in a file wait in `held` stays there while later
jobs run through. -/
def holdingDuring (session : Session) (held : IO Unit) : IO Unit := do
  let files ← fakeFiles session
  files.holdCompletions
  held
  files.state.modify fun state => { state with holding := false }

/-- The checks of the send commands. -/
def sendChecks (context : HostContext) : List Check :=
  [{  name :=
        "repl-mode phase 10: two lines of a project's Lean file sent one after the other reach the project REPL in the order they were sent, though the second's route search finishes first"
      run :=
        withSend context fun session fake => do
          discard <| sendLineOf session mainPath
          stepTurn session fake fakeProject.name
          holdingDuring session do
              discard <| cursorAt session (mainRowStart 1)
              discard <| ranAfter session Repl.Send.lineName
          discard <| cursorAt session (mainRowStart 2)
          discard <| ranAfter session Repl.Send.lineName
          (← fakeFiles session).letGo
          session.step
          stepTurn session fake fakeProject.name
          stepTurn session fake fakeProject.name
          let history ← echoAfter session s!"{historyProbe} {fakeProject.name}"
          let sent := #[mainLine 0, mainLine 1, mainLine 2]
          saw
              ((← sentInputs fake) == sent &&
                history == s!"history: {" | ".intercalate sent.toList}")
              s!"{← sentInputs fake}; {history}" },
    { name :=
        "repl-mode phase 10 criterion 6: with no REPL running, repl-send-line from a project's Lean file opens one with no prompt, the source keeping the focus, says it started, and sends the line once the session has started, exactly once"
      run :=
        withSend context fun session fake => do
          let echo ← sendLineOf session mainPath
          let focused ← probed session focusedProbe
          stepTurn session fake fakeProject.name
          let transcripts ← probed session transcriptsProbe
          let line := "[" ++ firstObject ++ ","
          saw
              (echo == "repl-send-line: started *repl: fake-project example*" &&
                says focused "focused: Main.lean" &&
                transcripts ==
                  s!"transcripts: *repl: fake-project example* = > {line} | {line} | > " &&
                (← sentInputs fake) == #[line])
              s!"{echo}; {focused}; {transcripts}; {← sentInputs fake}" },
    { name :=
        "repl-mode phase 10 criterion 1: a region of two rows of a project's Lean file is appended as an input to the open project REPL's transcript with its output, the source unchanged, and the input is in the backend's history"
      run :=
        withSend context fun session fake => do
          discard <| sendLineOf session mainPath
          stepTurn session fake fakeProject.name
          let region := firstObject ++ ",\n " ++ secondObject
          unless ← exStepped session s!"{selectName} 1 {1 + region.utf8ByteSize}" do
            return false
          let echo ← ranAfter session Repl.Send.regionName
          stepTurn session fake fakeProject.name
          let transcripts ← probed session transcriptsProbe
          let main ← probed session mainProbe
          let history ← echoAfter session s!"{historyProbe} {fakeProject.name}"
          let line := "[" ++ firstObject ++ ","
          saw
              (transcripts ==
                  s!"transcripts: *repl: fake-project example* = > {line} | {line} | > {rowsText region} | {rowsText region} | > " &&
                main == s!"main: {rowsText mainText}" &&
                history == s!"history: {line} | {region}" &&
                (← sentInputs fake) == #[line, region])
              s!"{echo}; {transcripts}; {main}; {history}" },
    { name :=
        "repl-send-declaration where the syntax tree answers no declaration, in a file of no language, sends nothing, says there is none at point and leaves the open REPL as it was"
      run :=
        withSend context fun session fake => do
          discard <| sendLineOf session mainPath
          stepTurn session fake fakeProject.name
          visit session sourcePath
          let before ← probed session transcriptsProbe
          let inputs ← sentInputs fake
          let echo ← ranAfter session Repl.Send.declarationName
          let after ← probed session transcriptsProbe
          saw
              (echo == "repl-send-declaration: no declaration at point" && before == after &&
                (← sentInputs fake) == inputs)
              s!"{echo}; {after}" },
    { name :=
        "repl-mode phase 10 criterion 3: a line of a config file goes to the editor-environment REPL, and one of a project's file to the project's REPL in its directory"
      run :=
        withSend context fun session fake => do
          discard <| sendLineOf session initPath
          stepTurn session fake fakeEditor.name
          discard <| sendLineOf session mainPath
          stepTurn session fake fakeProject.name
          let contexts ← probed session contextsProbe
          let transcripts ← probed session transcriptsProbe
          let configLine := (initText.splitOn "\n").headD ""
          let mainLine := "[" ++ firstObject ++ ","
          saw
              (contexts == "contexts: fake-editor editor; fake-project directory /work/example" &&
                transcripts ==
                  s!"transcripts: *repl: fake-editor* = > {configLine} | {configLine} | > ; *repl: fake-project example* = > {mainLine} | {mainLine} | > ")
              s!"{contexts}; {transcripts}" },
    { name :=
        "repl-mode phase 10 criterion 4: with both REPLs open, a line of the config directory, which holds a generated lakefile, reaches the editor-environment REPL and leaves the project REPL and the buffers as they were"
      run :=
        withSend context fun session fake => do
          discard <| sendLineOf session mainPath
          stepTurn session fake fakeProject.name
          discard <| sendLineOf session initPath
          stepTurn session fake fakeEditor.name
          let before ← probed session transcriptsProbe
          let buffers ← probed session buffersProbe
          let echo ← sendLineOf session initPath
          stepTurn session fake fakeEditor.name
          let after ← probed session transcriptsProbe
          let configLine := (initText.splitOn "\n").headD ""
          let mainLine := "[" ++ firstObject ++ ","
          let project := s!"*repl: fake-project example* = > {mainLine} | {mainLine} | > "
          saw
              (says before project && says after project &&
                says after
                  s!"*repl: fake-editor* = > {configLine} | {configLine} | > {configLine} | {configLine} | > " &&
                (← probed session buffersProbe) == buffers)
              s!"{echo}; {before}; {after}" },
    { name :=
        "repl-mode phase 10 criterion 5: a line of a buffer no registered backend serves leaves every REPL buffer and the buffer list unchanged and says no REPL serves it"
      run :=
        withSend context fun session fake => do
          discard <| sendLineOf session mainPath
          stepTurn session fake fakeProject.name
          discard <| sendLineOf session initPath
          stepTurn session fake fakeEditor.name
          visit session sourcePath
          let before ← probed session transcriptsProbe
          let buffers ← probed session buffersProbe
          let inputs ← sentInputs fake
          let echo ← sendLineOf session sourcePath
          let after ← probed session transcriptsProbe
          saw
              (echo == "repl-send-line: no REPL serves v.rs" && before == after &&
                (← probed session buffersProbe) == buffers &&
                (← sentInputs fake) == inputs)
              s!"{echo}; {after}" },
    { name :=
        "repl-mode phase 10 criterion 5: a line of a Lean file under no lakefile and outside the config directory opens no REPL, changes no buffer, and says no REPL serves it once the search has run"
      run :=
        withSend context (lakefile := false) fun session fake => do
          visit session mainPath
          let buffers ← probed session buffersProbe
          let echo ← sendLineOf session mainPath
          let transcripts ← probed session transcriptsProbe
          saw
              (echo == "repl-send-line: no REPL serves Main.lean" &&
                transcripts == "transcripts: " &&
                (← probed session buffersProbe) == buffers &&
                (← sentInputs fake).isEmpty)
              s!"{echo}; {transcripts}" },
    { name :=
        "opening a Lean file gives its buffer the minor mode repl-source, and opening a file no backend serves does not"
      run :=
        withSend context fun session _ => do
          visit session mainPath
          let main ← probed session focusedProbe
          visit session sourcePath
          let rust ← probed session focusedProbe
          saw (main == s!"focused: Main.lean [{Repl.Send.modeName}]" && rust == "focused: v.rs []")
              s!"{main}; {rust}" },
    { name :=
        "repl-send-line on a blank line of a project's Lean file says there is nothing to send, opens no REPL and changes no buffer"
      run :=
        withSend context fun session fake => do
          visit session mainPath
          let buffers ← probed session buffersProbe
          unless ← cursorAt session (mainRowStart 3) do
            return false
          let echo ← ranAfter session Repl.Send.lineName
          let transcripts ← probed session transcriptsProbe
          saw
              (echo == "repl-send-line: nothing to send" && transcripts == "transcripts: " &&
                (← probed session buffersProbe) == buffers &&
                (← ordersOf fake).isEmpty)
              s!"{echo}; {transcripts}" },
    { name :=
        "repl-send-region with a collapsed cursor says there is no region, opens no REPL and changes no buffer"
      run :=
        withSend context fun session fake => do
          visit session mainPath
          let buffers ← probed session buffersProbe
          unless ← cursorAt session 1 do
            return false
          let echo ← ranAfter session Repl.Send.regionName
          let transcripts ← probed session transcriptsProbe
          saw
              (echo == "repl-send-region: no region" && transcripts == "transcripts: " &&
                (← probed session buffersProbe) == buffers &&
                (← ordersOf fake).isEmpty)
              s!"{echo}; {transcripts}" },
    { name :=
        "repl-send-region over a block of two rows sends each row's part of the rectangle, joined by a line break"
      run :=
        withSend context fun session fake => do
          discard <| sendLineOf session mainPath
          stepTurn session fake fakeProject.name
          unless ← exStepped session s!"{blockName} 1 {mainRowStart 1 + 8}" do
            return false
          let echo ← ranAfter session Repl.Send.regionName
          stepTurn session fake fakeProject.name
          let block := firstObject ++ "\n" ++ "{\"b\": [{"
          saw ((← sentInputs fake) == #[mainLine 0, block]) s!"{echo}; {← sentInputs fake}" }]

end ReplTest.Linked
