import Editor.Api
import Editor.Command.Call
import KillRingApi

/-!
# The kill commands

Emacs's kill commands as commands of any scheme, over the core's kill ring
(`Editor/KillRing.lean`; `Editor/Api.lean`, "The kill ring"): `kill-line`,
`kill-region` and `kill-ring-save`, under the names the interface package
`kill-ring-api` declares (`KillRingApi.names`). Evil's insert state binds
`C-k` to `kill-line`; the other two are run by name.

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
- None writes the clipboard.

Pinned by `KillRingTest.killRingChecks`.
-/

namespace Editor.KillCommands

/-- The label of a kill's entry on the kill ring ("Pushing and appending",
in the module docs). -/
def made : String :=
  "kill-ring.kill"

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

/-- Puts `text` on the kill ring: added to the newest entry, at its start
when `backward` and at its end otherwise, when the last command was a kill
(`KillRingApi.kills`), and pushed as a new entry labelled `made` otherwise
("Pushing and appending", in the module docs). -/
def kill (text : String) (backward : Bool) (linewise : Bool := false) : EditorM Unit := do
  let follows :=
    match (← editorState).lastCommand with
    | some invocation => KillRingApi.kills.contains invocation.command
    | none => false
  if follows then
    extendKill text (atStart := backward)
  else
    pushKill { text, linewise, made }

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

end Editor.KillCommands
