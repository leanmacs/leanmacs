import Acp.Conversation.Input
import AcpTest.Check

/-!
# Model tests: `Acp/Conversation/Input.lean`

`inputChecks`: the input region's pure rules. The marker has no line feed
and one span, of the turn-marker face, that stops at its end, the boundary,
so nothing drawn reaches the region (agent-chat-interface phase 7's
**criterion 7**, acp's half); the input area is a head at or after the
transcript's end and nothing before it; and the prompt a region sends is
its text trimmed of surrounding whitespace, Markdown syntax kept as typed,
and none for a blank region (**criterion 3**'s text). The test driver's
root, `AcpTest/Model.lean`, runs them.
-/

namespace AcpTest

open Acp.Conversation

/-- The checks of the input region's pure rules. -/
def inputChecks : List Check :=
  [{  name :=
        "the marker's text has no line feed, and its one span is the turn-marker face's and stops at its end"
      run := do
        let marker := Input.marker
        saw
            (!marker.text.contains '\n' && marker.text == "-- prompt: " &&
              Input.markerBytes == marker.text.utf8ByteSize &&
              (marker.spans.map fun span => (span.start, span.stop, span.face)) ==
                #[(0, Input.markerBytes, turnFace)] &&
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
        "the prompt a region sends is its text trimmed, Markdown syntax kept as typed, and none for a blank region"
      run := do
        saw
            (Input.promptOf? "\nhi\n" == some "hi" && Input.promptOf? "hi" == some "hi" &&
              Input.promptOf? "**bold**" == some "**bold**" &&
              Input.promptOf? "# heading\n- item" == some "# heading\n- item" &&
              Input.promptOf? "" == none &&
              Input.promptOf? " \n" == none &&
              Input.promptOf? "\t" == none)
            s!"{Input.promptOf? "\nhi\n"}" }]

end AcpTest
