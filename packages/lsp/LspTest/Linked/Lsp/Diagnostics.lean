import Editor.Test.Linked.Host
import Editor.Test.Linked.Keys
import Lsp.Diagnostics.Shown
import LspApiTest.Fake
import LspTest.Check
import LspTest.Linked.Support.Stage

/-!
# Linked tests: the diagnostics shown

The diagnostics a session receives, shown where they are
(`Lsp/Diagnostics/Shown.lean`, `Lsp/Float.lean`, and the layer
`Lsp/Session.lean` sets), through the headless host stepped on the
check's thread over `lsp-api`'s fake, on the stage of
`LspTest/Linked/Support/Stage.lean`. Each check sizes the frame, opens
`shownFile`, whose rows are eleven bytes each, settles, and reads what the
host prints of the scene: the focused view's decorations, its gutter
marks, its status line and the echo area.

- **AC1**: an error's range is drawn in `diagnostic-error` and a warning's
  in `diagnostic-warning`.
- **AC2**: a row of an error, a warning and a hint carries one mark, `E`.
- **AC3**: a diagnostic's mark wins its row over version control's.
- **AC4**: a move into a diagnostic echoes its severity and first line; a
  message of the move's own command is kept, and the diagnostic shown after
  the next move.
- **AC5**: a four-line message echoes `(+3 lines)`.
- **AC6**: `diagnostic-show` over two overlapping diagnostics floats both in
  full, beside the cursor.
- **AC7**: a move closes the float, as an edit and `quit` do.
- **AC9**: an `#eval`'s information is drawn in `diagnostic-info` and
  marked `i`.
- **AC10**: an edit above a diagnostic carries its underline and mark until
  the next publish replaces them.
- **AC11**: the mode line counts errors, warnings and information.
- **AC12**: the mode line says `checking`, `checked` and `stopped`.
- **Leaving**: a buffer that leaves its session loses its underlines and
  its gutter marks.

None is of the wiring set: the root runs them in a plain group.
-/

namespace LspTest.Linked

open Editor
open Editor.Test
open Editor.Test.Linked
open LspApi
open LspApiTest

/-- The frame's width and height the checks size it to. -/
def shownFrame : Nat × Nat :=
  (1200, 900)

/-- Sizes the frame (`shownFrame`), reloads, opens `shownFile` and settles. -/
def openShown (session : Session) : IO Unit := do
  session.resize shownFrame.1 shownFrame.2
  session.ask [.reload]
  opened session shownFile

/-- The line of `lines` that starts with `head`, if there is one. -/
def lineOf (lines : Array String) (head : String) : String :=
  (lines.find? (·.startsWith head)).getD s!"(no {head}line)"

/-- What the scene prints of view 0: its decorations line, its marks line and
its status line, each `(no …)` when it has none. -/
def focusedLines (session : Session) : IO (String × String × String) := do
  let lines ← session.sceneLines
  return (lineOf lines "decorations 0: ", lineOf lines "marks 0: ", lineOf lines "status 0 ")

/-- Moves the focused window's cursor to `offset` with `test-goto`, and
settles. -/
def goto (session : Session) (offset : Nat) : IO Bool := do
  unless ← exStepped session s!"{gotoName} {offset}" do
    return false
  settled session
  return true

/-- Runs `line` on the ex line and settles. -/
def exSettled (session : Session) (line : String) : IO Bool := do
  unless ← exStepped session line do
    return false
  settled session
  return true

/-- The view lines of the scene. -/
def viewLines (session : Session) : IO (Array String) := do
  return (← session.sceneLines).filter (·.startsWith "view ")

/-- The echo area's text after `test-float-probe`. -/
def floatProbe (session : Session) : IO String := do
  session.ask [.run floatProbeName]
  session.echo

/-- The text the float of `severityItems`' error and its overlapping
warning holds: the error first, every line of each. -/
def overlapText : String :=
  "error\ntype mismatch\n\nwarning\nw one\nw two\nw three\nw four"

/-- The checks of the diagnostics shown through the stepped host, over
`packages`, the packages the root hands in (`Lsp.packages`). -/
def diagnosticsShownChecks (context : HostContext) (packages : Array Package) : List Check :=
  [{  name :=
        "AC1: an error's range is decorated diagnostic-error and a warning's diagnostic-warning"
      run :=
        withSessions context packages severities fun session _ _ => do
          openShown session
          let (decorations, _, _) ← focusedLines session
          saw
              (says decorations "diagnostic-error 15..20" &&
                says decorations "diagnostic-warning 11..17" &&
                says decorations "diagnostic-warning 37..38")
              decorations },
    { name :=
        "AC2: a row of an error, a warning and a hint carries one mark, E in diagnostic-mark.error"
      run :=
        withSessions context packages severities fun session _ _ => do
          openShown session
          let (_, marks, _) ← focusedLines session
          saw
              (marks ==
                "marks 0: E diagnostic-mark.error 11..20 W diagnostic-mark.warning 37..38 i diagnostic-mark.info 48..49")
              marks },
    { name :=
        "AC3: a diagnostic's mark wins its row over version control's, which keeps the rows on either side"
      run :=
        withSessions context packages (quiet #[diagnosticOn 2 4 5 .error "bad c"])
          fun session _ _ => do
          openShown session
          unless ← exSettled session s!"{vcMarkName} 11 55" do
            return false
          let (_, marks, _) ← focusedLines session
          saw
              (marks ==
                "marks 0: E diagnostic-mark.error 26..27 ~ diff.changed 11..22 ~ diff.changed 33..55")
              marks },
    { name :=
        "AC4: a move into a diagnostic echoes its severity and first line; a message of the move's own is kept, and the diagnostic echoed after the next move"
      run :=
        withSessions context packages severities fun session _ _ => do
          openShown session
          unless ← goto session 18 do
            return false
          let moved ← session.echo
          unless ← exSettled session s!"{gotoSayName} 2 elsewhere" do
            return false
          unless ← exSettled session s!"{gotoSayName} 16 said here" do
            return false
          let said ← session.echo
          unless ← goto session 17 do
            return false
          let after ← session.echo
          unless ← goto session 1 do
            return false
          let left ← session.echo
          saw
              (moved == "\"error: type mismatch\"" && said == "\"said here\"" &&
                after == "\"error: type mismatch\"" &&
                left == "\"\"")
              s!"moved {moved}; said {said}; after {after}; left {left}" },
    { name := "AC5: a four-line message echoes its first line and (+3 lines)"
      run :=
        withSessions context packages severities fun session _ _ => do
          openShown session
          unless ← goto session 12 do
            return false
          let echo ← session.echo
          saw (echo == "\"warning: w one (+3 lines)\"") echo },
    { name :=
        "AC6: diagnostic-show over two overlapping diagnostics floats both in full beside the cursor"
      run :=
        withSessions context packages severities fun session _ _ => do
          openShown session
          unless ← goto session 16 do
            return false
          session.ask [.run Lsp.Diagnostics.Shown.showName]
          let views ← viewLines session
          let probed ← floatProbe session
          -- The fake display's cells are 8 across and 16 down, and the view
          -- is padded 8 with a gutter of 12: the cursor's column 5 of row 1
          -- is drawn from x 60, and its row ends at y 40, where the float
          -- starts, 60 percent of the frame across.
          saw
              (views.size == 2 && says (views[1]?.getD "") overlapText.quote &&
                (views[1]?.getD "").startsWith "view 2 60,40 720x" &&
                says probed "buffer yes; minors [lsp-float]; kept yes; at 0 16; beside yes")
              s!"views {views}; probe {probed}" },
    { name :=
        "AC7: a move closes the float, its buffer and its mode; so do an edit and the quit role's key"
      run :=
        withSessions context packages severities fun session _ _ => do
          openShown session
          let showAt (offset : Nat) : IO Bool := do
            unless ← goto session offset do
              return false
            session.ask [.run Lsp.Diagnostics.Shown.showName]
            return (← viewLines session).size == 2
          unless ← showAt 16 do
            return false
          unless ← goto session 1 do
            return false
          let moved ← viewLines session
          let movedProbe ← floatProbe session
          unless ← showAt 16 do
            return false
          unless ← exSettled session s!"{insertName} 0 0 x" do
            return false
          let edited ← viewLines session
          unless ← showAt 17 do
            return false
          session.pressKeys (keysOf "C-q")
          settled session
          let quit ← viewLines session
          let quitProbe ← floatProbe session
          saw
              (moved.size == 1 && edited.size == 1 && quit.size == 1 &&
                says movedProbe "buffer no; minors []; kept no; at -" &&
                says quitProbe "buffer no; minors []; kept no; at -")
              s!"moved {moved}; probe {movedProbe}; edited {edited}; quit {quit}; probe {quitProbe}" },
    { name := "AC9: an #eval's information is decorated diagnostic-info and its row marked i"
      run :=
        withSessions context packages evalShape fun session _ _ => do
          openShown session
          let (decorations, marks, _) ← focusedLines session
          saw
              (says decorations "diagnostic-info 55..60" &&
                marks == "marks 0: i diagnostic-mark.info 55..60")
              s!"{decorations}; {marks}" },
    { name :=
        "AC10: an edit above a diagnostic carries its underline and mark until the next publish replaces them"
      run :=
        withSessions context packages (quiet #[diagnosticOn 2 4 5 .error "bad c"])
          fun session fake _ => do
          openShown session
          let (before, beforeMarks, _) ← focusedLines session
          unless ← exSettled session s!"{insertName} 0 0 abc" do
            return false
          let (carried, carriedMarks, _) ← focusedLines session
          fake.serverSends 1 [.publish shownFile (some 2) #[diagnosticOn 0 0 3 .warning "first"]]
          settled session
          let (replaced, replacedMarks, _) ← focusedLines session
          saw
              (says before "diagnostic-error 26..27" &&
                beforeMarks == "marks 0: E diagnostic-mark.error 26..27" &&
                says carried "diagnostic-error 29..30" &&
                carriedMarks == "marks 0: E diagnostic-mark.error 29..30" &&
                says replaced "diagnostic-warning 0..3" &&
                !says replaced "diagnostic-error" &&
                replacedMarks == "marks 0: W diagnostic-mark.warning 0..3")
              s!"{before}; {beforeMarks}; {carried}; {carriedMarks}; {replaced}; {replacedMarks}" },
    { name := "AC11: the mode line counts errors, warnings and information, and not hints"
      run :=
        withSessions context packages severities fun session _ _ => do
          openShown session
          let (_, _, status) ← focusedLines session
          saw
              (says status "diagnostic-mark.error \"E 1\"" &&
                says status "diagnostic-mark.warning \"W 2\"" &&
                says status "diagnostic-mark.info \"i 1\"")
              status },
    { name :=
        "AC12: the mode line says checking while a check runs, checked once it has, and stopped after the server ended"
      run :=
        withSessions context packages unchecked fun session fake _ => do
          openShown session
          let (_, _, checking) ← focusedLines session
          fake.serverSends 1 [.state .checked]
          settled session
          let (_, _, checked) ← focusedLines session
          crash session fake 1
          crash session fake 2
          crash session fake 3
          let (_, _, stopped) ← focusedLines session
          saw
              (says checking "mode-line.secondary \"lean checking\"" &&
                says checked "mode-line.secondary \"lean checked\"" &&
                says stopped "mode-line.secondary \"lean stopped\"" &&
                !says stopped "exited")
              s!"{checking}; {checked}; {stopped}" },
    { name :=
        "a buffer that leaves its session, its language taken away, loses its diagnostics' underlines and gutter marks"
      run :=
        withSessions context packages severities fun session _ _ => do
          openShown session
          let (before, beforeMarks, _) ← focusedLines session
          session.ask [.run noLanguageName]
          settled session
          let (after, afterMarks, _) ← focusedLines session
          let probed ← probe session
          saw
              (says before "diagnostic-error" && beforeMarks != "(no marks 0: line)" &&
                !says after "diagnostic-" &&
                afterMarks == "(no marks 0: line)" &&
                says probed "probe: session -; diagnostics -;")
              s!"{before}; {beforeMarks}; {after}; {afterMarks}; {probed}" }]

end LspTest.Linked
