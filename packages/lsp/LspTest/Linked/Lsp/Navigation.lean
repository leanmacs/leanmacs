import Editor.Test.Linked.Host
import Editor.Test.Linked.Keys
import FilesApi
import Lsp.Diagnostics.Listed
import Lsp.Diagnostics.Motions
import LspApiTest.Fake
import LspTest.Check
import LspTest.Linked.Support.Stage

/-!
# Linked tests: getting to diagnostics

The motions to a diagnostic and the `*diagnostics*` list
(`Lsp/Diagnostics/Motions.lean`, `Lsp/Diagnostics/Listed.lean`), through
the headless host stepped on the check's thread over `lsp-api`'s fake, on
the stage of `LspTest/Linked/Support/Stage.lean`, under the script
`navigation`: `shownFile`'s diagnostics start at 4 (an error, row 0), 26
(a warning, row 2), 37 (an information, row 3) and 48 (an error, row 4),
reported out of order. Each check runs the commands on the ex line or by
name and reads `test-where`, `test-text` and the echo area. The stage runs
the test scheme, which has no evil, so a motion is run from the store by
the stage's `test-move`, which stands in for evil's move command; that
`lsp` binds `] d` and the rest as motion keys is pinned by
`LspTest.setupChecks`, and what evil makes of such a key by
`EvilTest.evilContributedChecks`. RET is the test scheme's `activate`.

- **AC1**: `diagnostic-next` moves to the next diagnostic's start and
  records a jump, and with a count of 2 two diagnostics on.
- **AC2**: on the last diagnostic it wraps to the first.
- **AC3**: a wrap says `diagnostics hit BOTTOM, continuing at TOP`, and
  `diagnostic-previous`'s `TOP, continuing at BOTTOM`.
- **AC4**: `diagnostic-next-error` passes a warning and an information.
- **None**: with no report the move says so and moves nothing.
- **A line break**: under a cell cursor's rule (`test-move-normal`, as
  evil's normal state rests), a diagnostic that starts on the line break of
  a row with content is landed on the cell before it, and the next press
  goes on to the next diagnostic, or wraps when it is the only one, rather
  than finding the same stop again.
- **AC5**: `:diagnostics` from a buffer with no workspace lists every
  buffer with a report, grouped by file and ordered by line, whole paths
  in the headers, and not a buffer with no session; from a buffer of a
  workspace, that workspace's buffers alone, the headers relative to its
  root.
- **AC6**: RET on an entry shows its file at its line and column, recording
  a jump in the window it is shown in. RET on a header says there is no
  diagnostic on that line and moves nothing; `diagnostics-visit` run from
  another buffer says that buffer is not the diagnostics buffer; with no
  files implementation, RET on an entry says so.
- **AC7**: a late publish regenerates the open list, the focus kept, and so
  does a buffer leaving its session, whose group goes.

None is of the wiring set: the root runs them in a plain group.
-/

namespace LspTest.Linked

open Editor
open Editor.Test
open Editor.Test.Linked
open LspApi
open LspApiTest

/-- Moves by the motion `name` with `test-move`, or `test-move-normal` when
`normal`, with `count` when it is given, and settles. -/
def movedBy (session : Session) (name : String) (count : Option Nat := none)
    (normal : Bool := false) : IO Bool :=
  let mover := if normal then moveNormalName else moveName
  exSettled session s!"{mover} {name}{(count.map (s!" {·}")).getD ""}"

/-- The script whose open of `shownFile` publishes an error starting on the
line break of row 0 (byte 10), and with `more` a warning on row 2 (26..27)
too. -/
def onLineBreak (more : Bool) : Fake.Script :=
  quiet
    (#[diagnosticOn 0 10 10 .error "expected token"] ++
      if more then #[diagnosticOn 2 4 5 .warning "unused c"] else #[])

/-- The echo area's text after `test-where`. -/
def whereSaid (session : Session) : IO String := do
  session.ask [.run whereName]
  session.echo

/-- The jump list `test-where` said in `said`, its entries joined by `, `. -/
def jumpsIn (said : String) : String :=
  let list := ((said.splitOn "jumps [")[1]?).getD ""
  (list.dropEnd 2).toString

/-- Whether the jump list `after` said is the one `before` said with
`entry` recorded last. -/
def gained (before after entry : String) : Bool :=
  let was := jumpsIn before
  jumpsIn after == if was.isEmpty then entry else s!"{was}, {entry}"

/-- The echo area's text after `test-text`. -/
def textSaid (session : Session) : IO String := do
  session.ask [.run textName]
  session.echo

/-- The lines of the list of `navigation`'s `shownFile` and `otherFile`
with no workspace: whole paths, `Other.lean` first. -/
def listedLines : List String :=
  ["/work/example/Other.lean · 1 diagnostic", "  error       1:5 bad y", "",
    "/work/example/Shown.lean · 4 diagnostics", "  error       1:5 bad a",
    "  warning     3:5 unused c", "  information 4:5 d is 4", "  error       5:5 bad e"]

/-- What `test-text` says of `lines`, quoted as the echo area is read. -/
def textOf (lines : List String) : String :=
  s!"text: {" | ".intercalate lines}".quote

/-- The offset of the start of the list's row `row` of `listedLines`. -/
def listedRow (row : Nat) : Nat :=
  (listedLines.take row).foldl (fun at_ line => at_ + line.utf8ByteSize + 1) 0

/-- Opens `shownFile`, `otherFile` and `looseFile`, which has no session, in
turn, and runs `:diagnostics` from `looseFile`. -/
def listAll (session : Session) : IO Bool := do
  openShown session
  opened session otherFile
  opened session looseFile
  exSettled session Lsp.Diagnostics.Listed.exName

/-- The checks of getting to diagnostics through the stepped host, over
`packages`, the packages the root hands in (`Lsp.packages`). -/
def diagnosticsNavigationChecks (context : HostContext) (packages : Array Package) : List Check :=
  [{  name := "AC1: diagnostic-next moves to the next diagnostic's start and records a jump"
      run :=
        withSessions context packages navigation fun session _ _ => do
          openShown session
          unless ← goto session 4 do
            return false
          let before ← whereSaid session
          unless ← movedBy session Lsp.Diagnostics.Motions.nextName do
            return false
          let echo ← session.echo
          let at_ ← whereSaid session
          saw
              (says at_ "where: Shown.lean 26;" && gained before at_ "Shown.lean:4" &&
                echo == "\"warning: unused c\"")
              s!"{before}; {at_}; {echo}" },
    { name := "AC1: a count of 2 moves two diagnostics on"
      run :=
        withSessions context packages navigation fun session _ _ => do
          openShown session
          unless ← goto session 4 do
            return false
          unless ← movedBy session Lsp.Diagnostics.Motions.nextName (some 2) do
            return false
          let at_ ← whereSaid session
          saw (says at_ "where: Shown.lean 37;") at_ },
    { name := "AC2: diagnostic-next on the last diagnostic wraps to the first"
      run :=
        withSessions context packages navigation fun session _ _ => do
          openShown session
          unless ← goto session 48 do
            return false
          unless ← movedBy session Lsp.Diagnostics.Motions.nextName do
            return false
          let at_ ← whereSaid session
          saw (says at_ "where: Shown.lean 4;") at_ },
    { name :=
        "AC3: a wrapping diagnostic-next says diagnostics hit BOTTOM, continuing at TOP, and a wrapping diagnostic-previous TOP, continuing at BOTTOM"
      run :=
        withSessions context packages navigation fun session _ _ => do
          openShown session
          unless ← goto session 48 do
            return false
          unless ← movedBy session Lsp.Diagnostics.Motions.nextName do
            return false
          let bottom ← session.echo
          unless ← movedBy session Lsp.Diagnostics.Motions.previousName do
            return false
          let top ← session.echo
          let at_ ← whereSaid session
          saw
              (bottom == "\"diagnostics hit BOTTOM, continuing at TOP\"" &&
                top == "\"diagnostics hit TOP, continuing at BOTTOM\"" &&
                says at_ "where: Shown.lean 48;")
              s!"{bottom}; {top}; {at_}" },
    { name := "AC4: diagnostic-next-error passes the warning and the information to the next error"
      run :=
        withSessions context packages navigation fun session _ _ => do
          openShown session
          unless ← goto session 4 do
            return false
          let before ← whereSaid session
          unless ← movedBy session Lsp.Diagnostics.Motions.nextErrorName do
            return false
          let at_ ← whereSaid session
          saw (says at_ "where: Shown.lean 48;" && gained before at_ "Shown.lean:4")
              s!"{before}; {at_}" },
    { name := "with no report, diagnostic-next says there are no diagnostics and moves nothing"
      run :=
        withSessions context packages navigation fun session _ _ => do
          openShown session
          opened session looseFile
          let before ← whereSaid session
          unless ← movedBy session Lsp.Diagnostics.Motions.nextName do
            return false
          let echo ← session.echo
          let at_ ← whereSaid session
          saw (echo == "\"diagnostic-next: no diagnostics\"" && at_ == before)
              s!"{echo}; {before}; {at_}" },
    { name :=
        "under a cell cursor's rule, diagnostic-next lands a diagnostic on a line break on the cell before it, the next press goes on to the next diagnostic, and diagnostic-previous comes back to that cell"
      run :=
        withSessions context packages (onLineBreak true) fun session _ _ => do
          openShown session
          unless ← goto session 0 do
            return false
          unless ← movedBy session Lsp.Diagnostics.Motions.nextName (normal := true) do
            return false
          let first ← whereSaid session
          unless ← movedBy session Lsp.Diagnostics.Motions.nextName (normal := true) do
            return false
          let second ← whereSaid session
          unless ← movedBy session Lsp.Diagnostics.Motions.previousName (normal := true) do
            return false
          let back ← whereSaid session
          saw
              (says first "where: Shown.lean 9;" && says second "where: Shown.lean 26;" &&
                says back "where: Shown.lean 9;")
              s!"{first}; {second}; {back}" },
    { name :=
        "under a cell cursor's rule, a second diagnostic-next from the cell an only diagnostic on a line break was landed on wraps to it and says so"
      run :=
        withSessions context packages (onLineBreak false) fun session _ _ => do
          openShown session
          unless ← goto session 0 do
            return false
          unless ← movedBy session Lsp.Diagnostics.Motions.nextName (normal := true) do
            return false
          let first ← whereSaid session
          unless ← movedBy session Lsp.Diagnostics.Motions.nextName (normal := true) do
            return false
          let echo ← session.echo
          let second ← whereSaid session
          saw
              (says first "where: Shown.lean 9;" && says second "where: Shown.lean 9;" &&
                echo == "\"diagnostics hit BOTTOM, continuing at TOP\"")
              s!"{first}; {echo}; {second}" },
    { name :=
        "AC5: :diagnostics lists both files' diagnostics, grouped by file and ordered by line, and not a buffer with no session"
      run :=
        withSessions context packages navigation fun session _ _ => do
          unless ← listAll session do
            return false
          let text ← textSaid session
          let at_ ← whereSaid session
          saw (text == textOf listedLines && says at_ "where: *diagnostics* 0;")
              s!"{text}; {at_}" },
    { name :=
        "AC5: :diagnostics from a buffer of a workspace lists that workspace's buffers alone, the headers relative to its root"
      run :=
        withSessions context packages navigation (extra := #[tomlPackage]) fun session _ _ => do
          openShown session
          unless ← exSettled session s!"{workspaceName} {root}" do
            return false
          opened session otherFile
          unless ← exSettled session s!"{workspaceName} {root}" do
            return false
          opened session notesFile
          -- From `notes.toml`, in no workspace: every buffer with a report,
          -- so it has one.
          unless ← exSettled session Lsp.Diagnostics.Listed.exName do
            return false
          let everything ← textSaid session
          opened session shownFile
          unless ← exSettled session Lsp.Diagnostics.Listed.exName do
            return false
          let inWorkspace ← textSaid session
          saw
              (says everything
                  "/work/toml/notes.toml · 1 diagnostic |   error       1:1 bad a key" &&
                inWorkspace ==
                  textOf
                    ["Other.lean · 1 diagnostic", "  error       1:5 bad y", "",
                      "Shown.lean · 4 diagnostics", "  error       1:5 bad a",
                      "  warning     3:5 unused c", "  information 4:5 d is 4",
                      "  error       5:5 bad e"])
              s!"{everything}; {inWorkspace}" },
    { name := "AC6: RET on an entry shows its file at its line and column"
      run :=
        withSessions context packages navigation fun session _ _ => do
          unless ← listAll session do
            return false
          -- The entry `error 5:5` is the list's row 7.
          unless ← goto session (listedRow 7) do
            return false
          session.pressKeys acceptKeys
          settled session
          let at_ ← whereSaid session
          -- The visit is shown in the window of `Loose.lean`, which it
          -- leaves from its start, recorded last.
          saw (says at_ "where: Shown.lean 48;" && (jumpsIn at_).endsWith "Loose.lean:0") at_ },
    { name :=
        "AC6: RET on a header row says there is no diagnostic on that line, and the focus and the cursor stay in *diagnostics*"
      run :=
        withSessions context packages navigation fun session _ _ => do
          unless ← listAll session do
            return false
          -- Row 3 is the header of `Shown.lean`'s group.
          unless ← goto session (listedRow 3) do
            return false
          let before ← whereSaid session
          session.pressKeys acceptKeys
          settled session
          let echo ← session.echo
          let at_ ← whereSaid session
          saw
              (echo == "\"diagnostics-visit: no diagnostic on this line\"" &&
                says at_ s!"where: *diagnostics* {listedRow 3};" &&
                at_ == before)
              s!"{echo}; {before}; {at_}" },
    { name :=
        "AC6: diagnostics-visit run from a buffer that is not the list, with the list open, says so, and moves nothing"
      run :=
        withSessions context packages navigation fun session _ _ => do
          unless ← listAll session do
            return false
          -- RET on the entry `error 5:5`, row 7, focuses `Shown.lean`.
          unless ← goto session (listedRow 7) do
            return false
          session.pressKeys acceptKeys
          settled session
          let before ← whereSaid session
          session.ask [.run Lsp.Diagnostics.Listed.visitName]
          settled session
          let echo ← session.echo
          let at_ ← whereSaid session
          saw
              (echo == "\"diagnostics-visit: Shown.lean is not the diagnostics buffer\"" &&
                says before "where: Shown.lean 48;" &&
                at_ == before)
              s!"{echo}; {before}; {at_}" },
    { name :=
        "AC6: with no files implementation, RET on an entry says so, and the focus stays in *diagnostics*"
      run :=
        withSessions context packages navigation (filesApi := false) fun session _ _ => do
          unless ← listAll session do
            return false
          unless ← goto session (listedRow 7) do
            return false
          session.pressKeys acceptKeys
          settled session
          let echo ← session.echo
          let at_ ← whereSaid session
          saw
              (echo == (FilesApi.noImplementation Lsp.Diagnostics.Listed.visitName).quote &&
                says at_ "where: *diagnostics* ")
              s!"{echo}; {at_}" },
    { name := "AC7: a late publish regenerates the open *diagnostics* buffer"
      run :=
        withSessions context packages navigation fun session fake _ => do
          unless ← listAll session do
            return false
          fake.serverSends 1
              [.publish otherFile (some 1)
                  #[diagnosticOn 0 4 5 .information "y is 2", diagnosticOn 0 0 3 .warning "def"]]
          settled session
          let text ← textSaid session
          let at_ ← whereSaid session
          saw
              (text ==
                  textOf
                    ["/work/example/Other.lean · 2 diagnostics", "  warning     1:1 def",
                      "  information 1:5 y is 2", "", "/work/example/Shown.lean · 4 diagnostics",
                      "  error       1:5 bad a", "  warning     3:5 unused c",
                      "  information 4:5 d is 4", "  error       5:5 bad e"] &&
                says at_ "where: *diagnostics* ")
              s!"{text}; {at_}" },
    { name :=
        "AC7: a buffer that leaves its session regenerates the open *diagnostics* buffer, its group gone"
      run :=
        withSessions context packages navigation fun session _ _ => do
          unless ← listAll session do
            return false
          -- RET on `Other.lean`'s entry, row 1, shows it, focused, in the
          -- other window; it then leaves its session.
          unless ← goto session (listedRow 1) do
            return false
          session.pressKeys acceptKeys
          settled session
          let visited ← whereSaid session
          session.ask [.run noLanguageName]
          settled session
          unless ← exSettled session s!"{textName} {Lsp.Diagnostics.Listed.bufferName}" do
            return false
          let text ← session.echo
          saw (says visited "where: Other.lean " && text == textOf (listedLines.drop 3))
              s!"{visited}; {text}" }]

end LspTest.Linked
