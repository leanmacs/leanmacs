import Editor.State

/-!
# The search line

A line typed at `/` or `?` read as Vim 9.1's `do_search` reads it
(`:help search-offset`, `:help //;`), pure: `SearchCommand.parse` cuts it
into parts, each a pattern, an offset and a direction, which the search
motions run one after another (`Evil/Motions.lean`, `searchMotion`).

- **The pattern** runs to the part's separator (`/` or `?`), as Vim's
  `skip_regexp` finds it under `magic`: a backslash escapes the character
  after it, so `a\/b` is one pattern; a `[` opens a collection
  (`skip_anyof`) the separator does not end, with an optional `^`, a
  leading `]` or `-`, a backslash before one of `]^-n\` or `nrtebdoxuU`,
  and the elements `[:name:]`, `[=x=]` and `[.x.]`; a `[` that does not
  close takes the rest of the line. In a `?` part `\?` is a literal `?`,
  and its backslash is dropped. An empty pattern is the last one.
- **The offset**, after a closing separator: `+N`, `-N` or `N` lines from
  the match (a bare `+` or `-` is 1); `e`, `s` or `b` (the same as `s`)
  with an optional `+N`, `-N` or `N` characters from its last character or
  its start. A pattern with no closing separator, or none after it, has no
  offset. The line that is empty to its end keeps the last offset; a part
  with a pattern or a separator sets its own.
- **What follows** the offset is ignored unless it is `;`, which must be
  followed by `/` or `?` starting the next part in that direction; anything
  else ends the line with `E386` (`noSeparatorAfterSemicolon`).
-/

namespace Editor.Evil

/-- One part of a search line (`:help //;`). -/
structure SearchPart where
  /-- The pattern, as typed; `none` for the last pattern. -/
  pattern : Option String
  /-- The offset; `none` to keep the last one, for a part empty to its end. -/
  offset : Option SearchOffset
  /-- Whether it searches forward, as a part typed after `/` does. -/
  forward : Bool
  deriving DecidableEq, Repr

/-- A search line, read: its parts in order, and why it ended early, if it
did, after the last of them. -/
structure SearchLine where
  /-- The parts, in order. -/
  parts : Array SearchPart
  /-- Why the line ended before its end: `E386` after a `;`. The parts
  before it run. -/
  error : Option String := none
  deriving DecidableEq, Repr

/-- What a search line says when `;` is followed by neither `/` nor `?`:
Vim's E386, with its two spaces. -/
def noSeparatorAfterSemicolon : String :=
  "E386: Expected '?' or '/'  after ';'"

namespace SearchCommand

/-- The names of the classes a collection's `[:name:]` may give, Vim's
(`get_char_class`). -/
def classNames : List String :=
  ["alnum", "alpha", "blank", "cntrl", "digit", "graph", "lower", "print", "punct", "space",
    "upper", "xdigit", "tab", "return", "backspace", "escape", "ident", "keyword", "fname"]

/-- How many characters of `chars` from `place`, a `[`, an element of a
collection takes: `[:name:]` for a class Vim knows, `[=x=]` or `[.x.]`;
none when there is none there. -/
def elementLength (chars : Array Char) (place : Nat) : Option Nat :=
  let char (index : Nat) : Option Char := chars[place + index]?
  match char 1 with
  | some ':' =>
    let name := ((chars.extract (place + 2) chars.size).toList.takeWhile (· != ':'))
    if
        char (name.length + 2) == some ':' && char (name.length + 3) == some ']' &&
          classNames.contains (String.ofList name) then
      some (name.length + 4)
    else none
  | some '=' => if char 3 == some '=' && char 4 == some ']' then some 5 else none
  | some '.' => if char 3 == some '.' && char 4 == some ']' then some 5 else none
  | _ => none

/-- Where the collection whose first character is at `place` (just after its
`[`) ends in `chars`: at its closing `]`, or at the end of the line when it
does not close. Vim's `skip_anyof`. -/
def collectionEnd (chars : Array Char) (place : Nat) : Nat :=
  Id.run do
    let mut here := place
    if chars[here]? == some '^' then
      here := here + 1
    if chars[here]? == some ']' || chars[here]? == some '-' then
      here := here + 1
    while here < chars.size && chars[here]? != some ']' do
      match chars[here]?, chars[here + 1]? with
      | some '-', next =>
        here := here + 1
        if next != some ']' && next.isSome then
          here := here + 1
      | some '\\', some next =>
        here := here + if "]^-n\\".contains next || "nrtebdoxuU".contains next then 2 else 1
      | some '[', _ =>
        here := here + (elementLength chars here).getD 1
      | _, _ =>
        here := here + 1
    return here

/-- The pattern of the part that starts at `place` in `chars`, typed after
`separator`, and where it ends: at its closing separator, or at the end of
the line. Vim's `skip_regexp`, which drops the backslash of `\?` in a `?`
part. -/
def patternFrom (chars : Array Char) (place : Nat) (separator : Char) : List Char × Nat :=
  Id.run do
    let mut here := place
    let mut pattern : Array Char := #[]
    while here < chars.size && chars[here]? != some separator do
      match chars[here]?, chars[here + 1]? with
      | some '[', _ =>
        let stop := collectionEnd chars (here + 1)
        pattern := pattern ++ chars.extract here (stop + 1)
        here := stop + 1
      | some '\\', some next =>
        pattern :=
          if separator == '?' && next == '?' then pattern.push '?'
          else (pattern.push '\\').push next
        here := here + 2
      | some char, _ =>
        pattern := pattern.push char
        here := here + 1
      | none, _ =>
        here := here + 1
    return (pattern.toList, min here chars.size)

/-- The offset at `place` in `chars`, after a part's closing separator, and
where it ends. Vim's: a sign or digit is a line offset; `e`, `s` or `b` a
character one; then a number, a bare sign being 1. -/
def offsetFrom (chars : Array Char) (place : Nat) : SearchOffset × Nat :=
  Id.run do
    let isSign (char : Option Char) := char == some '+' || char == some '-'
    let isDigit (char : Option Char) := char.any Char.isDigit
    let mut here := place
    let mut kind : SearchOffset.Kind := .none
    if isSign chars[here]? || isDigit chars[here]? then
      kind := .line
    else if chars[here]? == some 'e' then
      kind := .last
      here := here + 1
    else if chars[here]? == some 's' || chars[here]? == some 'b' then
      kind := .start
      here := here + 1
    let mut count : Int := 0
    if isSign chars[here]? || isDigit chars[here]? then
      let negative := chars[here]? == some '-'
      if isSign chars[here]? then
        here := here + 1
      let digits := (chars.extract here chars.size).toList.takeWhile Char.isDigit
      here := here + digits.length
      let magnitude : Int := if digits.isEmpty then 1 else (String.ofList digits).toNat!
      count := if negative then -magnitude else magnitude
    return ({ kind, count }, here)

/-- The line `typed` after `separator` (`/` or `?`), read into its parts
(the module docs). -/
def parse (typed : String) (separator : Char) : SearchLine :=
  Id.run do
    let chars := typed.toList.toArray
    let mut parts : Array SearchPart := #[]
    let mut here := 0
    let mut separator := separator
    repeat
      let forward := separator != '?'
      if here ≥ chars.size then
        -- Empty to its end: the last pattern and the last offset.
        parts := parts.push { pattern := none, offset := none, forward }
        break
      let (pattern, stop) := patternFrom chars here separator
      let afterSeparator := if chars[stop]? == some separator then stop + 1 else stop
      let (offset, next) := offsetFrom chars afterSeparator
      parts :=
        parts.push
          { pattern := if pattern.isEmpty then none else some (String.ofList pattern)
            offset := some offset, forward }
      if chars[next]? != some ';' then
        break
      match chars[next + 1]? with
      | some following =>
        if following == '/' || following == '?' then
          separator := following
          here := next + 2
        else
          return { parts, error := some noSeparatorAfterSemicolon }
      | none =>
        return { parts, error := some noSeparatorAfterSemicolon }
    return { parts }

end SearchCommand

end Editor.Evil
