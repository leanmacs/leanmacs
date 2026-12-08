import Acp.Conversation
import Acp.Repl.Keys
import AcpTest.Check

/-!
# Model tests: `Acp/Repl/Keys.lean`

`replKeysChecks`: the minor mode `agent-chat` and what its keys read, pure
(repl-mode phase 6, D11 and D12). The mode's roles and localleader keys are
exactly `activate` and `p k ] [ y o } { w` (the last three
agent-launcher-and-list phase 5's), each the command of
`Acp/Conversation.lean` of that name, it fills no item role, so the turn
keys and Vim's `j` and `k` stay the REPL's and Vim's, and it binds none of
the REPL's localleader keys; the code blocks are the folds scoped by item
as `ReplApi.Layout` lays them out whose inner key is the core Markdown's
code key, in buffer order, every other fold skipped; and the tool call on
a row is the item of a fold covering it whose id is a call's, live or
replayed, none off a call, the calls' fold keys built from the item ids
`Acp/Repl/Map.lean` writes (`callItemId`).
-/

namespace AcpTest

open Editor
open Acp.Repl

/-- A fold over `start` to `stop`, keyed `key`, covering the rows `first` to
`last`. -/
def coveredFold (key : String) (start stop first last : Nat) : Fold.Covered :=
  ({ start, stop, key, text := "" }, first, last)

/-- The key of the fold over the tool call `id`'s item, replayed when
`replayed`, its id written by `Acp/Repl/Map.lean`'s encoder and keyed as
the REPL keys an item's (`ReplApi.Layout`). -/
def callFoldKey (replayed : Bool) (id : String) : String :=
  ReplApi.Layout.foldKey (ReplApi.Layout.itemKey (callItemId replayed id) 0) id

/-- A REPL buffer's folds: a reply's code blocks `2` and `1`, a heading's,
an unscoped one, a tool call's and a replayed tool call's. -/
def chatFolds : Array Fold.Covered :=
  #[coveredFold (ReplApi.Layout.foldKey "1/message/m#0" (Editor.Markdown.codeKey 2)) 90 110 9 10,
    coveredFold (ReplApi.Layout.foldKey "1/message/m#0" (Editor.Markdown.codeKey 1)) 40 60 4 5,
    coveredFold (ReplApi.Layout.foldKey "1/message/m#0" "heading 1") 0 120 0 11,
    coveredFold (Editor.Markdown.codeKey 1) 200 210 20 20,
    coveredFold (callFoldKey false "call-edit-1") 130 170 13 16,
    coveredFold (callFoldKey true "call-r") 180 190 18 18]

/-- The checks of `Acp/Repl/Keys.lean`. -/
def replKeysChecks : List Check :=
  [{  name :=
        "agent-chat's activate is agent-activate and its localleader keys exactly p k ] [ y o } { w, each the command of that name: } and { the next and previous session, w the next waiting one"
      run := do
        let expected :=
          [("p", Acp.Conversation.promptName), ("k", Acp.Conversation.stopName),
            ("]", Acp.Conversation.nextCodeName), ("[", Acp.Conversation.previousCodeName),
            ("y", Acp.Conversation.copyCodeName), ("o", Acp.Conversation.SettingsMenu.name),
            ("}", Acp.Conversation.nextSessionName), ("{", Acp.Conversation.previousSessionName),
            ("w", Acp.Conversation.nextWaitingName)]
        saw
            (chatMode.name == chatModeName && chatModeName == "agent-chat" &&
              chatMode.roles == [(Role.activate, Acp.Conversation.activateName)] &&
              chatMode.locals == expected &&
              chatMode.localDescs.map (·.1) == expected.map (·.1))
            s!"{chatMode.locals}" },
    { name :=
        "agent-chat fills no item role and binds none of the REPL's localleader keys, so the turn keys and j and k stay"
      run := do
        let replKeys := ["s", "c", "r", "l", "P", "N", "t", "T", "i", "Q"]
        saw
            (!chatMode.roles.any
                  (fun (role, _) => role == Role.nextItem || role == Role.previousItem) &&
              !chatMode.locals.any (replKeys.contains ·.1))
            s!"{chatMode.locals}" },
    { name :=
        "the code blocks are the folds scoped by item with the core's code key, in buffer order; others are skipped"
      run := do
        saw (codeBlocks chatFolds == #[(40, 60), (90, 110)]) s!"{codeBlocks chatFolds}" },
    { name :=
        "the tool call on a row is the call of a fold covering it, live or replayed; none off a call"
      run := do
        saw
            (callAt chatFolds 14 == some "call-edit-1" &&
              callAt chatFolds 13 == some "call-edit-1" &&
              callAt chatFolds 18 == some "call-r" &&
              callAt chatFolds 4 == none &&
              callAt chatFolds 30 == none)
            s!"{callAt chatFolds 14} {callAt chatFolds 4}" }]

end AcpTest
