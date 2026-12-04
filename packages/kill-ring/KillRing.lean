import Editor.Api
import Editor.Command.Call
import KillRingApi

/-!
# The kill commands

Emacs's kill commands as commands of any scheme, over the core's kill ring
(`Editor/KillRing.lean`; `Editor/Api.lean`, "The kill ring"): `kill-line`,
`kill-region` and `kill-ring-save`, which put text on the ring, and
`yank` and `yank-pop`, which read it back, under the names the interface
package `kill-ring-api` declares (`KillRingApi.names`). Evil's insert state
binds `C-k` to `kill-line`, `C-y` to `yank` and `M-y` to `yank-pop`;
`kill-region` and `kill-ring-save` are run by name.

## Pushing and appending

- **A kill pushes a new entry, labelled `kill-ring.kill`** (`made`), and
  character-wise unless it killed whole lines. The label is no `evil.*`
  label, so evil's `"0`, `"1` to `"9` and `"-`, which read the ring by
  their own labels, skip a kill's entry.
- **A kill that directly follows a kill appends** to the newest entry
  instead (Emacs's `kill-append`): the last command, which the loop
  records once a command ran to its end (`EditorState.lastCommand`), is
  one of `KillRingApi.kills`. Only the name is read, so neither a scheme's
  own deletions nor a yank count as kills.
- **A kill that deleted forward adds at the entry's end, and one that
  deleted backward at its start.** `kill-line` deletes forward; a region
  is backward when its head is before its anchor, as Emacs's
  `(< end beg)` is.
- **The edit comes first, then the ring.** A refused edit never reaches
  the ring, and the ring is editor state, so a command that gives up or is
  interrupted is rolled back whole.

## `kill-line`

It acts on the head of the primary range of the view's selection.

- **With no count** (`Call.count` 0, what a key or a run by name hands
  it) it kills to the end of the line. When only blanks are left there,
  none included, it kills them and the line break, a CRLF whole: Emacs's
  `kill-line` with `kill-whole-line` nil.
- **With a count `n`** it kills from the cursor through `n` line breaks,
  to the start of the row `n` rows below (Emacs's `forward-line n`), or to
  the end of the text when there are fewer.
- **With nothing to kill**, at the end of the text, it gives up with
  `end of buffer` (`endOfBuffer`): no edit, no entry, and the last command
  stays the one before.
- **The deletion is one transaction** that carries the selection before
  and leaves a bar at the cursor, so in an insert session it is part of
  the session's step, and outside one a single undo takes it back.

## `kill-region` and `kill-ring-save`

Both read the view's selection as the scheme reports it: the primary
range, in the shape of the call's report (`Call.report`), covered as the
text store covers that shape (`TextId.extents`).

- **There is a region** when the report is selecting (a visual state) or,
  for a scheme without states, when the shape is exclusive and the range
  is not empty. Otherwise both give up with `no region is selected`
  (`noRegion`) and change nothing.
- **A block's rows are one text**, joined with line feeds, as Emacs's
  rectangle kill joins them, and deleted in one transaction.
- **A line-shaped region is whole lines, by the core's rule**
  (`TextId.wholeLines`; `Editor/Text.lean`, "Whole lines"), which evil's
  line-wise operators read too: a line-wise entry whose text ends in the
  buffer's line ending (`Buffer.lineEnding`). When its rows run to the end
  of a text with no final line break, `kill-region` deletes the line break
  before its first row instead, so no empty row is left, as Vim's `Vd` on
  the last line does. The empty text has no line to kill.
- **`kill-region` deletes in one transaction** and leaves a cursor at the
  region's start. **`kill-ring-save` changes neither the text nor the
  selection.**

## Where a yank's text is

`yank-pop` replaces the text the yank before it inserted, so `yank` and
each `yank-pop` record where that text is.

- **The record is a value the package keeps on the buffer**, under
  `yankedLocal` (`kill-ring-yanked`; `BufferId.setValue`), as evil keeps
  what a replace session overwrote: a `Yanked`, the view the command ran
  in, the text's revision after its edit, and the offsets the inserted text
  spans then. It is the package's own data, which only this package reads,
  and editor state, so a command that gives up or is interrupted takes it
  back with the rest. Neither the core's state nor the last command's
  arguments hold it: what yank-pop needs is its caller's
  (`Editor/KillRing.lean`), and the loop alone writes the last command.
- **A record that is not current is not used.** `yank-pop` reads it only
  when its view is the call's and its revision is the text's now;
  otherwise it gives up with `the yanked text has changed since the yank`
  (`lostYank`) and changes nothing. A job's edit between `C-y` and `M-y`
  leaves the yank the last command, since a job's delivery sets none, but
  changes the revision; so does an edit an earlier session left. The
  record is not carried through such an edit.

## `yank`

- **It inserts the entry yanking reads** (`KillRing.yanked?`, Emacs's
  `(current-kill 0)`) at the head of the primary range, in one transaction
  that leaves a bar after it, Emacs's point after a yank, and records
  where it went. It does not move where yanking reads, so a `C-y` after
  `C-y M-y M-y` and no kill inserts the entry the pops left it at; a kill
  sets it back to the newest (the core's `push` and `extend`). It pushes
  only a text taken in from the clipboard ("The clipboard"), and it is no
  kill (`KillRingApi.kills`), so a kill right after
  it pushes a new entry.
- **On an empty ring** it gives up with `kill ring is empty`
  (`emptyRing`): no edit and no record.
- **An empty entry** makes no edit, and is still recorded, as an empty
  range, so `M-y` after it works.
- **A line-wise entry is inserted as its text**, at the bar, its line
  ending included, as Emacs inserts any text; putting it on a line of its
  own is Vim's `p`, not this.
- **It sets no undo boundary**: outside an insert session the loop's
  makes it one step, and inside one it is part of the session's step, as
  `C-k` is.

## `yank-pop`

1. **It runs only directly after a yank**: when the last command
   (`EditorState.lastCommand`) is `yank` or `yank-pop` (`yanks`). After
   any other it gives up with `previous command was not a yank`
   (`notAfterYank`), so the text, where yanking reads and the last command
   stay as they were.
2. **It reads the record**, and gives up with `lostYank` when there is none
   current ("Where a yank's text is").
3. **It moves yanking one entry older** (`rotateKills 1`), wrapping from
   the oldest to the newest (the core's `KillRing.rotate`).
4. **It replaces the recorded range with that entry, as an undo step of
   its own**: a boundary in the buffer's history (`BufferId.closeGroup`)
   before the edit, which ends the step that holds the yank or the pop
   before, and one after it, which keeps text typed later in an insert
   session out of it. So after any number of `M-y`, one undo puts back
   the entry before. In an insert session that splits the session's step,
   as an arrow key does; outside one the loop's own boundary makes the
   same steps. The steps that can give up all come before the first
   boundary, so a refusal leaves the history as it was.
5. **It records the new range**, from the same start, and leaves the bar
   after it.

`popYanked` is steps 2 to 5, which `yank-pop` runs after its check.

## The clipboard

The kill commands keep the system clipboard in step with the ring, as
Emacs's `interprogram-cut-function` and `interprogram-paste-function` do,
over the core's clipboard port and its note of the editor's own requests
(`ClipboardNote`; `Editor/Api.lean`, "The clipboard note").

- **A kill writes the newest entry to the clipboard, last** (`syncKill`):
  the entry after the push or the extension (`KillRing.entry? 0`), so a
  kill that appends writes the whole entry, `"ab\n"` after `C-k C-k`, not
  the piece just killed. The edit comes first, then the ring, then the
  clipboard. `kill` is the last call of `kill-line`, `kill-region` and
  `kill-ring-save`, so the write is each command's last request of a port,
  under evil's rule "The clipboard is written last"
  (`packages/evil/Evil/Registers.lean`): a command interrupted, or one that
  gives up (`endOfBuffer`, `noRegion`), never writes, and one that wrote
  ran to its end. A kill's text is never empty, since each command gives
  up first when there is nothing to kill, so no empty text is written.
- **`yank` takes in a foreign clipboard text first** (`takeIn`), before it
  reads where yanking reads: it reads the clipboard, noted, and when it
  holds a text that is not empty and is not the text the note holds, what
  the editor last wrote there or took in, it pushes it as a new
  character-wise entry labelled `kill-ring.clipboard` (`taken`) and notes
  it held. So the editor's own kills, evil's `"+` writes, which evil notes,
  and a text already taken in are never taken in twice, as Emacs's
  `gui--last-selected-text-clipboard` keeps them. The label is no `evil.*`
  label, so evil's `"0`, `"1` to `"9` and `"-` skip it. The push sets
  yanking back to the newest entry, so `yank` then inserts the text. The
  read is `yank`'s first request of a port; the push and the note are
  state, rolled back if the yank is interrupted later or gives up.
- **`yank-pop` reads no clipboard**: it rotates the ring only, as Emacs's
  `current-kill` with a non-zero count consults no interprogram paste.
- **A clipboard that cannot be reached leaves the ring alone in use.** A
  kill still deletes and pushes its text, and a yank goes on with the ring.
  The echo area says `clipboardUnreachable` once: only when the note did
  not already have the clipboard refused (`sayUnreachable`). The note's
  refusal is set at the first refused noted request and cleared at the
  next one answered, a kill's write, evil's `"+`, or any noted read, so a
  later refusal is said again. A command that gives up after a refusal,
  such as `C-y` with no clipboard on an empty ring, rolls the note back
  with the rest, so the next command may say it.

## Departures from Emacs

- Only the primary range of several cursors is killed.
- A command cannot end a scheme's state. Run by name in evil's visual
  state, `kill-region` leaves the view in that state on a collapsed
  selection, and `kill-ring-save` leaves it in that state with the
  selection unchanged, as the Edit menu's commands explain
  (`packages/evil/Evil/Clipboard.lean`); ending it would be an entry of
  evil's run table.
- A kill run through the command prompt never appends to one before it:
  the prompt's own steps (`minibuffer-accept`, `execute-command`) are the
  last command.
- `kill-line` in a state whose cursor is on a cell (evil's normal state)
  can leave the cursor at the line's end. Only insert state binds it.
- Emacs's `save-interprogram-paste-before-kill` is not built. A foreign
  clipboard text is taken in only by `yank`, so a kill made before a yank
  replaces it on the clipboard without saving it to the ring.
- A text taken in is character-wise even when it ends in a line break.
  Evil's `"+p` reads such a text as line-wise.
- A refusal of the clipboard is said once until the clipboard answers
  again. Evil's `"+` keeps saying it every time.
- `yank` compares the clipboard's text with what the editor last wrote or
  took in, not with the ring: a text equal to an older entry is still taken
  in as a new one, as in Emacs.
- A clipboard text another program wrote is taken in by `C-y` as the
  newest entry even when an evil deletion or yank was pushed after it was
  copied, because evil's `d`, `y`, `x` and `c` do not write the clipboard
  unless they name `"+`: the editor cannot tell whether the foreign text
  came before or after the push without watching the clipboard, and this
  is what Emacs's own interprogram-paste rule gives when a push writes no
  clipboard. `M-y` then reaches the deletion.
- Only the primary range is yanked into, and only it is replaced.
- The record of a yank does not follow an edit made between it and the
  `M-y`, as Emacs's markers would: `yank-pop` gives up with `lostYank`.
- A line-wise entry is inserted as plain text.
- `yank` takes no prefix argument: Emacs's `C-u C-y`, which leaves point
  before the text, and `C-y` with a number are not built, nor is `M-y`
  with a count or a negative one, so it always moves one entry older.
- `M-y` after a command that is no yank does not open Emacs 28's
  `read-from-kill-ring` prompt; it gives up.
- `yank` run by name in a state whose cursor is on a cell (evil's normal
  state) inserts at the head. Only insert state binds it.

Pinned by `KillRingTest.killRingChecks`, for `yank` and `yank-pop` by
`KillRingTest.yankChecks`, and for the clipboard by
`KillRingTest.clipboardChecks`.
-/

namespace Editor.KillCommands

/-- The label of a kill's entry on the kill ring ("Pushing and appending",
in the module docs). -/
def made : String :=
  "kill-ring.kill"

/-- The label of an entry `yank` took in from the clipboard ("The
clipboard", in the module docs). -/
def taken : String :=
  "kill-ring.clipboard"

/-- What a kill or a yank says in the echo area when the clipboard could not
be reached and the note did not already say so ("The clipboard", in the
module docs). -/
def clipboardUnreachable : String :=
  "the clipboard could not be reached; the kill ring is used alone"

/-- What `kill-line` gives up with where there is nothing left to kill. -/
def endOfBuffer : String :=
  "end of buffer"

/-- What `kill-region` and `kill-ring-save` give up with where no region is
selected. -/
def noRegion : String :=
  "no region is selected"

/-- Whether `char` is a blank: a space or a tab. -/
private def isBlank (char : Char) : Bool :=
  char == ' ' || char == '\t'

/-- Says `clipboardUnreachable` in the echo area unless `wasRefused`, the
note's refusal before the request: a refusal is said once until the
clipboard answers again ("The clipboard", in the module docs). -/
def sayUnreachable (wasRefused : Bool) : EditorM Unit :=
  unless wasRefused do
    message clipboardUnreachable

/-- Writes the kill ring's newest entry to the clipboard, noted, as a kill's
last request ("The clipboard", in the module docs). -/
def syncKill : EditorM Unit := do
  let state ← editorState
  let some newest := state.kills.entry? 0 | return
  match ← Clipboard.writeNoted newest.text with
  | .ok () =>
    pure ()
  | .error .unavailable =>
    sayUnreachable state.clipboardNote.refused

/-- Puts `text` on the kill ring: added to the newest entry, at its start
when `backward` and at its end otherwise, when the last command was a kill
(`KillRingApi.kills`), and pushed as a new entry labelled `made` otherwise
("Pushing and appending", in the module docs); then writes the newest entry
to the clipboard (`syncKill`). -/
def kill (text : String) (backward : Bool) (linewise : Bool := false) : EditorM Unit := do
  let follows :=
    match (← editorState).lastCommand with
    | some invocation => KillRingApi.kills.contains invocation.command
    | none => false
  if follows then
    extendKill text (atStart := backward)
  else
    pushKill { text, linewise, made }
  syncKill

/-- The view's selection in `call`, and its primary range. -/
private def primary (call : Call) : EditorM (Selection × SelectionRange) := do
  let selection ← call.target.selection
  let some range := selection.ranges[selection.primary]? | throw .badSelection
  return (selection, range)

/-- Where `kill-line` stops from `head` of `text` with the count `count`
("`kill-line`", in the module docs). -/
def lineStop (text : TextId) (head count : Nat) : EditorM Nat := do
  if count == 0 then
    let lineEnd ← text.motion .lineEnd head
    if (← text.slice head lineEnd).all isBlank then
      text.motion .nextCell lineEnd
    else
      pure lineEnd
  else
    let mut here := head
    for _ in [0:count] do
      here ← text.motion .nextCell (← text.motion .lineEnd here)
    return here

/-- `kill-line`: kills from the cursor to the end of the line, or with a
count through that many line breaks ("`kill-line`", in the module
docs). -/
def killLine (call : Call) : EditorM Unit := do
  let (selection, range) ← primary call
  let text := call.target.buffer.text
  let stop ← lineStop text range.head call.count
  if stop ≤ range.head then
    giveUp endOfBuffer
  let killed ← text.slice range.head stop
  call.target.replaceExtents selection #[⟨range.head, stop⟩] ""
  kill killed (backward := false)

/-- What a region covers: the extents to delete, the text killed, whether
it is whole lines, and whether it runs backward. -/
structure Region where
  /-- The extents `kill-region` deletes, sorted and apart. -/
  extents : Array Extent
  /-- The text killed. -/
  text : String
  /-- Whether the text is whole lines. -/
  linewise : Bool
  /-- Whether the region's head is before its anchor. -/
  backward : Bool

/-- The region of `call`'s view, as the scheme reports it; gives up with
`noRegion` where there is none ("`kill-region` and `kill-ring-save`", in
the module docs). -/
def regionOf (call : Call) : EditorM Region := do
  let (_, range) ← primary call
  let report := call.report
  unless report.selecting || (report.shape == .exclusive && range.anchor != range.head) do
    giveUp noRegion
  let text := call.target.buffer.text
  let backward := range.head < range.anchor
  if report.shape == .line then
    -- Whole lines, by the core's rule (`TextId.wholeLines`).
    let first := (← text.pointOf (min range.anchor range.head)).row
    let last := (← text.pointOf (max range.anchor range.head)).row
    let lines ← text.wholeLines first last call.target.buffer.lineEnding.text
    if lines.start == lines.stop then
      giveUp noRegion
    return { extents := #[⟨lines.cut, lines.stop⟩], text := lines.taken, linewise := true,
             backward }
  let extents ← text.extents { ranges := #[range], primary := 0, shape := report.shape }
  let pieces ← extents.mapM fun extent => text.slice extent.start extent.stop
  let joined := "\n".intercalate pieces.toList
  if joined.isEmpty then
    giveUp noRegion
  return { extents, text := joined, linewise := false, backward }

/-- `kill-region`: deletes the view's region and kills its text, leaving a
cursor at its start ("`kill-region` and `kill-ring-save`", in the module
docs). -/
def killRegion (call : Call) : EditorM Unit := do
  let region ← regionOf call
  let (selection, _) ← primary call
  let start := (region.extents[0]?.map (·.start)).getD 0
  call.target.replaceEachCarrying (region.extents.map (·, "")) selection
      { ranges := #[⟨start, start⟩], primary := 0, shape := selection.shape }
  kill region.text region.backward region.linewise

/-- `kill-ring-save`: kills the view's region's text and leaves the text and
the selection as they are ("`kill-region` and `kill-ring-save`", in the
module docs). -/
def killRingSave (call : Call) : EditorM Unit := do
  let region ← regionOf call
  kill region.text region.backward region.linewise

/-- The name of the buffer's value that holds where the last yank or
yank-pop inserted its text ("Where a yank's text is", in the module
docs). -/
def yankedLocal : String :=
  "kill-ring-yanked"

/-- What `yank` gives up with on an empty kill ring. -/
def emptyRing : String :=
  "kill ring is empty"

/-- What `yank-pop` gives up with when the last command was no yank. -/
def notAfterYank : String :=
  "previous command was not a yank"

/-- What `yank-pop` gives up with when the record of the yanked text is
missing, another view's, or of a text that has changed since. -/
def lostYank : String :=
  "the yanked text has changed since the yank"

/-- The names whose run `yank-pop` may directly follow: `yank` and
`yank-pop`. -/
def yanks : Array String :=
  #[KillRingApi.yankName, KillRingApi.yankPopName]

/-- Where the last yank or yank-pop inserted its text: the view it was run
in, the text's revision after its edit, and the byte offsets the inserted
text spans then ("Where a yank's text is", in the module docs). -/
structure Yanked where
  /-- The view the yank was run in. -/
  view : ViewId
  /-- The text's revision after the yank's edit: the offsets are of the
  text then. -/
  revision : Nat
  /-- Where the inserted text starts. -/
  start : Nat
  /-- Where the inserted text ends. -/
  stop : Nat
  deriving DecidableEq, Repr

namespace Yanked

/-- The record as a buffer's value. -/
def encode (yanked : Yanked) : Value :=
  .record
    [("view", .nat yanked.view.index), ("revision", .nat yanked.revision),
      ("start", .nat yanked.start), ("stop", .nat yanked.stop)]

/-- The record a buffer's value holds, if it is one. -/
def decode? : Value → Option Yanked
  |
  .record
      [("view", .nat view), ("revision", .nat revision), ("start", .nat start),
        ("stop", .nat stop)] =>
    some { view := ⟨view⟩, revision, start, stop }
  | _ => none

end Yanked

/-- Keeps the record that the call's view's text from `start` to `stop`, as
it is now, is the yanked text. -/
private def keepYanked (call : Call) (start stop : Nat) : EditorM Unit := do
  let revision ← call.target.buffer.text.revision
  discard <|
      call.target.window.buffer.setValue yankedLocal
        (Yanked.encode { view := call.target.window.id, revision, start, stop })

/-- Takes in a text another program left on the clipboard: reads it, noted,
and pushes it as a new entry labelled `taken` unless it is empty or the text
the note holds ("The clipboard", in the module docs). -/
def takeIn : EditorM Unit := do
  let note := (← editorState).clipboardNote
  match ← Clipboard.readNoted with
  | .error .unavailable =>
    sayUnreachable note.refused
  | .ok none =>
    pure ()
  | .ok (some text) =>
    unless text.isEmpty || note.held == some text do
      pushKill { text, made := taken }
      Clipboard.noteHeld text

/-- `yank`: takes in a foreign clipboard text (`takeIn`), then inserts the
kill ring's entry yanking reads at the head of the primary range, leaving a
bar after it, and records where it went ("`yank`", in the module docs). -/
def yank (call : Call) : EditorM Unit := do
  takeIn
  let some entry := (← editorState).kills.yanked? | giveUp emptyRing
  let (selection, range) ← primary call
  let at_ := range.head
  unless entry.text.isEmpty do
    call.target.replaceExtents selection #[⟨at_, at_⟩] entry.text
  keepYanked call at_ (at_ + entry.text.utf8ByteSize)

/-- `yank-pop`'s steps after its check of the last command: moves yanking
one entry older and replaces the yanked text with that entry, as an undo
step of its own ("`yank-pop`", in the module docs). -/
def popYanked (call : Call) : EditorM Unit := do
  let text := call.target.buffer.text
  let some yanked := (← call.target.window.buffer.value? yankedLocal).bind Yanked.decode?
    | giveUp lostYank
  unless yanked.view == call.target.window.id && yanked.revision == (← text.revision) do
    giveUp lostYank
  rotateKills 1
  let some entry := (← editorState).kills.yanked? | giveUp emptyRing
  let (selection, _) ← primary call
  discard <| call.target.window.buffer.closeGroup
  unless yanked.start == yanked.stop && entry.text.isEmpty do
    call.target.replaceExtents selection #[⟨yanked.start, yanked.stop⟩] entry.text
  discard <| call.target.window.buffer.closeGroup
  keepYanked call yanked.start (yanked.start + entry.text.utf8ByteSize)

/-- `yank-pop`: directly after a yank or another yank-pop, replaces the
yanked text with the kill ring's entry one older, wrapping from the oldest
to the newest; after any other command it gives up with `notAfterYank`
("`yank-pop`", in the module docs). -/
def yankPop (call : Call) : EditorM Unit := do
  let follows :=
    match (← editorState).lastCommand with
    | some invocation => yanks.contains invocation.command
    | none => false
  unless follows do
    giveUp notAfterYank
  popYanked call

end Editor.KillCommands
