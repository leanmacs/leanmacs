import Repl.Render
import ReplTest.Repl.Transcript

/-!
# Model tests: `Repl/Render.lean`

`renderChecks`: how a transcript is drawn. Two turns of `echo` are each
input row `> <input>` then its output, the marker `> ` last with no line
feed; each kind of item is under its own face, a diagnostic after its line
and column; an empty item writes no row; an interrupted and a failed turn
end with their notes; where each turn starts, where its output starts and
where the transcript ends agree with the text; and the layout takes no
backend, so a transcript is drawn alike whatever sent it. The queue is
drawn after the transcript and before the marker, a `-- queued` note (or
`-- queued (paused)`) then each queued input in `repl.queued`, its rows no
turn's start and before the transcript's end; an empty queue draws
nothing. The test
driver's root, `ReplTest/Model.lean`, runs them.
-/

namespace ReplTest

open ReplApi
open ReplApiTest
open Repl
open Repl.Render

/-- The spans of `rich` as their faces' names and the text each covers. -/
def spansText (rich : Editor.RichText) : List (String × String) :=
  rich.spans.toList.map fun span =>
    (span.face.name, Editor.RichText.bytes rich.text span.start span.stop)

/-- The checks of the layout. -/
def renderChecks : List Check :=
  [{  name :=
        "two turns of echo are each their input row and their output, and the marker last with no line feed"
      run := do
        let shown := layout (played Fake.echo ["1 + 1", "2"])
        saw (shown.rich.text == "> 1 + 1\n1 + 1\n> 2\n2\n> ") (toString (repr shown.rich.text)) },
    { name :=
        "each kind of item is drawn under its own face, a diagnostic after its line and column, an input item as a sent input is"
      run := do
        let items : Array Item :=
          #[Fake.plainItem "i" .input "1 + 1", Fake.plainItem "o" .output "out",
            Fake.plainItem "e" .error "bad", Fake.plainItem "r" .result "2",
            Fake.plainItem "d" (.diagnostic 3 4) "unused", Fake.plainItem "n" .note "hint"]
        let shown := layout { blocks := #[.opening items] }
        saw
            (shown.rich.text == "> 1 + 1\nout\nbad\n2\n3:4: unused\nhint\n> " &&
              spansText shown.rich ==
                [("repl.prompt", "> "), ("repl.input", "1 + 1"), ("repl.output", "out"),
                  ("repl.error", "bad"), ("repl.result", "2"), ("repl.diagnostic", "3:4: unused"),
                  ("repl.note", "hint"), ("repl.prompt", "> ")])
            s!"{shown.rich.text} {spansText shown.rich}" },
    { name :=
        "an empty item writes no row, an item ending in a line feed gets no second one, and Markdown and rich content are drawn as their text"
      run := do
        let turn : Turn :=
          { input := "x", started := true
            items :=
              #[Fake.plainItem "a" .output "", Fake.plainItem "b" .output "two\n",
                { id := "m", kind := .result, content := .markdown "# R" },
                { id := "r", kind := .note, content := .rich (Fake.richCall 1 "done") }]
            ending := some .completed }
        let shown := layout { blocks := #[.turn turn] }
        saw
            (shown.rich.text == "> x\ntwo\n# R\nfake-run done\noutput\n> " &&
              shown.rich.folds.isEmpty &&
              shown.rich.links.isEmpty)
            (toString (repr shown.rich.text)) },
    { name :=
        "an interrupted turn ends with -- interrupted, a failed one with its words, and a note is -- and its text"
      run := do
        let interrupted : Turn := { input := "slow", started := true, ending := some .interrupted }
        let failed : Turn := { input := "x", started := true, ending := some (.failed "no") }
        let shown :=
          layout { blocks := #[.turn interrupted, .turn failed, .note "session ended: stopped"] }
        saw
            (shown.rich.text ==
                "> slow\n-- interrupted\n> x\n-- failed: no\n-- session ended: stopped\n> " &&
              (spansText shown.rich).filter (·.1 == "repl.note") ==
                [("repl.note", "-- interrupted"), ("repl.note", "-- failed: no"),
                  ("repl.note", "-- session ended: stopped")])
            (toString (repr shown.rich.text)) },
    { name :=
        "where each turn starts, where its output starts and where the transcript ends agree with the text"
      run := do
        let opening : Transcript :=
          {
            blocks :=
              #[.opening #[Fake.plainItem "in-0" .input "a", Fake.plainItem "o" .output "b"],
                .turn { input := "c", started := true, ending := some .completed }] }
        let transcript := playedTurn Fake.echo 2 "d" opening
        let shown := layout transcript
        -- "> a\nb\n> c\n> d\nd\n> "
        saw
            (shown.rich.text == "> a\nb\n> c\n> d\nd\n> " && shown.turnStarts == #[0, 6, 10] &&
              shown.turnRows == #[6, 10] &&
              shown.outputStarts == #[none, some 14] &&
              shown.outputStart 1 == some 14 &&
              shown.outputStart 0 == none &&
              shown.outputStart 7 == none &&
              shown.transcriptEnd == 16 &&
              shown.rich.text.utf8ByteSize == shown.transcriptEnd + Input.markerBytes)
            s!"{shown.rich.text} {shown.turnStarts} {shown.outputStarts} {shown.transcriptEnd}" },
    { name := "an empty transcript is the marker alone, and the layout takes no backend"
      run := do
        let empty := layout {}
        let echoed := played Fake.echo ["same"]
        saw
            (empty.rich == Input.marker && empty.transcriptEnd == 0 && empty.turnStarts.isEmpty &&
              (layout echoed).rich == (layout (played Fake.echo ["same"])).rich)
            (toString (repr empty.rich.text)) },
    { name :=
        "the queue is drawn after the transcript and before the marker: a -- queued note, then each queued input as > and its text, the text in repl.queued; paused, the note says so"
      run := do
        let inFlight :=
          ((({} : Transcript).send "go").applyBatch
                  { events := #[.turnStarted, .add (Fake.plainItem "out-1" .output "go")] }).enqueue
              "b" |>.enqueue
            "c"
        let shown := layout inFlight
        let paused := layout inFlight.pauseQueue
        saw
            (shown.rich.text == "> go\ngo\n-- queued\n> b\n> c\n> " &&
              paused.rich.text == "> go\ngo\n-- queued (paused)\n> b\n> c\n> " &&
              (spansText shown.rich).drop 3 ==
                [("repl.note", "-- queued"), ("repl.prompt", "> "), ("repl.queued", "b"),
                  ("repl.prompt", "> "), ("repl.queued", "c"), ("repl.prompt", "> ")] &&
              shown.turnStarts == #[0] &&
              shown.turnRows == #[0] &&
              shown.transcriptEnd == 26 &&
              shown.rich.text.utf8ByteSize == shown.transcriptEnd + Input.markerBytes)
            s!"{repr shown.rich.text} {spansText shown.rich} {shown.turnStarts} {shown.transcriptEnd}" },
    { name := "an empty queue draws nothing, paused or not"
      run := do
        let transcript := played Fake.echo ["1"]
        saw
            ((layout transcript).rich == (layout transcript.pauseQueue).rich &&
              (layout transcript).rich.text == "> 1\n1\n> ")
            "empty" }]

end ReplTest
