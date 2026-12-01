import Editor.Value
import LspApi.Event

/-!
# A document's diagnostics, as the editor holds them

The diagnostics a server last reported of a document, converted to the
editor's offsets (`docs/design/language-servers.md`, "Sessions from Lean, as
built"): each item's `start` and `stop` are byte offsets into the buffer's
text at `revision`, the revision of the version the server reported
against, with its severity, message, source and code. The package `lsp`
keeps the last report of each buffer as the buffer's value
`lsp-diagnostics` (`localName`), replacing the one before whole, as a
plain tree (`Reported.encode`, read back by `Reported.decode`): the store
of diagnostics phase 6 draws is built on it, and carries the offsets to
the revision shown.

Pinned by `LspTest.reportedChecks`.
-/

namespace Lsp

open Editor (Value)

/-- The name of the buffer value that holds the last report. -/
def Reported.localName : String :=
  "lsp-diagnostics"

/-- One diagnostic, its span in bytes of the text at its report's
revision. -/
structure Reported.Item where
  /-- The offset its span starts at. -/
  start : Nat
  /-- The offset its span stops at, not included. -/
  stop : Nat
  /-- How severe it is. -/
  severity : LspApi.Severity
  /-- What it says. -/
  message : String
  /-- Who produced it, when the server said. -/
  source : Option String := none
  /-- Its code, when the server gave one. -/
  code : Option String := none
  deriving DecidableEq, Repr, Inhabited

/-- A document's last report: the revision its offsets are in, and its
items. -/
structure Reported where
  /-- The revision of the buffer's text its offsets are in. -/
  revision : Nat
  /-- Its items, as the server sent them. -/
  items : Array Reported.Item
  deriving DecidableEq, Repr, Inhabited

namespace Reported

/-- A severity's word. -/
def severityWord : LspApi.Severity → String
  | .error => "error"
  | .warning => "warning"
  | .information => "information"
  | .hint => "hint"

/-- The severity of a word. -/
def severity? : String → Option LspApi.Severity
  | "error" => some .error
  | "warning" => some .warning
  | "information" => some .information
  | "hint" => some .hint
  | _ => none

/-- An optional string as a tree: null, or the string. -/
def optional : Option String → Value
  | none => .null
  | some text => .str text

/-- An optional string read from a tree: null is none. -/
def optional? : Value → Option (Option String)
  | .null => some none
  | .str text => some (some text)
  | _ => none

/-- The field `name` of `fields`, null when there is none. -/
def field (fields : List (String × Value)) (name : String) : Value :=
  ((fields.find? (·.1 == name)).map (·.2)).getD .null

/-- An item as a tree. -/
def Item.encode (item : Item) : Value :=
  .record
    [("start", .nat item.start), ("stop", .nat item.stop),
      ("severity", .str (severityWord item.severity)), ("message", .str item.message),
      ("source", optional item.source), ("code", optional item.code)]

/-- The item a tree is (`Item.encode`), if it is one. -/
def Item.decode : Value → Option Item
  | .record fields => do
    let .nat start := field fields "start" | none
    let .nat stop := field fields "stop" | none
    let .str word := field fields "severity" | none
    let severity ← severity? word
    let .str message := field fields "message" | none
    let source ← optional? (field fields "source")
    let code ← optional? (field fields "code")
    return { start, stop, severity, message, source, code }
  | _ => none

/-- A report as a tree. -/
def encode (reported : Reported) : Value :=
  .record
    [("revision", .nat reported.revision), ("items", .list (reported.items.toList.map Item.encode))]

/-- The report a tree is (`encode`), if it is one. -/
def decode : Value → Option Reported
  | .record fields => do
    let .nat revision := field fields "revision" | none
    let .list items := field fields "items" | none
    return { revision, items := (← items.mapM Item.decode).toArray }
  | _ => none

end Reported

end Lsp
