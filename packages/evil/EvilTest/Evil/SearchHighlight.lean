import Evil.Compiled
import Evil.SearchHighlight
import EvilTest.Check
import EvilTest.Support.Evil

/-!
# Model tests: `Evil/SearchHighlight.lean`

The model tests of `Evil/SearchHighlight.lean`:
`evilSearchHighlightChecks`. They assert the state evil's commands and
searches set (`EditorState.searchHighlight`,
`EditorState.searchHighlightHidden`); whether the loop then draws the
matches is the core's, pinned by `ModelTest.searchDecorationChecks`.
-/

namespace EvilTest

open Editor
open Editor.Test

/-- `fixture`'s driver on `exHanded` (or `handed`), fed `typed`. -/
def highlightFed (fixture typed : String) (handed : Loop.Keys Vim.Default.scheme := exHanded) :
    Option EvilDriver :=
  (evilDriver fixture handed).map (evilFed · typed)

/-- The ex line `name` typed after `:` and accepted, as keys. -/
def exTyped (name : String) : String :=
  s!": {" ".intercalate (name.toList.map Char.toString)} RET"

/-- Whether `typed`, after `/foo RET :noh RET` on `fixture`, leaves the
matches hidden. -/
def hiddenAfter (fixture typed : String) : Option Bool :=
  (highlightFed fixture s!"/ f o o RET {exTyped "noh"} {typed}").map
    (·.loop.state.searchHighlightHidden)

/-- The checks of `:nohlsearch`, `:hlsearch` and the searches that show the
matches again (`Evil/SearchHighlight.lean`), on the loop's driver over the
editor's models, under the Vim scheme that ships with evil's commands and
the kit's ex line (`exHanded`). -/
def evilSearchHighlightChecks : List Check :=
  [{  name :=
        "each spelling from :noh to :nohlsearch hides the matches, leaves the last search and the choice as they were, and says nothing"
      run :=
        pure <|
          Evil.hideSearchHighlightExNames.length == 8 &&
            Evil.hideSearchHighlightExNames.all fun name =>
              match highlightFed "|foo foo" s!"/ f o o RET {exTyped name}" with
              | none => false
              | some driver =>
                let state := driver.loop.state
                state.searchHighlightHidden &&
                  state.lastSearch == some { pattern := "foo", forward := true } &&
                  state.searchHighlight == none &&
                  state.echo.isEmpty },
    { name :=
        "after :noh every search shows the matches again: / and ? , n, N, * and # on a word, d/ and dn, and a / that fails with E486"
      run :=
        pure <|
          ["/ f o o RET", "? f o o RET", "n", "N", "*", "#", "d / f o o RET", "d n",
                "/ z z z RET"].all
            fun typed => hiddenAfter "|foo foo foo" typed == some false },
    { name :=
        "after :noh a cancelled /, a * with no word under the cursor, motions that are no search and character finds leave the matches hidden"
      run :=
        pure <|
          ["/ f o <Escape>", "j", "w", "f x", "f x ;"].all
              (fun typed => hiddenAfter "|foo x foo\nfoo" typed == some true) &&
            hiddenAfter "foo\n|  \nfoo" "k *" == some true },
    { name := "n keeps the last search as it was, and N keeps its direction"
      run :=
        pure <|
          ((highlightFed "|foo foo foo" "# n").map (·.loop.state.lastSearch) ==
              some (some { pattern := "\\<foo\\>", forward := false, smartCase := false })) &&
            (highlightFed "|foo foo foo" "/ f o o RET N").map (·.loop.state.lastSearch) ==
              some (some { pattern := "foo", forward := true }) },
    { name :=
        ":hlsearch chooses the highlight on and shows hidden matches; :hlsearch! toggles what is in effect, from config's setting and from none; search-highlight-mode false chooses it off"
      run :=
        let configured : Loop.Keys Vim.Default.scheme :=
          { exHanded with registered := { exHanded.registered with searchHighlight := true } }
        let choice (driver : Option EvilDriver) : Option (Option Bool × Bool) :=
          driver.map fun driver =>
            (driver.loop.state.searchHighlight, driver.loop.state.searchHighlightHidden)
        pure <|
          choice (highlightFed "|foo" s!"/ f o o RET {exTyped "noh"} {exTyped "hlsearch"}") ==
              some (some true, false) &&
            choice (highlightFed "|foo" (exTyped "hlsearch!") configured) ==
              some (some false, false) &&
            choice (highlightFed "|foo" (exTyped "hlsearch!")) == some (some true, false) &&
            choice
                ((evilDriver "|foo" exHanded).map fun driver =>
                  (driver.stepped
                      (driver.loop.invoke driver.handed
                        { command := Evil.searchHighlightModeName,
                          arguments := [.bool false] })).1) ==
              some (some false, false) &&
            choice (highlightFed "|foo" s!"{exTyped "hlsearch"} {exTyped "hlsearch!"}") ==
              some (some false, false) &&
            choice (highlightFed "|foo" s!"{exTyped "hlsearch!"} {exTyped "hlsearch!"}") ==
              some (some false, false) &&
            choice
                ((evilDriver "|foo" configured).map fun driver =>
                  evilFed
                    (driver.stepped
                        (driver.loop.invoke driver.handed
                          { command := Evil.searchHighlightModeName,
                            arguments := [.bool false] })).1
                    (exTyped "hlsearch!")) ==
              some (some true, false) }]

end EvilTest
