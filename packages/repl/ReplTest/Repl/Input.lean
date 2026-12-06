import Repl.Input
import ReplTest.Check

/-!
# Model tests: `Repl/Input.lean`

`inputChecks`: the input region's pure rules, the agent conversation's
(`AcpTest.inputChecks`) with the REPL's marker. The marker is `> `, with no
line feed and one span, of the prompt face, that stops at its end, the
boundary, so nothing drawn reaches the region; the input area is a head at
or after the transcript's end and nothing before it; and the input a region
sends is its text trimmed of surrounding whitespace, a draft started with
`o` sent without its leading line feed, and none for a blank region. The
test driver's root, `ReplTest/Model.lean`, runs them.
-/

namespace ReplTest

open Repl

/-- The checks of the input region's pure rules. -/
def inputChecks : List Check :=
  [{  name :=
        "the marker's text is `> ` with no line feed, and its one span is the prompt face's and stops at its end"
      run := do
        let marker := Input.marker
        saw
            (!marker.text.contains '\n' && marker.text == "> " &&
              Input.markerBytes == marker.text.utf8ByteSize &&
              (marker.spans.map fun span => (span.start, span.stop, span.face)) ==
                #[(0, Input.markerBytes, Input.promptFace)] &&
              Input.promptFace == ⟨"repl.prompt"⟩ &&
              marker.links.isEmpty &&
              marker.folds.isEmpty &&
              marker.stops.isEmpty &&
              marker.indents.isEmpty)
            s!"{repr marker.text}" },
    { name := "a head is in the input area at and after the transcript's end, and not before it"
      run := do
        saw
            (Input.inInput 10 10 && Input.inInput 11 10 && Input.inInput 30 10 &&
              !Input.inInput 9 10 &&
              !Input.inInput 0 10)
            "inInput" },
    { name :=
        "the input a region sends is its text trimmed, a draft started with o sent without its leading line feed, and none for a blank region"
      run := do
        saw
            (Input.inputOf? "\n1 + 1\n" == some "1 + 1" && Input.inputOf? "2" == some "2" &&
              Input.inputOf? "def f :=\n  1" == some "def f :=\n  1" &&
              Input.inputOf? "" == none &&
              Input.inputOf? " \n" == none &&
              Input.inputOf? "\t" == none)
            s!"{Input.inputOf? "\n1 + 1\n"}" }]

end ReplTest
