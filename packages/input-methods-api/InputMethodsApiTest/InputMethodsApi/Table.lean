import InputMethodsApi.Table

/-!
# Model tests: `InputMethodsApi/Table.lean`

The tests of a translation's cursor marker and of a method's trie:
`inputMethodsApiTableChecks`. The test driver's root,
`InputMethodsApiTest/Model.lean`, runs them.
-/

namespace InputMethodsApiTest

open InputMethodsApi

/-- The table of the trie's checks: `\a` gives `α`, `\and` `∧`, `\b` has no
translation, and `\to` gives `→` then `⟶`. -/
def trieTable : Table :=
  Table.ofEntries
    #[{ keys := "\\a", translations := #["α"] }, { keys := "\\and", translations := #["∧"] },
      { keys := "\\b", translations := #[] }, { keys := "\\to", translations := #["→", "⟶"] }]

/-- The checks of `InputMethodsApi/Table.lean`, each with what must hold as
a sentence. -/
def inputMethodsApiTableChecks : List (String × Bool) :=
  [("a translation with no marker is its text, leaving the cursor after it",
      Translation.ofText "→" == { text := "→", back := 0 }),
    ("a translation with the marker is its text without it, leaving the cursor where the marker was: ⟨$CURSOR⟩ is ⟨⟩ with the cursor 1 character back",
      Translation.ofText "⟨$CURSOR⟩" == { text := "⟨⟩", back := 1 } && cursorMarker == "$CURSOR"),
    ("a marker first leaves the cursor before the whole text, and a marker last after it",
      Translation.ofText "$CURSOR⟩⟩" == { text := "⟩⟩", back := 2 } &&
        Translation.ofText "⟨⟨$CURSOR" == { text := "⟨⟨", back := 0 }),
    ("of two markers the first is the cursor and the second is dropped",
      Translation.ofText "a$CURSORb$CURSORc" == { text := "abc", back := 2 }),
    ("a table's complete match is the translations of the entry of exactly those keys, the markers read once, and keys no entry has have none",
      trieTable.complete? "\\a" == some #[{ text := "α" }] &&
        trieTable.complete? "\\to" == some #[{ text := "→" }, { text := "⟶" }] &&
        (Table.ofEntries #[{ keys := "\\<>", translations := #["⟨$CURSOR⟩"] }]).complete? "\\<>" ==
          some #[{ text := "⟨⟩", back := 1 }] &&
        trieTable.complete? "\\an" == none &&
        trieTable.complete? "\\x" == none &&
        trieTable.complete? "\\b" == some #[]),
    ("a table's keys extend when a longer entry starts with them: a prefix of an entry does, a whole key with no longer one does not, and a key with a longer one does",
      trieTable.extends? "\\t" && trieTable.extends? "\\" && !trieTable.extends? "\\to" &&
        trieTable.extends? "\\a" &&
        !trieTable.extends? "\\x"),
    ("a later entry of the same keys replaces the earlier one",
      (trieTable.insert "\\a" #[{ text := "A" }]).complete? "\\a" == some #[{ text := "A" }]),
    ("a table's size counts the keys that have an entry",
      trieTable.size == 4 && (trieTable.insert "\\a" #[]).size == 4 && Table.empty.size == 0)]

end InputMethodsApiTest
