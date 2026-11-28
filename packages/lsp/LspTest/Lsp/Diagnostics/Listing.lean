import Lsp.Diagnostics.Listing
import LspTest.Check

/-!
# Model tests: `Lsp/Diagnostics/Listing.lean`

`listingChecks`: what `:diagnostics` lists: the groups by path, relative to
the scope's root and counted, a blank row between; the entries by line,
column, severity and report order, each padded, with its message's first
line and its word a span; the column in characters; hints; the empty list;
where each entry is; which buffers a scope takes; and what is kept, read
back. The test driver's root, `LspTest/Model.lean`, runs them.
-/

namespace LspTest

open Editor
open Lsp
open Lsp.Diagnostics.Listing

/-- The checks of what `:diagnostics` lists. -/
def listingChecks : List Check :=
  let entry (line column : Nat) (severity : LspApi.Severity) (message : String) : Entry :=
    { line, column, severity, message }
  let shown : File :=
    { path := "/work/example/Shown.lean"
      entries := #[entry 3 5 .warning "unused", entry 1 5 .error "type mismatch\n  x"] }
  let other : File := { path := "/work/example/Other.lean", entries := #[entry 1 5 .error "bad"] }
  let rendered := render (some "/work/example") #[shown, other]
  [{  name :=
        "groups are ordered by path, each header relative to the root and counted, a blank row between, each entry padded with its message's first line"
      run :=
        let expected :=
          "Other.lean · 1 diagnostic\n  error       1:5 bad\n\nShown.lean · 2 diagnostics\n  error       1:5 type mismatch\n  warning     3:5 unused"
        saw (rendered.text == expected) rendered.text.quote },
    { name := "a header outside the root, or with no root, is the whole path"
      run :=
        let loose : File := { path := "/scratch/Loose.lean", entries := #[entry 1 1 .hint "h"] }
        let text := (render (some "/work/example") #[loose]).text
        let unrooted := (render none #[other]).text
        saw
          (text == "/scratch/Loose.lean · 1 diagnostic\n  hint        1:1 h" &&
            unrooted == "/work/example/Other.lean · 1 diagnostic\n  error       1:5 bad")
          s!"{text.quote} {unrooted.quote}" },
    { name :=
        "entries are by line, then column, then the most severe first, then as reported"
      run :=
        let file : File :=
          { path := "/a"
            entries :=
              #[entry 2 1 .warning "w2", entry 1 9 .hint "late", entry 1 3 .information "i",
                entry 1 3 .error "e", entry 1 3 .information "i2"] }
        let lines := ((render none #[file]).text.splitOn "\n").drop 1
        saw
          (lines ==
            ["  error       1:3 e", "  information 1:3 i", "  information 1:3 i2",
              "  hint        1:9 late", "  warning     2:1 w2"])
          s!"{lines}" },
    { name := "an empty message lists an empty first line"
      run :=
        pure <|
          entryLine (entry 4 2 .error "") == "  error       4:2 " &&
            entryLine (entry 4 2 .error "first\nsecond") == "  error       4:2 first" },
    { name :=
        "a column counts characters, not bytes, on a row holding an arrow, from 1"
      run :=
        -- `a → b`: `→` is three bytes at byte 2, so `b` is at byte 6 and is
        -- the fifth character.
        pure <|
          columnOf "a → b" 0 == 1 && columnOf "a → b" 2 == 3 && columnOf "a → b" 5 == 4 &&
            columnOf "a → b" 6 == 5 },
    { name := "each entry's severity word is a span in its mark face"
      run :=
        -- `Other.lean · 1 diagnostic` is 26 bytes (`·` is two), so the first
        -- entry starts at 27 and its word at 29.
        saw
          (rendered.spans[0]? ==
              some { start := 29, stop := 34, face := ⟨"diagnostic-mark.error"⟩ } &&
            rendered.spans.size == 3 &&
            (rendered.spans[2]?.map (·.face)) == some ⟨"diagnostic-mark.warning"⟩)
          s!"{repr rendered.spans}" },
    { name := "with nothing to list the text says no diagnostics and nothing is located"
      run :=
        let empty := render none #[]
        pure (empty.text == "no diagnostics" && empty.located.isEmpty && empty.spans.isEmpty) },
    { name :=
        "each entry's row is located with its file, line and column, and a header or a blank row is not"
      run :=
        saw
          (locatedAt rendered.located 1 ==
              some { row := 1, path := "/work/example/Other.lean", line := 1, column := 5 } &&
            locatedAt rendered.located 5 ==
              some { row := 5, path := "/work/example/Shown.lean", line := 3, column := 5 } &&
            locatedAt rendered.located 0 == none &&
            locatedAt rendered.located 2 == none &&
            locatedAt rendered.located 3 == none)
          s!"{repr rendered.located}" },
    { name :=
        "a scope takes the buffers of its workspace alone, and no scope takes every buffer"
      run :=
        let here : Location := .local "/work/example"
        let there : Location := .local "/work/toml"
        pure <|
          inScope (some here) (some here) && !inScope (some here) (some there) &&
            !inScope (some here) none &&
            inScope none (some there) &&
            inScope none none },
    { name := "what is kept of the list is read back, with a scope and without"
      run :=
        let kept : Kept :=
          { buffer := 4, scope := some (.local "/work/example"), located := rendered.located }
        let unscoped : Kept := { kept with scope := none }
        pure <|
          store.decode (store.encode (some kept)) == some (some kept) &&
            store.decode (store.encode (some unscoped)) == some (some unscoped) &&
            store.decode (store.encode none) == some none }]

end LspTest
