import Repl.Source
import ReplTest.Check

/-!
# Model tests: `Repl/Source.lean`

`sourceChecks`: what a send takes from a source buffer. The declaration at
point (`Declaration.choose`) holds a head on its node's first byte, in its
middle and on its last (`stop - 1`), and none at `stop` or in a gap between
two; with nested rows it is the outermost; rows of other names are not
read. A region (`Source.isRegion`) is none for a collapsed cursor, of
either shape, and is one for an exclusive range with distinct ends, for a
`line` selection with equal ends and for a block. The test driver's root,
`ReplTest/Model.lean`, runs them.
-/

namespace ReplTest

open Repl
open Editor (Selection SelectionRange)

/-- Two top-level declarations, `[10, 30)` and `[32, 50)`, the first holding
a nested one, `[20, 25)`, and a row of another name over the gap. -/
private def declarationRows : Array Declaration.Row :=
  #[{ name := "declaration.outer", start := 20, stop := 25 },
    { name := "declaration.outer", start := 10, stop := 30 },
    { name := "function.outer", start := 28, stop := 34 },
    { name := "declaration.outer", start := 32, stop := 50 }]

/-- A selection of the one range from `anchor` to `head`, of `shape`. -/
private def selected (anchor head : Nat) (shape : Editor.Shape) : Selection :=
  { ranges := #[⟨anchor, head⟩], shape }

/-- The checks of the source rules. -/
def sourceChecks : List Check :=
  [{  name :=
        "repl-mode phase 10 criterion 2: the declaration at point holds a head on its first byte, in its middle and on its last, and none at its stop"
      run := do
        let heads := [10, 15, 29, 30, 32, 49, 50].map (Declaration.choose declarationRows)
        saw
            (heads ==
              [some (10, 30), some (10, 30), some (10, 30), none, some (32, 50), some (32, 50),
                none])
            (repr heads).pretty },
    { name :=
        "repl-mode phase 10 criterion 2: inside a nested declaration the outermost is chosen, in a gap between two there is none, and rows of other names are not read"
      run := do
        let nested := Declaration.choose declarationRows 22
        let gap := Declaration.choose declarationRows 31
        let other := Declaration.choose #[{ name := "function.outer", start := 0, stop := 9 }] 3
        let empty := Declaration.choose #[] 0
        saw (nested == some (10, 30) && gap == none && other == none && empty == none)
            s!"{(repr nested).pretty}, {(repr gap).pretty}, {(repr other).pretty}" },
    { name :=
        "a collapsed cursor is no region, exclusive or inclusive, while an exclusive range with distinct ends, a line selection with equal ends and a block are"
      run := do
        let cases :=
          [selected 4 4 .exclusive, selected 4 4 .inclusive, selected 2 7 .exclusive,
                selected 7 2 .inclusive, selected 4 4 .line, selected 4 4 .block].map
            Source.isRegion
        let several : Selection :=
          { ranges := #[⟨1, 1⟩, ⟨5, 8⟩], primary := 0, shape := .exclusive }
        saw (cases == [false, false, true, true, true, true] && Source.isRegion several)
            (repr cases).pretty }]

end ReplTest
