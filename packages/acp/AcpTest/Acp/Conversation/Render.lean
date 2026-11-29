import Acp.Conversation.Render
import Acp.Conversation.View
import AcpTest.Acp.Conversation.State
import AcpTest.Support.View

/-!
# Model tests: `Acp/Conversation/Render.lean` and `Acp/Conversation/View.lean`

`renderChecks`: a conversation's text as the default view shows it, its
header's mode line from the session's open and a mode event, a tool call
folded by default and unfolded through `unfolded`, the map of rows and
`rowOf`, a field's text with no final line feed terminated with the map
keeping one entry a row, a permission request as the queue lists it
(`queued`), and a config view built from the default with its message
field replaced (`styled`, `AcpTest/Support/View.lean`), whose span, link
and fold land at the message's place while every other item is the
default's. Rows are read from the description's text (`textRows`). The
test driver's root, `AcpTest/Model.lean`, runs them.
-/

namespace AcpTest

open AgentsApi
open AgentsApiTest
open Acp.Conversation
open Editor (RichText)

/-- `example1` opened in `mode-auto`, after `Fake.conversation`'s turn. -/
def talked : Acp.Conversation :=
  ((((example1.opened
                { session := 1, sessionId := Contract.sessionId, mode := some "mode-auto"
                  modes := Contract.modes }).prompted
            "Read notes.txt.").sent
        1).applyBatch
    { events := conversationEvents })

/-- The checks of the conversation's text. -/
def renderChecks : List Check :=
  [{  name :=
        "the default view shows the header, the prompt, the reply joined, the tool call folded, and the turn's end"
      run := do
        let lines := textRows (render defaultView talked).1
        saw
            (lines ==
              #["claude-code in /work/example", "title: Example title", "mode: Ask (mode-ask)",
                "usage: 1200 of 200000, 0.01 USD", "", "> Read notes.txt.", "Done.",
                "[+] edit: Edit notes.txt (completed) /work/example/notes.txt",
                "-- turn 1: end_turn"])
            s!"{lines}" },
    { name :=
        "the header's mode is - before the agent reports one, the mode's name and id from the open, and the id alone when no offered mode names it"
      run := do
        let before := textRows (render defaultView example1).1
        let opened :=
          textRows
            (render defaultView
                (example1.opened
                  { session := 1, sessionId := Contract.sessionId, mode := some "mode-auto"
                    modes := Contract.modes })).1
        let unnamed := textRows (render defaultView (example1.apply (.mode "mode-other"))).1
        saw
            (before[2]? == some "mode: -" && before[1]? == some "title: (untitled)" &&
              before[3]? == some "usage: -" &&
              opened[2]? == some "mode: Auto (mode-auto)" &&
              unnamed[2]? == some "mode: mode-other")
            s!"before {before}, opened {opened}, unnamed {unnamed}" },
    { name :=
        "an unfolded tool call shows its final diff alone, with its context, and the map of rows names the call on each of its rows; rowOf finds its first"
      run := do
        let unfolded := talked.toggled "call-edit-1"
        let (rich, map) := render defaultView unfolded
        let lines := textRows rich
        let first := rowOf defaultView unfolded "call-edit-1"
        let rows := (List.range map.size).filter fun row => map[row]? == some (some "call-edit-1")
        saw
            (lines.extract 7 12 ==
                #["[-] edit: Edit notes.txt (completed) /work/example/notes.txt",
                  "  /work/example/notes.txt", "      alpha", "    - beta", "    + gamma"] &&
              (lines.filter (· == "    - beta")).size == 1 &&
              first == some 7 &&
              rows == [7, 8, 9, 10, 11] &&
              map.size == lines.size &&
              rowOf defaultView unfolded "nobody" == none)
            s!"{lines}, first {first}, rows {rows}" },
    { name :=
        "a permission request shows its options and where it stands, answered by its option's name, withdrawn or closed"
      run := do
        let asked :=
          example1.applyBatch
            {
              events :=
                #[.permission 1 (some 1) Contract.call Contract.options,
                  .permission 2 (some 1) Contract.second Contract.options,
                  .permission 3 (some 1) Contract.second Contract.options,
                  .permission 4 (some 1) Contract.second Contract.options, .withdrawn 2] }
        let lines :=
          textRows (render defaultView ((asked.answered 1 Contract.allow).settle 4 .closed)).1
        saw
            (lines.extract 5 9 ==
              #["? permission 1: Edit notes.txt [Allow, Reject] (answered Allow)",
                "? permission 2: Edit notes.txt again [Allow, Reject] (withdrawn)",
                "? permission 3: Edit notes.txt again [Allow, Reject]",
                "? permission 4: Edit notes.txt again [Allow, Reject] (closed)"])
            s!"{lines}" },
    { name := "a user's message replayed from a loaded history is shown as a prompt is"
      run := do
        let lines :=
          textRows
            (render defaultView
                { example1 with items := #[.userMessage (some "msg-u1") "Read notes.txt."] }).1
        saw (lines[5]? == some "> Read notes.txt.") s!"{lines}" },
    { name :=
        "a field's text with no final line feed is terminated, so it merges into no other item's row, and the map keeps one entry a row"
      run := do
        let view := { defaultView with message := fun text => { text := s!"one\n{text}" } }
        let (rich, map) := render view talked
        let lines := textRows rich
        saw
            (lines.extract 6 9 ==
                #["one", "Done.", "[+] edit: Edit notes.txt (completed) /work/example/notes.txt"] &&
              map.size == lines.size)
            s!"{lines}" },
    { name :=
        "the default view lists a queued request by its agent, root, conversation, ticket and title, then its input, its diff and its options"
      run := do
        let request : PermissionRequest :=
          { agent := "claude-code", root := "/work/example", sessionId := Contract.sessionId
            ticket := 1, turn := some 1, call := Fake.editAsked, options := Fake.adapterOptions }
        let lines := textRows (defaultView.queued 2 request)
        let bare :=
          textRows
            (defaultView.queued 2 { request with call := { id := "call-2", title := "Run" } })
        saw
            (lines ==
                #["? claude-code in /work/example, conversation 2, ticket 1: Edit notes.txt",
                  "  input: {\"file_path\":\"/work/example/notes.txt\",\"old_string\":\"beta\",\"new_string\":\"gamma\"}",
                  "  /work/example/notes.txt", "    - beta", s!"    {noLineFeed}", "    + gamma",
                  s!"    {noLineFeed}",
                  "  options: allow-once (Yes), allow-session (Yes, for this session), reject (No)"] &&
              bare ==
                #["? claude-code in /work/example, conversation 2, ticket 1: Run",
                  "  input: (none)",
                  "  options: allow-once (Yes), allow-session (Yes, for this session), reject (No)"])
            s!"{lines}; bare {bare}" },
    { name :=
        "a config view built from the default with the message field replaced carries its span, link and fold at the message's place, and every other item and the header are exactly the default's"
      run := do
        let (rich, map) := render styled talked
        let (plain, plainMap) := render defaultView talked
        let start :=
          (headerPiece defaultView talked).text.utf8ByteSize +
            ((talked.items[0]?.map fun item =>
                  (piece defaultView talked item).text.utf8ByteSize).getD
              0)
        let others :=
          talked.items.all fun item =>
            match item with
            | .message .. => true
            | _ => piece styled talked item == piece defaultView talked item
        saw
            (rich.text == plain.text && map == plainMap && others &&
              headerPiece styled talked == headerPiece defaultView talked &&
              rich.spans == #[{ start, stop := start + 4, face := styledFace }] &&
              rich.links == #[{ start, stop := start + 4, target := .url styledUrl }] &&
              rich.folds == #[{ start, stop := start + 5, key := "message", text := "…" }] &&
              rich.stops.isEmpty &&
              rich.indents.isEmpty &&
              plain == { text := plain.text })
            s!"{repr rich}" }]

end AcpTest
