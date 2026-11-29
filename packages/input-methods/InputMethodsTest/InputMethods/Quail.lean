import Editor.Event
import Editor.InputMethod.Composing
import Editor.Test.Keys
import Editor.Value
import InputMethods.Quail
import InputMethodsTest.Check

/-!
# Model tests: `InputMethods/Quail.lean`

The model tests of the pure engine: `quailChecks`, one rule a check, over
tables built here. The test driver's root, `InputMethodsTest/Model.lean`,
runs them.
-/

namespace InputMethodsTest

open Editor
open InputMethods

/-- An entry of `keys` with `translations`. -/
def entryOf (keys : String) (translations : List String) : InputMethodsApi.Entry :=
  { keys, translations := translations.toArray }

/-- The table of the engine's checks: `\to` gives `→`, `\a` `α`, `\and`
`∧`, `\v` three translations, `\_` two and `\_1` one, and `\p` twelve,
two pages of them. -/
def quailTable : Quail.Table :=
  Quail.Table.ofEntries
    #[entryOf "\\to" ["→"], entryOf "\\a" ["α"], entryOf "\\and" ["∧"],
      entryOf "\\v" ["a", "b", "c"], entryOf "\\_" ["_", "‗"], entryOf "\\_1" ["₁"],
      entryOf "\\p" ((List.range 12).map fun index => s!"p{index + 1}")]

/-- What the engine answered each key the key string `text` names, fed in
order from nothing composed, each from the state the last answer composes. -/
def answers (text : String) (table : Quail.Table := quailTable) : Array InputMethod.Outcome :=
  ((Editor.Test.keys text).foldl
      (fun (state, answered) key =>
        let outcome := Quail.feed table state key
        ((outcome.state.bind Quail.State.decode?).getD {}, answered.push outcome))
      (({} : Quail.State), #[])).2

/-- The engine's answer to the last key of `text`, fed as `answers` feeds
it, over `table`. -/
def lastAnswer (text : String) (table : Quail.Table := quailTable) : InputMethod.Outcome :=
  (answers text table).back?.getD { state := none }

/-- The table of the checks of what is left once a key extends nothing: `a`
gives `A`, `abc` `X`, `bd` `Z` and `e` `E`, so `ab` is pending with no
complete match of its own, and what is left of it after `a`, `b`, starts
`bd` but is no entry. -/
def leftoverTable : Quail.Table :=
  Quail.Table.ofEntries
    #[entryOf "a" ["A"], entryOf "abc" ["X"], entryOf "bd" ["Z"], entryOf "e" ["E"]]

/-- The table of the checks of a leftover that is a complete match of its
own: `a` gives `A`, `b` `B` and `abyz` `W`, so `aby` is pending, and what is
left of it after `a`, `by`, settles into `b`'s `B` once `y` extends nothing. -/
def secondMatchTable : Quail.Table :=
  Quail.Table.ofEntries #[entryOf "a" ["A"], entryOf "b" ["B"], entryOf "abyz" ["W"]]

/-- The table of the cursor checks: `\\<>` gives `⟨$CURSOR⟩`, `\\<>>` gives
`⟪⟫` and `\\()` gives `($CURSOR)` and `⦅$CURSOR⦆`, so `\\()` shows
guidance; `x` gives `X`. -/
def cursorTable : Quail.Table :=
  Quail.Table.ofEntries
    #[entryOf "\\<>" ["⟨$CURSOR⟩"], entryOf "\\<>>" ["⟪⟫"],
      entryOf "\\()" ["($CURSOR)", "⦅$CURSOR⦆"], entryOf "x" ["X"]]

/-- What the answer to the last key of `text` over `cursorTable` commits,
with where it leaves the cursor, and whether it hands the key on. -/
def cursorShape (text : String) : String × Nat × Bool :=
  let outcome := lastAnswer text cursorTable
  (outcome.commit, outcome.cursorBack, outcome.handOn)

/-- The answer's fields the checks read: what it commits, its preedit, its
guidance, whether it hands the key on and whether it composes after. -/
def shape (outcome : InputMethod.Outcome) : String × String × String × Bool × Bool :=
  (outcome.commit, outcome.preedit, outcome.guidance, outcome.handOn, outcome.state.isSome)

/-- The checks of the Quail engine (`InputMethods/Quail.lean`). -/
def quailChecks : List Check :=
  [{  name :=
        "a key that starts an entry is consumed and pending, with nothing committed: \\ then t compose \\t, and a key that starts none, with nothing pending, is handed on"
      run :=
        pure
          ((answers "\\ t").map shape ==
              #[("", "\\", "", false, true), ("", "\\t", "", false, true)] &&
            shape (lastAnswer "a") == ("", "", "", true, false)) },
    { name :=
        "nothing is committed eagerly: a complete match that extends nothing stays pending until a key ends it"
      run := pure (shape (lastAnswer "\\ t o") == ("", "\\to", "", false, true)) },
    { name :=
        "a key that extends nothing commits the longest complete match and is handed on: \\a then x commits α and hands x on"
      run := pure (shape (lastAnswer "\\ a x") == ("α", "", "", true, false)) },
    { name := "the new key is handled afresh: after \\to, \\ commits → and is the pending key"
      run := pure (shape (lastAnswer "\\ t o \\") == ("→", "\\", "", false, true)) },
    { name :=
        "pending keys of which no prefix matches are committed as the text they print: \\t then x commits \\t and hands x on"
      run := pure (shape (lastAnswer "\\ t x") == ("\\t", "", "", true, false)) },
    { name :=
        "the rest of the pending keys after the longest match is fed again from nothing: with \\a and \\and, \\an then x commits αn and hands x on"
      run := pure (shape (lastAnswer "\\ a n x") == ("αn", "", "", true, false)) },
    { name :=
        "a leftover that the new key extends to the start of an entry is pending with it: with a, abc and bd, a b then d commits A and composes bd"
      run := pure (shape (lastAnswer "a b d" leftoverTable) == ("A", "bd", "", false, true)) },
    { name :=
        "a leftover that extends nothing with the new key, and is no match, is committed as typed: with a, abc and bd, a b then x commits Ab and hands x on"
      run := pure (shape (lastAnswer "a b x" leftoverTable) == ("Ab", "", "", true, false)) },
    { name :=
        "once the leftover is settled the new key is handled afresh: with a, abc, bd and e, a b then e commits Ab and composes e, rather than handing e on"
      run := pure (shape (lastAnswer "a b e" leftoverTable) == ("Ab", "e", "", false, true)) },
    { name :=
        "a leftover that is a complete match is committed as its translation: with a, b and abyz, a b then x commits AB and hands x on"
      run := pure (shape (lastAnswer "a b x" secondMatchTable) == ("AB", "", "", true, false)) },
    { name :=
        "a leftover that settles into a second complete match commits both translations: with a, b and abyz, a b y then x commits A, then B once y extends b to nothing, then y as typed, and hands x on"
      run := pure (shape (lastAnswer "a b y x" secondMatchTable) == ("ABy", "", "", true, false)) },
    { name :=
        "a key that prints nothing commits what is pending with its leftover settled: with a, b and abyz, a b then Enter commits AB and hands Enter on"
      run := pure (shape (lastAnswer "a b RET" secondMatchTable) == ("AB", "", "", true, false)) },
    { name :=
        "a key that extends nothing after paging commits the page in use: \\p then C-n then x commits p10, the first of the second page, and hands x on"
      run := pure (shape (lastAnswer "\\ p C-n x") == ("p10", "", "", true, false)) },
    { name := "Space ends a complete match by committing it and is not typed, and so does Tab"
      run :=
        pure
          (shape (lastAnswer "\\ t o SPC") == ("→", "", "", false, false) &&
            shape (lastAnswer "\\ t o TAB") == ("→", "", "", false, false)) },
    { name :=
        "Space and Tab with no complete match commit the pending keys as typed and are handed on, so the space is typed"
      run :=
        pure
          (shape (lastAnswer "\\ t SPC") == ("\\t", "", "", true, false) &&
            shape (lastAnswer "\\ t TAB") == ("\\t", "", "", true, false)) },
    { name :=
        "guidance is shown for a complete match with several translations, and for one with one translation that starts a longer entry; not for one with one that starts none, nor for no complete match"
      run :=
        pure
          ((lastAnswer "\\ v").guidance == "\\v [1/1] 1.a 2.b 3.c" &&
            (lastAnswer "\\ a").guidance == "\\a [1/1] 1.α" &&
            (lastAnswer "\\ t o").guidance == "" &&
            (lastAnswer "\\ t").guidance == "") },
    { name :=
        "the guidance's text is the pending keys, the page of the pages counted from 1, and the page's translations numbered from 1"
      run :=
        pure
          (({ pending := "\\v", page := 0, pages := 1, shown := #["a", "b", "c"] } :
                  Quail.Guidance).text ==
              "\\v [1/1] 1.a 2.b 3.c" &&
            ({ pending := "\\p", page := 1, pages := 2, shown := #["x"] } : Quail.Guidance).text ==
              "\\p [2/2] 1.x") },
    { name :=
        "a digit that extends nothing picks from the page shown: \\v then 2 commits b, and is not handed on"
      run := pure (shape (lastAnswer "\\ v 2") == ("b", "", "", false, false)) },
    { name :=
        "a digit no candidate of the page has extends nothing: \\v then 5 commits the first, a, and is handed on"
      run := pure (shape (lastAnswer "\\ v 5") == ("a", "", "", true, false)) },
    { name :=
        "a digit after a complete match that shows no guidance picks nothing and extends nothing: with \\to → → alone, \\to then 1 commits → and hands 1 on"
      run := pure (shape (lastAnswer "\\ t o 1") == ("→", "", "", true, false)) },
    { name :=
        "a digit that would extend the pending keys extends them, so every entry stays typable: \\_ then 1 composes \\_1"
      run := pure (shape (lastAnswer "\\ _ 1") == ("", "\\_1", "", false, true)) },
    { name :=
        "C-n and C-p move a page of the candidates, nine a page, and wrap; a digit and Space read the page shown"
      run :=
        let page1 := "\\p [1/2] 1.p1 2.p2 3.p3 4.p4 5.p5 6.p6 7.p7 8.p8 9.p9"
        let page2 := "\\p [2/2] 1.p10 2.p11 3.p12"
        pure
          ((answers "\\ p C-n C-n C-p C-p").map (·.guidance) ==
              #["", page1, page2, page1, page2, page1] &&
            shape (lastAnswer "\\ p C-n 2") == ("p11", "", "", false, false) &&
            shape (lastAnswer "\\ p C-p SPC") == ("p10", "", "", false, false)) },
    { name :=
        "C-n and C-p after a complete match that shows no guidance page nothing and extend nothing: \\to then C-n commits → and is handed on, and so does C-p"
      run :=
        pure
          (shape (lastAnswer "\\ t o C-n") == ("→", "", "", true, false) &&
            shape (lastAnswer "\\ t o C-p") == ("→", "", "", true, false)) },
    { name :=
        "C-n with no complete match extends nothing: \\t then C-n commits \\t and is handed on"
      run := pure (shape (lastAnswer "\\ t C-n") == ("\\t", "", "", true, false)) },
    { name :=
        "Backspace drops the last pending key, and with none left ends the composition, deleting nothing and handing nothing on"
      run :=
        pure
          (shape (lastAnswer "\\ t o <Backspace>") == ("", "\\t", "", false, true) &&
            shape (lastAnswer "\\ <Backspace>") == ("", "", "", false, false)) },
    { name := "Escape drops the pending keys, committing nothing, and is handed on"
      run := pure (shape (lastAnswer "\\ t <Escape>") == ("", "", "", true, false)) },
    { name := "any other key extends nothing: Enter after \\to commits → and is handed on"
      run := pure (shape (lastAnswer "\\ t o RET") == ("→", "", "", true, false)) },
    { name :=
        "a translation with a cursor commits its text, and the answer's cursorBack is its back: \\<> then Space commits ⟨⟩ leaving the cursor 1 character back"
      run := pure (cursorShape "\\ < > SPC" == ("⟨⟩", 1, false)) },
    { name :=
        "a key that extends nothing after a cursor translation commits it with its back and hands the key on: \\<> then a commits ⟨⟩, back 1, and hands a on"
      run := pure (cursorShape "\\ < > a" == ("⟨⟩", 1, true)) },
    { name :=
        "a cursor translation followed in the same commit by more text leaves the cursor at the commit's end: \\<>y settles into ⟨⟩y and \\<>x flushes into ⟨⟩X, each with back 0, while \\<> alone keeps back 1, and a translation with no marker leaves back 0"
      run :=
        pure
          (cursorShape "\\ < > x" == ("⟨⟩", 1, false) &&
            (Quail.settle cursorTable "\\<>y").1 == { text := "⟨⟩y", back := 0 } &&
            Quail.flush cursorTable "\\<>x" == { text := "⟨⟩X", back := 0 } &&
            (Quail.settle cursorTable "\\<>").1 == { text := "⟨⟩", back := 1 } &&
            cursorShape "\\ < > > SPC" == ("⟪⟫", 0, false)) },
    { name :=
        "a digit that picks a cursor translation commits its text with its back: \\() then 2 commits ⦅⦆ and \\() then 1 commits (), each leaving the cursor 1 character back"
      run :=
        pure
          (cursorShape "\\ ( ) 2" == ("⦅⦆", 1, false) &&
            cursorShape "\\ ( ) 1" == ("()", 1, false)) },
    { name := "the guidance shows a translation's text without the marker"
      run := pure ((lastAnswer "\\ ( )" cursorTable).guidance == "\\() [1/1] 1.() 2.⦅⦆") },
    { name :=
        "over two layers, the later layer's entry wins and the earlier's longer entries still extend"
      run :=
        let earlier := InputMethodsApi.Table.ofEntries #[entryOf "\\a" ["α"], entryOf "\\and" ["∧"]]
        let later := InputMethodsApi.Table.ofEntries #[entryOf "\\a" ["A"]]
        let table := Quail.Table.of { name := "", short := "", layers := #[later, earlier] }
        pure
          (table.complete? "\\a" == some #[{ text := "A" }] && table.extends? "\\a" &&
            shape (lastAnswer "\\ a n d SPC" table) == ("∧", "", "", false, false) &&
            shape (lastAnswer "\\ a SPC" table) == ("A", "", "", false, false)) },
    { name :=
        "the engine's state kept as a plain tree is read back as itself, and a tree that is no state reads as none"
      run :=
        let state : Quail.State := { pending := "\\p", page := 1 }
        pure
          (Quail.State.decode? state.encode == some state && (Quail.State.decode? .null).isNone &&
            (Quail.State.decode? (.record [("pending", .str "\\")])).isNone) }]

end InputMethodsTest
