import Acp.Conversation.Render
import Editor.KillRing
import Editor.Markdown.Description

/-!
# Where a conversation's turns and code blocks are

What the conversation's turn and code-block commands read
(`agent-next-turn`, `agent-previous-turn`, `agent-next-code`,
`agent-previous-code`, `agent-copy-code`; `Acp/Conversation.lean`), pure.
Every position is a byte of the buffer as the conversation's items were
last written, from the byte each item starts at (`Redraw.startsFor`: the
extents record's, or a fresh render's when the record is stale), so no
command renders to find one.

- **A turn** starts at the first byte of a prompt's item: a `.prompt`, or
  a `.userMessage` replayed from a loaded session's history, which is
  shown as a prompt is (`isTurnStart`, `turnStarts`). That byte is the
  start of the item's first row. The items before the first prompt (the
  session's start note) belong to no turn.
- **A code block** is a fold that a prompt's or a message's own
  description (`itemLines`, before its keys are scoped) keys with the core
  Markdown's code key (`Markdown.isCodeKey`), moved to the item's start
  (`codeBlocks`). The core's renderer declares one over exactly a fenced
  block's content rows, its fence lines left out and its last line feed
  dropped, so a block's range is its rows. An indented block declares no
  fold, so it is none. A config view that wraps or returns the rendered
  description keeps its folds, and so its code blocks; one that builds
  its own text has none.
- **Moving** (`after`, `before`) goes to the first position strictly after
  the cursor's head, or the last strictly before it, and to none past
  either end: the commands never wrap. So `before` from inside a turn or a
  block goes to its own start, and from its start to the one before.
- **The code block at the cursor** (`codeAt`) is the first whose range
  meets the cursor's row, so a cursor anywhere on its rows finds it, and
  on its placeholder when it is folded; an empty fence's range, empty at
  its one row's start, is found from that row.
- **What is copied** (`copied`) is the block's bytes and a final line
  feed, line-wise, as a yank of those rows would be; an empty fence is one
  empty line.

Pinned by `AcpTest.navigateChecks`.
-/

namespace Acp.Conversation.Navigate

open AgentsApi
open Editor (RichText Register)

/-- Whether `item` begins a turn: a prompt, or a replayed user's message
(the module docs). -/
def isTurnStart : Item → Bool
  | .prompt .. => true
  | .userMessage .. => true
  | _ => false

/-- The byte each turn of `conversation` starts at, in order, from `starts`,
the byte each item starts at (the module docs). -/
def turnStarts (conversation : Conversation) (starts : Array Nat) : Array Nat :=
  (conversation.items.zip starts).filterMap fun (item, start) =>
    if isTurnStart item then some start else none

/-- The range of each code block of `conversation` as `view` shows it, its
prompts and messages from `rendered`, in buffer order, from `starts`, the
byte each item starts at (the module docs). -/
def codeBlocks (view : ConversationView) (rendered : Rendered) (conversation : Conversation)
    (starts : Array Nat) : Array (Nat × Nat) :=
  conversation.items.zipIdx.foldl
    (fun blocks (item, index) =>
      match markdownOf? item, starts[index]? with
      | some _, some start =>
        let folds :=
          ((itemLines view rendered conversation index item).folds.filter fun fold =>
                Editor.Markdown.isCodeKey fold.key).insertionSort
            fun a b => a.start < b.start
        blocks ++ folds.map fun fold => (start + fold.start, start + fold.stop)
      | _, _ => blocks)
    #[]

/-- The first of `positions`, in order, strictly after `head`, if any. -/
def after (positions : Array Nat) (head : Nat) : Option Nat :=
  positions.find? (· > head)

/-- The last of `positions`, in order, strictly before `head`, if any. -/
def before (positions : Array Nat) (head : Nat) : Option Nat :=
  (positions.filter (· < head)).back?

/-- The first of `blocks` whose range meets the row from `lineStart` to
`lineStop`, its line feed left out (the module docs). -/
def codeAt (blocks : Array (Nat × Nat)) (lineStart lineStop : Nat) : Option (Nat × Nat) :=
  blocks.find? fun (start, stop) => start ≤ lineStop && lineStart ≤ stop

/-- The register a copy of `block` of the buffer text `text` sets: its bytes
and a final line feed, line-wise (the module docs). -/
def copied (text : String) (block : Nat × Nat) : Register :=
  { text := RichText.bytes text block.1 block.2 ++ "\n", linewise := true }

/-- The number of lines `register`, a copy's, holds: one a line feed. -/
def copiedLines (register : Register) : Nat :=
  register.text.foldl (fun count char => if char == '\n' then count + 1 else count) 0

end Acp.Conversation.Navigate
