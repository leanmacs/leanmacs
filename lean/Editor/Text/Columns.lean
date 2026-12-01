/-!
# Columns of a row in other units

The column of a place in one row of text, converted between the bytes of
UTF-8 the editor counts in and the UTF-16 code units a language server
counts in by default (`docs/design/text-and-display.md`, "Positions"): pure
functions over the row's content, the row without its line break, which a
caller has read already (`SnapshotId.rowContent`).

They are total, and clamp as the Language Server Protocol says a client
reads a position: a character past the line's end is the line's end.

- **`byteOfUtf16 row units`**: the byte column of the character boundary
  `units` code units into `row`. Past the row's end, the row's byte
  length. Between the two units of one character outside the Basic
  Multilingual Plane, that character's start.
- **`utf16OfByte row bytes`**: the other way, the code units before the byte
  column `bytes`. A byte inside a character gives that character's start;
  past the end, the row's length in code units.
- **`byteOfUtf8 row bytes`**: a byte column from a server that counts in
  UTF-8, snapped to the start of the character it is inside and clamped to
  the row's end. No units are counted.

## Why not the text port's `ColumnUnit.utf16`

The text port converts a point whose column is in UTF-16 code units
(`SnapshotId.offsetOf point .utf16`), but only an exact one: a point inside
a character or past its row's end is refused (`Editor/Text.lean`). A
server's position may be either, and the protocol says how to read it, so
the client clamps first, here, and then asks the port for the offset of a
point in bytes. On every exact point the two agree, which the model tests
hold against the text model (`ModelTest.textColumnsChecks`).

It is a core module because a client of any language server needs it, as
the conversion of an edit's points does (`docs/design/text-and-display.md`,
"Points in UTF-16 in an edit"): the package `lsp` converts its positions
with it (`packages/lsp/Lsp/Positions.lean`).
-/

namespace Editor.Columns

/-- How many UTF-16 code units `c` is: two outside the Basic Multilingual
Plane, one inside it. -/
def utf16Width (c : Char) : Nat :=
  if c.val < 0x10000 then 1 else 2

/-- The byte column of the character boundary `units` UTF-16 code units into
`row` (the module docs): the row's byte length past its end, and a
character's start for a unit between its two. -/
def byteOfUtf16 (row : String) (units : Nat) : Nat :=
  go row.toList 0 0
where
  /-- Walks the characters that are left, `counted` code units and `bytes`
  bytes in. -/
  go : List Char → Nat → Nat → Nat
    | [], _, bytes => bytes
    | c :: rest, counted, bytes =>
      if counted + utf16Width c ≤ units then go rest (counted + utf16Width c) (bytes + c.utf8Size)
      else bytes

/-- How many UTF-16 code units of `row` come before the byte column `bytes`
(the module docs): a byte inside a character counts to that character's
start, and one past the end gives the row's length in code units. -/
def utf16OfByte (row : String) (bytes : Nat) : Nat :=
  go row.toList 0 0
where
  /-- Walks the characters that are left, `passed` bytes and `counted` code
  units in. -/
  go : List Char → Nat → Nat → Nat
    | [], _, counted => counted
    | c :: rest, passed, counted =>
      if passed + c.utf8Size ≤ bytes then go rest (passed + c.utf8Size) (counted + utf16Width c)
      else counted

/-- The byte column `bytes` of `row`, from a server that counts in UTF-8,
snapped to the start of the character it is inside and clamped to the row's
byte length (the module docs). -/
def byteOfUtf8 (row : String) (bytes : Nat) : Nat :=
  go row.toList 0
where
  /-- Walks the characters that are left, `passed` bytes in. -/
  go : List Char → Nat → Nat
    | [], passed => passed
    | c :: rest, passed =>
      if passed + c.utf8Size ≤ bytes then go rest (passed + c.utf8Size) else passed

end Editor.Columns
