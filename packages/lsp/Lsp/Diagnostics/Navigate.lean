import Editor.Text
import Lsp.Reported

/-!
# Where `]d` and `]e` go

The pure rules of the package `lsp`'s motions to a diagnostic
(`docs/design/language-servers.md`, "Getting to diagnostics, as built"),
over the store's items carried to the buffer's revision and the cursor's
offset, which the motions' targets decide by
(`Lsp/Diagnostics/Motions.lean`).

- **The stops** (`stops`): the start of each item kept (every severity for
  `]d`, errors alone for `]e`), each mapped through where a cursor lands on
  it (`landing`), sorted and each once. So the order is by start whatever
  order the server reported in, and two diagnostics starting at one offset
  are one stop.
- **Next** (`next`): the first stop strictly after the cursor, else the
  first, wrapped. **Previous** (`previous`): the last stop strictly before
  it, else the last, wrapped. So on a diagnostic's start `]d` goes to the
  next one; inside one, `]d` goes to the next start and `[d` to its own,
  as Neovim's `goto_prev` does; and on the only diagnostic's start `]d`
  wraps to it. With no stops the answer is none.
- **A count** (`stepBy`): that many steps, each from the offset the last
  one reached, wrapped if any step wrapped; none and 1 are one step. So
  `3]d` is three stops on, and a count past the end wraps, as Neovim's
  `vim.diagnostic.jump { count }` does.
- **Landing** (`landing`): a start is where the cursor goes, but for a
  start at the text's end when the cursor is a cell (a shape other than
  `exclusive`: normal state): it goes to the text's last cell, as evil's
  resting rule puts a cursor there, so a parse error at the end of input
  is reachable and `]d` does not stall on it.
- **What is said** (`wrapMessage`, `noneMessage`): Vim's search wording
  with what was searched, `diagnostics hit BOTTOM, continuing at TOP`, and
  `<motion>: no diagnostics` or `no errors`.

Pinned by `LspTest.navigateChecks`.
-/

namespace Lsp.Diagnostics.Navigate

open Editor

/-- Where a motion goes: the offset, and whether it went past an end of the
buffer to get there. -/
structure Step where
  /-- The offset the cursor goes to. -/
  offset : Nat
  /-- Whether it wrapped. -/
  wrapped : Bool
  deriving DecidableEq, Repr

/-- Where a cursor of `shape` lands on a diagnostic that starts at `start`,
in a text that ends at `textEnd` and whose last cell starts at `lastCell`
(the module docs, "Landing"). -/
def landing (shape : Shape) (textEnd lastCell start : Nat) : Nat :=
  if shape != .exclusive && start ≥ textEnd then lastCell else start

/-- The stops of the items `keep` keeps, each start landed (`landing`), in
order and each once (the module docs, "The stops"). -/
def stops (items : Array Reported.Item) (keep : Reported.Item → Bool) (land : Nat → Nat) :
    Array Nat :=
  let landed := ((items.filter keep).map fun item => land item.start).qsort (· < ·)
  landed.foldl (fun kept offset => if kept.back? == some offset then kept else kept.push offset) #[]

/-- The first stop strictly after `cursor`, else the first, wrapped; none
with no stops. -/
def next (stops : Array Nat) (cursor : Nat) : Option Step :=
  match stops.find? (· > cursor) with
  | some offset => some { offset, wrapped := false }
  | none => stops[0]?.map fun offset => { offset, wrapped := true }

/-- The last stop strictly before `cursor`, else the last, wrapped; none
with no stops. -/
def previous (stops : Array Nat) (cursor : Nat) : Option Step :=
  match stops.reverse.find? (· < cursor) with
  | some offset => some { offset, wrapped := false }
  | none => stops.back?.map fun offset => { offset, wrapped := true }

/-- `step` taken `count` times (once for none), each from the offset the
last reached, starting at `cursor`: wrapped if any step wrapped, and none
when the first step is none (the module docs, "A count"). -/
def stepBy (step : Nat → Option Step) (cursor : Nat) (count : Option Nat) : Option Step := do
  let first ← step cursor
  (List.range (count.getD 1 - 1)).foldlM
      (fun (reached : Step) _ =>
        (step reached.offset).map fun next =>
          { offset := next.offset, wrapped := reached.wrapped || next.wrapped })
      first

/-- What a motion that wrapped says: of errors alone with `errorsOnly`, past
the bottom when `forward`. -/
def wrapMessage (errorsOnly forward : Bool) : String :=
  let what := if errorsOnly then "errors" else "diagnostics"
  if forward then s!"{what} hit BOTTOM, continuing at TOP"
  else s!"{what} hit TOP, continuing at BOTTOM"

/-- What the motion `name` says with nothing to move to: of errors alone
with `errorsOnly`. -/
def noneMessage (name : String) (errorsOnly : Bool) : String :=
  s!"{name}: no {if errorsOnly then "errors" else "diagnostics"}"

end Lsp.Diagnostics.Navigate
