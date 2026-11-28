import Compile
import Compile.Errors
import Compile.Run
import CompileTest.Check
import CompileTest.Compile
import CompileTest.Support.Compile
import Editor.Api
import Editor.DisplayRules
import Editor.File.Model
import Editor.InputScheme.Test
import Editor.Job.Model
import Editor.Layout
import Editor.Loop.Driver
import Editor.Process
import Editor.Process.Model
import Editor.Role
import Editor.Scene
import Editor.State
import Editor.Test.Driver
import Editor.Test.Keys
import Editor.Test.Models
import Editor.Test.Prompts
import Editor.Test.Shell
import Editor.Test.Workspace

/-!
# Model tests: `Compile/Run.lean`

The model tests of `Compile/Run.lean`: `runPanelChecks`, the run panel on
the loop's driver over the editor's models, the job model and the process
model, with the stand-ins for the workspace's attach (`compileFound`), and
its pure core. The test driver's root, `CompileTest/Model.lean`, runs them;
its module doc says what each shows. The stepping across a compile's list
and a run's is `CompileTest.compileLocationChecks`', beside the rule in
`Compile.lean`.
-/

namespace CompileTest

open Editor
open Editor.Test

/-- A driver of the run checks: the compile checks' keys, with the jobs
`registered`, by default the compile checks' (`compileJobs`), which have no
clock, the files of the compile and the run checks, and the children of
both (`runStreams`, `compileStreams`); `none` if making the state was
refused. -/
def runDriver (registered : String → Option (List Argument → Work) := compileJobs) :
    Option TestDriver :=
  let files :=
    (compileFiles ++ runFiles).foldl
      (fun (files : FileModel) (path, text) => files.withFile path text.toUTF8) {}
  (Loop.Driver.over compileKeys registered (EditorState.initial ⟨640, 480⟩)
        editorModel).toOption.map
    fun driver =>
    { driver with jobs := { files, processes := { streams := runStreams ++ compileStreams } } }

/-- `driver` once the oldest job that ended is delivered. -/
def finishedNext (driver : TestDriver) : TestDriver :=
  match driver.pending[0]? with
  | some job => (driver.finish job.id).1
  | none => driver

/-- The views that show `*run*` in `driver`. -/
def runViews (driver : TestDriver) : Array ViewId :=
  match driver.loop.state.findBuffer Compile.runBufferName with
  | some id => Compile.viewsOf driver.loop.state id
  | none => #[]

/-- The header of a run of `line` in `/r` (`Run.header`), its state
`state`, its number `run`. -/
def runHeader (line state : String) (run : Nat := 1) : String :=
  s!"r@main: {line} · {state} · run {run}"

/-- How many children `driver`'s process model started for `line` in
`/r`. -/
def startsOf (driver : TestDriver) (line : String) : Nat :=
  (driver.jobs.processes.started.filter (· == shellCommand "/r" line)).size

/-- The pure checks of the run panel: its state, its header, the shifts and
the standard error spans. -/
def runCoreChecks : List Check :=
  [{  name :=
        "criterion 5, pure: the header's state is running with the elapsed time while a run is in flight, and once it ended exit N, signal N, killed or stopped with its duration, or could not start; the header is the label, the line, the state and the run's number"
      run :=
        let ended (how : Compile.How) : Compile.Record := { runs := 2, ended := some (how, 1500) }
        let running : Compile.Record :=
          { runs := 3, running := some { run := 3, line := "x", started := 300 } }
        pure
          (Compile.Run.state running 1000 == "running 0.7 s" &&
            Compile.Run.state (ended (.exited (.code 0))) 9999 == "exit 0 after 1.5 s" &&
            Compile.Run.state (ended (.exited (.code 1))) 0 == "exit 1 after 1.5 s" &&
            Compile.Run.state (ended (.exited (.signal 9))) 0 == "signal 9 after 1.5 s" &&
            Compile.Run.state (ended .killed) 0 == "killed after 1.5 s" &&
            Compile.Run.state (ended (.stopped "the pipe broke")) 0 ==
              "stopped after 1.5 s: the pipe broke" &&
            Compile.Run.state (ended (.couldNotStart "no sh")) 0 == "could not start: no sh" &&
            Compile.Run.header "r@main" "make" running 1000 ==
              "r@main: make · running 0.7 s · run 3" &&
            Compile.Run.header "r@main" "make" (ended .killed) 0 ==
              "r@main: make · killed after 1.5 s · run 2") },
    { name :=
        "a rewrite of the header that grows it by a number of bytes moves a location's byte range and a span by as many, its rows kept, so the location's span stays on its text; one that shrinks it moves them back"
      run :=
        let site : Compile.Site :=
          { file := "/r/src/main.rs", line := 12, column := some 5, columnBase := 1
            severity := .error, format := "general", first := 1, last := 1, start := 30,
            stop := 46 }
        let span : Decoration := { start := 30, stop := 46, face := ⟨"compilation.error"⟩ }
        let moved := site.shift 3
        pure
          (moved.start == 33 && moved.stop == 49 && moved.first == 1 && moved.last == 1 &&
            Compile.Decoration.shift span 3 ==
              { span with
                start := 33, stop := 49 } &&
            (moved.shift (-3)) == site &&
            Compile.Decoration.shift span (-40) ==
              { span with
                start := 0, stop := 6 }) },
    { name :=
        "criterion 6, pure: the standard error lines of a delivery appended after its standard output lines each get one span in run.stderr from their first byte to their last, at the offsets where they land; standard output lines and an empty line get none"
      run :=
        pure
          (Compile.stderrSpans 10 #["out1", "αβ"] #["err1", "", "e2"] ==
              #[{ start := 10 + 5 + 5, stop := 10 + 5 + 5 + 4, face := Compile.stderrFace },
                { start := 10 + 5 + 5 + 5 + 1, stop := 10 + 5 + 5 + 5 + 1 + 2
                  face := Compile.stderrFace }] &&
            Compile.stderrSpans 0 #["only out"] #[] == #[] &&
            Compile.stderrFace == ⟨"run.stderr"⟩) }]

/-- The run panel's checks (`Compile/Run.lean`), on the loop's driver over
the editor's models, the job model and the process model, with the
stand-ins for the workspace's attach (`compileFound`), and pure. -/
def runPanelChecks : List Check :=
  runCoreChecks ++
    [{  name :=
          "criterion 1: run-command in a buffer of /r under a layout with a bottom edge stores its line for the workspace and starts it into *run*, made read-only in the mode run, in a window docked at the bottom, the focus staying; run from another buffer of the workspace reruns the line with no prompt, in the same window"
        run :=
          pure <|
            match runDriver with
            | none => false
            | some driver =>
              let opened := settledAfter (withBottomEdge driver) "C-o a"
              let ran := drained (ranLine opened "pausing")
              let fromMain := settledAfter ran "C-o 9"
              let again := pressedOn fromMain "C-r r"
              let state := ran.loop.state
              let shown := runViews ran
              ran.jobs.processes.started.back? == some (shellCommand "/r" "pausing") &&
                (runRecordOf ran).last == some ("pausing", "/r") &&
                shown.size == 1 &&
                shown.all (fun view => state.frame.docked.contains (view, .bottom)) &&
                state.frame.focused == ⟨0⟩ &&
                (showing ran).map (·.buffer.name) == some "a.lean" &&
                (compileBuffer ran Compile.runBufferName).map (·.readOnly) == some true &&
                (compileBuffer ran Compile.runBufferName).bind (·.major) ==
                  some Compile.runModeName &&
                (state.findBuffer Compile.runBufferName).bind
                    (fun id => (state.workspaceOf? id).map (·.1.location)) ==
                  some (.local "/r") &&
                (showing fromMain).map (·.buffer.name) == some "main.rs" &&
                again.loop.state.prompt.isNone &&
                startsOf again "pausing" == 2 &&
                runViews again == shown &&
                again.loop.state.frame.focused == ⟨0⟩ },
      { name :=
          "with no bottom edge in the layout *run* opens in the stack, and a display rule for the mode run decides over the bottom edge: one for the focused target shows it in the window run-command was asked from"
        run :=
          pure <|
            match runDriver with
            | none => false
            | some driver =>
              let plain := drained (ranLine (settledAfter driver "C-o a") "pausing")
              let ruled :=
                withDisplayRules (withBottomEdge driver)
                  #[{ mode := some Compile.runModeName, target := .focused, focus := false }]
              let placed := drained (ranLine (settledAfter ruled "C-o a") "pausing")
              plain.loop.state.frame.docked.isEmpty && runViews plain == #[⟨2⟩] &&
                plain.loop.state.frame.windows == #[⟨0⟩, ⟨2⟩] &&
                placed.loop.state.frame.docked.isEmpty &&
                (showing placed).map (·.buffer.name) == some Compile.runBufferName },
      { name :=
          "criterion 2: {day} is the last run of digits in the focused buffer's file name, padded: from /r/Day3.lean and /r/2024Day03.lean, run-command cat inputs/{day}.txt runs cat inputs/03.txt in /r, the record keeping the line with {day} and the day; run from /r/Day04.lean then runs cat inputs/04.txt"
        run :=
          pure <|
            match runDriver with
            | none => false
            | some driver =>
              let line := "cat inputs/{day}.txt"
              let fromDay3 := drained (ranLine (settledAfter driver "C-o 5") line)
              let fromYear := drained (ranLine (settledAfter driver "C-o 7") line)
              let fromDay4 := drained (pressedOn (settledAfter fromDay3 "C-o 8") "C-r r")
              fromDay3.jobs.processes.started.back? ==
                  some (shellCommand "/r" "cat inputs/03.txt") &&
                (runRecordOf fromDay3).last == some (line, "/r") &&
                (runRecordOf fromDay3).day == some "03" &&
                runText fromDay3 ==
                  some (runHeader "cat inputs/03.txt" "exit 0 after 0.0 s" ++ "\nday 3\n") &&
                fromYear.jobs.processes.started.back? ==
                  some (shellCommand "/r" "cat inputs/03.txt") &&
                fromDay4.jobs.processes.started.back? ==
                  some (shellCommand "/r" "cat inputs/04.txt") &&
                (runRecordOf fromDay4).last == some (line, "/r") &&
                (runRecordOf fromDay4).day == some "04" &&
                runHeaderOf fromDay4 ==
                  some (runHeader "cat inputs/04.txt" "exit 0 after 0.0 s" 2) },
      { name :=
          "the run line is recorded in the run history, with {day}, and offered by run-command's prompt, which holds the last line; compile's history is not touched; an empty answer says run-command: no command; run with nothing run asks for a line"
        run :=
          pure <|
            match runDriver with
            | none => false
            | some driver =>
              let opened := settledAfter driver "C-o 5"
              let ran := drained (ranLine opened "cat inputs/{day}.txt")
              let asked := pressedOn ran "C-r c"
              let empty := (fedTo opened (presses "C-r c C-e y")).1
              let unrun := pressedOn opened "C-r r"
              let project : Project.Identity := .remote "github.com/o/r"
              asked.loop.state.prompt.map (·.label) == some Compile.runPromptLabel &&
                (showing asked asked.loop.state.frame.focused).bind (·.text) ==
                  some "cat inputs/{day}.txt" &&
                (candidatesOf asked).map (·.all.map (·.text)) == some #["cat inputs/{day}.txt"] &&
                ran.loop.state.workspaces.getOfProject Compile.runHistoryStore project ==
                  #["cat inputs/{day}.txt"] &&
                ran.loop.state.workspaces.getOfProject Compile.historyStore project == #[] &&
                echoOf empty == some Compile.noRunCommand &&
                empty.jobs.processes.started == opened.jobs.processes.started &&
                unrun.loop.state.prompt.map (·.label) == some Compile.runPromptLabel },
      { name :=
          "criterion 3: run from *run*, which has no file, and from /r/src/a.lean, whose name holds no digits, substitutes the day of the workspace's last run"
        run :=
          pure <|
            match runDriver with
            | none => false
            | some driver =>
              let first := drained (ranLine (settledAfter driver "C-o 6") "cat inputs/{day}.txt")
              let inPanel := pressedOn first "C-r o"
              let fromPanel := drained (pressedOn inPanel "C-r r")
              let fromFile := drained (pressedOn (settledAfter fromPanel "C-o a") "C-r r")
              (showing inPanel inPanel.loop.state.frame.focused).map (·.buffer.name) ==
                  some Compile.runBufferName &&
                startsOf fromPanel "cat inputs/03.txt" == 2 &&
                fromPanel.jobs.processes.started.back? ==
                  some (shellCommand "/r" "cat inputs/03.txt") &&
                startsOf fromFile "cat inputs/03.txt" == 3 &&
                (runRecordOf fromFile).day == some "03" },
      { name :=
          "criterion 4: with no last run in the workspace, run-command cat {day} from /r/src/a.lean starts no process and no job and says why, naming {day}; a line with no {day} from the same buffer runs"
        run :=
          pure <|
            match runDriver with
            | none => false
            | some driver =>
              let opened := settledAfter driver "C-o a"
              let refused := ranLine opened "cat {day}"
              let plain := ranLine opened "make"
              refused.jobs.processes.started == opened.jobs.processes.started &&
                refused.pending.isEmpty &&
                refused.posting.isEmpty &&
                echoOf refused == some Compile.noDay &&
                ((echoOf refused).map fun echo => (echo.splitOn "{day}").length == 2) ==
                  some true &&
                (runRecordOf refused).last == none &&
                plain.jobs.processes.started.back? == some (shellCommand "/r" "make") },
      { name :=
          "criterion 5: the header shows running with the elapsed time while the child runs, and exit N with the run's duration once it exits, for exit 0 and exit 1; the echo area says the end with the label"
        run :=
          pure <|
            match runDriver with
            | none => false
            | some driver =>
              let run (line : String) :=
                let asked := ranLine (settledAfter driver "C-o a") line
                let first := postedNext (withClock asked 700)
                (asked, first, drained (withClock first 1500))
              let (asked, first, done) := run "pausing"
              let (_, _, failed) := run "failing"
              runHeaderOf asked == some (runHeader "pausing" "running 0.0 s") &&
                runText first == some (runHeader "pausing" "running 0.7 s" ++ "\np1\n") &&
                runText done ==
                  some (runHeader "pausing" "exit 0 after 1.5 s" ++ "\np1\np2\np3\n") &&
                echoOf done == some "r@main: exit 0 after 1.5 s" &&
                runHeaderOf failed == some (runHeader "failing" "exit 1 after 1.5 s") &&
                echoOf failed == some "r@main: exit 1 after 1.5 s" &&
                (runRecordOf done).running.isNone &&
                (runRecordOf done).ended == some (.exited (.code 0), 1500) },
      { name :=
          "with the clock run-clock registered, a tick delivered while the child is silent rewrites the header's elapsed time; the run's end cancels the clock"
        run :=
          pure <|
            match runDriver clockedJobs with
            | none => false
            | some driver =>
              let asked := ranLine (settledAfter driver "C-o a") "pausing"
              let ticked := postedOf (withClock asked 2000) "run-clock local /r"
              let output := postedOf (postedOf ticked "run local /r") "run local /r"
              let ended := finishedNext output
              asked.posting.map (·.key) == #[some "run local /r", some "run-clock local /r"] &&
                runText ticked == some (runHeader "pausing" "running 2.0 s" ++ "\n") &&
                runHeaderOf ended == some (runHeader "pausing" "exit 0 after 2.0 s") &&
                !ended.posting.any (·.key == some "run-clock local /r") },
      { name :=
          "criterion 6: a delivery's standard error line in *run* carries one span in run.stderr over its bytes, and its standard output lines none, before and after the header is rewritten at the end; a location on standard error keeps its compilation.error span too, after the stderr one"
        run :=
          pure <|
            match runDriver with
            | none => false
            | some driver =>
              let opened := settledAfter driver "C-o a"
              let first := postedNext (ranLine opened "streams")
              let done := drained first
              let boom := drained (ranLine opened "boom")
              let spans (driver : TestDriver) :=
                (compileBuffer driver Compile.runBufferName).map (·.spans)
              let running := (runHeader "streams" "running 0.0 s").utf8ByteSize
              let ended := (runHeader "streams" "exit 0 after 0.0 s").utf8ByteSize
              let boomHeader := (runHeader "boom" "exit 0 after 0.0 s").utf8ByteSize
              let stderr (start length : Nat) : Decoration :=
                { start, stop := start + length, face := Compile.stderrFace }
              runText first == some (runHeader "streams" "running 0.0 s" ++ "\nout1\nerr1\n") &&
                spans first == some #[stderr (running + 1 + 5) 4] &&
                runText done ==
                  some (runHeader "streams" "exit 0 after 0.0 s" ++ "\nout1\nerr1\ndone\n") &&
                spans done == some #[stderr (ended + 1 + 5) 4] &&
                spans boom ==
                  some
                    #[stderr (boomHeader + 1) "src/main.rs:12:5: error: boom".utf8ByteSize,
                      { start := boomHeader + 1, stop := boomHeader + 17
                        face := ⟨"compilation.error"⟩ }] },
      { name :=
          "criterion 7: a path:line:col the general format reads in run output is a location of the run record; next-error from *run* visits its file at its line and column, the focus staying in *run*, and RET there visits it and focuses the visiting view"
        run :=
          pure <|
            match runDriver with
            | none => false
            | some driver =>
              let ran := drained (ranLine (settledAfter driver "C-o a") "boom")
              let inPanel := pressedOn ran "C-r o"
              let panel := inPanel.loop.state.frame.focused
              let stepped := drained (pressedOn inPanel "C-k n")
              let activated := drained (pressedOn stepped "RET")
              let fileOf (driver : TestDriver) (view : ViewId) : Option String :=
                (showing driver view).bind fun shown => shown.buffer.file.map (·.path.toString)
              (runRecordOf ran).locations.map
                    (fun site => (site.file.toString, site.line, site.column)) ==
                  #[("/r/src/main.rs", 12, some 5)] &&
                (showing inPanel panel).map (·.buffer.name) == some Compile.runBufferName &&
                fileOf stepped ⟨0⟩ == some "/r/src/main.rs" &&
                (showing stepped).bind (·.cursors) == some #[⟨135, 135⟩] &&
                stepped.loop.state.frame.focused == panel &&
                (runRecordOf stepped).current == some 0 &&
                (Compile.recordOf stepped.loop.state placeR).current == none &&
                activated.loop.state.frame.focused == ⟨0⟩ &&
                (showing activated).bind (·.cursors) == some #[⟨135, 135⟩] },
      { name :=
          "criterion 10: kill-run on a running child kills it, the header says killed with the elapsed time, the echo area says it, and a late output of the killed run is dropped; with nothing running kill-run says so"
        run :=
          pure <|
            match runDriver with
            | none => false
            | some driver =>
              let running := postedNext (ranLine (settledAfter driver "C-o a") "pausing")
              let killed := pressedOn running "C-r k"
              let stale := pressedOn killed "C-r z"
              let again := pressedOn killed "C-r k"
              killed.jobs.processes.killed == #[shellCommand "/r" "pausing"] &&
                runText killed == some (runHeader "pausing" "killed after 0.0 s" ++ "\np1\n") &&
                echoOf killed == some "r@main: killed after 0.0 s" &&
                !killed.posting.any (·.key == some "run local /r") &&
                runText stale == runText killed &&
                echoOf again == some (Compile.nothingRunningRun "r@main") },
      { name :=
          "criterion 11: run-command while a run is going kills the old child and starts the new one in the same step, with no prompt; *run* then holds only the new run's output, and the old run's held post is dropped"
        run :=
          pure <|
            match runDriver with
            | none => false
            | some driver =>
              let running := postedNext (ranLine (settledAfter driver "C-o a") "slow-a")
              let replaced := ranLine running "fast-b"
              let done := drained replaced
              let ours :=
                replaced.jobs.processes.started.filter fun command =>
                  command == shellCommand "/r" "slow-a" || command == shellCommand "/r" "fast-b"
              replaced.jobs.processes.killed == #[shellCommand "/r" "slow-a"] &&
                ours == #[shellCommand "/r" "slow-a", shellCommand "/r" "fast-b"] &&
                replaced.loop.state.prompt.isNone &&
                replaced.posting.isEmpty &&
                runText done == some (runHeader "fast-b" "exit 0 after 0.0 s" 2 ++ "\nb1\n") },
      { name :=
          "a compile and a run of one workspace run at once, each keyed by its own job key, into their own buffers"
        run :=
          pure <|
            match runDriver with
            | none => false
            | some driver =>
              let both := ranLine (pressedOn (settledAfter driver "C-o a") "C-k m") "pausing"
              both.posting.map (·.key) == #[some "compile local /r", some "run local /r"] &&
                both.jobs.processes.killed.isEmpty &&
                (compiledText (drained both) "*compilation: r@main*").isSome &&
                (runText (drained both)).isSome },
      -- As the code review asked (review 2026-11-28-0445-6c17).
      { name :=
          "a run in /w after one in /r gets its own panel, *run: r@feature*, since *run* is taken; each run record keeps its own buffer, each run writes only to its own, and a rerun in /r writes to *run* again; a buffer that holds *run: r@feature* gives *run: r@feature*<2>"
        run :=
          pure <|
            match runDriver with
            | none => false
            | some driver =>
              let inR := drained (ranLine (settledAfter driver "C-o a") "pausing")
              let inW := drained (ranLine (settledAfter inR "C-o w") "build")
              let again := drained (pressedOn (settledAfter inW "C-o a") "C-r r")
              let squatted := pressedOn (settledAfter inR "C-o w") "C-r s"
              let pushed := drained (ranLine squatted "build")
              let named := "*run: r@feature*"
              let keeps (driver : TestDriver) (place : Compile.Place) (name : String) : Bool :=
                let state := driver.loop.state
                (state.findBuffer name).isSome &&
                  Compile.kept state (Compile.recordOf state place .run) == state.findBuffer name
              let inWHeader := "r@feature: build · exit 0 after 0.0 s · run 1"
              runText inW == some (runHeader "pausing" "exit 0 after 0.0 s" ++ "\np1\np2\np3\n") &&
                namedText inW named == some (inWHeader ++ "\nb1\n") &&
                keeps inW placeR Compile.runBufferName &&
                keeps inW placeW named &&
                runText again ==
                  some (runHeader "pausing" "exit 0 after 0.0 s" 2 ++ "\np1\np2\np3\n") &&
                namedText again named == namedText inW named &&
                namedText pushed s!"{named}<2>" == some (inWHeader ++ "\nb1\n") &&
                namedText pushed named == some "" &&
                keeps pushed placeW s!"{named}<2>" },
      { name :=
          "the ex line runs the run commands: :run-command pausing runs it, :kill-run kills it and :run reruns it"
        run :=
          pure <|
            match runDriver with
            | none => false
            | some driver =>
              let opened := settledAfter driver "C-o a"
              let made := (fedTo opened (exLine "run-command pausing")).1
              let killed := (fedTo made (exLine "kill-run")).1
              let again := (fedTo killed (exLine "run")).1
              made.jobs.processes.started.back? == some (shellCommand "/r" "pausing") &&
                killed.jobs.processes.killed == #[shellCommand "/r" "pausing"] &&
                startsOf again "pausing" == 2 },
      { name :=
          "a run order crosses as arguments and back with its kind, a run's job key is apart from the compile's, and the run mode fills refresh with run and activate with compile-goto-error"
        run :=
          let order : Compile.Order :=
            { line := "cat {day}", directory := "/r", place := placeR, run := 2, kind := .run }
          pure
            (Compile.Order.ofArguments? order.arguments == some order &&
              Compile.Kind.run.jobKey placeR == "run local /r" &&
              Compile.Kind.run.jobKey (.directory "/x") == "run directory /x" &&
              Compile.Kind.compile.jobKey placeR == placeR.jobKey &&
              Compile.runMode.roles.map (fun (role, command) => (role.name, command)) ==
                [(Role.refresh.name, Compile.runName), (Role.activate.name, Compile.gotoName)]) }]

end CompileTest
