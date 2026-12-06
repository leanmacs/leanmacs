import Repl.Render
import ReplTest.Repl.Transcript
import ReplTest.Support.Beats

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
nothing. The pieces are keyed in order, an item's key counting the earlier
items of its id, and an empty transcript is the one blank queue piece; rich
content is drawn with its spans, links and folds at the item's offset, and
every fold's key is scoped by its item's, so two items' folds never share
one; Markdown is drawn as its rendered description, scoped and ended by a
line feed, and with none as its source in its kind's face; and the positions
read from the pieces' byte lengths are the whole render's for every
transcript of the walk through the scripts (`ReplTest/Support/Beats.lean`).
The test driver's root, `ReplTest/Model.lean`, runs them.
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
    { name := "an empty item writes no row, and an item ending in a line feed gets no second one"
      run := do
        let turn : Turn :=
          { input := "x", started := true
            items :=
              #[Fake.plainItem "a" .output "", Fake.plainItem "b" .output "two\n",
                { id := "m", kind := .result, content := .markdown "" },
                { id := "r", kind := .note, content := .rich {} }]
            ending := some .completed }
        let shown := layout { blocks := #[.turn turn] }
        saw (shown.rich.text == "> x\ntwo\n> ") (toString (repr shown.rich.text)) },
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
            "empty" },
    { name :=
        "the pieces are keyed in order: each opening item, each turn's input row, items and ending, each note, and the queue last"
      run := do
        let opened := ({} : Transcript).apply (.add (Fake.plainItem "o" .output "hello"))
        let echoed := playedTurn Fake.echo 2 "2" (playedTurn Fake.echo 1 "1" opened)
        let interrupted :=
          ((echoed.send "slow").applyBatch
                { events := (Fake.echo.onInput 3 "slow").headD #[] }).applyBatch
            { events := Fake.echo.onInterrupt }
        let transcript := (interrupted.note "n").enqueue "q"
        let keys := (pieces transcript).map (·.key)
        saw
            (keys ==
              #[.item "o#0", .input 0, .item "out-1#0", .ending 0, .input 1, .item "out-2#0",
                .ending 1, .input 2, .item "out-3#0", .ending 2, .note 0, .queue])
            (repr keys).pretty },
    { name :=
        "an item's key counts the earlier items of its id: a later session's reuse of an id after its end gets #1, and an empty transcript is the queue piece alone"
      run := do
        let ended := ((played Fake.streams ["go"]).apply (.ended .stopped)).note "session restarted"
        let keys := (pieces (playedTurn Fake.streams 1 "go" ended)).map (·.key)
        saw
            (keys.filter (· matches .item _) == #[.item "out-1#0", .item "out-1#1"] &&
              (pieces {}).map (·.key) == #[.queue] &&
              (pieces {}).all (·.blank))
            (repr keys).pretty },
    { name :=
        "rich content is drawn with its span, its link and its fold, moved to the item's offset, the fold's key scoped by the item's key"
      run := do
        let turn : Turn :=
          { input := "x", started := true
            items :=
              #[{ id := "call-1", kind := .note, content := .rich (Fake.richCall 1 "pending") }] }
        let shown := (layout { blocks := #[.turn turn] }).rich
        let title := "fake-run pending"
        saw
            (shown.text == s!"> x\n{title}\noutput\n> " &&
              spansText shown ==
                [("repl.prompt", "> "), ("repl.input", "x"), ("repl.title", title),
                  ("repl.prompt", "> ")] &&
              shown.links ==
                #[{ start := 4, stop := 4 + title.utf8ByteSize
                    target :=
                      .command { command := "fake-run", arguments := [.str "call-1", .nat 2] } }] &&
              shown.folds ==
                #[{ start := 5 + title.utf8ByteSize, stop := 12 + title.utf8ByteSize
                    key := "call-1#0: call-1", text := "fake-run (folded)", folded := true }])
            (repr shown).pretty },
    { name :=
        "two rich items that each declare the fold key output get the keys a#0: output and b#0: output"
      run := do
        let folded (id : String) : Item :=
          { id, kind := .output
            content :=
              .rich
                { text := "head\nbody\n"
                  folds :=
                    #[{ start := 5, stop := 10, key := "output", text := "(folded)",
                        folded := true }] } }
        let shown := (layout { blocks := #[.opening #[folded "a", folded "b"]] }).rich
        saw
            (shown.folds.map (·.key) == #["a#0: output", "b#0: output"] &&
              shown.folds.map (·.start) == #[5, 15])
            (repr shown.folds).pretty },
    { name :=
        "a Markdown item is drawn as its rendered description, its folds scoped and a line feed added, and with none as its source in its kind's face"
      run := do
        let item : Item := { id := "m", kind := .result, content := .markdown "# R" }
        let described : Editor.RichText :=
          { text := "R", spans := #[{ start := 0, stop := 1, face := ⟨"text.heading"⟩ }]
            folds :=
              #[{ start := 0, stop := 1, key := "heading 0", text := "R ...", folded := false }] }
        let rendered : Rendered := fun key => if key == "m#0" then some described else none
        let blocks := #[Block.opening #[item]]
        let drawn := (layout { blocks } rendered).rich
        let source := (layout { blocks }).rich
        saw
            (drawn.text == "R\n> " &&
              spansText drawn == [("text.heading", "R"), ("repl.prompt", "> ")] &&
              drawn.folds.map (·.key) == #["m#0: heading 0"] &&
              source.text == "# R\n> " &&
              spansText source == [("repl.result", "# R"), ("repl.prompt", "> ")])
            s!"{repr drawn} {repr source}" },
    { name :=
        "the positions read from the pieces' byte lengths are the whole render's, for every transcript of the walk through the scripts, the queue, a restart and a clear"
      run := do
        let differing :=
          walkthrough.filter fun transcript =>
            let held := pieces transcript
            let lengths := held.map fun piece => (pieceRows (fun _ => none) piece).text.utf8ByteSize
            let whole := layout transcript
            layoutOf held lengths != whole.toPositions ||
              whole.rich.text.utf8ByteSize != whole.transcriptEnd + Input.markerBytes
        saw (differing.isEmpty && 30 < walkthrough.size) s!"{walkthrough.size} {repr differing}" }]

end ReplTest
