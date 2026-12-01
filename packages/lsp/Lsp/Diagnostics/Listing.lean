import Editor.Scene
import Editor.Store
import Editor.Workspace
import Lsp.Diagnostics
import Lsp.Diagnostics.Echo
import Lsp.Reported

/-!
# What `:diagnostics` lists

The pure rules of the `*diagnostics*` buffer of the package `lsp`
(`docs/design/language-servers.md`, "Getting to diagnostics, as built"),
which `Lsp/Diagnostics/Listed.lean` carries out on the editor.

- **Which buffers** (`inScope`): asked from a buffer with a workspace, the
  open buffers holding a report whose workspace is that one; asked from one
  with none, every open buffer holding a report.
- **Groups** (`render`): one a buffer, ordered by the header's path; a
  header is the path relative to the scope's root when under it, else
  whole, then ` · <n> diagnostic` or ` · <n> diagnostics` (`headerOf`); a
  blank line between two.
- **Entries**: each diagnostic carried to its buffer's revision, ordered
  by line, then column, then most severe first (`Diagnostics.rank`), then
  as reported. An entry is two spaces, the severity's word padded to the
  longest (`information`), a space, `<line>:<col>` (both from 1, the column
  in characters), a space and the message's first line (`entryLine`). Its
  word is a span in its mark face (`Severity.markFace`). Hints are listed.
- **Empty**: the text is `no diagnostics`, and nothing is located.
- **Where each entry is** (`Located`, `locatedAt`): the rows of the text
  that are entries, each with its file, line and column, for RET.
- **What is kept** (`Kept`, `store`): the buffer's number, the scope it
  lists and where its entries are, in the unscoped store
  `lsp-diagnostics-list`, version 1.

Pinned by `LspTest.listingChecks`.
-/

namespace Lsp.Diagnostics.Listing

open Editor
open LspApi (Severity)

/-- Whether a buffer in the workspace at `workspace` is listed for the scope
`scope` (the module docs, "Which buffers"). -/
def inScope (scope workspace : Option Location) : Bool :=
  match scope with
  | none => true
  | some _ => workspace == scope

/-- One diagnostic as it is listed: its line and column, from 1, the column
in characters, its severity and its message. -/
structure Entry where
  /-- The line of its start, from 1. -/
  line : Nat
  /-- The column of its start in characters, from 1. -/
  column : Nat
  /-- How severe it is. -/
  severity : Severity
  /-- What it says. -/
  message : String
  deriving DecidableEq, Repr

/-- A buffer's diagnostics as they are listed: its file's path and its
entries, as reported. -/
structure File where
  /-- The path of its file. -/
  path : String
  /-- Its diagnostics, in the order reported. -/
  entries : Array Entry
  deriving DecidableEq, Repr

/-- A row of the list that is an entry: the row, and the file, line and
column it is of. -/
structure Located where
  /-- The row of the list it is on. -/
  row : Nat
  /-- The path of its file. -/
  path : String
  /-- Its line, from 1. -/
  line : Nat
  /-- Its column in characters, from 1. -/
  column : Nat
  deriving DecidableEq, Repr, Inhabited

/-- What the list holds: its text, the spans of its severities' words, and
where its entries are. -/
structure Rendered where
  /-- The text. -/
  text : String
  /-- The words' spans. -/
  spans : Array Decoration
  /-- Its entries' rows. -/
  located : Array Located
  deriving Repr

/-- The column, in characters from 1, of the byte `bytes` of the row whose
text is `row`: one more than the characters that start before it. -/
def columnOf (row : String) (bytes : Nat) : Nat :=
  let (_, count) :=
    row.toList.foldl
      (fun (at_, count) char =>
        if at_ < bytes then (at_ + char.utf8Size, count + 1) else (at_, count))
      (0, 0)
  count + 1

/-- The width the severity's word is padded to: `information`'s. -/
def wordWidth : Nat :=
  "information".length

/-- The path `path` as its header says it: relative to `root` when under
it, else whole. -/
def shownPath (root : Option String) (path : String) : String :=
  match root with
  | none => path
  | some root =>
    let prefix_ := if root.endsWith "/" then root else root ++ "/"
    if path.startsWith prefix_ then (path.drop prefix_.length).toString else path

/-- A group's header: the path shown, then its count. -/
def headerOf (shown : String) (count : Nat) : String :=
  s!"{shown} · {count} diagnostic{if count == 1 then "" else "s"}"

/-- An entry's line (the module docs, "Entries"). -/
def entryLine (entry : Entry) : String :=
  let word := Reported.severityWord entry.severity
  let padded := word.pushn ' ' (wordWidth - word.length)
  s!"  {padded} {entry.line}:{entry.column} {(Echo.linesOf entry.message).headD ""}"

/-- `entries` in the list's order: by line, then column, then most severe,
then as reported. -/
def ordered (entries : Array Entry) : Array Entry :=
  entries.insertionSort fun a b =>
    a.line < b.line ||
      (a.line == b.line &&
        (a.column < b.column || (a.column == b.column && rank a.severity > rank b.severity)))

/-- What the list holds of `files`, their headers relative to `root` (the
module docs). -/
def render (root : Option String) (files : Array File) : Rendered :=
  Id.run do
    let shown := files.map fun file => (shownPath root file.path, file)
    let sorted := shown.qsort fun a b => a.1 < b.1
    let mut lines : Array String := #[]
    let mut spans : Array Decoration := #[]
    let mut located : Array Located := #[]
    let mut offset := 0
    for (path, file) in sorted do
      unless lines.isEmpty do
        lines := lines.push ""
        offset := offset + 1
      let header := headerOf path file.entries.size
      lines := lines.push header
      offset := offset + header.utf8ByteSize + 1
      for entry in ordered file.entries do
        let line := entryLine entry
        let word := Reported.severityWord entry.severity
        spans :=
          spans.push
            { start := offset + 2, stop := offset + 2 + word.utf8ByteSize
              face := Severity.markFace entry.severity }
        located :=
          located.push
            { row := lines.size, path := file.path, line := entry.line, column := entry.column }
        lines := lines.push line
        offset := offset + line.utf8ByteSize + 1
    if lines.isEmpty then
      return { text := "no diagnostics", spans := #[], located := #[] }
    return { text := "\n".intercalate lines.toList, spans, located }

/-- The entry on the row `row`, if one is there. -/
def locatedAt (located : Array Located) (row : Nat) : Option Located :=
  located.find? (·.row == row)

/-- What is kept of the list (the module docs, "What is kept"). -/
structure Kept where
  /-- The list's buffer, by number. -/
  buffer : Nat
  /-- The workspace whose buffers it lists, or none for every buffer. -/
  scope : Option Location
  /-- Where its entries are. -/
  located : Array Located
  deriving DecidableEq, Repr

/-- An entry's place as a tree. -/
def Located.encode (located : Located) : Value :=
  .list [.nat located.row, .str located.path, .nat located.line, .nat located.column]

/-- The entry's place a tree is (`Located.encode`), if it is one. -/
def Located.decode : Value → Option Located
  | .list [.nat row, .str path, .nat line, .nat column] => some { row, path, line, column }
  | _ => none

/-- What is kept, as a tree. -/
def Kept.encode (kept : Kept) : Value :=
  .record
    [("buffer", .nat kept.buffer), ("scope", (kept.scope.map Location.encode).getD .null),
      ("located", .list (kept.located.toList.map Located.encode))]

/-- What is kept, as a tree is (`Kept.encode`), if it is. -/
def Kept.decode : Value → Option Kept
  | .record fields => do
    let .nat buffer := Reported.field fields "buffer" | none
    let scope ←
      match Reported.field fields "scope" with
      | .null =>
        some none
      | tree =>
        (Location.decode? tree).map some
    let .list located := Reported.field fields "located" | none
    return { buffer, scope, located := (← located.mapM Located.decode).toArray }
  | _ => none

/-- What is kept of the list, if one was made, in the unscoped store. -/
def store : Editor.Store (Option Kept) :=
  { name := "lsp-diagnostics-list", version := 1, initial := none
    encode := fun kept => (kept.map Kept.encode).getD .null
    decode := fun tree =>
      match tree with
      | .null => some none
      | tree => (Kept.decode tree).map some }

end Lsp.Diagnostics.Listing
