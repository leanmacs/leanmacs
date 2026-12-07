import Editor.KillRing
import Editor.RichText

/-!
# Moving between code blocks, and copying one

What the chat's code commands read (`agent-next-code`,
`agent-previous-code`, `agent-copy-code`; `Acp/Conversation.lean`), pure,
over the code blocks of a REPL buffer, each a byte range read from the
buffer's code folds (`Acp.Repl.codeBlocks`, `Acp/Repl/Keys.lean`): the
core's renderer declares one over exactly a fenced block's content rows,
its fence lines left out and its last line feed dropped, so a block's
range is its rows. The chat's turns are the REPL's (`repl-next-turn`,
`repl-previous-turn`).

- **Moving** (`after`, `before`) goes to the first position strictly after
  the cursor's head, or the last strictly before it, and to none past
  either end: the commands never wrap. So `before` from inside a block
  goes to its own start, and from its start to the one before.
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

open Editor (RichText Register)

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
