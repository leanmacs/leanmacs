/-!
# A history of typed lines, as plain data

A prompt's history (`docs/design/keymaps-and-modes.md`, "The searches"):
the lines typed at a prompt that keeps one, as Vim 9.1 keeps its
`cmdline-history`, with the rules of recalling them, and no text and no
editor state. The editor state keeps one under each name
(`EditorState.history`, `Editor/State.lean`, "Histories"), and a prompt
that names one adds to it and recalls from it (`Editor/Api.lean`).

- **Add** (`LineHistory.add`, Vim's `add_to_history`): an empty line is not
  added; an entry equal to the one added, text and separator, is taken out
  and the new one appended, so a line typed again is the newest; the
  oldest is dropped past `LineHistory.limit` (Vim's default `'history'`, 200).
  An entry remembers the separator it was typed after (`/` or `?` for a
  search), or none, as `*` and `#` add theirs (Vim's `nv_ident` adds with
  `NUL`), and two entries equal in text but not in separator are two.
- **Recall** (`LineHistory.recallFrom`, the loop of Vim's `getcmdline` over
  `hiscnt` and `lookfor`): a step older or newer from the place the last
  recall left (`Recall.position`; none is the line as typed). With
  `prefixed` (`<Up>`, `<Down>`) only an entry that starts with the prefix
  counts, the text before the cursor when the recall started
  (`Recall.lookfor`); without (`S-<Up>`, `<PageUp>`, `C-p`), any. Older
  than the oldest it stays where it is; newer than the newest it puts the
  prefix back. Where nothing is found the minibuffer is left as it is.
  The prefix is taken again from the text before the cursor when the text
  differs from what the last recall put there (`Recall.left`), Vim's rule
  that a key other than the recall keys and the cursor keys clears
  `lookfor`; the place in the history is kept. Typing a character and
  deleting it again leaves the same text, and the prefix is kept, where Vim
  would take it again from the same text: no visible difference.
- **The separator** (`HistoryEntry.as`, Vim's rewrite in `getcmdline`): an
  entry typed after the other separator has its unescaped old separators
  turned into the new one, and the new one escaped where it is not
  already, so `?q/r?e` recalled after `/` is `q\/r/e`. An entry with no
  separator has none to turn but has the new one escaped, so `?\/` added
  by `*` is `\?\/` recalled after `?`; at a prompt with no separator an
  entry is as added.

Pinned by `ModelTest.historyChecks`.
-/

namespace Editor

/-- A line in a history: its text, and the separator it was typed after
(`/` or `?` for a search; none for a prompt that has none, and for a
line added by `*` or `#`). -/
structure HistoryEntry where
  /-- The line, as typed. -/
  text : String
  /-- The separator it was typed after, if the prompt has one; none for a
  line `*` or `#` added. -/
  separator : Option Char := none
  deriving DecidableEq, Repr, Inhabited

/-- A history: its entries, oldest first. -/
structure LineHistory where
  /-- The entries, oldest first, none empty and no two equal. -/
  entries : Array HistoryEntry := #[]
  deriving DecidableEq, Repr, Inhabited

/-- Where a recall through a history has got to ("Recall", in the module
docs). -/
structure Recall where
  /-- The index of the entry the last recall put in the minibuffer; none
  for the line as typed. -/
  position : Option Nat := none
  /-- The prefix an entry must start with to count, under `prefixed`: the
  text before the cursor when it was taken. -/
  lookfor : String := ""
  /-- The text the last recall put in the minibuffer. -/
  left : String := ""
  deriving DecidableEq, Repr, Inhabited

namespace LineHistory

/-- The most entries a history keeps: Vim 9.1's default `'history'`. -/
def limit : Nat :=
  200

/-- `history` with `entry` added ("Add", in the module docs). -/
def add (history : LineHistory) (entry : HistoryEntry) : LineHistory :=
  if entry.text.isEmpty then history
  else
    let pushed := (history.entries.filter (· != entry)).push entry
    { entries := pushed.extract (pushed.size - limit) pushed.size }

/-- The index a step from `position` reaches in a history of `size`
entries, older when `older`: none where the step leaves the entries (older
than the oldest, or newer than the newest, which is the line as typed,
`some none`). -/
def stepFrom (size : Nat) (position : Option Nat) (older : Bool) : Option (Option Nat) :=
  match position, older with
  | none, true => if size == 0 then none else some (some (size - 1))
  | none, false => none
  | some 0, true => none
  | some index, true => some (some (index - 1))
  | some index, false => if index + 1 ≥ size then some none else some (some (index + 1))

end LineHistory

/-- `entry`'s text as it is put in a minibuffer whose prompt's separator is
`separator` ("The separator", in the module docs). -/
def HistoryEntry.as (entry : HistoryEntry) (separator : Option Char) : String :=
  match separator with
  | some new =>
    -- An entry with no separator has no old one to turn.
    if entry.separator == some new then entry.text
    else
      let chars := entry.text.toList
      let escaped (index : Nat) : Bool := index > 0 && chars[index - 1]? == some '\\'
      String.join
        ((chars.zip (List.range chars.length)).map fun (char, index) =>
          if some char == entry.separator && !escaped index then new.toString
          else if char == new && !escaped index then "\\" ++ char.toString else char.toString)
  | none => entry.text

namespace LineHistory

/-- A recall through `history` from `last?`, the place the last recall
left, none before the first, one step older when `older` and newer
otherwise, counting only entries that start with the prefix when
`prefixed` ("Recall", in the module docs). `text` is the minibuffer's text
and `before` the part of it before the cursor; `separator` the prompt's.
The answer is the place reached and the text to put in the minibuffer;
none when nothing is recalled, and the minibuffer is left as it is. -/
def recallFrom (history : LineHistory) (last? : Option Recall) (older prefixed : Bool)
    (text before : String) (separator : Option Char := none) : Option (Recall × String) :=
  -- The prefix is kept while the text is what the last recall left there.
  let start : Recall :=
    match last? with
    | some last => if last.left == text then last else { last with lookfor := before }
    | none => { lookfor := before }
  let size := history.entries.size
  let counts (index : Nat) : Bool :=
    !prefixed || (history.entries[index]?.any (·.text.startsWith start.lookfor))
  -- At most one step an entry, and one past the newest.
  let rec walk (fuel : Nat) (position : Option Nat) : Option (Option Nat) :=
    match fuel with
    | 0 => none
    | fuel + 1 =>
      match stepFrom size position older with
      | none => none
      | some none => some none
      | some (some index) => if counts index then some (some index) else walk fuel (some index)
  match walk (size + 1) start.position with
  | none => none
  | some reached =>
    if reached == start.position then none
    else
      let shown :=
        match reached with
        | none => start.lookfor
        | some index => (history.entries[index]?.map (·.as separator)).getD start.lookfor
      some
        ({ start with
            position := reached, left := shown },
          shown)

end LineHistory

end Editor
