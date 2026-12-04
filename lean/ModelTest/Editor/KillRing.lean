import Editor.KillRing
import ModelTest.Check

/-!
# Model tests: `Editor/KillRing.lean`

The model tests of `Editor/KillRing.lean`: `killRingChecks`. The root module
`ModelTest` runs them; its module doc says what each shows.
-/

namespace ModelTest

open Editor

/-- A ring entry of `text` that is not line-wise and has the empty label,
as the checks write one. -/
def killed (text : String) : KillRing.Entry :=
  { text }

/-- A ring that had `texts` pushed in turn under the cap `max`. -/
def killsPushed (max : Nat) (texts : List String) : KillRing :=
  texts.foldl (fun ring text => ring.push max (killed text)) {}

/-- The checks of the kill ring's operations. -/
def killRingChecks : List Check :=
  [{  name := "the kill ring keeps Emacs's kill-ring-max of 120 when config sets no cap"
      run := return KillRing.defaultMax == 120 },
    { name := "an empty kill ring has no entry and nothing to yank"
      run :=
        let ring : KillRing := {}
        return ring.entries.isEmpty && ring.entry? 0 == none && ring.yanked? == none },
    { name := "pushing under the cap keeps every entry, newest first"
      run :=
        let ring := killsPushed 3 ["a", "b"]
        return ring.entries == #[killed "b", killed "a"] },
    { name := "pushing more entries than the cap keeps the newest, up to the cap, newest first"
      run :=
        let ring := killsPushed 3 ["a", "b", "c", "d", "e"]
        return ring.entries == #[killed "e", killed "d", killed "c"] &&
          ring.entry? 0 == some (killed "e") && ring.entry? 2 == some (killed "c") &&
          ring.entry? 3 == none },
    { name := "extending the newest entry at its end and at its start joins the text into that \
        one entry, and the ring's length is unchanged"
      run :=
        let ring := ((killsPushed 5 ["one", "two"]).extend " line" false).extend "the " true
        return ring.entries == #[killed "the two line", killed "one"] && ring.entries.size == 2 },
    { name := "extending a line-wise entry keeps it line-wise"
      run :=
        let ring := (KillRing.push 5 { text := "a\n", linewise := true } {}).extend "b\n" false
        return ring.entries == #[{ text := "a\nb\n", linewise := true }] },
    { name := "extending an empty ring starts it with one entry"
      run :=
        let ring := KillRing.extend "x" true {}
        return ring.entries == #[killed "x"] },
    { name := "yanking reads the newest entry after a push"
      run := return (killsPushed 5 ["a", "b", "c"]).yanked? == some (killed "c") },
    { name := "rotating by one reads the next older entry, and past the oldest wraps to the newest"
      run :=
        let ring := killsPushed 5 ["a", "b", "c"]
        return (ring.rotate 1).yanked? == some (killed "b") &&
          (ring.rotate 2).yanked? == some (killed "a") &&
          (ring.rotate 3).yanked? == some (killed "c") &&
          ((ring.rotate 2).rotate 1).yanked? == some (killed "c") },
    { name := "rotating by minus one from the newest reads the oldest"
      run := return ((killsPushed 5 ["a", "b", "c"]).rotate (-1)).yanked? == some (killed "a") },
    { name := "rotating leaves the entries as they were"
      run :=
        let ring := killsPushed 5 ["a", "b", "c"]
        return (ring.rotate 2).entries == ring.entries },
    { name := "a push or an extension sets yanking back to the newest entry"
      run :=
        let rotated := (killsPushed 5 ["a", "b", "c"]).rotate 2
        return (rotated.push 5 (killed "d")).yanked? == some (killed "d") &&
          (rotated.extend "!" false).yanked? == some (killed "c!") },
    { name := "an empty ring rotates to itself"
      run := return KillRing.rotate 3 ({} : KillRing) == {} },
    { name := "a pushed entry keeps the label its pusher gave it, and an extension of it keeps \
        the label"
      run :=
        let ring := KillRing.push 5 { text := "a", made := "label" } {}
        return ring.entry? 0 == some { text := "a", made := "label" } &&
          (ring.extend "b" false).entry? 0 == some { text := "ab", made := "label" } },
    { name := "extending an empty ring starts an entry with the empty label"
      run := return (KillRing.extend "x" false {}).entry? 0 == some { text := "x", made := "" } }]

end ModelTest
