import Lsp.Reported

/-!
# Where `]d` and `]e` go

The pure rules of the package `lsp`'s motions to a diagnostic
(`docs/design/language-servers.md`, "Getting to diagnostics, as built"),
over the store's items carried to the buffer's revision and the cursor's
offset, which the motions' targets decide by
(`Lsp/Diagnostics/Motions.lean`).

- **The stops** (`stops`): the start of each item kept (every severity for
  `]d`, errors alone for `]e`), each landed where a cursor on it rests
  (`land`, the caller's resting rule, `Vocabulary.rested`), then sorted by
  where it rests and each place once, keeping the least start there (a
  `Stop`). So the order is by start whatever order the server reported in,
  two diagnostics starting at one offset are one stop, and so are two
  whose starts rest on one cell: under normal state's rule a diagnostic
  that starts on the line break of a row with content, or at the text's
  end, rests on the cell before, and is that cell's stop.
- **Next** (`next`): the first stop resting strictly after the cursor,
  else the first, wrapped. **Previous** (`previous`): the last resting
  strictly before it, else the last, wrapped. The cursor is compared with
  where it rests on each stop, not with the stop's start, so a press from
  a stop the rule moved back goes on and does not find the same stop
  again. On a diagnostic's start `]d` goes to the next one; inside one,
  `]d` goes to the next start and `[d` to its own, as Neovim's
  `goto_prev` does; and on the only diagnostic's start `]d` wraps to it.
  With no stops the answer is none.
- **Where it goes** (`Step`): a cursor goes where the stop rests, and an
  operator takes up to where it starts, so `d]d` takes up to a
  diagnostic's real start, a line break included.
- **A count** (`stepBy`): that many steps, each from where the last one
  rests, wrapped if any step wrapped; none and 1 are one step. So
  `3]d` is three stops on, and a count past the end wraps, as Neovim's
  `vim.diagnostic.jump { count }` does.
- **What is said** (`wrapMessage`, `noneMessage`): Vim's search wording
  with what was searched, `diagnostics hit BOTTOM, continuing at TOP`, and
  `<motion>: no diagnostics` or `no errors`.

Pinned by `LspTest.navigateChecks`.
-/

namespace Lsp.Diagnostics.Navigate

/-- A place a motion stops at (the module docs, "The stops"). -/
structure Stop where
  /-- Where a cursor on it rests. -/
  rest : Nat
  /-- Where the first diagnostic resting there starts: what an operator
  takes up to. -/
  start : Nat
  deriving DecidableEq, Repr

/-- Where a motion goes: the stop, and whether it went past an end of the
buffer to get there. -/
structure Step where
  /-- The stop: a cursor goes where it rests, and an operator takes up to
  where it starts. -/
  stop : Stop
  /-- Whether it wrapped. -/
  wrapped : Bool
  deriving DecidableEq, Repr

/-- The stops of the items `keep` keeps, each start landed where a cursor
on it rests (`land`), in order of where they rest and each place once,
with the least start there (the module docs, "The stops"). -/
def stops {m : Type → Type} [Monad m] (items : Array Reported.Item) (keep : Reported.Item → Bool)
    (land : Nat → m Nat) : m (Array Stop) := do
  let landed ←
    (items.filter keep).mapM fun item =>
        return ({ rest := ← land item.start, start := item.start } : Stop)
  let ordered := landed.qsort fun a b => a.rest < b.rest || (a.rest == b.rest && a.start < b.start)
  return ordered.foldl
      (fun kept stop => if kept.back?.any (·.rest == stop.rest) then kept else kept.push stop) #[]

/-- The first stop resting strictly after `cursor`, else the first,
wrapped; none with no stops. -/
def next (stops : Array Stop) (cursor : Nat) : Option Step :=
  match stops.find? (·.rest > cursor) with
  | some stop => some { stop, wrapped := false }
  | none => stops[0]?.map fun stop => { stop, wrapped := true }

/-- The last stop resting strictly before `cursor`, else the last, wrapped;
none with no stops. -/
def previous (stops : Array Stop) (cursor : Nat) : Option Step :=
  match stops.reverse.find? (·.rest < cursor) with
  | some stop => some { stop, wrapped := false }
  | none => stops.back?.map fun stop => { stop, wrapped := true }

/-- `step` taken `count` times (once for none), each from where the last
rests, starting at `cursor`: wrapped if any step wrapped, and none
when the first step is none (the module docs, "A count"). -/
def stepBy (step : Nat → Option Step) (cursor : Nat) (count : Option Nat) : Option Step := do
  let first ← step cursor
  (List.range (count.getD 1 - 1)).foldlM
      (fun (reached : Step) _ =>
        (step reached.stop.rest).map fun next =>
          { stop := next.stop, wrapped := reached.wrapped || next.wrapped })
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
