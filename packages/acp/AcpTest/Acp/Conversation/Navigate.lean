import Acp.Conversation.Navigate
import Acp.Conversation.Redraw
import Acp.Conversation.Rendered
import Acp.Conversation.View
import AcpTest.Acp.Conversation.State
import Editor.Markdown.Doc
import Editor.Test.Markdown

/-!
# Model tests: `Acp/Conversation/Navigate.lean`

`navigateChecks`: where a conversation's turns and code blocks are, and the
moves and the copy its commands make (agent-chat-interface phase 4). Over a
conversation of a note, a prompt, a message of `code.md`, a tool call, a
turn's end, a second prompt, a message of `agent-reply.md` and a replayed
user's message, the messages rendered purely by the core's renderer from
the fixtures' canned layers (`Editor.Test.Markdown`): the turns start at
the two prompts and the user's message (**criteria 1 and 2**), `after`
and `before` move between them and stop at either end; the code blocks are
the four fences of `code.md` and `agent-reply.md`'s one, each range the
block's rows with no fence line and no final line feed, an indented block
and a heading none, a fenced prompt's block behind `> `, and none with no
rendered Markdown (**criteria 3 and 4**); the block at the cursor is found
from each of its rows and from an empty fence's one row, and its copy is
its rows and a final line feed, line-wise (**criterion 5**); and a config
view that wraps the rendered description keeps its blocks, moved. The test
driver's root, `AcpTest/Model.lean`, runs them.
-/

namespace AcpTest

open AgentsApi
open AgentsApiTest
open Editor (RichText)
open Acp.Conversation
open Acp.Conversation.Navigate

/-- `fixture`'s document as an item of `example1` renders it, described. -/
def navigateRich (fixture : Editor.Markdown.Cases.Fixture) : RichText :=
  (Editor.Markdown.render (Rendered.options example1.root) fixture.source fixture.layers).richText

/-- A conversation of two turns and a replayed user's message, its two
messages `code.md` and `agent-reply.md` (the module docs). -/
def navigated : Acp.Conversation :=
  { example1 with
    items :=
      #[.note "session started", .prompt "Read the code." (some 1),
        .message (some "msg-1") Editor.Test.Markdown.code.source, .toolCall Fake.editCompleted,
        .turnEnded 1 "end_turn", .prompt "Again." (some 2),
        .message (some "msg-2") Editor.Test.Markdown.agentReply.source,
        .userMessage none "Earlier."] }

/-- `navigated`'s rendered Markdown: its two messages' descriptions. -/
def navigatedRendered : Rendered := fun index =>
  if index == 2 then some (navigateRich Editor.Test.Markdown.code)
  else if index == 6 then some (navigateRich Editor.Test.Markdown.agentReply) else none

/-- The byte each of `conversation`'s items starts at as `view` shows it, a
fresh render's. -/
def navigateStarts (view : ConversationView) (rendered : Rendered)
    (conversation : Acp.Conversation) : Array Nat :=
  Redraw.startsFor view rendered conversation none

/-- The text of each of `blocks` in `text`. -/
def blockTexts (text : String) (blocks : Array (Nat × Nat)) : Array String :=
  blocks.map fun (start, stop) => RichText.bytes text start stop

/-- The start and the end, its line feed left out, of the row of `text`
holding `needle`'s first place. -/
def rowAround (text needle : String) : Nat × Nat :=
  let place := (text.splitOn needle).head!.utf8ByteSize
  let leading := RichText.bytes text 0 place
  let start := leading.utf8ByteSize - ((leading.splitOn "\n").getLast!.utf8ByteSize)
  let rest := RichText.bytes text place text.utf8ByteSize
  (start, place + (rest.splitOn "\n").head!.utf8ByteSize)

/-- The checks of `Acp/Conversation/Navigate.lean`. -/
def navigateChecks : List Check :=
  let starts := navigateStarts defaultView navigatedRendered navigated
  let text := (render defaultView navigatedRendered navigated).1.text
  let turns := turnStarts navigated starts
  let blocks := codeBlocks defaultView navigatedRendered navigated starts
  [{  name :=
        "a turn starts at each prompt's item and at a replayed user's message, and the note and the header belong to none"
      run :=
        saw
          (turns == #[starts[1]!, starts[5]!, starts[7]!] && !turns.contains starts[0]! &&
            !turns.contains 0 &&
            RichText.bytes text turns[0]! (turns[0]! + 16) == "> Read the code." &&
            RichText.bytes text turns[1]! (turns[1]! + 8) == "> Again.")
          s!"{turns} of {starts}" },
    { name :=
        "the next turn is the first that starts after the cursor, the previous the last before it, and none past either end"
      run :=
        saw
          (after turns 0 == some turns[0]! && after turns (turns[0]! + 3) == some turns[1]! &&
            after turns turns[0]! == some turns[1]! &&
            after turns turns[2]! == none &&
            before turns (starts[6]! + 2) == some turns[1]! &&
            before turns turns[1]! == some turns[0]! &&
            before turns turns[0]! == none)
          s!"{turns}" },
    { name :=
        "the code blocks are the fences of each rendered message in buffer order, each its rows with no fence line and no final line feed, and no indented block or heading"
      run :=
        let texts := blockTexts text blocks
        saw
          (texts ==
              #["fn main() {\n    let x = 1;\n}", "{\"a\": 1}", "plain text", "fn f() {}",
                "fn shown(text: &str) -> String {\n    text.to_owned()\n}"] &&
            !texts.any (·.contains "indented") &&
            blocks.all fun (start, _) => start ≥ starts[2]!)
          s!"{texts}" },
    { name :=
        "a prompt whose text is a fence finds its block behind `> `, two bytes into its row, and with no rendered Markdown there are none"
      run :=
        let fenced : Acp.Conversation :=
          { example1 with items := #[.prompt Editor.Test.Markdown.code.source (some 1)] }
        let rendered : Rendered := fun index =>
          if index == 0 then some (navigateRich Editor.Test.Markdown.code) else none
        let fencedStarts := navigateStarts defaultView rendered fenced
        let found := codeBlocks defaultView rendered fenced fencedStarts
        let fencedText := (render defaultView rendered fenced).1.text
        saw
          (found[0]?.map (·.1) == some (fencedStarts[0]! + 2) &&
            (blockTexts fencedText found)[0]? == some "fn main() {\n    let x = 1;\n}" &&
            codeBlocks defaultView Rendered.none navigated
                (navigateStarts defaultView Rendered.none navigated) ==
              #[])
          s!"{found} of {fencedStarts}" },
    { name :=
        "the next code block is the first that starts after the cursor, the previous the last before it, from inside a block its own start, and none past either end"
      run :=
        let firsts := blocks.map (·.1)
        saw
          (after firsts 0 == some firsts[0]! && after firsts firsts[0]! == some firsts[1]! &&
            after firsts firsts[4]! == none &&
            before firsts (firsts[0]! + 5) == some firsts[0]! &&
            before firsts firsts[1]! == some firsts[0]! &&
            before firsts firsts[0]! == none)
          s!"{firsts}" },
    { name :=
        "the code block at the cursor is found from each of its rows and none from the row before it or an indented block's, an empty fence from its one row, and its copy is its rows and a final line feed, line-wise"
      run :=
        let row (needle : String) := rowAround text needle
        let found (needle : String) := codeAt blocks (row needle).1 (row needle).2
        let rust := blocks[0]?
        let foldsText := (navigateRich Editor.Test.Markdown.folds).text
        let foldsBlocks :=
          ((navigateRich Editor.Test.Markdown.folds).folds.filter
                (Editor.Markdown.isCodeKey ·.key)).map
            fun fold => (fold.start, fold.stop)
        let empty := foldsBlocks[2]!
        saw
          (rust.isSome && found "fn main() {" == rust && found "    let x = 1;" == rust &&
            found "}\n\n{\"a\"" == rust &&
            codeAt blocks (rust.get!.1 - 1) (rust.get!.1 - 1) == none &&
            (text.splitOn "\nindented code\nsecond row\n").length == 2 &&
            found "indented code" == none &&
            found "second row" == none &&
            codeAt foldsBlocks empty.1 empty.1 == some empty &&
            copied text rust.get! ==
              { text := "fn main() {\n    let x = 1;\n}\n", linewise := true } &&
            copiedLines (copied text rust.get!) == 3 &&
            copied foldsText empty == { text := "\n", linewise := true } &&
            copiedLines (copied foldsText empty) == 1)
          s!"{blocks}" },
    { name :=
        "a config view that puts a line before the rendered description keeps its code blocks, moved by that line"
      run :=
        let wrapped : ConversationView :=
          { defaultView with
            message := fun _ rendered => (ConversationView.lines #["intro"]).append rendered }
        let wrappedStarts := navigateStarts wrapped navigatedRendered navigated
        let moved := codeBlocks wrapped navigatedRendered navigated wrappedStarts
        let wrappedText := (render wrapped navigatedRendered navigated).1.text
        saw
          (blockTexts wrappedText moved == blockTexts text blocks &&
            moved[0]?.map (·.1) == some (wrappedStarts[2]! + "intro\n".utf8ByteSize))
          s!"{moved}" }]

end AcpTest
