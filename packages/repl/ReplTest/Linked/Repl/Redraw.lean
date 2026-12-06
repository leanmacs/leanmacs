import ReplTest.Linked.Support.Rich
import ReplTest.Linked.Support.Stage

/-!
# Linked tests: `Repl/Redraw.lean`

`redrawChecks`: the REPL buffer written item by item, with rich items'
folds and command spans, on the stepped stage over repl-api's fake, each
check named by phase 4's criterion it confirms.

- **Criterion 3**: over `grows`, a replace by id rewrites only that item's
  bytes: the bytes before it and from the next item on are those before,
  the draft in the region and the cursor's place in it are unchanged, and
  the redraw wrote `n#0` alone.
- **Criteria 4 and 5**: over `rich`, the call's fold is keyed
  `call-1#0: call-1`, folded, and the buffer's views draw its placeholder
  in place of its row (`BufferId.shownFolds`; a scene prints a view's text,
  not its folds); `TAB` (`toggle`) on that row unfolds it, no placeholder
  is drawn, and the generated text is unchanged.
- **Criterion 6**: over `twinFolds`, the two items' folds are keyed
  `a#0: output` and `b#0: output`; toggling `a`'s leaves `b`'s folded, and
  toggling `b`'s back leaves `a`'s shown.
- **Criterion 7**: over `rich`, `RET` (`activate`) on the call's title
  runs `fake-run` with `call-1` and `2`, the transcript unchanged and no
  input ordered.
- **Criterion 8**: on a sized frame, over `grows`, a view whose cursor is on
  `last` and whose top row is `after` keeps both on the same text when the
  note above them is replaced by three rows, and a second view in the
  region keeps its draft and follows.
- `RET` in the input region still sends with a command span and a fold in
  the transcript, and replacing a toggled item keeps its fold shown.

The root, `ReplTest/Linked.lean`, runs them.
-/

namespace ReplTest.Linked

open Editor
open Editor.Test
open Editor.Test.Linked
open ReplApi
open ReplApiTest

/-- The checks of the item-by-item writes, folds and command spans. -/
def redrawChecks (context : HostContext) : List Check :=
  [{  name :=
        "phase 4 criterion 3: replacing an item by id rewrites only its bytes: the bytes before and after it, the draft in the region and the cursor in it are unchanged"
      run :=
        withRepl context grows (extra := richPackages) fun session fake => do
          unless ← openedRepl session "fake-lean" do
            return false
          unless ← sent session "go" do
            return false
          unless ← typed session "draft" do
            return false
          let from_ := numberAfter (← inputOf session) "from " |>.getD 0
          unless ← exStepped session s!"{selectName} {from_ + 2} {from_ + 2}" do
            return false
          let before ← transcriptOf session
          let inputBefore ← inputOf session
          stepTurn session fake
          let after ← transcriptOf session
          let inputAfter ← inputOf session
          let shown ← probed session shownProbe
          saw
              (before == "transcript: > go | running | after | last | more | end | > " &&
                after ==
                  "transcript: > go | done | with | three rows | after | last | more | end | > " &&
                says inputBefore "text [draft], head 2" &&
                says inputAfter "text [draft], head 2" &&
                shown == "shown: wrote [n#0]")
              s!"{before}; {after}; {inputBefore}; {inputAfter}; {shown}" },
    { name :=
        "phase 4 criteria 4 and 5: a rich item's fold is shown folded with its placeholder, and toggle on its row unfolds it, writing nothing"
      run :=
        withRepl context Fake.rich (extra := richPackages) fun session _ => do
          unless ← openedRepl session "fake-lean" do
            return false
          unless ← sent session "go" do
            return false
          let folded ← probed session foldsProbe
          let drawnFolded ← probed session drawnProbe
          let before ← transcriptOf session
          unless ← exStepped session s!"{cursorToRow} 2" do
            return false
          pressRole session .toggle
          let shown ← probed session foldsProbe
          let drawnShown ← probed session drawnProbe
          let after ← transcriptOf session
          saw
              (says folded "call-1#0: call-1 " && says folded " folded" &&
                drawnFolded == "drawn: [fake-run (folded) 2-2]" &&
                says shown "call-1#0: call-1 " &&
                says shown " shown" &&
                drawnShown == "drawn: []" &&
                after == before)
              s!"{folded}; {drawnFolded}; {shown}; {drawnShown}; {before}; {after}" },
    { name := "phase 4 criterion 6: toggling one item's fold leaves another item's fold as it was"
      run :=
        withRepl context twinFolds (extra := richPackages) fun session _ => do
          unless ← openedRepl session "fake-lean" do
            return false
          unless ← sent session "go" do
            return false
          let first ← probed session foldsProbe
          unless ← exStepped session s!"{cursorToRow} 2" do
            return false
          pressRole session .toggle
          let second ← probed session foldsProbe
          unless ← exStepped session s!"{cursorToRow} 4" do
            return false
          pressRole session .toggle
          let unfolded ← probed session foldsProbe
          unless ← exStepped session s!"{cursorToRow} 4" do
            return false
          pressRole session .toggle
          let third ← probed session foldsProbe
          let foldOf (said key : String) : String :=
            ((said.splitOn s!"{key} ").drop 1).headD "" |>.splitOn "," |>.headD ""
          saw
              (says first "a#0: output " && says first "b#0: output " &&
                says (foldOf first "a#0: output") "folded" &&
                says (foldOf first "b#0: output") "folded" &&
                says (foldOf second "a#0: output") "shown" &&
                says (foldOf second "b#0: output") "folded" &&
                says (foldOf unfolded "a#0: output") "shown" &&
                says (foldOf unfolded "b#0: output") "shown" &&
                says (foldOf third "a#0: output") "shown" &&
                says (foldOf third "b#0: output") "folded")
              s!"{first}; {second}; {unfolded}; {third}" },
    { name :=
        "phase 4 criterion 7: activate on a rich item's command span runs the named command with its arguments, writing nothing and sending nothing"
      run :=
        withRepl context Fake.rich (extra := richPackages) fun session fake => do
          unless ← openedRepl session "fake-lean" do
            return false
          unless ← sent session "go" do
            return false
          let before ← probed session ranProbe
          let transcript ← transcriptOf session
          unless ← exStepped session s!"{cursorToRow} 1" do
            return false
          pressRole session .activate
          let after ← probed session ranProbe
          saw
              (before == "ran: none" && after == "ran: fake-run call-1 2" &&
                (← transcriptOf session) == transcript &&
                (← ordersOf fake) == #[.input "go"])
              s!"{before}; {after}; {transcript}; {repr (← ordersOf fake)}" },
    { name :=
        "phase 4 criterion 8: after a replace of an item above the cursor, a reading view keeps its cursor and its top row on the same text, and a view in the region keeps its draft and follows"
      run :=
        withRepl context grows (extra := richPackages) fun session fake => do
          unless ← openedRepl session "fake-lean" do
            return false
          sized session
          unless ← sent session "go" do
            return false
          session.ask [.run splitName]
          session.step
          unless ← typed session "draft" do
            return false
          session.ask [.run otherName]
          session.step
          unless ← exStepped session s!"{cursorToRow} 3" do
            return false
          unless ← exStepped session s!"{scrollTo} 2" do
            return false
          let headBefore ← headOf session
          let scrollBefore ← probed session scrollProbe
          stepTurn session fake
          let transcript ← transcriptOf session
          let head ← headOf session
          let scroll ← probed session scrollProbe
          session.ask [.run otherName]
          session.step
          let other ← inputOf session
          let otherScroll ← probed session scrollProbe
          let last := "> go\ndone\nwith\nthree rows\nafter\n".utf8ByteSize
          saw
              (headBefore == some "> go\nrunning\nafter\n".utf8ByteSize &&
                topIn scrollBefore == "2:0" &&
                transcript ==
                  "transcript: > go | done | with | three rows | after | last | more | end | > " &&
                head == some last &&
                topIn scroll == "4:0" &&
                says other "text [draft], head 5" &&
                says otherScroll "end shown true")
              s!"{headBefore}; {scrollBefore}; {transcript}; {head}; {scroll}; {other}; {otherScroll}" },
    { name := "RET in the input region still sends with a command span and a fold in the transcript"
      run :=
        withRepl context Fake.rich (extra := richPackages) fun session fake => do
          unless ← openedRepl session "fake-lean" do
            return false
          unless ← sent session "go" do
            return false
          stepTurn session fake
          stepTurn session fake
          unless ← typed session "again" do
            return false
          pressRole session .activate
          saw
              ((← ordersOf fake) == #[.input "go", .input "again"] &&
                (← probed session ranProbe) == "ran: none")
              s!"{repr (← ordersOf fake)}" },
    { name := "replacing a rich item whose fold was toggled keeps its fold shown"
      run :=
        withRepl context Fake.rich (extra := richPackages) fun session fake => do
          unless ← openedRepl session "fake-lean" do
            return false
          unless ← sent session "go" do
            return false
          unless ← exStepped session s!"{cursorToRow} 2" do
            return false
          pressRole session .toggle
          stepTurn session fake
          let transcript ← transcriptOf session
          let folds ← probed session foldsProbe
          saw
              (says transcript "fake-run completed" && says folds "call-1#0: call-1 " &&
                says folds " shown" &&
                !says folds "folded")
              s!"{transcript}; {folds}" }]

end ReplTest.Linked
