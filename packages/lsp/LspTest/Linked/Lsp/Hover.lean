import Editor.Test.Linked.Host
import Editor.Test.Linked.Keys
import Lsp.Hover
import LspApiTest.Fake
import LspTest.Check
import LspTest.Linked.Support.Scene
import LspTest.Linked.Support.Stage
import LspTest.Support.Hover

/-!
# Linked tests: the type under the cursor

The hover `K` asks (`lsp-hover`, `Lsp/Session.lean`; `Lsp/Hover.lean`,
`Lsp/Hover/Shown.lean`), through the headless host stepped on the check's
thread over `lsp-api`'s fake answering as `hovering` does, on the stage of
`LspTest/Linked/Support/Stage.lean`, under the test scheme, where a state's
binding holds everywhere, so a check presses `K` itself. Each check sizes
the frame, opens `shownFile` (`openShown`) and reads what the host prints
of the scene with the helpers of `LspTest/Linked/Support/Scene.lean`.

- **AC1**: `K` on a name floats the server's hover beside the cursor, its
  fenced signature in `text.code-block`; the hover is asked at the cursor's
  position in the session's encoding; `K` in a buffer with no session
  says so; and `K` in a buffer whose session stopped (its server crashed
  three times in a row, the stage's `crash` over `unchecked`) says
  `lsp-hover: the lean server is stopped` and asks nothing.
- **AC2**: an empty hover leaves no float and says `lsp-hover: no
  information`.
- **AC3**: a move closes the hover float, as an edit and the quit role's key
  do.
- **AC4**: an answer that arrives after the cursor moved opens no float,
  and an empty one says nothing; `K` back at the name floats again.

None is of the wiring set: the root runs them in a plain group.
-/

namespace LspTest.Linked

open Editor
open Editor.Test
open Editor.Test.Linked
open LspApi
open LspApiTest

/-- The hovers the fake was asked, each as its path, line and character. -/
def hoversAsked (fake : Fake) : IO (Array (String × Nat × Nat)) := do
  return (← requestsOf fake).filterMap fun request =>
      match request with
      | .hover _ path position => some (path, position.line, position.character)
      | _ => none

/-- Presses `K` and settles. -/
def hoverHere (session : Session) : IO Unit := do
  session.pressKeys (keysOf "K")
  settled session

/-- The checks of the hover through the stepped host, over `packages`, the
packages the root hands in (`Lsp.packages`). -/
def hoverShownChecks (context : HostContext) (packages : Array Package) : List Check :=
  let shut := "buffer no; minors []; kept no; at -"
  [{  name :=
        "AC1: K on a name floats the server's hover beside the cursor, its fenced signature in text.code-block"
      run :=
        withSessions context packages hovering fun session fake _ => do
          openShown session
          unless ← goto session 4 do
            return false
          hoverHere session
          let asked ← hoversAsked fake
          let views ← viewLines session
          let decorations := lineOf (← session.sceneLines) s!"decorations {floatId views}: "
          let probed ← floatProbe session
          saw
              (asked == #[(shownFile, 0, 4)] && views.size == 2 &&
                says (views[1]?.getD "") (Editor.Markdown.Fenced.floatText foldlHover).1.quote &&
                says decorations s!"text.code-block 0..{foldlSignature.utf8ByteSize}" &&
                says probed "buffer yes; minors [lsp-float]; kept yes; at 0 4; beside yes")
              s!"asked {asked}; views {views}; {decorations}; probe {probed}" },
    { name := "AC1: the hover is asked at the cursor's position in the session's encoding"
      run :=
        withSessions context packages hovering fun session fake _ => do
          openShown session
          opened session arrowsFile
          unless ← goto session 13 do
            return false
          hoverHere session
          let asked ← hoversAsked fake
          let views ← viewLines session
          saw (asked == #[(arrowsFile, 0, 10)] && views.size == 2)
              s!"asked {asked}; views {views}" },
    { name := "K in a buffer with no session says so, and asks nothing"
      run :=
        withSessions context packages hovering fun session fake _ => do
          openShown session
          opened session looseFile
          hoverHere session
          let echo ← session.echo
          let asked ← hoversAsked fake
          saw (echo == "\"lsp-hover: no language server for this buffer\"" && asked.isEmpty)
              s!"echo {echo}; asked {asked}" },
    { name := "K in a buffer whose session stopped says the server's state, and asks nothing"
      run :=
        -- `unchecked`: a check reached would reset the crash count.
        withSessions context packages unchecked fun session fake _ => do
          openShown session
          crash session fake 1
          crash session fake 2
          crash session fake 3
          hoverHere session
          let echo ← session.echo
          let asked ← hoversAsked fake
          saw (echo == "\"lsp-hover: the lean server is stopped\"" && asked.isEmpty)
              s!"echo {echo}; asked {asked}" },
    { name := "AC2: an empty hover leaves no float and says no information"
      run :=
        withSessions context packages hovering fun session fake _ => do
          openShown session
          unless ← goto session 15 do
            return false
          hoverHere session
          let asked ← hoversAsked fake
          let views ← viewLines session
          let echo ← session.echo
          let probed ← floatProbe session
          saw
              (asked == #[(shownFile, 1, 4)] && views.size == 1 &&
                echo == "\"lsp-hover: no information\"" &&
                says probed shut)
              s!"asked {asked}; views {views}; echo {echo}; probe {probed}" },
    { name := "AC3: a move closes the hover float; so do an edit and the quit role's key"
      run :=
        withSessions context packages hovering fun session _ _ => do
          openShown session
          let hoverAt (offset : Nat) : IO Bool := do
            unless ← goto session offset do
              return false
            hoverHere session
            return (← viewLines session).size == 2
          unless ← hoverAt 4 do
            return false
          unless ← goto session 2 do
            return false
          let moved ← viewLines session
          let movedProbe ← floatProbe session
          unless ← hoverAt 4 do
            return false
          unless ← exSettled session s!"{insertName} 0 0 x" do
            return false
          let edited ← viewLines session
          unless ← hoverAt 5 do
            return false
          session.pressKeys (keysOf "C-q")
          settled session
          let quit ← viewLines session
          let quitProbe ← floatProbe session
          saw
              (moved.size == 1 && edited.size == 1 && quit.size == 1 && says movedProbe shut &&
                says quitProbe shut)
              s!"moved {moved}; probe {movedProbe}; edited {edited}; quit {quit}; probe {quitProbe}" },
    { name := "AC4: an answer that arrives after the cursor moved opens no float"
      run :=
        withSessions context packages hovering fun session fake _ => do
          openShown session
          -- `K` at `start`, its command run and its hover queued, then a move
          -- to 2 before any job runs, so the answer comes after the move.
          let lateFrom (start : Nat) : IO Bool := do
            unless ← goto session start do
              return false
            session.pressKeys (keysOf "K")
            unless ← session.handled do
              return false
            unless ← exStepped session s!"{gotoName} 2" do
              return false
            settled session
            return true
          unless ← lateFrom 4 do
            return false
          let asked ← hoversAsked fake
          let trace ← fake.trace
          let views ← viewLines session
          let echo ← session.echo
          let probed ← floatProbe session
          unless ← goto session 4 do
            return false
          hoverHere session
          let again ← viewLines session
          -- An empty answer after the move says nothing either.
          unless ← lateFrom 15 do
            return false
          let emptyViews ← viewLines session
          let emptyEcho ← session.echo
          saw
              (asked == #[(shownFile, 0, 4)] && trace.contains (.respond 1) && views.size == 1 &&
                says probed shut &&
                !says echo Lsp.Hover.noInformation &&
                again.size == 2 &&
                emptyViews.size == 1 &&
                !says emptyEcho Lsp.Hover.noInformation)
              s!"asked {asked}; views {views}; echo {echo}; probe {probed}; again {again}; empty {emptyViews}, {emptyEcho}" }]

end LspTest.Linked
