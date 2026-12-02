import Evil

/-!
# Evil: `C-a` and `C-x`

Vim's `CTRL-A` and `CTRL-X` with `nrformats` holding `hex` alone: the
number at or after the cursor has an amount added. Evil itself binds
neither; evil users have them from evil-numbers, which follows Vim. The
rule is `addToNumber`, pure, over one line's text (no line break) and a
byte offset on it, read from Vim's `do_addsub`:

1. **Finding the number, on the line, from the head.** First back up from
   the head over hex digits; if that lands on an `x` or `X` preceded by `0`
   and followed by a hex digit, the number is that hex number, so a head
   on the `x` or on any hex digit of `0x1f` finds it. Otherwise go forward
   from the head to the first decimal digit, then back over the digits
   before it, so a head inside `1234` takes the whole number. With no digit
   at or after the head on the line, nothing is found: a number wholly
   before the head is not found, and no line is crossed.
2. **Hex from its `0`.** Digits found that start `0x` or `0X` followed by a
   hex digit are hex too, so a head on the `0`, or before it, finds `0xff`
   as hex. `0x` with no hex digit after it is the decimal `0` (`0xg`
   becomes `1xg`).
3. **Sign.** A `-` right before a decimal number's first digit is its sign,
   whatever precedes the `-` (`foo-1` becomes `foo0`), and a head on the
   `-` finds the number after it. Hex is unsigned: a `-` before `0x` is
   left (`-0x1` becomes `-0x2`).
4. **Arithmetic.** Decimal is an unbounded `Int`: crossing zero adds or
   drops the `-` (`0` less 1 is `-1`, `-1` plus 1 is `0`). Hex is unsigned
   64-bit and wraps, as Vim's does (`0x0` less 1 is `0xffffffffffffffff`);
   a hex number of more than 64 bits is read as the largest 64-bit value,
   as Vim reads one.
5. **Width.** When the number's first digit is `0` (every hex number,
   whose prefix starts `0`, and a decimal such as `007`), its digit count,
   the `-` and the prefix left out, is kept by padding with leading zeros:
   `007` plus 1 is `008`, `-007` plus 10 is `003`, `0x00ff` plus 1 is
   `0x0100`, `0xff` less 255 is `0x00`. A decimal whose first digit is not
   `0` gets no padding (`99` plus 1 is `100`).
6. **Hex case.** The prefix's `x` or `X` is kept. The result's letters take
   the case of the last letter of the number as it was, its `x` or `X`
   included, as Vim's do: `0xfe` plus 1 is `0xff`, `0xFE` plus 1 is
   `0xFF`, `0xFe` plus 1 is `0xff`, and `0X9` plus 1 is `0XA`.

The commands are `incrementNumber` (`increment-number`, `C-a`) and
`decrementNumber` (`decrement-number`, `C-x`), whose arguments are the
count and the register (`addAtCursor`):

7. **Cursor.** It rests on the result's last digit. With no number found
   the command gives up (`noNumber`): the text and the cursor are as they
   were and, a give-up being rolled back, it is not the last change (Vim
   beeps).
8. **One edit.** The number, with its sign where it had one, is replaced
   in one edit carrying the selection from before, so it is one step of
   the history, which `u` takes back with the cursor from before, and the
   last change, which `.` replays. The amount is the count, 1 with none,
   added by `C-a` and taken away by `C-x`. The register named is read and
   ignored, as `r`'s is. The line is read up to where its content ends, so
   a CRLF line break is never part of it.

**Departures from Vim** (`docs/design/keymaps-and-modes.md`): decimal is
not clamped at Vim's 64-bit limits; binary `0b`, octal and alphabetic
numbers are not recognised (`0b101` plus 1 is `1b101`, where Vim's default
`nrformats=bin,hex` gives `0b110`); and the padding of rule 5 follows Vim,
where evil-numbers drops leading zeros by default.

Pinned by `EvilTest.evilNumberChecks`.
-/

namespace Editor.Evil

/-- The edit `addToNumber` gives: the span of the line to replace, as byte
offsets with `stop` exclusive, the sign included when the number had one,
and the number written there in its place. -/
structure NumberEdit where
  /-- Where the span starts. -/
  start : Nat
  /-- Where the span stops, exclusive. -/
  stop : Nat
  /-- The new number. -/
  text : String
  deriving BEq, Repr

/-- Whether `byte` is an ASCII decimal digit. -/
private def isDigitByte (byte : UInt8) : Bool :=
  48 ≤ byte && byte ≤ 57

/-- Whether `byte` is an ASCII hex digit, of either case. -/
private def isHexByte (byte : UInt8) : Bool :=
  isDigitByte byte || (97 ≤ byte && byte ≤ 102) || (65 ≤ byte && byte ≤ 70)

/-- Whether `byte` is an ASCII `x` or `X`. -/
private def isXByte (byte : UInt8) : Bool :=
  byte == 120 || byte == 88

/-- Whether `byte` is an ASCII letter. -/
private def isLetterByte (byte : UInt8) : Bool :=
  (97 ≤ byte && byte ≤ 122) || (65 ≤ byte && byte ≤ 90)

/-- The value of the hex digit `byte`. -/
private def hexValue (byte : UInt8) : Nat :=
  if isDigitByte byte then byte.toNat - 48
  else if 97 ≤ byte then byte.toNat - 87 else byte.toNat - 55

/-- The values 64-bit hex wraps at. -/
private def hexModulus : Nat :=
  2 ^ 64

/-- `digits` after as many `0`s as make it `width` long, or as it is when
it is that long already. -/
private def padded (width : Nat) (digits : String) : String :=
  String.ofList (List.replicate (width - digits.length) '0') ++ digits

/-- The number at or after the byte offset `column` of `line`, with `delta`
added: rules 1 to 6 of the module docs. `none` when there is no number at
or after `column` on the line. Every byte it reads that it acts on is
ASCII, and no UTF-8 continuation byte is, so it walks `line`'s bytes. -/
def addToNumber (line : String) (column : Nat) (delta : Int) : Option NumberEdit :=
  Id.run do
    let bytes := line.toUTF8
    let byte (index : Nat) : UInt8 := if h : index < bytes.size then bytes[index] else 0
    -- Rule 1: on the `x` or a digit of a hex number, back to its `0`.
    let mut first := column
    while first > 0 && isHexByte (byte first) do
      first := first - 1
    if
        first > 0 && isXByte (byte first) && byte (first - 1) == 48 &&
          isHexByte (byte (first + 1)) then
      first := first - 1
    else
      first := column
      while first < bytes.size && !isDigitByte (byte first) do
        first := first + 1
      if first ≥ bytes.size then
        return none
      while first > 0 && isDigitByte (byte (first - 1)) do
        first := first - 1
    -- Rule 2: hex from its `0`.
    if byte first == 48 && isXByte (byte (first + 1)) && isHexByte (byte (first + 2)) then
      let mut stop := first + 2
      let mut value := 0
      -- Rule 6: the case of the last letter, the `x` included.
      let mut upper := byte (first + 1) == 88
      while isHexByte (byte stop) do
        value := value * 16 + hexValue (byte stop)
        if isLetterByte (byte stop) then
          upper := byte stop ≤ 90
        stop := stop + 1
      -- Rule 4: more than 64 bits reads as the largest value, and it wraps.
      let read := min value (hexModulus - 1)
      let sum := ((read : Int) + delta) % (hexModulus : Int)
      let digits := String.ofList (Nat.toDigits 16 sum.toNat)
      let digits := if upper then digits.map Char.toUpper else digits
      let lead := String.ofList ['0', Char.ofNat (byte (first + 1)).toNat]
      return some { start := first, stop, text := lead ++ padded (stop - first - 2) digits }
    else
      let mut stop := first
      let mut value := 0
      while isDigitByte (byte stop) do
        value := value * 10 + (byte stop).toNat - 48
        stop := stop + 1
      -- Rule 3: the sign.
      let negative := first > 0 && byte (first - 1) == 45
      let start := if negative then first - 1 else first
      let sum := (if negative then -(value : Int) else value) + delta
      let digits := toString sum.natAbs
      -- Rule 5: a leading zero keeps the width.
      let digits := if byte first == 48 then padded (stop - first) digits else digits
      return some { start, stop, text := (if sum < 0 then "-" else "") ++ digits }

/-- What `command` gives up with when there is no number at or after the
cursor on its line. -/
def noNumber (command : String) : String :=
  s!"{command}: no number at or after the cursor"

/-- Adds `sign` times the count, 1 with none, to the number at or after the
cursor of the call's window, giving up as `name` with none (rules 7 and 8,
in the module docs). -/
def addAtCursor (name : String) (sign : Int) (call : Call) : EditorM Unit := do
  let text := call.target.buffer.text
  let before ← call.target.selection
  let some range := before.ranges[before.primary]? | throw .badSelection
  let head := range.head
  let lineStart ← text.motion .lineStart head
  let lineEnd ← text.motion .lineEnd head
  let line ← text.slice lineStart lineEnd
  let some edit := addToNumber line (head - lineStart) (sign * max 1 (countOf call))
    | giveUp (noNumber name)
  discard <| call.target.window.id.setWanted none
  -- On the result's last digit.
  let last := lineStart + edit.start + edit.text.utf8ByteSize - 1
  call.target.replaceCarrying ⟨lineStart + edit.start, lineStart + edit.stop⟩ edit.text before
      (cursorAt call last)
  settle call last

/-- Vim's `CTRL-A`: `increment-number`. -/
def incrementNumber : Call → EditorM Unit :=
  addAtCursor "increment-number" 1

/-- Vim's `CTRL-X`: `decrement-number`. -/
def decrementNumber : Call → EditorM Unit :=
  addAtCursor "decrement-number" (-1)

end Editor.Evil
