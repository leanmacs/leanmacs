import Evil

/-!
# Evil's registers

What a yank and a deletion keep, and what a put inserts
(`docs/design/keymaps-and-modes.md`, "Registers"). A register is a text and
whether it is line-wise (`Register`), kept by name in the editor state
(`Editor/State.lean`, "Registers"), so a command that sets one and then
does not run to its end leaves the register it had.

- **The unnamed register** is kept under the core's name for it, `"`
  (`unnamed`, which is `Register.unnamedName`), the name Vim gives it, so
  `p` puts a text another package's command set there (acp's
  `agent-copy-code`).
- **Every yank and every deletion sets the unnamed register** (`store`),
  whatever register the call named, as Vim's does, **and pushes what it
  took onto the kill ring** (`Editor/KillRing.lean`), labelled by what made
  it (`Made`): "The numbered registers", below.
- **The names evil knows** (`named?`): the empty name, which is a call that
  named no register, and `"`, which are the unnamed register; and `+`, the
  system clipboard, reached through the clipboard port
  (`Editor/Clipboard.lean`); and the name a command names the clipboard by
  when it will write it itself (`clipboardLater`, "The clipboard is
  written last"), which no key types; `0`, `1` to `9` and `-`, read
  off the kill ring ("The numbered registers"); and the letters `a` to `z`
  and `A` to `Z` ("The named registers"). Any other name (`!`, `*`, `_`,
  `=`, `10`, a letter outside ASCII) gives the command up (`noRegister`).
  The table in the editor state is by name, so a letter register is one
  more name and no new request.

## The named registers

Vim's `"a` to `"z`, kept in the editor state under the lowercase letter
(`letterRegister`), which both `"a` and `"A` read and write.

- **A lowercase letter replaces** what its register held; **an uppercase
  one appends** to its lowercase letter's register (`appendRegister`), and
  onto a register never set it sets it. By Vim's rule (`op_yank`, with no
  `>` in `cpoptions`): two character-wise texts join with nothing between;
  when either is line-wise the result is line-wise, the old text's lines
  then the new one's, each side taken as whole lines, so a character-wise
  side gains a line break at its end (the carriage return and line feed a
  line-wise side ends in, if one does, so a put in a buffer of such lines
  keeps them).
- **The unnamed register holds the whole letter register** after the
  store, as Vim's points to the register last written: after `"ayy`,
  `j` and `"Ayy`, `p` puts both lines.
- **The ring gets what the command took**, never the appended whole, so
  `"1` after `"Add` is the deleted line alone, as Vim's is. Its label is
  the one the store would have had under no name filtered by
  `Made.forLetter`: a named yank is kept out of `"0` (`:help quote0`) and
  a named small deletion out of `"-` (`:help quote-`), both labelled
  `Made.named`, and a numbered deletion is still `"1` "even when the
  command specified another register" (`:help quote1`), though not `"-`.
  `Made.named` entries are on the ring for the commands that cycle it.
- **A put from a letter register that was never set, or holds the empty
  text, gives up with Vim's E353 sentence** (`nothingInRegister`), naming
  the register as the call did (`"Ap` says `register A`).
- **Naming a letter never writes the clipboard.** In which registers a
  letter store writes there is no departure from Vim.

## The numbered registers

Vim's `"0`, `"1` to `"9` and `"-` are a view of the kill ring, not a
second history: one ring holds every yank and deletion, as `M-y` will
cycle through, and the registers are read off it by the label each entry
carries (`Made.tag`, kept by the core as `KillRing.Entry.made`, which it
never reads).

- **Every store pushes**, an empty text included (`yh` at a line's start,
  `c$` on an empty line), so after any store the unnamed register and the
  newest ring entry hold the same text and line-wise flag, but for one
  store: one naming an uppercase letter onto a register that held a text,
  after which the unnamed register holds the whole appended register and
  the newest entry what the command took ("The named registers"). A put,
  `replace` (`Evil/Operators.lean`) among them, pushes nothing.
- **A yank is labelled `Made.yank`**; **a deletion or a change by Vim's
  numbering rule** (`deletionMade`, `:help quote1`): numbered when it is
  line-wise, holds a line feed, or was made with one of the motions Vim
  lists (`numberingMotions`: `%`, `(`, `)`, `` ` ``, `/`, `?`, `n`, `N`,
  `{`, `}`), which reaches the operator as `Vocabulary.Operand.motion`;
  small when it is within one line. A one-line deletion with a listed
  motion is both (`Made.numberedSmall`), as Vim puts it in `"1` and `"-`.
  A store naming a letter is labelled by `Made.forLetter`, which gives
  `Made.named` to what none of `"0`, `"1` to `"9` and `"-` read.
- **`"0` is the newest yank** (`lastYank?`), **`"n` the `n`-th newest
  numbered deletion** (`numberedEntry?`), and **`"-` the newest small
  deletion** (`smallDelete?`). An entry of a label evil did not give (a
  kill another package pushed, the empty label) is none of them. A register
  none of them holds, or one holding the empty text, has nothing to put
  (`nothingToPut`).
- **Departures from Vim, recorded:** a yank or a deletion naming `"0`,
  `"1` to `"9` or `"-` acts as one naming no register, the name selecting
  nothing more, where Vim writes the named register; a store naming `"+`
  (or `clipboardLater`) is on the ring too, so `"+yw` is also `"0` and
  `"+dd` also `"1`, where Vim keeps such stores out of them; and a
  numbered register past the ring's cap (config's `killRingMax`) is gone;
  and only a letter register says Vim's E353 sentence when it has nothing
  to put: the unnamed register, `"0`, `"1` to `"9`, `"-` and the clipboard
  say `nothingToPut`, where Vim says E353 for them too.
- **Deferred:** dot repeat stepping `"1p` to `"2p`, as Vim does.

## The clipboard is written last

The clipboard is outside the editor: what is written there stays when a
command is rolled back. A command is stopped only before a request it
makes of a port, never after its last. So a command that names the
clipboard edits, places its cursor, and then stores (`store`), whose write
of the clipboard is the last request the command makes: a command that
wrote the clipboard ran to its end. A write that is refused is said in the
echo area, every time, and the text is in the unnamed register.

**Evil's clipboard requests are noted** in the editor state's clipboard
note (`Clipboard.writeNoted` and `readNoted`; `Editor/Api.lean`, "The
clipboard note"): a write notes the text as held, and a read whether the
clipboard answered. The notes are state requests after the port request,
which are never guarded, so the write is still the command's last request
of a port. Evil reads none of it; it is there so that the kill commands'
`C-y` reads a text `"+` wrote as the editor's own and does not take it in
again (`packages/kill-ring/KillRing.lean`, "The clipboard").

A yank that took no cell empties the unnamed register and writes nothing
to the clipboard.

**A command that goes on after a store has the write kept for it.** A
store is a command's last request only when the command ends there. Dot
repeat's replay of a change that began an insert session does not: after
the change it inserts the typed text and leaves the insert
(`Evil/Repeat.lean`), and an interrupt or a refusal there would
roll the text back with the clipboard already written. So such a command
names the clipboard by another name, `clipboardLater`:

- `store` under that name sets the unnamed register and keeps the same
  register under `clipboardLater` in the editor state, and makes no
  request of the clipboard.
- The command empties what is kept there before it runs the change
  (`keepClipboard`), and when everything else is done writes the text
  kept there, if there is one, as its last request (`writeKept`). What is
  kept is rolled back with the command, being editor state.
- It is kept under a name of its own, and not read back from the unnamed
  register, so that a change that stored nothing writes nothing, and one
  that stored the text the unnamed register already held writes it.
- A put that names the clipboard this way reads the clipboard: the name
  stands for it.

## Putting

`put` is the command `p` and `P` run (`putAfter`, `putBefore`). It inserts
the register its call names (`fetch`): the unnamed one, or the text the
clipboard holds, read through the clipboard port, which is line-wise when
it ends in a line feed.

| The register | `P` | `p` | The cursor |
|---|---|---|---|
| Character-wise | Inserts at the cursor | Inserts after the cursor's cell, and at the cursor on an empty line | The last cell put when the text holds no line break, and the first cell put when it holds one |
| Line-wise | Inserts the lines at the start of the cursor's line | Inserts them at the start of the next line. Below a last line with no line break it inserts the buffer's line ending and then the lines without their last line break, so the text ends the way it ended | The first non-blank of the first line put |

- **The text is put `count` times**, in one edit, which carries the
  selection from before the command and the cursor it leaves
  (`Target.replaceCarrying`), so a put is one step of the history.
- **With nothing to put the command gives up** and changes nothing: a
  register nothing was set in or that holds the empty text, a clipboard
  that holds no text (`nothingToPut`), a letter register nothing was set in
  or that holds the empty text (`nothingInRegister`, Vim's E353), and a
  clipboard that cannot be reached (`clipboardUnavailable`).
- **A put in place of a visual selection is the operator `replace`**
  (`Evil/Operators.lean`), which the Edit menu's Paste runs in a
  visual state (`Evil/Clipboard.lean`). It puts the register it
  names in place of the selection and sets the unnamed register to the
  text it replaced, never through `store`, so that text never reaches the
  clipboard. The visual tables do not bind `p` and `P` to it.

Pinned by `EvilTest.evilOperatorChecks` and `EvilTest.evilRegisterChecks`,
by key.
-/

namespace Editor.Evil

/-- The name the unnamed register is kept under in the editor state. -/
def unnamed : String :=
  Register.unnamedName

/-- The name of the register that is the system clipboard. -/
def clipboard : String :=
  "+"

/-- The name a command names the clipboard by when it will write the
clipboard itself, as its last request ("The clipboard is written last", in
the module docs): a store under it keeps what is to be written under this
name in the editor state. A key names a register by the text it prints, so
no key types it. -/
def clipboardLater : String :=
  "+ written later"

/-- What a command gives up with when its call names the register `name`,
which evil has none of: a name that is none of `"`, `+`, `0`, `1` to `9`,
`-` and the letters. -/
def noRegister (name : String) : String :=
  s!"no register {name}"

/-- What a put gives up with when the letter register it names, as the call
named it (`a` or `A`), holds nothing to put: nothing was set in it, or it
holds the empty text. Vim's E353 sentence. -/
def nothingInRegister (name : String) : String :=
  s!"E353: Nothing in register {name}"

/-- What a command says in the echo area when the clipboard it was to write
could not be reached, and what one gives up with when the clipboard it was
to read could not. -/
def clipboardUnavailable : String :=
  "the clipboard is unavailable"

/-- What a put gives up with when the register it names holds nothing to
put: nothing was set in it, it holds the empty text, or the clipboard holds
no text. -/
def nothingToPut : String :=
  "nothing to put"

/-- What made an entry of the kill ring, of the entries evil pushes ("The
numbered registers", in the module docs): the label an entry carries is its
`tag`, which the core keeps and never reads (`KillRing.Entry.made`). -/
inductive Made where
  /-- A yank: what `"0` reads. -/
  | yank
  /-- A deletion Vim numbers and does not count as small: what `"1` to
  `"9` read. -/
  | numbered
  /-- A deletion within one line that Vim does not number: what `"-`
  reads. -/
  | small
  /-- A deletion within one line made with one of the motions Vim numbers
  a deletion by (`numberingMotions`): both `"1` to `"9` and `"-` read
  it. -/
  | numberedSmall
  /-- A yank or a deletion Vim does not number that named a letter
  register: on the ring, and read by none of `"0`, `"1` to `"9` and
  `"-`. -/
  | named
  deriving DecidableEq, Repr

/-- The label of an entry `made` made, as the kill ring keeps it. -/
def Made.tag : Made → String
  | .yank => "evil.yank"
  | .numbered => "evil.delete"
  | .small => "evil.small-delete"
  | .numberedSmall => "evil.small-delete.numbered"
  | .named => "evil.named"

/-- What made an entry of the label `tag`, if evil gave it; none for a
label of another package's (a kill's) and for the empty label. -/
def Made.ofTag? (tag : String) : Option Made :=
  [Made.yank, .numbered, .small, .numberedSmall, .named].find? (·.tag == tag)

/-- Whether `"1` to `"9` read an entry `made` made. -/
def Made.isNumbered : Made → Bool
  | .numbered | .numberedSmall => true
  | _ => false

/-- Whether `"-` reads an entry `made` made. -/
def Made.isSmall : Made → Bool
  | .small | .numberedSmall => true
  | _ => false

/-- What a store `made` made is, when its call named a letter register
("The named registers", in the module docs): Vim keeps a named yank out of
`"0` and a named small deletion out of `"-`, and writes `"1` for a numbered
deletion "even when the command specified another register" (`:help
quote1`). -/
def Made.forLetter : Made → Made
  | .numbered | .numberedSmall => .numbered
  | .yank | .small | .named => .named

/-- The motions a deletion within one line made with is numbered all the
same, by the names `Evil/Vim/Default.lean` binds `%`, `(`, `)`, `` ` ``,
`/`, `?`, `n`, `N`, `{` and `}` to: Vim's list, `:help quote1`. -/
def numberingMotions : List String :=
  ["matching-bracket", "sentence-forward", "sentence-backward", "mark-exact", "search-forward",
    "search-backward", "search-next", "search-previous", "paragraph-forward", "paragraph-backward"]

/-- What a deletion of `register` made with the motion `motion` (none for a
doubled operator, a selection and a text object) made, by Vim's rule ("The
numbered registers", in the module docs): numbered when it is line-wise,
holds a line feed or was made with one of `numberingMotions`; small when it
is within one line; both when both hold. -/
def deletionMade (register : Register) (motion : Option String) : Made :=
  let lines := register.linewise || register.text.any (· == '\n')
  let numbered := lines || motion.any numberingMotions.contains
  if numbered && !lines then .numberedSmall else if numbered then .numbered else .small

/-- The register of the newest entries of `ring` whose label evil gave and
`holds`, `back` such entries back from the newest, 0 the newest. -/
def ringRegister? (holds : Made → Bool) (back : Nat) (ring : KillRing) : Option Register :=
  let held := ring.entries.filter fun entry => (Made.ofTag? entry.made).any holds
  held[back]?.map (·.toRegister)

/-- What `"0` holds: the newest yank on `ring`. -/
def lastYank? (ring : KillRing) : Option Register :=
  ringRegister? (· == .yank) 0 ring

/-- What `"n` holds, for `n` from 1 to 9: the `n`-th newest numbered
deletion on `ring`. None for 0. -/
def numberedEntry? (n : Nat) (ring : KillRing) : Option Register :=
  if n == 0 then none else ringRegister? Made.isNumbered (n - 1) ring

/-- What `"-` holds: the newest small deletion on `ring`. -/
def smallDelete? (ring : KillRing) : Option Register :=
  ringRegister? Made.isSmall 0 ring

/-- A register evil knows, as a call names it. -/
inductive Named where
  /-- The unnamed register. -/
  | unnamed
  /-- The system clipboard. -/
  | clipboard
  /-- The system clipboard, for a command that will write it itself as its
  last request. -/
  | clipboardLater
  /-- `"0`, the last yank, read off the kill ring. -/
  | lastYank
  /-- `"1` to `"9`, the numbered deletions, read off the kill ring: `n`
  from 1 to 9. -/
  | numbered (n : Nat)
  /-- `"-`, the last small deletion, read off the kill ring. -/
  | smallDelete
  /-- `"a` to `"z`, kept under `letterRegister lower`: `lower` is the
  lowercase letter, and `append` is whether the name was the uppercase one,
  which appends to the register instead of replacing it. -/
  | letter (lower : Char) (append : Bool)
  deriving DecidableEq, Repr

/-- The name the letter register `lower` is kept under in the editor state:
the lowercase letter, Vim's name for it. -/
def letterRegister (lower : Char) : String :=
  lower.toString

/-- `register` as whole lines, for an append that is line-wise
(`appendRegister`): a line-wise text as it is when it ends in a line break,
and any other with `sep` after it. -/
def asLines (register : Register) (sep : String) : String :=
  if register.linewise && register.text.endsWith "\n" then register.text else register.text ++ sep

/-- What a letter register holds after `new` is appended to `old`, by Vim's
rule ("The named registers", in the module docs): two character-wise texts
joined with nothing between; otherwise line-wise, the old text's lines then
the new one's (`asLines`), a side's missing last line break being the
carriage return and line feed a line-wise side ends in, if one does, and a
line feed otherwise. -/
def appendRegister (old new : Register) : Register :=
  if !old.linewise && !new.linewise then { text := old.text ++ new.text }
  else
    let crlf (register : Register) := register.linewise && register.text.endsWith "\r\n"
    let sep := if crlf old || crlf new then "\r\n" else "\n"
    { text := asLines old sep ++ asLines new sep, linewise := true }

/-- The register the name `name` stands for: the unnamed one for the empty
name, which is a call that named none, and for `"`; the clipboard for `+`,
and for `clipboardLater`, the name of a command that will write it itself;
the last yank for `0`, a numbered deletion for `1` to `9`, and the last
small deletion for `-`; the letter register for `a` to `z`, and for `A` to
`Z` its lowercase letter's, to append to, ASCII letters only; and none for
any other name. -/
def named? (name : String) : Option Named :=
  if name.isEmpty || name == unnamed then some .unnamed
  else
    if name == clipboard then some .clipboard
    else
      if name == clipboardLater then some .clipboardLater
      else
        if name == "0" then some .lastYank
        else
          if name == "-" then some .smallDelete
          else
            match name.toList with
            | [char] =>
              if '1' ≤ char && char ≤ '9' then some (.numbered (char.toNat - '0'.toNat))
              else
                if 'a' ≤ char && char ≤ 'z' then some (.letter char false)
                else if 'A' ≤ char && char ≤ 'Z' then some (.letter char.toLower true) else none
            | _ => none

/-- The register `name` stands for, for a command that is about to act:
the command gives up when evil has no register of that name. A command
that takes a register's name asks this before it changes anything it is
not to change for a register there is none of. -/
def registerNamed (name : String) : EditorM Named := do
  let some named := named? name | giveUp (noRegister name)
  return named

/-- Writes `text` to the clipboard, unless it is empty, and notes the write
in the editor state (`Clipboard.writeNoted`). A write that is refused is
said in the echo area (`clipboardUnavailable`), every time. The write is
this operation's one request of a port, and the notes after it are state
requests, so a command calls it last ("The clipboard is written last", in
the module docs). -/
def writeClipboard (text : String) : EditorM Unit := do
  unless text.isEmpty do
    match ← Clipboard.writeNoted text with
    | .ok () =>
      pure ()
    | .error .unavailable =>
      message clipboardUnavailable

/-- Keeps `register` as what a yank or a deletion took, which `made` says,
for a call that named the register `name`: for a name that is not a
letter, the unnamed register holds it,
it is pushed on the kill ring with `made`'s label ("The numbered
registers", in the module docs), and when the name
is the clipboard's and the text is not empty the clipboard is written too
(`writeClipboard`), the text being in the unnamed register whether or not
the write is refused. The write is this operation's last request, so a
command calls it last ("The clipboard is written last", in the module
docs). Under the name of a command that will write the clipboard itself
(`clipboardLater`) nothing is written: the register is kept under that
name too, for that command's `writeKept`. Under `"0`, `"1` to `"9` and
`"-` it does what it does under no name. Under a letter ("The named
registers", in the module docs) the letter register holds `register`, or
for an uppercase letter what it held with `register` appended
(`appendRegister`), the unnamed register holds the same, and the ring gets
`register` alone, labelled by `Made.forLetter`. A name evil has no
register of gives the command up. -/
def store (name : String) (register : Register) (made : Made) : EditorM Unit := do
  match ← registerNamed name with
  | .letter lower append =>
    let old := (← editorState).register? (letterRegister lower)
    let kept := if append then (old.map (appendRegister · register)).getD register else register
    setRegister (letterRegister lower) kept
    setRegister unnamed kept
    pushKill { toRegister := register, made := made.forLetter.tag }
  | named =>
    setRegister unnamed register
    pushKill { toRegister := register, made := made.tag }
    match named with
    | .clipboard =>
      writeClipboard register.text
    | .clipboardLater =>
      setRegister clipboardLater register
    | _ =>
      pure ()

/-- Has nothing kept to be written to the clipboard later: what a command
that names the clipboard by `clipboardLater` does before the change it
runs, so that what is kept afterwards is what that change stored. -/
def keepClipboard : EditorM Unit :=
  setRegister clipboardLater { text := "" }

/-- Writes to the clipboard the text a store kept to be written later
(`clipboardLater`), if one did and the text is not empty, and has nothing
kept from then on. The write is its last request of a port, so a command
calls it last. -/
def writeKept : EditorM Unit := do
  let some kept := (← editorState).register? clipboardLater | return
  keepClipboard
  writeClipboard kept.text

/-- The register a put is to insert, for a call that named the register
`name`: the unnamed register or a letter register from the editor state,
the one `"0`, `"1` to `"9` or `"-` reads off the kill ring, or the text the
clipboard holds, which is line-wise when it ends in a line feed, the
clipboard holding a text and no flag, the read noted in the editor state
(`Clipboard.readNoted`). The command gives up when there is
nothing to put (`nothingToPut`, and for a letter register Vim's E353
sentence, `nothingInRegister`, naming it as `name` does), when the
clipboard cannot be reached (`clipboardUnavailable`), and for a name evil
has no register of. -/
def fetch (name : String) : EditorM Register := do
  let register ←
    match ← registerNamed name with
    | .unnamed =>
      pure ((← editorState).register? unnamed)
    | .letter lower _ =>
      match (← editorState).register? (letterRegister lower) with
      | some register =>
        if register.text.isEmpty then
          giveUp (nothingInRegister name)
        pure (some register)
      | none =>
        giveUp (nothingInRegister name)
    | .lastYank =>
      pure (lastYank? (← editorState).kills)
    | .numbered n =>
      pure (numberedEntry? n (← editorState).kills)
    | .smallDelete =>
      pure (smallDelete? (← editorState).kills)
    | .clipboard | .clipboardLater =>
      match ← Clipboard.readNoted with
      | .ok held =>
        pure (held.map fun text => { text, linewise := text.endsWith "\n" })
      | .error .unavailable =>
        giveUp clipboardUnavailable
  match register with
  | some register =>
    if register.text.isEmpty then
      giveUp nothingToPut
    return register
  | none =>
    giveUp nothingToPut

/-- `text` without the line break it ends in, if it ends in one. -/
def withoutLastBreak (text : String) : String :=
  if text.endsWith "\r\n" then (text.dropEnd 2).toString
  else if text.endsWith "\n" then (text.dropEnd 1).toString else text

/-- The put command, after the cursor when `after` and before it otherwise,
as it is called ("Putting", in the module docs): with the count and the
register a command's key compiles to, each of which may be left out. The
register's text is inserted `count` times, 1 with no count, in one edit
that carries the selection from before the command and the cursor it
leaves, and the window keeps no wanted column. With nothing to put the
command gives up (`fetch`). -/
def put (after : Bool) (call : Call) : EditorM Unit := do
  let (count, name) :=
    match call.arguments with
    | .nat count :: .str name :: _ => (count, name)
    | .nat count :: _ => (count, "")
    | _ => (0, "")
  let register ← fetch name
  let text := call.target.buffer.text
  let before ← call.target.selection
  let some range := before.ranges[before.primary]? | throw .badSelection
  let head := range.head
  let put := String.join (List.replicate (max count 1) register.text)
  discard <| call.target.window.id.setWanted none
  if register.linewise then
    -- The cursor goes to the first non-blank of the first line put.
    let indent := (put.takeWhile fun char => char == ' ' || char == '\t').utf8ByteSize
    let below ← text.motion .lineEnd head
    if !after then
      let start ← text.motion .lineStart head
      call.target.replaceCarrying ⟨start, start⟩ put before (cursorAt call (start + indent))
      settle call (start + indent)
    else if below < (← text.byteLength) then
      -- Past the line's line break, where the next line starts.
      let start ← text.motion .nextCell below
      call.target.replaceCarrying ⟨start, start⟩ put before (cursorAt call (start + indent))
      settle call (start + indent)
    else
      -- Below a last line with no line break: the line break goes before
      -- the lines, and their last one is left out.
      let ending := call.target.buffer.lineEnding.text
      let start := below + ending.utf8ByteSize + indent
      call.target.replaceCarrying ⟨below, below⟩ (ending ++ withoutLastBreak put) before
          (cursorAt call start)
      settle call start
  else
    -- After the cursor's cell, which on an empty line is at the cursor.
    let start ←
      if after && head < (← text.motion .lineEnd head) then
        text.motion .nextCell head
      else
        pure head
    let stop := start + put.utf8ByteSize
    if put.any (· == '\n') then
      call.target.replaceCarrying ⟨start, start⟩ put before (cursorAt call start)
      settle call start
    else
      -- On the last cell put. The edit carries the start of the text's last
      -- character, which is that cell's start unless the cell is of more
      -- than one character.
      let last := stop - (put.back.utf8Size)
      call.target.replaceCarrying ⟨start, start⟩ put before (cursorAt call last)
      settle call (← text.motion .previousCell stop)

/-- The command that puts a register after the cursor, Vim's `p`. -/
def putAfter (call : Call) : EditorM Unit :=
  put true call

/-- The command that puts a register before the cursor, Vim's `P`. -/
def putBefore (call : Call) : EditorM Unit :=
  put false call

end Editor.Evil
