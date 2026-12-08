import Editor.Text

/-!
# What a send takes from a source buffer

The pure rules of the send commands' text (docs/design/repl.md, "Send to
the REPL"):

- **A region** (`Source.isRegion`): the view's selection is a region when
  its shape is `line` or `block`, or one of its ranges has distinct ends.
  A collapsed cursor, of either shape, is none, so a one-cell inclusive
  selection (`v` on one character) reads as no region: a known limit.
- **The declaration at point** (`Declaration.choose`): over the rows of
  the text objects query's captures round the cursor, each a name and the
  range of its node, the rows named `declaration.outer` whose range holds
  the head's byte (`start ≤ head < stop`), and of those the outermost, the
  widest, so a nested capture can never shrink it. With none, none.

Pinned by `ReplTest.sourceChecks`.
-/

namespace Repl

open Editor (Selection)

namespace Source

/-- Whether `selection` is a region a send takes (the module docs). -/
def isRegion (selection : Selection) : Bool :=
  selection.shape == .line || selection.shape == .block ||
    selection.ranges.any fun range => range.anchor != range.head

end Source

namespace Declaration

/-- The capture name the declaration at point is read from. -/
def captureName : String :=
  "declaration.outer"

/-- A capture of the text objects query, as the rule reads it: its name and
the range of its node. -/
structure Row where
  /-- The capture's name. -/
  name : String
  /-- The offset its node starts at. -/
  start : Nat
  /-- The offset its node stops at, not included. -/
  stop : Nat
  deriving DecidableEq, Repr

/-- The range of the declaration at the byte `head`, from `rows` (the module
docs): the outermost `declaration.outer` row that holds it; none when no
row does. -/
def choose (rows : Array Row) (head : Nat) : Option (Nat × Nat) :=
  rows.foldl
    (fun best row =>
      if row.name == captureName && row.start ≤ head && head < row.stop then
        match best with
        | some (start, stop) =>
          if row.stop - row.start > stop - start then some (row.start, row.stop) else best
        | none => some (row.start, row.stop)
      else best)
    none

end Declaration

end Repl
