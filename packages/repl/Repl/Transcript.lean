import ReplApi.Event

/-!
# A REPL's transcript

What a REPL buffer shows above its marker (docs/design/repl.md, "The REPL
buffer"), as plain data, pure: blocks in order, each the items a session
sent before its first input (`Block.opening`), a turn (`Block.turn`: the
input sent, its items and how it ended), or a note of the REPL's own
(`Block.note`: the session's end, a restart). How it is drawn is
`Repl/Render.lean`'s.

- **A send** (`send`) adds a turn holding the input, not yet started. The
  turn is drawn at once, so the input is shown before the backend takes it.
- **An event is applied** (`apply`):
  - `turnStarted` marks the first waiting turn, one neither started nor
    closed, as started;
  - `add` puts the item in the turn in flight, one started and not ended;
    with none, it is an opening item, put before the waiting turns at the
    end, so an item the backend sent before it took the input stays above
    it (the protocol lets the two cross on the long poll);
  - `append` extends the item of its id, and `replace` puts the item in the
    place of the one of its id, wherever it is. Each reaches the last item
    of its id alone: ids are unique within a session, and a later session's
    items come after an earlier one's, so this is the current session's
    item, and an earlier session's of the same id (a fresh session numbers
    its items from the start again) is never changed;
  - `turnEnded` sets the ending of the turn in flight;
  - `ended` closes every turn not yet ended (`close`, with
    `sessionEndedWords`) and adds the note `session ended: <how>`
    (`Ending.words`);
  - `status` changes nothing here: its fields are the record's.
- **A close** (`close why`) ends every turn not yet ended, waiting or in
  flight, `failed: <why>`: the REPL closes a turn whose input the backend
  refused (`notTakenWords`) and every turn of a session that has ended
  (`sessionEndedWords`). A closed turn is never matched again, so a later
  session's start and items go to its own turn, never to a turn an earlier
  session left open.
- **A note** (`note`) adds a note; **a clear** (`clear`) empties the
  blocks, keeping the queue and its pause.
- **The queue** (`queued`, `paused`): the inputs sent while a turn was in
  flight, oldest first, drawn after the blocks and not yet turns.
  `enqueue` appends one, `dequeue?` takes the oldest off, `pauseQueue`
  pauses it and `clearQueue` empties and unpauses it, saying how many it
  held. Which input goes when, and when the queue pauses, is
  `Repl/Record.lean`'s. No send, note, close or event touches the queue:
  each of them changes the blocks alone.

Turns are numbered from 0 in the order they were sent (`turns`): a landing
names its turn by that number (`Repl/Landing.lean`).

Pinned by `ReplTest.transcriptChecks`.
-/

namespace Repl

open ReplApi

/-- One evaluation: the input sent, the items it gave, and how it ended. -/
structure Turn where
  /-- The input sent. -/
  input : String
  /-- Whether the backend took it: its `turnStarted` came. -/
  started : Bool := false
  /-- The items it gave, in order. -/
  items : Array Item := #[]
  /-- How it ended, once it has. -/
  ending : Option TurnEnding := none
  deriving DecidableEq, Repr, Inhabited

/-- Whether `turn` is in flight: started and not ended. -/
def Turn.inFlight (turn : Turn) : Bool :=
  turn.started && turn.ending.isNone

/-- Whether `turn` waits for the backend to take it: not started and not
closed. -/
def Turn.waiting (turn : Turn) : Bool :=
  !turn.started && turn.ending.isNone

/-- One block of a transcript (the module docs). -/
inductive Block where
  /-- Items a session sent outside any turn: before its first input. -/
  | opening (items : Array Item)
  /-- A turn. -/
  | turn (turn : Turn)
  /-- A note of the REPL's own. -/
  | note (text : String)
  deriving DecidableEq, Repr, Inhabited

/-- What a REPL buffer shows above its marker (the module docs). -/
structure Transcript where
  /-- The blocks, in order. -/
  blocks : Array Block := #[]
  /-- The inputs sent while a turn was in flight, waiting to be sent, oldest
  first. -/
  queued : Array String := #[]
  /-- Whether the queue is paused: nothing of it is sent until it is
  resumed. -/
  paused : Bool := false
  deriving DecidableEq, Repr, Inhabited

/-- A session's ending in words: `stopped`, `exited <code>` or
`failed: <words>`. -/
def Ending.words : Ending → String
  | .stopped => "stopped"
  | .exited code => s!"exited {code}"
  | .failed words => s!"failed: {words}"

namespace Transcript

/-- The turns of `transcript`, in the order they were sent: a turn's number
is its index here. -/
def turns (transcript : Transcript) : Array Turn :=
  transcript.blocks.filterMap fun
    | .turn turn => some turn
    | _ => none

/-- `transcript` with the input `text` sent: a turn not yet started. -/
def send (transcript : Transcript) (text : String) : Transcript :=
  { transcript with blocks := transcript.blocks.push (.turn { input := text }) }

/-- The words a turn the backend never took is closed with. -/
def notTakenWords : String :=
  "not taken"

/-- The words a turn is closed with when its session ends before it does. -/
def sessionEndedWords : String :=
  "the session ended"

/-- `transcript` with every turn not yet ended closed, its ending
`failed: <why>` (the module docs). -/
def close (transcript : Transcript) (why : String) : Transcript :=
  { transcript with
    blocks :=
      transcript.blocks.map fun
        | .turn turn =>
          if turn.ending.isNone then .turn { turn with ending := some (.failed why) }
          else .turn turn
        | block => block }

/-- `transcript` with the note `text`. -/
def note (transcript : Transcript) (text : String) : Transcript :=
  { transcript with blocks := transcript.blocks.push (.note text) }

/-- The transcript's blocks emptied, its queue and its pause kept. -/
def clear (transcript : Transcript) : Transcript :=
  { transcript with blocks := #[] }

/-- `transcript` with `text` queued after the inputs queued already. -/
def enqueue (transcript : Transcript) (text : String) : Transcript :=
  { transcript with queued := transcript.queued.push text }

/-- The oldest queued input and `transcript` without it, if one is
queued. -/
def dequeue? (transcript : Transcript) : Option (String × Transcript) :=
  transcript.queued[0]?.map fun text =>
    (text, { transcript with queued := transcript.queued.extract 1 })

/-- `transcript` with its queue paused. -/
def pauseQueue (transcript : Transcript) : Transcript :=
  { transcript with paused := true }

/-- `transcript` with its queue emptied and unpaused, and how many inputs
were queued. -/
def clearQueue (transcript : Transcript) : Transcript × Nat :=
  ({ transcript with
      queued := #[], paused := false },
    transcript.queued.size)

/-- `blocks` with the first block that `pick` changes changed. -/
private def changeFirst (blocks : Array Block) (pick : Block → Option Block) : Array Block :=
  match blocks.findIdx? (fun block => (pick block).isSome) with
  | some index =>
    match blocks[index]?.bind pick with
    | some block => blocks.set! index block
    | none => blocks
  | none => blocks

/-- `blocks` with the last block that `pick` changes changed. -/
private def changeLast (blocks : Array Block) (pick : Block → Option Block) : Array Block :=
  (changeFirst blocks.reverse pick).reverse

/-- `transcript` with the item `item` added (the module docs). -/
private def add (transcript : Transcript) (item : Item) : Transcript :=
  let blocks := transcript.blocks
  if
      blocks.any
        (fun
          | .turn turn => turn.inFlight
          | _ => false) then
    { transcript with
      blocks :=
        changeLast blocks fun
          | .turn turn =>
            if turn.inFlight then some (.turn { turn with items := turn.items.push item }) else none
          | _ => none }
  else
    -- An opening item: before the turns waiting at the end.
    let waiting :=
      (blocks.toList.reverse.takeWhile fun
          | .turn turn => turn.waiting
          | _ => false).length
    let at_ := blocks.size - waiting
    let before := blocks.extract 0 at_
    let after := blocks.extract at_ blocks.size
    let before :=
      match before.back? with
      | some (.opening items) => before.pop.push (.opening (items.push item))
      | _ => before.push (.opening #[item])
    { transcript with blocks := before ++ after }

/-- `items` with the last item of `id` changed by `change`, if one is of
it. -/
private def changeLastItem (items : Array Item) (id : String) (change : Item → Item) :
    Option (Array Item) :=
  (items.reverse.findIdx? (·.id == id)).map fun back =>
    let index := items.size - 1 - back
    items.modify index change

/-- `transcript` with the last item of `id` changed by `change`: the last item
of `id` in the last block that holds one (the module docs). -/
private def changeItem (transcript : Transcript) (id : String) (change : Item → Item) :
    Transcript :=
  { transcript with
    blocks :=
      changeLast transcript.blocks fun
        | .opening items => (changeLastItem items id change).map .opening
        | .turn turn =>
          (changeLastItem turn.items id change).map fun items => .turn { turn with items }
        | _ => none }

/-- `transcript` with `event` applied (the module docs). -/
def apply (transcript : Transcript) : Event → Transcript
  | .add item => transcript.add item
  | .append id text =>
    transcript.changeItem id fun item => { item with content := item.content.append text }
  | .replace item => transcript.changeItem item.id fun _ => item
  | .turnStarted =>
    { transcript with
      blocks :=
        changeFirst transcript.blocks fun
          | .turn turn => if turn.waiting then some (.turn { turn with started := true }) else none
          | _ => none }
  | .turnEnded ending =>
    { transcript with
      blocks :=
        changeLast transcript.blocks fun
          | .turn turn =>
            if turn.inFlight then some (.turn { turn with ending := some ending }) else none
          | _ => none }
  | .status _ => transcript
  | .ended how => (transcript.close sessionEndedWords).note s!"session ended: {Ending.words how}"

/-- `transcript` with every event of `batch` applied, in order. -/
def applyBatch (transcript : Transcript) (batch : Batch) : Transcript :=
  batch.events.foldl apply transcript

end Transcript

end Repl
