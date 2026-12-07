/-!
# Moving between a REPL's turns

What `repl-next-turn` and `repl-previous-turn` read (`Repl.lean`), pure,
lifted from acp's former conversation buffer's turn moves
(`Acp/Conversation/Navigate.lean`, before repl-mode phase 7): the
positions are the
first bytes of the turns' input rows (`Repl.Render.Layout.turnStarts`).

- **Moving** (`after`, `before`) goes to the first position strictly after
  the cursor's head, or the last strictly before it, and to none past
  either end: the commands never wrap. So `before` from inside a turn goes
  to its own start, and from its start to the one before.

Pinned by `ReplTest.navigateChecks`.
-/

namespace Repl.Navigate

/-- The first of `positions`, in order, strictly after `head`, if any. -/
def after (positions : Array Nat) (head : Nat) : Option Nat :=
  positions.find? (· > head)

/-- The last of `positions`, in order, strictly before `head`, if any. -/
def before (positions : Array Nat) (head : Nat) : Option Nat :=
  (positions.filter (· < head)).back?

end Repl.Navigate
