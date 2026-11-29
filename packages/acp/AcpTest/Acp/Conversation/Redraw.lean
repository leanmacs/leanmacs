import Acp.Conversation.Input
import Acp.Conversation.Redraw
import AcpTest.Acp.Conversation.Render
import AcpTest.Support.View

/-!
# Model tests: `Acp/Conversation/Redraw.lean`

`redrawChecks`: the plan of a redraw, item by item. A chunk appended to
the last message writes that message's extent alone, a tool call replaced
mid-conversation writes its item alone and moves the later items by the
length change, a call asked whole writes the call's item
(agent-chat-interface phase 3's **criterion 4**, the plan's half), a call
rewritten keeps its fold's key, so a toggled fold stays toggled once the
buffer merges it (**criterion 1**, the plan's half), a usage event the header
alone, a pushed item one insertion at the transcript's end, before the
input region's marker, no change no write, and the whole text for a record
that with the marker disagrees with the generated part's length (one whose
length alone is it, as a buffer without the marker would have, among
them), holds another count of items or is another conversation's, and
for a next with fewer items than the previous. `whole` writes the render
then the marker over the generated part (agent-chat-interface phase 7).
Stepping through a session's events, a usage event, a long tool call, two
calls asked whole and a permission settled, the plan's writes applied with `RichText.splice` give
exactly the whole render followed by the marker, text and every part
(phase 7's **criterion 6**, the plan's half: no write reaches past the
marker), for the default view and
for a styled one, and the map of rows from the extents is the whole
render's, the items it wrote those `renders` names, and the same for the
default view handed rendered Markdown (`markdownish`). `renders` names the
chunked message alone for a chunk, the call when it is asked whole, nothing for a
usage event, the pushed item for a push, and every item with no previous,
no record or one that disagrees. A chunk to the second of two rendered
messages keeps the first one's toggled fold, its key scoped by its item.
A whole batch in one step plans the header's write and one
insertion, which give the whole render too. The map of rows a command
reads (`rowMapFor`) is the record's when it describes the conversation,
and a fresh render's with no record, a stale count of items or another
conversation's number, and so are the item starts a command reads
(`startsFor`), each a fresh render's piece's place in its text. The record round-trips through its tree. The test driver's root,
`AcpTest/Model.lean`, runs them.
-/

namespace AcpTest

open AgentsApi
open AgentsApiTest
open Editor (RichText)
open Acp.Conversation
open Acp.Conversation.Redraw

/-- `example1` opened in `mode-auto`, prompted and labelled turn 1. -/
def promptedExample : Acp.Conversation :=
  ((example1.opened
            { session := 1, sessionId := Contract.sessionId, mode := some "mode-auto"
              modes := Contract.modes }).prompted
        "Read notes.txt.").sent
    1

/-- `held` after each of `writes`, in order, through the splice rule. -/
def applied (held : RichText) (writes : Array Write) : RichText :=
  writes.foldl (fun rich write => RichText.splice rich write.start write.stop write.piece) held

/-- A conversation's rendered Markdown as a check hands it to the planner:
`Rendered.none` by default, or `markdownish`. -/
abbrev Lookup :=
  Acp.Conversation → Rendered

/-- The description a buffer holds after `whole`'s write over an empty one,
its rendered Markdown `lookup`'s. -/
def wholeText (view : ConversationView) (conversation : Acp.Conversation)
    (lookup : Lookup := fun _ => Rendered.none) : RichText :=
  applied {} (whole view (lookup conversation) conversation 0).writes

/-- The record of `conversation` as `whole` writes it. -/
def shownOf (view : ConversationView) (conversation : Acp.Conversation)
    (lookup : Lookup := fun _ => Rendered.none) : Shown :=
  (whole view (lookup conversation) conversation 0).shown

/-- The plan from `previous`, as `whole` wrote it, to `next`, over the held
text `whole` wrote, `next`'s rendered Markdown `lookup`'s. -/
def planFrom (view : ConversationView) (previous next : Acp.Conversation)
    (lookup : Lookup := fun _ => Rendered.none) : Plan :=
  plan view (lookup next) previous (shownOf view previous lookup) next
    (wholeText view previous lookup).text.utf8ByteSize

/-- The conversations a session steps through: `example1`, its open, its
prompt and its label, then `Fake.conversation`'s events one at a time, a
usage event, a permission request and a 25-line call, then the edit and
the long call asked whole, the request's settling and a note. -/
def stepped : Array Acp.Conversation :=
  let opened :=
    example1.opened
      { session := 1, sessionId := Contract.sessionId, mode := some "mode-auto"
        modes := Contract.modes }
  let prompted := opened.prompted "Read notes.txt."
  let labelled := prompted.sent 1
  let events :=
    conversationEvents ++
      #[.usage 1300 200000 none, .permission 1 (some 1) Contract.call Contract.options,
        .toolCall (printed 25)]
  let afterEvents :=
    events.foldl
      (fun (steps : Array Acp.Conversation) event =>
        steps.push ((steps.back?.getD labelled).apply event))
      #[]
  let edit := (afterEvents.back?.getD labelled).shownWhole "call-edit-1"
  let whole := edit.shownWhole "call-bash-2"
  #[example1, opened, prompted, labelled] ++ afterEvents ++
    #[edit, whole, whole.settle 1 .closed, (whole.settle 1 .closed).noted "session stopped"]

/-- Whether, stepping through `stepped` from `whole`'s write of its first,
each plan's writes applied to the description before give exactly the whole
render of the next, and the map of rows from its record is the whole
render's, each conversation's rendered Markdown `lookup`'s; and each plan
wrote exactly the items `renders` names. -/
def incremental (view : ConversationView) (lookup : Lookup := fun _ => Rendered.none) : Bool :=
  Id.run do
    let some first := stepped[0]? | return false
    let mut held := wholeText view first lookup
    let mut shown := shownOf view first lookup
    let mut previous := first
    for next in stepped.extract 1 stepped.size do
      let length := held.text.utf8ByteSize
      let named := renders (some previous) (some shown) next length
      let made := plan view (lookup next) previous shown next length
      held := applied held made.writes
      shown := made.shown
      previous := next
      let (rendered, map) := render view (lookup next) next
      unless
        held == rendered.append Input.marker && rowMap next shown == map &&
          made.shown.wrote == named do
        return false
    return true

/-- The checks of the redraw plan. -/
def redrawChecks : List Check :=
  [{  name :=
        "a chunk appended to the last message plans one write, over exactly that message's extent, and no header write"
      run := do
        let before := promptedExample.apply (.chunk (some "msg-1") "Do")
        let after := before.apply (.chunk (some "msg-1") "ne.")
        let shown := shownOf defaultView before
        let made := planFrom defaultView before after
        let start := shown.header.bytes + (shown.items[0]?.map (·.bytes)).getD 0
        saw
            (made.writes.map (fun write => (write.start, write.stop)) ==
                #[(start, start + (shown.items[1]?.map (·.bytes)).getD 0)] &&
              (made.writes.map (·.piece.text)) == #["Done.\n"] &&
              made.shown.wrote == #[1] &&
              !made.shown.wroteHeader)
            s!"{repr made}" },
    { name :=
        "a tool call replaced mid-conversation plans one write of that item alone; the later items keep their sizes and their place moves by the length change"
      run := do
        let failed := talked.apply (.toolCall { Fake.editCompleted with status := "failed" })
        let shown := shownOf defaultView talked
        let made := planFrom defaultView talked failed
        let change := (made.shown.items[2]?.map (·.bytes)).getD 0
        let was := (shown.items[2]?.map (·.bytes)).getD 0
        saw
            (made.writes.size == 1 && made.shown.wrote == #[2] && !made.shown.wroteHeader &&
              (made.writes.map (·.start)) == #[(shown.starts[2]?).getD 0] &&
              made.shown.items[3]? == shown.items[3]? &&
              (made.shown.starts[3]?).getD 0 + was == (shown.starts[3]?).getD 0 + change &&
              change + 3 == was)
            s!"{repr made}; was {repr shown}" },
    { name := "asking a tool call whole plans one write of its item"
      run := do
        let made := planFrom defaultView talked (talked.shownWhole "call-edit-1")
        saw (made.writes.size == 1 && made.shown.wrote == #[2] && !made.shown.wroteHeader)
            s!"{repr made}" },
    { name :=
        "a call's fold toggled in the held description is still toggled after the call's status changes and it is spliced again, its key kept, as the buffer's splice merges the held toggles; and a call written for the first time is folded"
      run := do
        let held := wholeText defaultView talked
        let key := "item 2: tool call"
        let toggled :=
          { held with
            folds :=
              held.folds.map fun fold =>
                if fold.key == key then { fold with folded := false } else fold }
        let failed := talked.apply (.toolCall { Fake.editCompleted with status := "failed" })
        let made := planFrom defaultView talked failed
        -- The buffer's splice keeps each surviving key's toggle
        -- (`Fold.merge`), which the pure splice rule leaves to it.
        let spliced := applied toggled made.writes
        let after := { spliced with folds := Editor.Fold.merge toggled.folds spliced.folds }
        let pushed :=
          applied held (planFrom defaultView talked (talked.apply (.toolCall (printed 3)))).writes
        saw
            (made.shown.wrote == #[2] &&
              (after.folds.find? (·.key == key)).map (fun fold => (fold.folded, fold.text)) ==
                some (false, callRow { Fake.editCompleted with status := "failed" } true) &&
              (pushed.folds.find? (·.key == "item 4: tool call")).map (·.folded) == some true)
            s!"{repr after.folds}" },
    { name := "a usage event plans the header's write alone"
      run := do
        let shown := shownOf defaultView talked
        let made := planFrom defaultView talked (talked.apply (.usage 1300 200000 none))
        saw
            ((made.writes.map fun write => (write.start, write.stop)) ==
                #[(0, shown.header.bytes)] &&
              made.shown.wrote.isEmpty &&
              made.shown.wroteHeader)
            s!"{repr made}" },
    { name :=
        "a pushed item plans one insertion at the transcript's end, before the input region's marker, not at the generated part's end"
      run := do
        let length := (wholeText defaultView talked).text.utf8ByteSize
        let made := planFrom defaultView talked (talked.noted "session stopped")
        let transcriptEnd := length - Input.markerBytes
        saw
            ((made.writes.map fun write => (write.start, write.stop, write.piece.text)) ==
                #[(transcriptEnd, transcriptEnd, "-- session stopped\n")] &&
              made.shown.wrote == #[4] &&
              made.shown.items.size == 5)
            s!"{repr made}" },
    { name :=
        "whole's one write is the render's description followed by the input region's marker, over the generated part from 0 to its end"
      run := do
        let made := whole defaultView Rendered.none talked 40
        let (rendered, _) := render defaultView Rendered.none talked
        saw
            ((made.writes.map fun write => (write.start, write.stop, write.piece)) ==
                #[(0, 40, rendered.append Input.marker)] &&
              made.shown.length == rendered.text.utf8ByteSize)
            s!"{repr made}" },
    { name :=
        "a record whose length and the marker's make the generated part's agrees and plans item by item; one whose length alone makes it, as a buffer without the marker would, plans whole"
      run := do
        let shown := shownOf defaultView talked
        let next := talked.noted "x"
        let withMarker :=
          plan defaultView Rendered.none talked shown next (shown.length + Input.markerBytes)
        let without := plan defaultView Rendered.none talked shown next shown.length
        saw
            (shown.agrees talked next (shown.length + Input.markerBytes) &&
              !shown.agrees talked next shown.length &&
              withMarker.shown.wrote == #[4] &&
              !withMarker.shown.wroteHeader &&
              without.writes == (whole defaultView Rendered.none next shown.length).writes)
            s!"{repr withMarker}; {repr without}" },
    { name := "no change plans no write"
      run := do
        let made := planFrom defaultView talked talked
        saw (made.writes.isEmpty && made.shown.wrote.isEmpty && !made.shown.wroteHeader)
            s!"{repr made}" },
    { name :=
        "a record that disagrees with the generated part's length, or holds another count of items, plans the whole text"
      run := do
        let length := (wholeText defaultView talked).text.utf8ByteSize
        let shown := shownOf defaultView talked
        let next := talked.noted "x"
        let longer := plan defaultView Rendered.none talked shown next (length + 1)
        let fewer :=
          plan defaultView Rendered.none talked { shown with items := shown.items.pop } next length
        let whole1 := whole defaultView Rendered.none next (length + 1)
        let whole2 := whole defaultView Rendered.none next length
        saw
            (longer.writes == whole1.writes && longer.shown == whole1.shown &&
              fewer.writes == whole2.writes &&
              fewer.shown == whole2.shown &&
              (whole2.writes.map fun write => (write.start, write.stop)) == #[(0, length)])
            s!"{repr longer}" },
    { name :=
        "a record of another conversation, or a next with fewer items than the previous, plans the whole text of next"
      run := do
        let length := (wholeText defaultView talked).text.utf8ByteSize
        let shown := shownOf defaultView talked
        let next := talked.noted "x"
        let other :=
          plan defaultView Rendered.none talked { shown with number := shown.number + 9 } next
            length
        let shorter := { talked with items := talked.items.pop }
        let shrunk := plan defaultView Rendered.none talked shown shorter length
        let whole1 := whole defaultView Rendered.none next length
        let whole2 := whole defaultView Rendered.none shorter length
        saw
            (other.writes == whole1.writes && other.shown == whole1.shown &&
              shrunk.writes == whole2.writes &&
              shrunk.shown == whole2.shown &&
              shorter.items.size < talked.items.size)
            s!"{repr other}; {repr shrunk}" },
    { name :=
        "stepping through a session's events, a usage event, a long tool call, two calls asked whole and a permission settled, each plan's writes spliced into the text before give exactly the whole render, every part with it, the map of rows is the whole render's and the items written are those renders names, for the default view, a styled one, and the default handed rendered Markdown with a prose span, a stop, a link and a fold code 1 a prompt and a message"
      run := do
        saw (incremental defaultView && incremental styled && incremental defaultView markdownish)
            s!"default {incremental defaultView}, styled {incremental styled}, markdownish {incremental defaultView markdownish}" },
    { name :=
        "renders names the chunked message alone for a chunk, the call alone when it is asked whole, no item for a usage event, the pushed item for a push, and every item with no previous, no record or one that disagrees"
      run := do
        let before := promptedExample.apply (.chunk (some "msg-1") "Do")
        let after := before.apply (.chunk (some "msg-1") "ne.")
        let named (previous next : Acp.Conversation) : Array Nat :=
          renders (some previous) (some (shownOf defaultView previous)) next
            (wholeText defaultView previous).text.utf8ByteSize
        let length := (wholeText defaultView talked).text.utf8ByteSize
        let shown := shownOf defaultView talked
        let all := Array.range talked.items.size
        saw
            (named before after == #[1] && named talked (talked.shownWhole "call-edit-1") == #[2] &&
              named talked (talked.apply (.usage 1300 200000 none)) == #[] &&
              named talked (talked.noted "session stopped") == #[4] &&
              renders none (some shown) talked length == all &&
              renders (some talked) none talked length == all &&
              renders (some talked) (some shown) talked (length + 1) == all)
            s!"chunk {named before after}" },
    { name :=
        "in a conversation of two rendered messages, a chunk to the second, spliced, keeps the first message's fold item 0: code 1 with its toggled state"
      run := do
        let two :=
          { promptedExample with
            items := #[.message (some "msg-1") "one", .message (some "msg-2") "two"] }
        let chunked := two.apply (.chunk (some "msg-2") " more")
        let held := wholeText defaultView two markdownish
        let toggled :=
          { held with
            folds :=
              held.folds.map fun fold =>
                if fold.key == "item 0: code 1" then { fold with folded := true } else fold }
        let made := planFrom defaultView two chunked markdownish
        let after := applied toggled made.writes
        saw
            (made.shown.wrote == #[1] &&
              (after.folds.find? (·.key == "item 0: code 1")).map (·.folded) == some true &&
              (after.folds.find? (·.key == "item 1: code 1")).map (·.folded) == some false)
            s!"{repr after.folds}" },
    { name :=
        "a whole batch in one step, its mode, chunks, calls, usage, title and turn's end, plans the header's write and one insertion, which spliced in turn give exactly the whole render, for the default view and a styled one"
      run := do
        let next := promptedExample.applyBatch { events := conversationEvents }
        let holds (view : ConversationView) : Bool :=
          let made := planFrom view promptedExample next
          let (rendered, map) := render view Rendered.none next
          applied (wholeText view promptedExample) made.writes == rendered.append Input.marker &&
            rowMap next made.shown == map &&
            made.writes.size == 2 &&
            made.shown.wrote == #[1, 2, 3] &&
            made.shown.wroteHeader
        saw (holds defaultView && holds styled)
            s!"default {holds defaultView}, styled {holds styled}" },
    { name :=
        "the map of rows for a conversation is its record's when the record is of that conversation and its count of items, even where a fresh render's differs"
      run := do
        let shown := shownOf defaultView talked
        let taller := { shown with header := { shown.header with rows := shown.header.rows + 1 } }
        let map := rowMapFor defaultView Rendered.none talked (some taller)
        saw
            (map == rowMap talked taller && map != (render defaultView Rendered.none talked).2 &&
              rowMapFor defaultView Rendered.none talked (some shown) ==
                (render defaultView Rendered.none talked).2)
            s!"{map}" },
    { name :=
        "the map of rows for a conversation is a fresh render's when there is no record, when the record holds another count of items, which its own map would truncate, or when it is another conversation's"
      run := do
        let next := talked.noted "x"
        let stale := shownOf defaultView talked
        let taller := { stale with header := { stale.header with rows := stale.header.rows + 1 } }
        let rendered := (render defaultView Rendered.none next).2
        let fresh := rowMapFor defaultView Rendered.none
        saw
            (fresh next none == rendered && fresh next (some stale) == rendered &&
              rowMap next stale != rendered &&
              fresh talked (some { taller with number := taller.number + 9 }) ==
                (render defaultView Rendered.none talked).2)
            s!"{fresh next (some stale)}" },
    { name :=
        "the starts a command reads are the record's when it describes the conversation, and a fresh render's otherwise"
      run := do
        let shown := shownOf defaultView talked
        let moved := { shown with header := { shown.header with bytes := shown.header.bytes + 3 } }
        let header := headerPiece defaultView talked
        let fresh :=
          (pieces defaultView Rendered.none talked).foldl
              (fun (starts, next) piece => (starts.push next, next + piece.text.utf8ByteSize))
              (#[], header.text.utf8ByteSize) |>.1
        let text := (render defaultView Rendered.none talked).1.text
        let holds :=
          (pieces defaultView Rendered.none talked).zip fresh |>.all fun (piece, start) =>
            RichText.bytes text start (start + piece.text.utf8ByteSize) == piece.text
        let starts := startsFor defaultView Rendered.none
        saw
            (starts talked (some moved) == moved.starts && moved.starts != fresh &&
              starts talked none == fresh &&
              starts talked (some { moved with number := moved.number + 9 }) == fresh &&
              starts (talked.noted "x") (some moved) ==
                (startsFor defaultView Rendered.none (talked.noted "x") none) &&
              holds &&
              fresh.size == talked.items.size)
            s!"{starts talked none}" },
    { name := "the record round-trips through its tree"
      run := do
        let shown := (planFrom defaultView talked (talked.shownWhole "call-edit-1")).shown
        saw (Shown.decode shown.encode == some shown && Shown.decode (.nat 1) == none)
            s!"{repr shown}" }]

end AcpTest
