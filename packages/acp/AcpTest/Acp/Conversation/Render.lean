import Acp.Conversation.Render
import Acp.Conversation.View
import AcpTest.Acp.Conversation.State
import AcpTest.Support.View

/-!
# Model tests: `Acp/Conversation/Render.lean` and `Acp/Conversation/View.lean`

`renderChecks`: a conversation's text as the default view shows it, its
header's mode line from the session's open and a mode event, a tool call
with all its rows under one fold the view declares, scoped by its item
(agent-chat-interface phase 3's **criterion 1**, the reader's half), the
view's line count handed to a call and none once it is asked whole
(**criterion 3**, through the reader), the conversation's root handed to a
call (agent-chat-interface phase 6), the map of rows and
`rowOf`, a field's text with no final line feed terminated with the map
keeping one entry a row, a permission request as the queue lists it
(`queued`), a text of its call's content in the rows an unfolded call shows
it in, with no empty row after a last line feed, and a config view built from the default with its message
field replaced (`styled`, `AcpTest/Support/View.lean`), whose span, link
and fold land at the message's place, its fold's key scoped by the item,
while every other item is the default's; and, with a lookup of rendered
Markdown (`Rendered`), a prompt, a message and a replayed user's message
shown from the description of their index and an item with none as its
plain text, a message's stops and link moved to its place, and the folds
of two rendered messages, each `code 1`, scoped `item <i>` apart, the
header's scoped `header`. Rows are read from the description's text
(`textRows`). The test driver's root, `AcpTest/Model.lean`, runs them.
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

/-- The byte `conversation`'s second item, `talked`'s message, starts at as
the default view shows it, with no rendered Markdown. -/
def messageStart (conversation : Acp.Conversation) : Nat :=
  (headerPiece defaultView conversation).text.utf8ByteSize +
    ((conversation.items[0]?.map fun item =>
          (piece defaultView Rendered.none conversation 0 item).text.utf8ByteSize).getD
      0)

/-- The checks of the conversation's text. -/
def renderChecks : List Check :=
  [{  name :=
        "the default view shows the header, the prompt, the reply joined, the tool call with its final diff alone, with its context, and the turn's end"
      run := do
        let lines := textRows (render defaultView Rendered.none talked).1
        saw
            (lines ==
              #["claude-code in /work/example", "title: Example title", "mode: Ask (mode-ask)",
                "usage: 1200 of 200000, 0.01 USD", "", "> Read notes.txt.", "Done.",
                "[-] edit: Edit notes.txt (completed) /work/example/notes.txt",
                "  /work/example/notes.txt", "      alpha", "    - beta", "    + gamma",
                "-- turn 1: end_turn"])
            s!"{lines}" },
    { name :=
        "the header's mode is - before the agent reports one, the mode's name and id from the open, and the id alone when no offered mode names it"
      run := do
        let before := textRows (render defaultView Rendered.none example1).1
        let opened :=
          textRows
            (render defaultView Rendered.none
                (example1.opened
                  { session := 1, sessionId := Contract.sessionId, mode := some "mode-auto"
                    modes := Contract.modes })).1
        let unnamed :=
          textRows (render defaultView Rendered.none (example1.apply (.mode "mode-other"))).1
        saw
            (before[2]? == some "mode: -" && before[1]? == some "title: (untitled)" &&
              before[3]? == some "usage: -" &&
              opened[2]? == some "mode: Auto (mode-auto)" &&
              unnamed[2]? == some "mode: mode-other")
            s!"before {before}, opened {opened}, unnamed {unnamed}" },
    { name :=
        "the tool call's piece is one fold over all its rows, keyed item <i>: tool call, folded, with the folded summary row as its placeholder, and the map of rows names the call on each of its rows; rowOf finds its first"
      run := do
        let (rich, map) := render defaultView Rendered.none talked
        let lines := textRows rich
        let first := rowOf defaultView Rendered.none talked "call-edit-1"
        let rows := (List.range map.size).filter fun row => map[row]? == some (some "call-edit-1")
        let start :=
          (headerPiece defaultView talked).text.utf8ByteSize +
            ((talked.items.extract 0 2).zipIdx.foldl
              (fun total (item, index) =>
                total + (piece defaultView Rendered.none talked index item).text.utf8ByteSize)
              0)
        let stop :=
          start +
            ((talked.items[2]?.map fun item =>
                  (piece defaultView Rendered.none talked 2 item).text.utf8ByteSize).getD
              0)
        saw
            (rich.folds ==
                #[{ start, stop, key := "item 2: tool call"
                    text := callRow Fake.editCompleted true, folded := true }] &&
              RichText.bytes rich.text start stop ==
                "[-] edit: Edit notes.txt (completed) /work/example/notes.txt\n  /work/example/notes.txt\n      alpha\n    - beta\n    + gamma\n" &&
              (lines.filter (· == "    - beta")).size == 1 &&
              first == some 7 &&
              rows == [7, 8, 9, 10, 11] &&
              map.size == lines.size &&
              rowOf defaultView Rendered.none talked "nobody" == none)
            s!"{repr rich.folds}, first {first}, rows {rows}" },
    { name :=
        "the reader hands a tool call the view's line count, so a long output shows its first lines and a row of the hidden count, and once the call is asked whole all of it"
      run := do
        let long := { example1 with items := #[.toolCall (printed 25)] }
        let cut := textRows (render defaultView Rendered.none long).1
        let whole := textRows (render defaultView Rendered.none (long.shownWhole "call-bash-2")).1
        let numbered (n : Nat) := (List.range n).toArray.map fun index => s!"  line {index + 1}"
        saw
            (cut.extract 6 cut.size == numbered 10 ++ #["  (15 more lines)"] &&
              whole.extract 6 whole.size == numbered 25)
            s!"cut {cut}; whole {whole}" },
    { name :=
        "a config view with another line count is handed that count for a tool call, and none once the call is asked whole"
      run := do
        let counting : ConversationView :=
          { defaultView with
            outputLines := 3
            toolCall := fun _ shown => ConversationView.lines #[s!"limit {shown.limit}"] }
        let long := { example1 with items := #[.toolCall (printed 25)] }
        let cut := textRows (render counting Rendered.none long).1
        let whole := textRows (render counting Rendered.none (long.shownWhole "call-bash-2")).1
        saw (cut[5]? == some "limit (some 3)" && whole[5]? == some "limit none")
            s!"cut {cut}; whole {whole}" },
    { name := "the reader hands a tool call the conversation's root"
      run := do
        let rooted : ConversationView :=
          { defaultView with
            toolCall := fun _ shown =>
              ConversationView.lines #[s!"root {(shown.root.map (·.toString)).getD "-"}"] }
        let lines :=
          textRows
            (render rooted Rendered.none { example1 with items := #[.toolCall (printed 1)] }).1
        saw (lines[5]? == some "root /work/example") s!"{lines}" },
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
          textRows
            (render defaultView Rendered.none
                ((asked.answered 1 Contract.allow).settle 4 .closed)).1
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
            (render defaultView Rendered.none
                { example1 with items := #[.userMessage (some "msg-u1") "Read notes.txt."] }).1
        saw (lines[5]? == some "> Read notes.txt.") s!"{lines}" },
    { name :=
        "a field's text with no final line feed is terminated, so it merges into no other item's row, and the map keeps one entry a row"
      run := do
        let view := { defaultView with message := fun text _ => { text := s!"one\n{text}" } }
        let (rich, map) := render view Rendered.none talked
        let lines := textRows rich
        saw
            (lines.extract 6 9 ==
                #["one", "Done.", "[-] edit: Edit notes.txt (completed) /work/example/notes.txt"] &&
              map.size == lines.size)
            s!"{lines}" },
    { name :=
        "the default view lists a queued request by its agent, root, conversation, ticket and title, then its input, its diff and its options, and a text of its call's content as an unfolded call shows it, a last line feed starting no empty row"
      run := do
        let request : PermissionRequest :=
          { agent := "claude-code", root := "/work/example", sessionId := Contract.sessionId
            ticket := 1, turn := some 1, call := Fake.editAsked, options := Fake.adapterOptions }
        let lines := textRows (defaultView.queued 2 request)
        let bare :=
          textRows
            (defaultView.queued 2 { request with call := { id := "call-2", title := "Run" } })
        let ran : ToolCall :=
          { id := "call-3", title := "Run", kind := "execute", status := "pending"
            content := #[.text "one\ntwo\n"] }
        let texted := textRows (defaultView.queued 2 { request with call := ran })
        let unfolded := (textRows (defaultView.toolCall ran { limit := none })).extract 1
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
                  "  options: allow-once (Yes), allow-session (Yes, for this session), reject (No)"] &&
              texted ==
                #["? claude-code in /work/example, conversation 2, ticket 1: Run",
                  "  input: (none)", "  one", "  two",
                  "  options: allow-once (Yes), allow-session (Yes, for this session), reject (No)"] &&
              texted.extract 2 4 == unfolded)
            s!"{lines}; bare {bare}; texted {texted}; unfolded {unfolded}" },
    { name :=
        "a config view built from the default with the message field replaced carries its span, link and fold at the message's place, and every other item and the header are exactly the default's"
      run := do
        let (rich, map) := render styled Rendered.none talked
        let (plain, plainMap) := render defaultView Rendered.none talked
        let start := messageStart talked
        let others :=
          talked.items.zipIdx.all fun (item, index) =>
            match item with
            | .message .. => true
            | _ =>
              piece styled Rendered.none talked index item ==
                piece defaultView Rendered.none talked index item
        let defaultFaces :=
          #[agentFace, rootFace, titleFace, modeFace, usageFace, turnFace, toolOutputFace,
            diffHeaderFace, removedFace, addedFace]
        let styledLink (link : Editor.Link) : Bool := link.target == .url styledUrl
        let messageFold (fold : Editor.Foldable) : Bool := fold.key == "item 1: message"
        saw
            (rich.text == plain.text && map == plainMap && others &&
              headerPiece styled talked == headerPiece defaultView talked &&
              rich.spans.filter (·.face == styledFace) ==
                #[{ start, stop := start + 4, face := styledFace }] &&
              rich.spans.filter (·.face != styledFace) == plain.spans &&
              rich.links.filter styledLink ==
                #[{ start, stop := start + 4, target := .url styledUrl }] &&
              rich.links.filter (!styledLink ·) == plain.links &&
              rich.folds.filter messageFold ==
                #[{ start, stop := start + 5, key := "item 1: message", text := "…" }] &&
              rich.folds.filter (!messageFold ·) == plain.folds &&
              rich.stops.isEmpty &&
              rich.indents.isEmpty &&
              plain.spans.all (defaultFaces.contains ·.face) &&
              plain ==
                { text := plain.text, spans := plain.spans, links := plain.links
                  folds := plain.folds })
            s!"{repr rich}" },
    { name :=
        "with a lookup of rendered Markdown, a prompt, a message and a replayed user's message show the description it gives for their index, and an item it has none for is shown as its plain text"
      run := do
        let conversation :=
          { example1 with
            items :=
              #[.prompt "p" none, .message (some "msg-1") "m", .userMessage (some "msg-u1") "u",
                .message (some "msg-2") "plain"] }
        let rendered : Rendered := fun index =>
          if index < 3 then some (markdownishOf s!"R{index}") else none
        let pieceAt (index : Nat) : Option RichText :=
          conversation.items[index]?.map (piece defaultView rendered conversation index)
        let behind (text : String) : RichText :=
          ConversationView.terminated (({ text := "> " } : RichText).append (markdownishOf text))
        saw
            (pieceAt 0 == some (ConversationView.scope "item 0" (behind "R0")) &&
              pieceAt 1 ==
                some
                  (ConversationView.scope "item 1"
                    (ConversationView.terminated (markdownishOf "R1"))) &&
              pieceAt 2 == some (ConversationView.scope "item 2" (behind "R2")) &&
              pieceAt 3 == some { text := "plain\n" })
            s!"{repr (pieceAt 0)}; {repr (pieceAt 3)}" },
    { name :=
        "a message's rendered description lands at the message's place: its align-to stops and its link moved to the message's first byte, the link's target unchanged"
      run := do
        let described : RichText :=
          { text := "a b\n1 2", stops := #[{ offset := 2, x := 17 }, { offset := 6, x := 17 }]
            links := #[{ start := 0, stop := 1, target := .url "https://example.invalid/x" }] }
        let rendered : Rendered := fun index => if index == 1 then some described else none
        let (rich, _) := render defaultView rendered talked
        let start := messageStart talked
        saw
            (rich.stops == #[{ offset := start + 2, x := 17 }, { offset := start + 6, x := 17 }] &&
              rich.links.filter (·.target == .url "https://example.invalid/x") ==
                #[{ start, stop := start + 1, target := .url "https://example.invalid/x" }] &&
              (RichText.bytes rich.text start (start + 7)) == "a b\n1 2")
            s!"{repr rich}" },
    { name :=
        "two rendered messages that each declare a fold code 1 render with the folds item <i>: code 1 and item <j>: code 1, and the header's folds are scoped header"
      run := do
        let two :=
          { example1 with items := #[.message (some "msg-1") "one", .message (some "msg-2") "two"] }
        let folded : ConversationView :=
          { defaultView with
            header := fun header =>
              { defaultView.header header with
                folds := #[{ start := 0, stop := 1, key := "agent", text := "…" }] } }
        let (rich, _) := render folded (markdownish two) two
        saw ((rich.folds.map (·.key)) == #["header: agent", "item 0: code 1", "item 1: code 1"])
            s!"{repr rich.folds}" }]

end AcpTest
