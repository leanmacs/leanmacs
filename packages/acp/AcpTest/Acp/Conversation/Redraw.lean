import Acp.Conversation.Redraw
import AcpTest.Acp.Conversation.Render
import AcpTest.Support.View

/-!
# Model tests: `Acp/Conversation/Redraw.lean`

`redrawChecks`: the plan of a redraw, item by item. A chunk appended to
the last message writes that message's extent alone, a tool call replaced
mid-conversation writes its item alone and moves the later items by the
length change, a toggle writes the call's item, a usage event the header
alone, a pushed item one insertion at the held text's end, no change no
write, and the whole text for a record that disagrees with the held
length, holds another count of items or is another conversation's, and
for a next with fewer items than the previous.
Stepping through a session's events, a toggle, a usage event and a
permission settled, the plan's writes applied with `RichText.splice` give
exactly the whole render, text and every part, for the default view and
for a styled one, and the map of rows from the extents is the whole
render's. A whole batch in one step plans the header's write and one
insertion, which give the whole render too. The map of rows a command
reads (`rowMapFor`) is the record's when it describes the conversation,
and a fresh render's with no record, a stale count of items or another
conversation's number. The record round-trips through its tree. The test driver's root,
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

/-- The description a buffer holds after `whole`'s write over an empty one. -/
def wholeText (view : ConversationView) (conversation : Acp.Conversation) : RichText :=
  applied {} (whole view conversation 0).writes

/-- The record of `conversation` as `whole` writes it. -/
def shownOf (view : ConversationView) (conversation : Acp.Conversation) : Shown :=
  (whole view conversation 0).shown

/-- The plan from `previous`, as `whole` wrote it, to `next`, over the held
text `whole` wrote. -/
def planFrom (view : ConversationView) (previous next : Acp.Conversation) : Plan :=
  plan view previous (shownOf view previous) next (wholeText view previous).text.utf8ByteSize

/-- The conversations a session steps through: `example1`, its open, its
prompt and its label, then `Fake.conversation`'s events one at a time, the
call unfolded, a usage event, a permission request and its settling. -/
def stepped : Array Acp.Conversation :=
  let opened :=
    example1.opened
      { session := 1, sessionId := Contract.sessionId, mode := some "mode-auto"
        modes := Contract.modes }
  let prompted := opened.prompted "Read notes.txt."
  let labelled := prompted.sent 1
  let events :=
    conversationEvents ++
      #[.usage 1300 200000 none, .permission 1 (some 1) Contract.call Contract.options]
  let afterEvents :=
    events.foldl
      (fun (steps : Array Acp.Conversation) event =>
        steps.push ((steps.back?.getD labelled).apply event))
      #[]
  let toggled := (afterEvents.back?.getD labelled).toggled "call-edit-1"
  #[example1, opened, prompted, labelled] ++ afterEvents ++
    #[toggled, toggled.settle 1 .closed, (toggled.settle 1 .closed).noted "session stopped"]

/-- Whether, stepping through `stepped` from `whole`'s write of its first,
each plan's writes applied to the description before give exactly the whole
render of the next, and the map of rows from its record is the whole
render's. -/
def incremental (view : ConversationView) : Bool :=
  Id.run do
    let some first := stepped[0]? | return false
    let mut held := wholeText view first
    let mut shown := shownOf view first
    let mut previous := first
    for next in stepped.extract 1 stepped.size do
      let made := plan view previous shown next held.text.utf8ByteSize
      held := applied held made.writes
      shown := made.shown
      previous := next
      let (rendered, map) := render view next
      unless held == rendered && rowMap next shown == map do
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
    { name := "toggling a tool call plans one write of its item"
      run := do
        let made := planFrom defaultView talked (talked.toggled "call-edit-1")
        saw (made.writes.size == 1 && made.shown.wrote == #[2] && !made.shown.wroteHeader)
            s!"{repr made}" },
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
    { name := "a pushed item plans one insertion at the held text's end"
      run := do
        let length := (wholeText defaultView talked).text.utf8ByteSize
        let made := planFrom defaultView talked (talked.noted "session stopped")
        saw
            ((made.writes.map fun write => (write.start, write.stop, write.piece.text)) ==
                #[(length, length, "-- session stopped\n")] &&
              made.shown.wrote == #[4] &&
              made.shown.items.size == 5)
            s!"{repr made}" },
    { name := "no change plans no write"
      run := do
        let made := planFrom defaultView talked talked
        saw (made.writes.isEmpty && made.shown.wrote.isEmpty && !made.shown.wroteHeader)
            s!"{repr made}" },
    { name :=
        "a record that disagrees with the held length, or holds another count of items, plans the whole text"
      run := do
        let length := (wholeText defaultView talked).text.utf8ByteSize
        let shown := shownOf defaultView talked
        let next := talked.noted "x"
        let longer := plan defaultView talked shown next (length + 1)
        let fewer := plan defaultView talked { shown with items := shown.items.pop } next length
        let whole1 := whole defaultView next (length + 1)
        let whole2 := whole defaultView next length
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
        let other := plan defaultView talked { shown with number := shown.number + 9 } next length
        let shorter := { talked with items := talked.items.pop }
        let shrunk := plan defaultView talked shown shorter length
        let whole1 := whole defaultView next length
        let whole2 := whole defaultView shorter length
        saw
            (other.writes == whole1.writes && other.shown == whole1.shown &&
              shrunk.writes == whole2.writes &&
              shrunk.shown == whole2.shown &&
              shorter.items.size < talked.items.size)
            s!"{repr other}; {repr shrunk}" },
    { name :=
        "stepping through a session's events, a toggle, a usage event and a permission settled, each plan's writes spliced into the text before give exactly the whole render, every part with it, and the map of rows is the whole render's, for the default view and a styled one"
      run := do
        saw (incremental defaultView && incremental styled)
            s!"default {incremental defaultView}, styled {incremental styled}" },
    { name :=
        "a whole batch in one step, its mode, chunks, calls, usage, title and turn's end, plans the header's write and one insertion, which spliced in turn give exactly the whole render, for the default view and a styled one"
      run := do
        let next := promptedExample.applyBatch { events := conversationEvents }
        let holds (view : ConversationView) : Bool :=
          let made := planFrom view promptedExample next
          let (rendered, map) := render view next
          applied (wholeText view promptedExample) made.writes == rendered &&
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
        let map := rowMapFor defaultView talked (some taller)
        saw
            (map == rowMap talked taller && map != (render defaultView talked).2 &&
              rowMapFor defaultView talked (some shown) == (render defaultView talked).2)
            s!"{map}" },
    { name :=
        "the map of rows for a conversation is a fresh render's when there is no record, when the record holds another count of items, which its own map would truncate, or when it is another conversation's"
      run := do
        let next := talked.noted "x"
        let stale := shownOf defaultView talked
        let taller := { stale with header := { stale.header with rows := stale.header.rows + 1 } }
        let rendered := (render defaultView next).2
        saw
            (rowMapFor defaultView next none == rendered &&
              rowMapFor defaultView next (some stale) == rendered &&
              rowMap next stale != rendered &&
              rowMapFor defaultView talked (some { taller with number := taller.number + 9 }) ==
                (render defaultView talked).2)
            s!"{rowMapFor defaultView next (some stale)}" },
    { name := "the record round-trips through its tree"
      run := do
        let shown := (planFrom defaultView talked (talked.toggled "call-edit-1")).shown
        saw (Shown.decode shown.encode == some shown && Shown.decode (.nat 1) == none)
            s!"{repr shown}" }]

end AcpTest
