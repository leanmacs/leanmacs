import Repl.Generated.Follow
import ReplTest.Check

/-!
# Model tests: `Repl/Generated/Follow.lean`

`followChecks`: the pure rules of a REPL buffer's views around a write, the
agent conversation's (`AcpTest.generatedFollowChecks`) with only the input
area following. Each view is sorted by where its cursor is (`kind`): in the
region, on the trailer, or kept on its row, a head on the transcript's last
line among them; only the first two follow (`follows`), and the sort reads
the cursor alone, so a cursor moved back into the region follows at the
next write whatever it was before. A following view's scroll aims for the
later of its cursor and the transcript's last byte (`target`), and is kept
when the last row's start is among the rows it shows (`shown`); a kept
view's top row is put back at its row and column, clamped (`keptPoint`).
Through item-by-item writes (`through`), a kept point before every write
keeps its offset, one at or after a write's stop moves by the length change
of the writes before it and so keeps its text, and one inside a write keeps
its row and column relative to the write's first row, clamped to the
piece's rows; a single write over everything gives `keptPoint`'s answer.
The test driver's root, `ReplTest/Model.lean`, runs them.
-/

namespace ReplTest

open Repl.Generated.Follow

/-- The checks of the pure rules of a REPL buffer's views. -/
def followChecks : List Check :=
  [{  name := "a head at or after the generated part's end is in the region"
      run := do
        saw (kind 20 3 (some 15) 20 == .region && kind 25 3 (some 15) 20 == .region)
            s!"{repr (kind 20 3 (some 15) 20)}" },
    { name := "a head on the trailer's bytes keeps its distance back from the generated part's end"
      run := do
        saw (kind 15 3 (some 15) 20 == .trailer 5 && kind 19 3 (some 15) 20 == .trailer 1)
            s!"{repr (kind 15 3 (some 15) 20)}" },
    { name :=
        "a head on the transcript's last line, or the row after it, is kept on its row: only the input area follows"
      run := do
        saw
            (kind 12 3 (some 15) 20 == .kept 3 && kind 14 4 none 20 == .kept 4 &&
              kind 4 1 (some 15) 20 == .kept 1)
            s!"{repr (kind 12 3 (some 15) 20)}" },
    { name := "with no transcript end nothing is in the region or on the trailer"
      run := do
        saw (kind 20 2 none 20 == .kept 2 && kind 25 3 none 20 == .kept 3)
            s!"{repr (kind 20 2 none 20)}" },
    { name :=
        "the sort reads the cursor alone: a head kept before and now in the region is in the region, and follows"
      run := do
        let before := kind 4 1 (some 15) 20
        let after := kind 21 3 (some 15) 20
        saw (before == .kept 1 && !follows before && after == .region && follows after)
            s!"{repr before} {repr after}" },
    { name := "the region and the trailer follow, and a kept row does not"
      run := do
        saw (follows .region && follows (.trailer 3) && !follows (.kept 2)) "follows" },
    { name := "a following view aims for the later of its cursor and the transcript's last byte"
      run := do
        saw (target 30 14 == 30 && target 10 14 == 14 && target 14 14 == 14) s!"{target 10 14}" },
    { name :=
        "the last row is shown when its start is one of the rows' starts, and not for no rows or a start between two"
      run := do
        saw
            (shown #[0, 8, 16] 8 && shown #[0, 8, 16] 16 && !shown #[] 0 && !shown #[0, 8, 16] 12 &&
              !shown #[0, 8, 16] 24)
            "shown" },
    { name :=
        "a kept top row keeps its row and column, the row clamped to the last line and the column to the row's length"
      run := do
        saw
            (keptPoint 2 3 5 10 == (2, 3) && keptPoint 7 3 5 10 == (4, 3) &&
              keptPoint 2 12 5 10 == (2, 10) &&
              keptPoint 0 0 0 0 == (0, 0))
            s!"{keptPoint 7 3 5 10}" },
    { name := "through keeps a point before every write's range at its offset"
      run := do
        let writes : Array Spliced :=
          #[{ start := 20, stop := 30, startRow := 3, stopRow := 5, length := 4, rows := 1 }]
        saw (through writes 10 1 2 == .at 10 && through writes 19 2 0 == .at 19)
            s!"{repr (through writes 10 1 2)}" },
    { name :=
        "through moves a point at or after a write's stop by the length change of the writes before it: a point on after, below a write that grows one row into three, keeps the text after"
      run := do
        let before := "> go\nrunning\nafter\n"
        let piece := "done\nwith\nthree rows\n"
        let after := "> go\n" ++ piece ++ "after\n"
        let writes : Array Spliced :=
          #[{ start := 5, stop := 13, startRow := 1, stopRow := 2, length := piece.utf8ByteSize
              rows := rowsOf piece }]
        let kept := through writes 13 2 0
        let at_ :=
          match kept with
          | .at offset => offset
          | .point .. => 0
        saw
            ((before.drop 13).toString.startsWith "after" &&
              (after.drop at_).toString.startsWith "after" &&
              through writes 15 2 2 == .at (15 + piece.utf8ByteSize - 8))
            s!"{repr kept}" },
    { name :=
        "through keeps a point inside a write at its row and column relative to the range's first row, its row clamped to the piece's rows, the rows of an earlier write counted"
      run := do
        let one : Array Spliced :=
          #[{ start := 5, stop := 30, startRow := 1, stopRow := 5, length := 12, rows := 2 }]
        let two : Array Spliced :=
          #[{ start := 20, stop := 30, startRow := 4, stopRow := 6, length := 6, rows := 3 },
            { start := 0, stop := 5, startRow := 0, stopRow := 1, length := 10, rows := 2 }]
        let deleted : Array Spliced :=
          #[{ start := 20, stop := 30, startRow := 4, stopRow := 6, length := 0, rows := 0 },
            { start := 0, stop := 5, startRow := 0, stopRow := 1, length := 10, rows := 2 }]
        saw
            (through one 8 1 3 == .point 1 3 && through one 25 4 7 == .point 2 7 &&
              through two 22 4 2 == .point 5 2 &&
              through two 27 5 1 == .point 6 1 &&
              through deleted 25 5 1 == .at 25)
            s!"{repr (through two 22 4 2)} {repr (through deleted 25 5 1)}" },
    { name := "a single write over everything gives exactly keptPoint's answer, phase 2's rule"
      run := do
        let cases : List (Nat × Nat × Nat × Nat) :=
          [(2, 3, 5, 10), (7, 3, 5, 10), (2, 12, 5, 10), (0, 0, 1, 0)]
        saw
            (cases.all fun (row, column, count, rowLength) =>
              let writes : Array Spliced :=
                #[{ start := 0, stop := 100, startRow := 0, stopRow := 9, length := 80,
                    rows := count }]
              match through writes 50 row column with
              | .point placed at_ =>
                keptPoint placed at_ count rowLength == keptPoint row column count rowLength
              | .at _ => false)
            "single" },
    { name := "writes given in descending start are each counted once, whatever their count"
      run := do
        let writes : Array Spliced :=
          #[{ start := 40, stop := 40, startRow := 8, stopRow := 8, length := 6, rows := 1 },
            { start := 20, stop := 25, startRow := 4, stopRow := 5, length := 15, rows := 3 },
            { start := 5, stop := 10, startRow := 1, stopRow := 2, length := 0, rows := 0 }]
        saw
            (through writes 2 0 2 == .at 2 && through writes 12 2 2 == .at 7 &&
              through writes 30 6 0 == .at 35 &&
              through writes 40 8 0 == .at 51 &&
              through writes 45 8 5 == .at 56 &&
              through writes 22 4 2 == .point 3 2)
            s!"{repr (through writes 40 8 0)} {repr (through writes 22 4 2)}" },
    { name := "the rows of a written text are its line feeds, and one more for a last row with none"
      run := do
        saw (rowsOf "" == 0 && rowsOf "a\n" == 1 && rowsOf "a\nb\n" == 2 && rowsOf "a\n> " == 2)
            s!"{rowsOf "a\n> "}" }]

end ReplTest
