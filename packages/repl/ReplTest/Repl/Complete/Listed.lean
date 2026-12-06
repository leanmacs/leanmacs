import Editor.Command
import Editor.Completion.AtPointContract
import Editor.Test.Editing
import Editor.Test.Hosted
import Editor.Test.Models
import Editor.Text.Model
import Repl.Complete.Listed
import ReplApiTest.ReplApi.Backend
import ReplTest.Check

/-!
# Model tests: `Repl/Complete/Listed.lean`

`listedChecks`: the at-point source `repl` on the editor's models, over a
REPL buffer whose input region starts at a boundary, its record in the
store `repl-sessions`, and repl-api's two fake backends registered
(`ReplApiTest.twoBackends`). It is held to the at-point sources' contract
(`Completion.AtPointContract`, under the sentences of the core's
`ModelTest.atPointContractChecks`) with the region the whole text and with
it empty after the text; it answers none anywhere before the region, on
every occasion; in the region it answers from the region's start to the
cursor, completed from the source `repl`, on a key and on `/`, a trigger
of `fake-agent`'s, and none on `.`, which is not; and none for `fake-lean`,
which has no trigger, on `/`, for a session starting or ended, and in a
buffer that is no REPL's. The test driver's root, `ReplTest/Model.lean`,
runs them.
-/

namespace ReplTest

open Editor
open Editor.Test

/-- An open record of `backend`, on the buffer 0, its session 1. -/
def openRecord (backend : String := "fake-agent") : Repl.Record :=
  { number := 1, buffer := 0, backend, context := .editor, session := some 1, phase := .open }

/-- A runner of the at-point contract (`Completion.AtPointContract.Runner`)
on the editor's models: the source asked at `offset`, on `occasion`, from
the one window of a state of one buffer holding `text` (`barState`), whose
editable tail starts at `boundary text`, with the store `repl-sessions`
holding `records`, dispatched with repl-api's two fake backends registered;
with what it answered and whether it left the editor state and the texts as
they were. -/
def replRunner (boundary : String → Nat) (records : Array Repl.Record := #[openRecord]) :
    Editor.Completion.AtPointContract.Runner := fun text offset occasion atPoint =>
  match (TextM.lift (barState text offset)).runModel editorModel with
  | (.error _, _) => none
  | (.ok bare, model) =>
      let tailed : EditorState :=
      { bare with
        buffers :=
          bare.buffers.modify 0 fun buffer =>
            buffer.map fun buffer => { buffer with editableFrom := some (boundary text) } }
      let start := tailed.setUnscopedValue Repl.store.name (Repl.store.encode records)
      let asking : EditorM (Guarded (Option Editor.Completion.Region) × EditorState) :=
      (atPoint.ask { view := ⟨0⟩, offset, occasion }).dispatched
        (hostedRegistry #[ReplApiTest.twoBackends]).registered start
      match asking.runModel model with
    | (.ok (.finished answer, after), left) =>
      some (answer, after == start && left.texts.contents == model.texts.contents)
    | _ => none

/-- What the at-point source `repl` answers at `offset` of `text`, the region
from `boundary`, on `occasion`, with `records` in the store. -/
def replAnswer (text : String) (boundary offset : Nat) (occasion : Editor.Completion.Occasion)
    (records : Array Repl.Record := #[openRecord]) : Option (Option Editor.Completion.Region) :=
  (replRunner (fun _ => boundary) records text offset occasion Repl.Complete.Listed.atPoint).map
    (·.1)

/-- The text the region checks ask over: two transcript rows, then `/re` in the
region from 8. -/
def regionText : String :=
  "> go\ngo\n/re"

/-- The checks of `Repl/Complete/Listed.lean`. -/
def listedChecks : List Check :=
  (Editor.Completion.AtPointContract.properties.flatMap fun property =>
      [{  name := s!"the at-point source repl: {property.name}, the region the whole text"
          run := pure (property.holds (replRunner fun _ => 0) Repl.Complete.Listed.atPoint) },
        { name := s!"the at-point source repl: {property.name}, the region empty after the text"
          run :=
            pure
              (property.holds (replRunner fun text => text.utf8ByteSize)
                Repl.Complete.Listed.atPoint) }]) ++
    [{  name :=
          "at every offset before the region, on every occasion, the at-point source repl answers none"
        run :=
          let answers :=
            (List.range 8).flatMap fun offset =>
              [Editor.Completion.Occasion.key, .trigger '/', .trigger '.', .pause 240].map
                fun occasion => replAnswer regionText 8 offset occasion
          saw (answers.all (· == some none)) s!"{repr answers}" },
      { name :=
          "in the region, the at-point source repl answers from its start to the cursor, completed from the source repl, on a key and on fake-agent's trigger /, and none on ."
        run :=
          let region : Option (Option Editor.Completion.Region) :=
            some (some { start := 8, stop := 10, sources := [.source "repl"] })
          let answers :=
            [replAnswer regionText 8 10 .key, replAnswer regionText 8 10 (.trigger '/'),
              replAnswer regionText 8 10 (.trigger '.')]
          saw (answers == [region, region, some none]) s!"{repr answers}" },
      { name :=
          "the at-point source repl answers none on / for fake-lean, which has no trigger, for a session starting or ended, and in a buffer that is no REPL's"
        run :=
          let answers :=
            [replAnswer regionText 8 10 (.trigger '/') #[openRecord "fake-lean"],
              replAnswer regionText 8 10 .key #[{ openRecord with phase := .starting }],
              replAnswer regionText 8 10 .key #[{ openRecord with phase := .ended "stopped" }],
              replAnswer regionText 8 10 .key #[{ openRecord with buffer := 1 }],
              replAnswer regionText 8 10 .key #[]]
          saw (answers.all (· == some none)) s!"{repr answers}" }]

end ReplTest
