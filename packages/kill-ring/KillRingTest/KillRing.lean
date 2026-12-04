import Editor.Api
import Editor.Command.Call
import Editor.InputScheme
import Editor.Invocation
import Editor.KillRing
import Editor.State
import Editor.Test.Driver
import Editor.Test.Editing
import Editor.Test.Loop
import KillRing
import KillRingApi
import KillRingTest.Check

/-!
# Model tests: `KillRing.lean`

The model tests of the kill commands: `killRingChecks`, on the kit's
editing driver (`Editor.Test.editingDriver`) over the test scheme, whose
`self-insert`, moves, `<Delete>` and `C-z` stand in for a scheme's
commands. `C-k` is bound to `kill-line` here, as evil's insert state binds
it, and the ring is read from the driver's state.

The test scheme reports nothing of a view, so its selection is exclusive
and nothing is selecting: a selection the shifted arrows make is a region
there, as for a scheme without states. A visual state's report is handed
in by the driver's own commands (`killDriver`'s `report`), as
`EvilTest/Evil/Clipboard.lean`'s `t-paste` overrides it, and `t-over`
selects a range and runs `kill-region` or `kill-ring-save` in the same
command, so the command before it is still the last command. The test
driver's root, `KillRingTest/Model.lean`, runs them.
-/

namespace KillRingTest

open Editor
open Editor.Test

/-- The report of a visual state whose selection has the shape `shape`. -/
def visual (shape : Shape := .inclusive) : InputScheme.Report :=
  { selecting := true, shape }

/-- `call` with `report` in place of its own, when one is given. -/
def reported (call : Call) (report : Option InputScheme.Report) : Call :=
  match report with
  | some report => { call with report }
  | none => call

/-- `run` as a driver's command, called with `report` in place of the
call's own, when one is given. -/
def called (run : Call → EditorM Unit) (report : Option InputScheme.Report) : Dispatched :=
  fun call => do
  run (reported call report)
  return none

/-- The command `t-over anchor head name`: selects the range from `anchor`
to `head` and runs `kill-region`, or `kill-ring-save` for any other `name`,
in the same command, with `report` in place of the call's own, when one is
given. -/
def over (report : Option InputScheme.Report) : Dispatched := fun call => do
  let [.nat anchor, .nat head, .str name] := call.arguments | throw .badRange
  let selection ← call.target.selection
  call.target.select
      { selection with
        ranges := #[{ anchor, head }], primary := 0 }
  let call := reported { call with arguments := [] } report
  if name == KillRingApi.killRegionName then
    KillCommands.killRegion call
  else
    KillCommands.killRingSave call
  return none

/-- A driver of the test scheme over `fixture` (`editingDriver`), with
`C-k` bound to `kill-line`, the three kill commands under their names,
`kill-region` and `kill-ring-save` called with `report` when one is given,
and `t-over` (`over`). -/
def killDriver (fixture : String) (report : Option InputScheme.Report := none) :
    Option TestDriver :=
  editingDriver fixture [("C-k", { command := KillRingApi.killLineName })]
    [(KillRingApi.killLineName, called KillCommands.killLine none),
      (KillRingApi.killRegionName, called KillCommands.killRegion report),
      (KillRingApi.killRingSaveName, called KillCommands.killRingSave report),
      ("t-over", over report)]

/-- `driver` with its buffers' line ending a carriage return and line feed
(`Buffer.lineEnding`). -/
def crlf (driver : TestDriver) : TestDriver :=
  let state := driver.loop.state
  { driver with
    loop :=
      { driver.loop with
        state :=
          { state with buffers := state.buffers.map (·.map ({ · with lineEnding := .crlf })) } } }

/-- `driver` once `name` has run by name with `arguments`, as a step of its
own. -/
def ran (driver : TestDriver) (name : String) (arguments : List Argument := []) : TestDriver :=
  (driver.stepped (driver.loop.invoke driver.handed { command := name, arguments })).1

/-- `killDriver fixture` fed the keys `keys` names. -/
def keyed (fixture keys : String) : Option TestDriver :=
  (killDriver fixture).map (keysFed · keys)

/-- The kill ring's entries in `driver`, newest first. -/
def entries (driver : TestDriver) : Array KillRing.Entry :=
  driver.loop.state.kills.entries

/-- The texts of the kill ring's entries in `driver`, newest first. -/
def texts (driver : TestDriver) : Array String :=
  (entries driver).map (·.text)

/-- A character-wise entry of `text`, labelled as a kill. -/
def killed (text : String) (linewise : Bool := false) : KillRing.Entry :=
  { text, linewise, made := "kill-ring.kill" }

/-- The checks of the kill commands (`KillRing.lean`). -/
def killRingChecks : List Check :=
  [{  name :=
        "C-k in the middle of a line deletes up to the line's end, leaves the bar where it was and pushes that text, labelled kill-ring.kill and character-wise"
      run :=
        pure <|
          (keyed "ab|cd\nef" "C-k").any fun driver =>
            shownOf driver == "ab|\nef" && entries driver == #[killed "cd"] },
    { name :=
        "C-k at the end of a line deletes its line break and pushes it; a CRLF line break goes whole"
      run :=
        pure <|
          (keyed "ab|\ncd" "C-k").any
              (fun driver => shownOf driver == "ab|cd" && entries driver == #[killed "\n"]) &&
            (keyed "ab|\r\ncd" "C-k").any fun driver =>
              shownOf driver == "ab|cd" && entries driver == #[killed "\r\n"] },
    { name := "C-k with only blanks after the bar kills the blanks and the line break"
      run :=
        pure <|
          (keyed "ab| \t\ncd" "C-k").any fun driver =>
            shownOf driver == "ab|cd" && texts driver == #[" \t\n"] },
    { name :=
        "C-k at the end of the text gives up with end of buffer, leaving the text, the ring and the last command as they were"
      run :=
        pure <|
          (keyed "a|b" "<ArrowRight> C-k").any fun driver =>
            shownOf driver == "ab|" && entries driver == #[] &&
              echoOf driver == some "kill-line: end of buffer" &&
              driver.loop.state.lastCommand == some { command := "edit-right" } },
    { name :=
        "kill-line with a count of 2 kills from the bar through two line breaks; with a count past the last line it kills to the text's end"
      run :=
        pure <|
          (killDriver "a|b\ncd\nef\ngh").any
              (fun driver =>
                let after := ran driver KillRingApi.killLineName [.nat 2]
                shownOf after == "a|ef\ngh" && texts after == #["b\ncd\n"]) &&
            (killDriver "a|b\ncd").any fun driver =>
              let after := ran driver KillRingApi.killLineName [.nat 5]
              shownOf after == "a|" && texts after == #["b\ncd"] },
    { name := "C-k C-k leaves one entry: the line's text, then its line break"
      run :=
        pure <|
          (keyed "ab|cd\nef" "C-k C-k").any fun driver =>
            shownOf driver == "ab|ef" && entries driver == #[killed "cd\n"] },
    { name := "C-k, a move, C-k leaves two entries, and so does C-k, a typed character, C-k"
      run :=
        pure <|
          (keyed "ab|cd\nef\ngh" "C-k <ArrowRight> C-k").any
              (fun driver => shownOf driver == "ab\n|\ngh" && texts driver == #["ef", "cd"]) &&
            (keyed "ab|cd\nef" "C-k x C-k").any fun driver =>
              shownOf driver == "abx|ef" && texts driver == #["\n", "cd"] },
    { name :=
        "a kill after a command whose name is not a kill's, a deletion of the kit's (<Delete>), pushes a new entry"
      run :=
        pure <|
          (keyed "ab|cd\nef" "C-k <Delete> C-k").any fun driver =>
            shownOf driver == "ab|" && texts driver == #["ef", "cd"] },
    { name :=
        "kill-region over a forward selection deletes it, leaves a bar at its start and pushes its text; in a visual state's report, inclusive, it takes the character under the head too"
      run :=
        pure <|
          (keyed "a|bcd" "S-<ArrowRight> S-<ArrowRight>").any
              (fun driver =>
                let after := ran driver KillRingApi.killRegionName
                shownOf after == "a|d" && entries after == #[killed "bc"]) &&
            (killDriver "a|bcd" (visual .inclusive)).any fun driver =>
              let after := ran driver "t-over" [.nat 1, .nat 2, .str KillRingApi.killRegionName]
              shownOf after == "a|d" && entries after == #[killed "bc"] },
    { name :=
        "kill-region over a backward selection right after a kill-line adds its text at the start of the newest entry"
      run :=
        pure <|
          (keyed "ab|cd\nef" "C-k").any fun driver =>
            let after := ran driver "t-over" [.nat 2, .nat 0, .str KillRingApi.killRegionName]
            shownOf after == "|\nef" && entries after == #[killed "abcd"] },
    { name :=
        "kill-region and kill-ring-save with a report that is not selecting and a cell-shaped cursor give up with no region is selected and change nothing; so do they over an empty exclusive range"
      run :=
        pure <|
          ([KillRingApi.killRegionName, KillRingApi.killRingSaveName].all fun name =>
            (killDriver "ab|cd" (some { shape := .inclusive })).any
                (fun driver =>
                  let after := ran driver name
                  shownOf after == "ab|cd" && entries after == #[] &&
                    echoOf after == some s!"{name}: no region is selected") &&
              (killDriver "ab|cd").any fun driver =>
                let after := ran driver name
                shownOf after == "ab|cd" && entries after == #[] &&
                  echoOf after == some s!"{name}: no region is selected") },
    { name :=
        "kill-region over a line-shaped selection pushes a line-wise entry ending in a line feed; on a last line with no line break it also deletes the line break before it"
      run :=
        pure <|
          (killDriver "ab\nc|d\nef" (visual .line)).any
              (fun driver =>
                let after := ran driver KillRingApi.killRegionName
                shownOf after == "ab\n|ef" &&
                  entries after == #[killed "cd\n" (linewise := true)]) &&
            (killDriver "ab\nc|d" (visual .line)).any fun driver =>
              let after := ran driver KillRingApi.killRegionName
              shownOf after == "ab|" && entries after == #[killed "cd\n" (linewise := true)] },
    { name :=
        "kill-region over a line-shaped selection of a last line with no line break, in a CRLF buffer, deletes the whole CRLF before it and pushes the line ending in a CRLF, as evil's V d does"
      run :=
        pure <|
          (killDriver "ab\r\nc|d" (visual .line)).any fun driver =>
            let after := ran (crlf driver) KillRingApi.killRegionName
            shownOf after == "ab|" && entries after == #[killed "cd\r\n" (linewise := true)] },
    { name :=
        "kill-region over a line-shaped selection of a text's only line, with no line break, deletes it all and pushes it line-wise"
      run :=
        pure <|
          (killDriver "c|d" (visual .line)).any fun driver =>
            let after := ran driver KillRingApi.killRegionName
            shownOf after == "|" && entries after == #[killed "cd\n" (linewise := true)] },
    { name :=
        "kill-region and kill-ring-save in a visual state's report over a collapsed exclusive range give up with no region is selected and change nothing"
      run :=
        pure <|
          [KillRingApi.killRegionName, KillRingApi.killRingSaveName].all fun name =>
            (killDriver "ab|cd" (visual .exclusive)).any fun driver =>
              let after := ran driver name
              shownOf after == "ab|cd" && entries after == #[] &&
                echoOf after == some s!"{name}: no region is selected" },
    { name :=
        "kill-region over a block-shaped selection pushes the rows' pieces joined with line feeds and deletes each"
      run :=
        pure <|
          (killDriver "a|bc\ndef" (visual .block)).any fun driver =>
            let after := ran driver "t-over" [.nat 1, .nat 6, .str KillRingApi.killRegionName]
            shownOf after == "a|\nd" && texts after == #["bc\nef"] },
    { name :=
        "kill-ring-save pushes the selection's text and leaves the text and the selection as they were"
      run :=
        pure <|
          (keyed "a|bcd" "S-<ArrowRight> S-<ArrowRight>").any fun driver =>
            let after := ran driver KillRingApi.killRingSaveName
            driverText after == some "abcd" && selectionOf after == selectionOf driver &&
              entries after == #[killed "bc"] },
    { name :=
        "kill-ring-save right after a kill-line appends to its entry, and a kill-line right after a kill-ring-save appends to the saved text"
      run :=
        pure <|
          (keyed "ab|cd\nef" "C-k").any
              (fun driver =>
                let after := ran driver "t-over" [.nat 0, .nat 2, .str KillRingApi.killRingSaveName]
                driverText after == some "ab\nef" && texts after == #["cdab"]) &&
            (keyed "a|bcd" "S-<ArrowRight> S-<ArrowRight>").any fun driver =>
              let after := keysFed (ran driver KillRingApi.killRingSaveName) "C-k"
              shownOf after == "abc|" && texts after == #["bcd"] },
    { name := "one C-z after C-k restores the text and leaves the kill on the ring"
      run :=
        pure <|
          (keyed "ab|cd\nef" "C-k C-z").any fun driver =>
            shownOf driver == "ab|cd\nef" && texts driver == #["cd"] }]

end KillRingTest
