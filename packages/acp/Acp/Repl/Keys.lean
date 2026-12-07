import Acp.Conversation.SettingsMenu
import Acp.Repl.Map
import Editor.Fold
import Editor.Markdown.Description
import Editor.Role
import ReplApi.Layout

/-!
# The chat on the REPL: the minor mode `agent-chat` and what its keys read

An agent's chat is a REPL buffer on acp's backend, and its backend names
the minor mode `agent-chat` (`ReplApi.Registration.minorMode`), which the
REPL gives each buffer of the backend after its own mode `repl`
(docs/design/agent-hosting.md, "The chat on the REPL, as built";
docs/design/repl.md, "The agent chat's minor mode"). Pure:

- **The mode** (`chatMode`): `activate` is `agent-activate`, which follows
  a tool call on its row and otherwise does what the REPL's `activate`
  does; the localleader's `p` prompts, `k` stops, `]` and `[` move to the
  next and previous code block, `y` copies the code block at the cursor,
  `o` opens the transient `agent-settings`, `}` and `{` visit the next and
  previous session in the order across every project, the shifted twins
  of the code-block keys stepping by the bigger unit, and `w` visits the
  first other waiting session (agent-launcher-and-list phase 5,
  `Acp/Table/Every.lean`). It fills neither
  `next-item` nor `previous-item`, so the turn keys and Vim's `j` and `k`
  stay the REPL's and Vim's, and it binds none of the REPL's localleader
  keys (`s c r l P N t T i Q`). The names are the commands' in
  `Acp/Conversation.lean`, which `AcpTest.replKeysChecks` pins them
  against.
- **The code blocks** (`codeBlocks`) of the REPL buffer are its folds whose
  key, scoped by item as repl-api lays it out (`ReplApi.Layout`), holds the
  core Markdown's code key (`Editor.Markdown.isCodeKey`), each its byte
  range, in buffer order: what `agent-next-code`, `agent-previous-code` and
  `agent-copy-code` move to and copy (`Acp/Conversation/Navigate.lean`).
- **The tool call on a row** (`callAt`): the item of a fold covering the
  row whose id is a tool call's, live or replayed, read back by its owner
  (`callIdOf?`, `Acp/Repl/Map.lean`), its call's id; none off a call.

Pinned by `AcpTest.replKeysChecks`.
-/

namespace Acp.Repl

open Editor

/-- The minor mode's name, which acp's backend's registration names. -/
def chatModeName : String :=
  "agent-chat"

/-- The minor mode `agent-chat` (the module docs). -/
def chatMode : Editor.Mode :=
  { name := chatModeName
    roles := [(Role.activate, "agent-activate")]
    locals :=
      [("p", "agent-prompt"), ("k", "agent-stop"), ("]", "agent-next-code"),
        ("[", "agent-previous-code"), ("y", "agent-copy-code"),
        ("o", Acp.Conversation.SettingsMenu.name), ("}", "agent-next-session"),
        ("{", "agent-previous-session"), ("w", "agent-next-waiting")]
    roleDescs := [(Role.activate, "send the input region, or follow the tool call's location")]
    localDescs :=
      [("p", "prompt the agent"), ("k", "stop the session"), ("]", "next code block"),
        ("[", "previous code block"), ("y", "copy the code block"), ("o", "agent settings"),
        ("}", "next session"), ("{", "previous session"), ("w", "next waiting session")] }

/-- The inner key of `fold`'s key, scoped by item (`ReplApi.Layout`), and
its item's id; none for a key no item scopes. -/
def scoped? (fold : Foldable) : Option (String × String) :=
  (ReplApi.Layout.FoldKey.parse? fold.key).map fun (item, _, inner) => (item, inner)

/-- The byte range of each code block of a REPL buffer whose folds are
`covered`, in buffer order (the module docs). -/
def codeBlocks (covered : Array Fold.Covered) : Array (Nat × Nat) :=
  ((covered.filterMap fun (fold, _, _) =>
        match scoped? fold with
        | some (_, inner) =>
          if Editor.Markdown.isCodeKey inner then some (fold.start, fold.stop) else none
        | none => none).insertionSort
    fun a b => a.1 < b.1)

/-- The id of the tool call of a fold of `covered` covering the row `row`,
if any (the module docs). -/
def callAt (covered : Array Fold.Covered) (row : Nat) : Option String :=
  covered.findSome? fun (fold, first, last) =>
    if first ≤ row && row ≤ last then (scoped? fold).bind (callIdOf? ·.1) else none

end Acp.Repl
