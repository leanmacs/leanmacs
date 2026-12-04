import Editor.Api
import Editor.Clipboard
import Editor.Clipboard.Model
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
command, so the command before it is still the last command.

`yankChecks` are the checks of `yank` and `yank-pop` on the same driver,
which binds `C-y` and `M-y` as evil's insert state does. `t-yank-popped`
runs a yank, its pops and any text typed after them in one command, so the
loop sets no undo boundary between them, standing in for an insert session; `t-push`, `t-push-lines`
and `t-type-at` set up an entry or an edit that no key of the driver
makes.

`clipboardChecks` are the checks of the clipboard sync on the same driver,
over its clipboard model (`driver.model.clipboard`), which a check sets
directly (`clipped`) where another program would write it with no request;
`t-elsewhere` writes it with an unnoted request, standing in for another
program, and `t-write-noted` with a noted one, standing in for another
package's write, such as evil's `"+`. The interrupt sweeps place an
interrupt key after each number of asks of the flag in turn, as
`EvilTest/Evil/Clipboard.lean`'s sweep does. The test driver's root,
`KillRingTest/Model.lean`, runs them.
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

/-- The command `t-yank-popped n`, or `t-yank-popped n text`: runs `yank`
and then `yank-pop`'s steps after its check of the last command
(`KillCommands.popYanked`) `n` times, and then inserts `text`, when given,
at the head of the primary range, as typing does, all in one command, so
the loop sets no boundary between them, as in an insert session. -/
def yankPopped : Dispatched := fun call => do
  let (times, typed) ←
    match call.arguments with
    | [.nat times] =>
      pure (times, "")
    | [.nat times, .str typed] =>
      pure (times, typed)
    | _ =>
      throw .badRange
  let call := { call with arguments := [] }
  KillCommands.yank call
  for _ in [0:times] do
    KillCommands.popYanked call
  unless typed.isEmpty do
    let selection ← call.target.selection
    let some range := selection.ranges[selection.primary]? | throw .badSelection
    call.target.replaceExtents selection #[⟨range.head, range.head⟩] typed
  return none

/-- The command `t-push text`, or `t-push-lines text` when `linewise`:
pushes `text` on the kill ring, labelled `t`. -/
def pushed (linewise : Bool) : Dispatched := fun call => do
  let [.str text] := call.arguments | throw .badRange
  pushKill { text, linewise, made := "t" }
  return none

/-- The command `t-type-at offset text`: inserts `text` at the byte offset
`offset`, an edit of the text that is no yank. -/
def typedAt : Dispatched := fun call => do
  let [.nat offset, .str text] := call.arguments | throw .badRange
  call.target.replaceExtents (← call.target.selection) #[⟨offset, offset⟩] text
  return none

/-- The command `t-write-noted text`: writes `text` to the clipboard and
notes it (`Clipboard.writeNoted`), standing in for another package's noted
write, such as evil's `"+`. -/
def writtenNoted : Dispatched := fun call => do
  let [.str text] := call.arguments | throw .badRange
  discard <| Clipboard.writeNoted text
  return none

/-- The command `t-elsewhere text`: writes `text` to the clipboard and notes
nothing, standing in for another program. -/
def writtenElsewhere : Dispatched := fun call => do
  let [.str text] := call.arguments | throw .badRange
  discard <| Clipboard.write text
  return none

/-- A driver of the test scheme over `fixture` (`editingDriver`), with
`C-k` bound to `kill-line`, `C-y` to `yank` and `M-y` to `yank-pop`, the
five commands under their names, `kill-region` and `kill-ring-save`
called with `report` when one is given, `t-over` (`over`),
`t-yank-popped` (`yankPopped`), `t-push` and `t-push-lines` (`pushed`),
`t-type-at` (`typedAt`), `t-write-noted` (`writtenNoted`) and
`t-elsewhere` (`writtenElsewhere`). -/
def killDriver (fixture : String) (report : Option InputScheme.Report := none) :
    Option TestDriver :=
  editingDriver fixture
    [("C-k", { command := KillRingApi.killLineName }), ("C-y", { command := KillRingApi.yankName }),
      ("M-y", { command := KillRingApi.yankPopName })]
    [(KillRingApi.killLineName, called KillCommands.killLine none),
      (KillRingApi.killRegionName, called KillCommands.killRegion report),
      (KillRingApi.killRingSaveName, called KillCommands.killRingSave report),
      (KillRingApi.yankName, called KillCommands.yank none),
      (KillRingApi.yankPopName, called KillCommands.yankPop none), ("t-over", over report),
      ("t-yank-popped", yankPopped), ("t-push", pushed false), ("t-push-lines", pushed true),
      ("t-type-at", typedAt), ("t-write-noted", writtenNoted), ("t-elsewhere", writtenElsewhere)]

/-- `driver` with `invocation` as its state's last command, as a job's
delivery, which sets none, leaves the one before it. -/
def lastCommandSet (driver : TestDriver) (invocation : Invocation) : TestDriver :=
  { driver with loop := { driver.loop with state := driver.loop.state.setLastCommand invocation } }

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

/-- Three lines killed one at a time, a move between each, so none
appends: the ring is `cc`, `bb`, `aa`, newest first, and the bar is at the
end of the text left, two empty lines. -/
def threeKills : String :=
  "C-k <ArrowDown> C-k <ArrowDown> C-k"

/-- `killDriver "|aa\nbb\ncc"` fed `threeKills` and then `keys`. -/
def afterThree (keys : String) : Option TestDriver :=
  keyed "|aa\nbb\ncc" s!"{threeKills} {keys}"

/-- The checks of `yank` and `yank-pop` (`KillRing.lean`). -/
def yankChecks : List Check :=
  [{  name :=
        "C-k in the middle of a line, then C-y, puts the killed text back at the bar with the bar after it, and pushes nothing"
      run :=
        pure <|
          (keyed "ab|cd\nef" "C-k C-y").any fun driver =>
            shownOf driver == "abcd|\nef" && entries driver == #[killed "cd"] },
    { name :=
        "C-k C-k at the start of a line, then C-y, puts the line and its line break back as one text"
      run :=
        pure <|
          (keyed "ab\n|cd\nef" "C-k C-k C-y").any fun driver =>
            shownOf driver == "ab\ncd\n|ef" && entries driver == #[killed "cd\n"] },
    { name :=
        "after three kills, C-y inserts the newest, M-y replaces it with the second, and a second M-y with the oldest, the bar after it"
      run :=
        pure <|
          (afterThree "C-y").any (fun driver => shownOf driver == "\n\ncc|") &&
            (afterThree "C-y M-y").any (fun driver => shownOf driver == "\n\nbb|") &&
            (afterThree "C-y M-y M-y").any fun driver =>
              shownOf driver == "\n\naa|" && texts driver == #["cc", "bb", "aa"] },
    { name :=
        "M-y at the oldest entry wraps to the newest: C-y and three M-y insert the newest again with yanking reading it, and a fourth M-y the second"
      run :=
        pure <|
          (afterThree "C-y M-y M-y M-y").any
              (fun driver => shownOf driver == "\n\ncc|" && driver.loop.state.kills.yank == 0) &&
            (afterThree "C-y M-y M-y M-y M-y").any fun driver =>
              shownOf driver == "\n\nbb|" && driver.loop.state.kills.yank == 1 },
    { name :=
        "M-y after a typed character gives up with previous command was not a yank, leaving the text, the ring and the last command as they were; so does M-y as the first key"
      run :=
        pure <|
          (keyed "ab|cd" "C-k x").any
              (fun before =>
                let after := keysFed before "M-y"
                shownOf after == shownOf before &&
                  after.loop.state.kills == before.loop.state.kills &&
                  after.loop.state.lastCommand == before.loop.state.lastCommand &&
                  echoOf after == some "yank-pop: previous command was not a yank") &&
            (keyed "ab|cd" "M-y").any fun driver =>
              shownOf driver == "ab|cd" && driver.loop.state.lastCommand == none &&
                echoOf driver == some "yank-pop: previous command was not a yank" },
    { name := "M-y after C-y and then a move gives up with previous command was not a yank"
      run :=
        pure <|
          (keyed "ab|cd" "C-k C-y <ArrowLeft> M-y").any fun driver =>
            shownOf driver == "abc|d" && driver.loop.state.kills.yank == 0 &&
              echoOf driver == some "yank-pop: previous command was not a yank" },
    { name :=
        "C-y on an empty ring gives up with kill ring is empty, leaving the text and the last command as they were"
      run :=
        pure <|
          (keyed "ab|cd" "C-y").any fun driver =>
            shownOf driver == "ab|cd" && driver.loop.state.lastCommand == none &&
              echoOf driver == some "yank: kill ring is empty" },
    { name := "C-y inserts a line-wise entry as its text at the bar, with the bar after it"
      run :=
        pure <|
          (killDriver "ab|cd").any fun driver =>
            let after := keysFed (ran driver "t-push-lines" [.str "gone\n"]) "C-y"
            shownOf after == "abgone\n|cd" },
    { name :=
        "C-y after C-y M-y M-y, with no kill since, inserts the entry yanking was left at; a C-k then resets it, so C-y inserts that kill"
      run :=
        pure <|
          (afterThree "C-y M-y M-y <ArrowLeft> C-y").any
              (fun driver => shownOf driver == "\n\naaa|a") &&
            (afterThree "C-y M-y M-y <Home> C-k C-y").any fun driver =>
              shownOf driver == "\n\naa|" && texts driver == #["aa", "cc", "bb", "aa"] &&
                driver.loop.state.kills.yank == 0 },
    { name := "C-k right after C-y pushes a new entry: a yank is no kill"
      run :=
        pure <|
          (keyed "ab|cd\nef" "C-k C-y C-k").any fun driver =>
            shownOf driver == "abcd|ef" && texts driver == #["\n", "cd"] },
    { name :=
        "each yank-pop is its own undo step: after a yank and two pops in one command, one C-z puts back the second entry and another the newest; after C-y M-y, one C-z puts back the newest"
      run :=
        pure <|
          (afterThree "").any
              (fun driver =>
                let popped := ran driver "t-yank-popped" [.nat 2]
                let once := keysFed popped "C-z"
                shownOf popped == "\n\naa|" && driverText once == some "\n\nbb" &&
                  driverText (keysFed once "C-z") == some "\n\ncc") &&
            (afterThree "C-y M-y C-z").any fun driver => driverText driver == some "\n\ncc" },
    { name :=
        "text typed after a yank-pop in the same insert session is an undo step of its own: after a yank, a pop and typed text in one command, one C-z takes back only the typed text, leaving the popped entry, and another puts back the newest"
      run :=
        pure <|
          (afterThree "").any fun driver =>
            let typed := ran driver "t-yank-popped" [.nat 1, .str "xy"]
            let once := keysFed typed "C-z"
            driverText typed == some "\n\nbbxy" && driverText once == some "\n\nbb" &&
              driverText (keysFed once "C-z") == some "\n\ncc" },
    { name :=
        "M-y after the text changed since the yank, with the yank still the last command as after a job's edit, gives up with the yanked text has changed since the yank and leaves the text as the edit did"
      run :=
        pure <|
          (keyed "ab|cd" "C-k C-y").any fun driver =>
            let edited :=
              lastCommandSet (ran driver "t-type-at" [.nat 0, .str "z"])
                { command := KillRingApi.yankName }
            let after := keysFed edited "M-y"
            driverText after == some "zabcd" &&
              echoOf after == some "yank-pop: the yanked text has changed since the yank" },
    { name := "C-y of an empty entry inserts nothing, and M-y then puts the next entry at the bar"
      run :=
        pure <|
          (keyed "ab|cd" "C-k").any fun driver =>
            let yanked := keysFed (ran driver "t-push" [.str ""]) "C-y"
            shownOf yanked == "ab|" && shownOf (keysFed yanked "M-y") == "abcd|" }]

/-- `driver` with its clipboard model `clipboard`, set without a request,
as another program would leave it. -/
def clipped (driver : TestDriver) (clipboard : ClipboardModel) : TestDriver :=
  { driver with model := { driver.model with clipboard } }

/-- The text `driver`'s clipboard model holds. -/
def heldOf (driver : TestDriver) : Option String :=
  driver.model.clipboard.held

/-- The clipboard note of `driver`'s state. -/
def noteOf (driver : TestDriver) : ClipboardNote :=
  driver.loop.state.clipboardNote

/-- `killDriver fixture` on the clipboard model `clipboard`, fed the keys
`keys` names. -/
def clipKeyed (fixture : String) (clipboard : ClipboardModel) (keys : String) : Option TestDriver :=
  (killDriver fixture).map fun driver => keysFed (clipped driver clipboard) keys

/-- `driver` with an interrupt key placed to arrive after `asks` asks of the
flag (`WatchModel.arrivesAfter`). -/
def interruptedAfter (driver : TestDriver) (asks : Nat) : TestDriver :=
  { driver with
    model := { driver.model with watch := { driver.model.watch with arrivesAfter := some asks } } }

/-- Whether every run of `keys` from `driver` with an interrupt placed after
each of 0 to 79 asks is `stopped` or `whole`, more than one is `stopped`, and
the last is `whole`. -/
def sweeps (driver : TestDriver) (keys : String) (stopped whole : TestDriver → Bool) : Bool :=
  let runs := (List.range 80).map fun asks => keysFed (interruptedAfter driver asks) keys
  runs.all (fun run => stopped run || whole run) && (runs.filter stopped).length > 1 &&
    (runs.getLast?.map whole).getD false

/-- A character-wise entry of `text`, labelled as taken in from the
clipboard. -/
def takenIn (text : String) : KillRing.Entry :=
  { text, made := KillCommands.taken }

/-- The checks of the kill commands' clipboard sync (`KillRing.lean`, "The
clipboard"). -/
def clipboardChecks : List Check :=
  [{  name :=
        "C-k leaves the clipboard model holding the killed text, and the clipboard note holding it too"
      run :=
        pure <|
          (keyed "ab|cd\nef" "C-k").any fun driver =>
            heldOf driver == some "cd" && noteOf driver == { held := some "cd" } },
    { name :=
        "C-k C-k leaves the clipboard model holding the whole appended entry, the line and its line break"
      run := pure <| (keyed "|ab\ncd" "C-k C-k").any fun driver => heldOf driver == some "ab\n" },
    { name :=
        "kill-ring-save and kill-region write the region's text; a backward kill-region appending to a kill writes the entry with the text added at its start"
      run :=
        pure <|
          ([KillRingApi.killRingSaveName, KillRingApi.killRegionName].all fun name =>
              (keyed "a|bcd" "S-<ArrowRight> S-<ArrowRight>").any fun driver =>
                heldOf (ran driver name) == some "bc") &&
            (keyed "ab|cd\nef" "C-k").any fun driver =>
              heldOf (ran driver "t-over" [.nat 2, .nat 0, .str KillRingApi.killRegionName]) ==
                some "abcd" },
    { name :=
        "a C-k at the end of the text and a kill-region with no region give up and leave the clipboard holding what it held"
      run :=
        pure <|
          (clipKeyed "a|b" { held := some "before" } "<ArrowRight> C-k").any
              (fun driver => heldOf driver == some "before" && noteOf driver == {}) &&
            (clipKeyed "ab|cd" { held := some "before" } "").any fun driver =>
              heldOf (ran driver KillRingApi.killRegionName) == some "before" },
    { name :=
        "C-y after another program wrote the clipboard inserts its text, takes it in as the newest entry, character-wise and labelled kill-ring.clipboard, and notes it held"
      run :=
        pure <|
          (killDriver "x|").any fun driver =>
            let after := keysFed (ran driver "t-elsewhere" [.str "copied"]) "C-y"
            shownOf after == "xcopied|" && entries after == #[takenIn "copied"] &&
              noteOf after == { held := some "copied" } },
    { name := "a second C-y of the same foreign text inserts it again and takes nothing in"
      run :=
        pure <|
          (killDriver "x|").any fun driver =>
            let after := keysFed (ran driver "t-elsewhere" [.str "copied"]) "C-y z C-y"
            shownOf after == "xcopiedzcopied|" && entries after == #[takenIn "copied"] },
    { name :=
        "C-y with the editor's own text on the clipboard takes nothing in: after a C-k, and after another package's noted write, whoever wrote it last"
      run :=
        pure <|
          (keyed "ab|cd" "C-k C-y").any
              (fun driver => shownOf driver == "abcd|" && entries driver == #[killed "cd"]) &&
            (killDriver "ab|cd").any fun driver =>
              let noted :=
                ran (keysFed (ran driver "t-write-noted" [.str "noted"]) "C-k") "t-write-noted"
                  [.str "noted"]
              let after := keysFed noted "C-y"
              heldOf noted == some "noted" && shownOf after == "abcd|" &&
                entries after == #[killed "cd"] },
    { name :=
        "M-y reads no clipboard: with a foreign text set on the clipboard after C-y, M-y replaces the yank with the older entry and takes nothing in"
      run :=
        pure <|
          (keyed "|aa\nbb" "C-k <ArrowDown> C-k C-y").any fun driver =>
            let after := keysFed (clipped driver { held := some "foreign" }) "M-y"
            shownOf driver == "\nbb|" && shownOf after == "\naa|" && texts after == #["bb", "aa"] &&
              heldOf after == some "foreign" },
    { name :=
        "a foreign text on the clipboard is taken in by C-y even when another package pushed an entry after it was copied, with no clipboard write, as evil's d d does: C-y inserts the foreign text and M-y then reaches the pushed entry"
      run :=
        pure <|
          (clipKeyed "x|" { held := some "URL" } "").any fun driver =>
            let pushed := ran driver "t-push" [.str "line"]
            let yanked := keysFed pushed "C-y"
            let popped := keysFed yanked "M-y"
            shownOf yanked == "xURL|" && texts yanked == #["URL", "line"] &&
              shownOf popped == "xline|" },
    { name := "C-y with the empty text on the clipboard takes nothing in"
      run :=
        pure <|
          (keyed "ab|cd" "C-k").any fun driver =>
            let after := keysFed (clipped driver { held := some "" }) "C-y"
            shownOf after == "abcd|" && entries after == #[killed "cd"] },
    { name :=
        "with a clipboard that is not available, C-k deletes and pushes the text and says the clipboard could not be reached, and C-y then puts it back from the ring and says nothing: the refusal is said once"
      run :=
        pure <|
          !KillCommands.clipboardUnreachable.isEmpty &&
            (clipKeyed "ab|cd\nef" { available := false } "C-k").any fun killed' =>
              let yanked := keysFed killed' "C-y"
              shownOf killed' == "ab|\nef" && entries killed' == #[killed "cd"] &&
                echoOf killed' == some KillCommands.clipboardUnreachable &&
                noteOf killed' == { refused := true } &&
                shownOf yanked == "abcd|\nef" &&
                entries yanked == #[killed "cd"] &&
                echoOf yanked == some "" },
    { name :=
        "with a clipboard that is not available and a note not yet refused, C-y puts the entry back from the ring and says the clipboard could not be reached, noting the refusal, and a second C-y says nothing"
      run :=
        pure <|
          (clipKeyed "ab|cd" { available := false } "").any fun driver =>
            let yanked := keysFed (ran driver "t-push" [.str "k"]) "C-y"
            let again := keysFed yanked "C-y"
            shownOf yanked == "abk|cd" && echoOf yanked == some KillCommands.clipboardUnreachable &&
              noteOf yanked == { refused := true } &&
              shownOf again == "abkk|cd" &&
              echoOf again == some "" &&
              noteOf again == { refused := true } },
    { name :=
        "once the clipboard answers a kill's write the refusal is no longer noted, and the next refused kill says it again"
      run :=
        pure <|
          (clipKeyed "ab|cd\nef" { available := false } "C-k C-y").any fun driver =>
            let answered := keysFed (clipped driver {}) "C-k"
            let refused := keysFed (clipped answered { available := false }) "<ArrowDown> C-k"
            heldOf answered == some "\n" && noteOf answered == { held := some "\n" } &&
              echoOf refused == some KillCommands.clipboardUnreachable &&
              noteOf refused == { held := some "\n", refused := true } },
    { name :=
        "C-y with no clipboard on an empty ring gives up with kill ring is empty, and the clipboard note is as it was"
      run :=
        pure <|
          (clipKeyed "ab|cd" { available := false } "C-y").any fun driver =>
            shownOf driver == "ab|cd" && echoOf driver == some "yank: kill ring is empty" &&
              noteOf driver == {} },
    { name :=
        "a C-k stopped by the interrupt before any one of its requests leaves the text, the ring, the note and the clipboard as they were; one that wrote the clipboard ran to its end; and a stopped second C-k of C-k C-k leaves the clipboard holding the first kill, never a partial append"
      run :=
        pure <|
          (killDriver "ab|cd\nef").any
              (fun driver =>
                sweeps (clipped driver { held := some "before" }) "C-k"
                  (fun run =>
                    shownOf run == "ab|cd\nef" && entries run == #[] && noteOf run == {} &&
                      heldOf run == some "before" &&
                      echoOf run == some "kill-line: interrupted")
                  fun run => heldOf run == some "cd" && shownOf run == "ab|\nef") &&
            (keyed "|ab\ncd" "C-k").any fun driver =>
              sweeps driver "C-k"
                (fun run =>
                  shownOf run == "|\ncd" && entries run == #[killed "ab"] &&
                    heldOf run == some "ab")
                fun run => heldOf run == some "ab\n" && entries run == #[killed "ab\n"] },
    { name :=
        "a C-y of a foreign text stopped by the interrupt leaves the text, the ring and the note as they were; one that ran to its end took it in"
      run :=
        pure <|
          (killDriver "x|").any fun driver =>
            sweeps (clipped driver { held := some "copied" }) "C-y"
              (fun run => shownOf run == "x|" && entries run == #[] && noteOf run == {}) fun run =>
              shownOf run == "xcopied|" && entries run == #[takenIn "copied"] &&
                noteOf run == { held := some "copied" } }]

end KillRingTest
