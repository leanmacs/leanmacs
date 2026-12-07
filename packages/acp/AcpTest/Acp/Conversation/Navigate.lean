import Acp.Conversation.Navigate
import AcpTest.Check

/-!
# Model tests: `Acp/Conversation/Navigate.lean`

`navigateChecks`: the moves and the copy the chat's code commands make
(agent-chat-interface phase 4), over block ranges given directly, as the
chat reads them from a REPL buffer's code folds (`Acp.Repl.codeBlocks`),
in a text of two fenced blocks and an empty fence: `after` and `before`
go to the first position strictly after the cursor and the last strictly
before it, from inside a block to its own start, and to none past either
end (**criteria 3 and 4**); the block at the cursor is found from each of
its rows and from an empty fence's one row, and none from a row outside
every block; and its copy is its rows and a final line feed, line-wise,
an empty fence one empty line (**criterion 5**). Where the blocks are,
and the turns, is the REPL's and the backend's (`ReplTest.navigateChecks`,
`AcpTest.replKeysChecks`). The test driver's root, `AcpTest/Model.lean`,
runs them.
-/

namespace AcpTest

open Editor (RichText)
open Acp.Conversation.Navigate

/-- A buffer's text holding two fenced blocks and an empty fence. -/
def navigatedText : String :=
  "intro\n```rust\nfn main() {\n    let x = 1;\n}\n```\nbetween\n```\nfn f() {}\n```\n```\n```\nend\n"

/-- The byte `needle` first starts at in `navigatedText`. -/
def navigatedAt (needle : String) : Nat :=
  (navigatedText.splitOn needle).head!.utf8ByteSize

/-- The rust block's range: its rows, no fence line and no final line feed. -/
def rustBlock : Nat × Nat :=
  (navigatedAt "fn main", navigatedAt "}\n```\nbetween" + 1)

/-- The second block's range. -/
def secondBlock : Nat × Nat :=
  (navigatedAt "fn f()", navigatedAt "fn f()" + "fn f() {}".utf8ByteSize)

/-- The empty fence's range: empty, at its one row's start. -/
def emptyBlock : Nat × Nat :=
  (navigatedAt "```\nend", navigatedAt "```\nend")

/-- The blocks of `navigatedText`, in buffer order. -/
def navigatedBlocks : Array (Nat × Nat) :=
  #[rustBlock, secondBlock, emptyBlock]

/-- The start and the end, its line feed left out, of the row of
`navigatedText` holding `needle`'s first place. -/
def navigatedRow (needle : String) : Nat × Nat :=
  let place := navigatedAt needle
  let leading := RichText.bytes navigatedText 0 place
  let start := leading.utf8ByteSize - ((leading.splitOn "\n").getLast!.utf8ByteSize)
  let rest := RichText.bytes navigatedText place navigatedText.utf8ByteSize
  (start, place + (rest.splitOn "\n").head!.utf8ByteSize)

/-- The checks of `Acp/Conversation/Navigate.lean`. -/
def navigateChecks : List Check :=
  let firsts := navigatedBlocks.map (·.1)
  let found (needle : String) :=
    codeAt navigatedBlocks (navigatedRow needle).1 (navigatedRow needle).2
  [{  name :=
        "the next position is the first strictly after the cursor, the previous the last strictly before it, from inside a block its own start, and none past either end or of none"
      run :=
        saw
          (after firsts 0 == some firsts[0]! && after firsts firsts[0]! == some firsts[1]! &&
            after firsts (firsts[0]! + 3) == some firsts[1]! &&
            after firsts firsts[2]! == none &&
            before firsts (firsts[0]! + 5) == some firsts[0]! &&
            before firsts firsts[1]! == some firsts[0]! &&
            before firsts firsts[0]! == none &&
            after #[] 0 == none &&
            before #[] 9 == none)
          s!"{firsts}" },
    { name :=
        "the code block at the cursor is found from each of its rows and none from a row outside every block, and an empty fence from its one row"
      run :=
        saw
          (RichText.bytes navigatedText rustBlock.1 rustBlock.2 ==
              "fn main() {\n    let x = 1;\n}" &&
            found "fn main() {" == some rustBlock &&
            found "    let x = 1;" == some rustBlock &&
            found "}\n```\nbetween" == some rustBlock &&
            found "```rust" == none &&
            found "between" == none &&
            found "fn f()" == some secondBlock &&
            found "intro" == none &&
            codeAt navigatedBlocks emptyBlock.1 emptyBlock.1 == some emptyBlock)
          s!"{navigatedBlocks}" },
    { name :=
        "a block's copy is its rows and a final line feed, line-wise, an empty fence one empty line, and its lines are counted by line feed"
      run :=
        saw
          (copied navigatedText rustBlock ==
              { text := "fn main() {\n    let x = 1;\n}\n", linewise := true } &&
            copiedLines (copied navigatedText rustBlock) == 3 &&
            copied navigatedText secondBlock == { text := "fn f() {}\n", linewise := true } &&
            copied navigatedText emptyBlock == { text := "\n", linewise := true } &&
            copiedLines (copied navigatedText emptyBlock) == 1)
          s!"{repr (copied navigatedText rustBlock).text}" }]

end AcpTest
