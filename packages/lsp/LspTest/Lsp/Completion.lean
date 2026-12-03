import Lsp.Completion
import LspTest.Check
import LspTest.Support.Session

/-!
# Model tests: `Lsp/Completion.lean`

`completionChecks`: the verdict on an answer, listed only while the session
at point it was asked for is open in the same view, on the same buffer,
with its region starting where it did and the cursor at the region's end;
an answer's items mapped with the item each candidate came from; the
resolve of a delivered candidate, asked once and matched by its ticket;
and the store's tree read back. The test driver's root,
`LspTest/Model.lean`, runs them.
-/

namespace LspTest

open Lsp.Completion

/-- A completion asked after `def y := Array.fo` at 0:17, by the view 2
showing the buffer 1, its region from offset 15 to the cursor at 17. -/
def askedFo : Asked :=
  { ticket := 4, key := leanKey, run := 1, view := 2, buffer := 1, start := 15, cursor := 17
    index := 0, generation := 3
    region := { start := { line := 0, character := 15 }, stop := { line := 0, character := 17 } }
    before := "def y := Array.fo" }

/-- The session at point as `askedFo` left it. -/
def nowFo : Now :=
  { view := 2, buffer := 1, start := 15, stop := 17, cursor := 17 }

/-- The checks of `Lsp/Completion.lean`. -/
def completionChecks : List Check :=
  [{  name :=
        "an answer is listed while its session at point is open in its view on its buffer, its region starting where it did and the cursor at the region's end, typed text after it included; it is dropped with no session, another view or buffer, a region that starts elsewhere, or a cursor inside the region"
      run :=
        let verdicts :=
          [verdict askedFo (some nowFo),
            verdict askedFo
              (some
                { nowFo with
                  stop := 18, cursor := 18 }),
            verdict askedFo none, verdict askedFo (some { nowFo with view := 3 }),
            verdict askedFo (some { nowFo with buffer := 4 }),
            verdict askedFo
              (some
                { nowFo with
                  start := 16, stop := 18, cursor := 18 }),
            verdict askedFo (some { nowFo with cursor := 16 })]
        saw (verdicts == [.list, .list, .drop, .drop, .drop, .drop, .drop]) s!"{repr verdicts}" },
    { name :=
        "an answer's items come to candidates, each with the item it came from, an item whose range cannot replace the region left out"
      run :=
        let answer : LspApi.Completion.Answer :=
          {
            items :=
              #[{ label := "foldl", kind := LspApi.Completion.Kind.ofNumber? 3, text := "foldl" },
                { label := "far", text := "far"
                  edit :=
                    some
                      { start := { line := 0, character := 15 }
                        stop := { line := 0, character := 18 } } },
                { label := "forM", text := "forM" }] }
        let mapped := candidates askedFo .utf16 answer
        saw
          (mapped.map (fun (candidate, index) => (candidate.text, candidate.kind, index)) ==
            #[("foldl", some "function", 0), ("forM", none, 2)])
          s!"{repr mapped}" },
    { name :=
        "a delivered candidate with no documentation is resolved once, by the item it came from; one documented, resolved before, or with a resolve pending is not; the answer of the pending ticket names its position, and another ticket nothing"
      run :=
        let delivered : Delivered :=
          { ticket := 4, key := leanKey, run := 1, view := 2, index := 0, generation := 3
            items := #[0, 2, 5] }
        let asked := delivered.asking 9 1
        saw
          (delivered.toResolve 1 false == some 2 && delivered.toResolve 1 true == none &&
            delivered.toResolve 3 false == none &&
            asked.toResolve 2 false == none &&
            ({ asked with pending := none } : Delivered).toResolve 1 false == none &&
            ({ asked with pending := none } : Delivered).toResolve 2 false == some 5 &&
            (asked.resolved? 9).map (·.1) == some 1 &&
            (asked.resolved? 9).bind (·.2.pending) == none &&
            (asked.resolved? 8).isNone)
          s!"{repr asked}" },
    { name :=
        "the store's tree reads back as it was written: empty, with a completion asked, and with an answer delivered and a resolve pending; a tree of another shape is none"
      run :=
        let delivered : Delivered :=
          { ticket := 4, key := leanKey, run := 1, view := 2, index := 0, generation := 3
            items := #[0, 2], resolved := #[1], pending := some (9, 1) }
        let kepts : List Kept :=
          [{}, { next := 5, asked := some askedFo }, { next := 10, delivered := some delivered },
            { next := 11, delivered := some { delivered with pending := none } }]
        let back := kepts.map fun kept => store.decode (store.encode kept)
        saw
          (back == kepts.map some && (store.decode (.list [.nat 1])).isNone &&
            store.name == "lsp-completion" &&
            store.version == 1)
          s!"{repr back}" }]

end LspTest
