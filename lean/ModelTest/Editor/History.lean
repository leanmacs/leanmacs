import Editor.History
import ModelTest.Check

/-!
# Model tests: `Editor/History.lean`

The model tests of `Editor/History.lean`: `historyChecks`. The root module
`ModelTest` runs them; its module doc says what each shows.
-/

namespace ModelTest

open Editor

/-- A history of the lines `typed`, oldest first, each typed after `/`. -/
def searchTyped (typed : List String) : LineHistory :=
  typed.foldl (fun history text => history.add { text, separator := some '/' }) {}

/-- The texts of `history`'s entries, oldest first. -/
def historyTexts (history : LineHistory) : List String :=
  history.entries.toList.map (·.text)

/-- A recall step: older or newer, with the prefix or without, and the text
typed before it (none for the text the last step left) with the cursor at
its end, or at `cursor` bytes when given. -/
structure RecallKey where
  /-- Older (`<Up>`) or newer (`<Down>`). -/
  older : Bool
  /-- Whether only an entry that starts with the prefix counts. -/
  prefixed : Bool := true
  /-- The text the minibuffer holds before the step, when the user changed
  it since the last step. -/
  typed : Option String := none
  /-- Where the cursor is in that text, in bytes; its end by default. -/
  cursor : Option Nat := none

/-- The text the minibuffer holds after `keys`, from `start`, over
`history` and with the prompt's separator `/`: each step recalls, and one
that finds nothing leaves the text as it was (Table H of the vim-search
roadmap's phase 5). -/
def recalled (history : LineHistory) (start : String) (keys : List RecallKey) : String :=
  let step (at_ : Option Recall × String) (key : RecallKey) : Option Recall × String :=
    let text := key.typed.getD at_.2
    let cursor := key.cursor.getD text.utf8ByteSize
    let before := String.fromUTF8? (text.toUTF8.extract 0 cursor) |>.getD text
    match history.recallFrom at_.1 key.older key.prefixed text before (some '/') with
    | some (reached, shown) => (some reached, shown)
    | none => (at_.1, text)
  (keys.foldl step (none, start)).2

/-- The checks of a history as plain data (`Editor/History.lean`), pure:
Table H of the vim-search roadmap's phase 5, from Vim 9.1. -/
def historyChecks : List Check :=
  let up : RecallKey := { older := true }
  let down : RecallKey := { older := false }
  let sUp : RecallKey := { older := true, prefixed := false }
  let sDown : RecallKey := { older := false, prefixed := false }
  let seeded := searchTyped ["ab", "xy", "ac", "xz"]
  [{  name :=
        "a history adds a line at the newest place, not an empty one, moves a line typed again to the newest place, keeps a line typed after the other separator apart, and keeps the newest 200"
      run :=
        pure <|
          historyTexts (searchTyped ["fab", "far", "fob"]) == ["fab", "far", "fob"] &&
            historyTexts (searchTyped ["fab", ""]) == ["fab"] &&
            historyTexts (searchTyped ["ab", "xy", "ab"]) == ["xy", "ab"] &&
            ((searchTyped ["ab"]).add { text := "ab", separator := some '?' }).entries.size == 2 &&
            -- `*` and `#` add with no separator, Vim's `NUL`: apart from a
            -- line typed after `/`, and one again moves to the newest place.
            ((searchTyped ["ab"]).add { text := "ab" }).entries.size == 2 &&
            ((searchTyped ["ab", "xy"]).add { text := "ab" } |>.add { text := "xy" } |>.add
                  { text := "ab" }).entries.toList ==
              [{ text := "ab", separator := some '/' }, { text := "xy", separator := some '/' },
                { text := "xy" }, { text := "ab" }] &&
            LineHistory.limit == 200 &&
            historyTexts (searchTyped ((List.range 205).map toString)) ==
              (List.range 200).map fun index => toString (index + 5) },
    { name :=
        "<Up> recalls the newest entry that starts with the text before the cursor, and the next older one again; with none older it stays, and with no match it changes nothing"
      run :=
        pure <|
          recalled seeded "" [up] == "xz" && recalled seeded "" [up, up] == "ac" &&
            recalled seeded "a" [up] == "ac" &&
            recalled seeded "a" [up, up] == "ab" &&
            recalled seeded "a" [up, up, up] == "ab" &&
            recalled seeded "q" [up] == "q" },
    { name :=
        "<Down> goes back newer, and past the newest puts back the text as it was before the first recall; with nothing newer it changes nothing"
      run :=
        pure <|
          recalled seeded "a" [up, up, down] == "ac" && recalled seeded "a" [up, down] == "a" &&
            recalled seeded "a" [up, down, down] == "a" &&
            recalled seeded "x" [down] == "x" },
    { name := "S-<Up>, <PageUp> and C-p recall any entry, and S-<Down> goes back to the text typed"
      run :=
        pure <|
          recalled seeded "a" [sUp] == "xz" && recalled seeded "a" [sUp, sUp] == "ac" &&
            recalled seeded "a" [sUp, sUp, sDown] == "xz" &&
            recalled seeded "a" [sUp, sDown] == "a" },
    { name :=
        "an edit takes the prefix again from the text before the cursor and keeps the place in the history, and moving the cursor keeps the prefix"
      run :=
        pure <|
          recalled seeded "a" [up, { up with typed := some "ax" }] == "ax" &&
            recalled seeded "" [up, { up with typed := some "x" }] == "xy" &&
            recalled seeded "a" [up, { up with cursor := some 1 }] == "ab" },
    { name :=
        "an entry recalled after the other separator has its unescaped separators turned and the new one escaped: ?q?e then / gives q/e, /q/e then ? gives q?e, ?q/r?e then / gives q\\/r/e, ?f\\?b then / gives f\\?b"
      run :=
        let after (text : String) (typed now : Char) : String :=
          ({ text, separator := some typed } : HistoryEntry).as (some now)
        pure <|
          after "q?e" '?' '/' == "q/e" && after "q/e" '/' '?' == "q?e" &&
            after "q/r?e" '?' '/' == "q\\/r/e" &&
            after "f\\?b" '?' '/' == "f\\?b" &&
            after "f/b" '?' '/' == "f\\/b" &&
            after "q/e" '/' '/' == "q/e" },
    { name :=
        "an entry with no separator, as * and # add it, is recalled with the prompt's separator escaped where it is not already and nothing else turned: \\<fab\\> after / and ? is \\<fab\\>, ?\\/ after / is ?\\/ and after ? is \\?\\/; at a prompt with no separator it is as added"
      run :=
        let bare (text : String) (now : Option Char) : String := ({ text } : HistoryEntry).as now
        pure <|
          bare "\\<fab\\>" (some '/') == "\\<fab\\>" &&
            bare "\\<fab\\>" (some '?') == "\\<fab\\>" &&
            bare "?\\/" (some '/') == "?\\/" &&
            bare "?\\/" (some '?') == "\\?\\/" &&
            bare "\\?\\/" (some '?') == "\\?\\/" &&
            bare "a?b/c" none == "a?b/c" }]

end ModelTest
