import LspApi

/-!
# The crate's text, read into `lsp-api`'s values

The crate (`rust/src/reply.rs`) hands Lean each reply as text that `lsp`
alone defines, and this module reads it into `lsp-api`'s types: one event a
line; a line a kind word, then tab-separated `name=value` fields, each
value escaped (`\\`, `\t`, `\n`, `\r`); a list as its items' fields
repeated in order, each item starting with the same field; an optional
field left out when absent.

- The replies: `started` (`Started`), `sent` (`Sent`), `asked` (`Asked`),
  `ended` (`Ended`), and `refused` with its reason.
- A batch's lines (`Batch`): `diagnostics`, `hover`, `completion` (its
  ticket, encoding and incomplete flag, then its items, each starting with
  `item.label`), `resolved` (its ticket, then the documentation's `format`,
  `markdown` or `plaintext`, and text when there is one), `state`, and
  `stopped`, `lsp-api`'s `ended` event, named apart on the wire so it never
  reads as the end's reply.

A line that does not read (a bad escape, an unknown kind, a field missing,
out of order or left over, a number that is not one) is an error, which
the service answers as a refusal, never a panic. The same golden lines are
held as literals in `reply.rs`'s tests and in `LspTest/Lsp/Codec.lean`.

It also writes the one text Lean hands the crate: a change's list, one
change a line (`changesText`), as the crate's `changes_of` reads it.
-/

namespace Lsp.Codec

open LspApi

/-- `value` with its escapes undone, or why it does not read. -/
def unescape (value : String) : Except String String :=
  let rec go : List Char → String → Except String String
    | [], done => .ok done
    | '\\' :: '\\' :: rest, done => go rest (done.push '\\')
    | '\\' :: 't' :: rest, done => go rest (done.push '\t')
    | '\\' :: 'n' :: rest, done => go rest (done.push '\n')
    | '\\' :: 'r' :: rest, done => go rest (done.push '\r')
    | '\\' :: _, _ => .error s!"a bad escape in {repr value}"
    | character :: rest, done => go rest (done.push character)
  go value.toList ""

/-- `value` escaped for a field. -/
def escape (value : String) : String :=
  value.foldl
    (fun escaped character =>
      match character with
      | '\\' => escaped ++ "\\\\"
      | '\t' => escaped ++ "\\t"
      | '\n' => escaped ++ "\\n"
      | '\r' => escaped ++ "\\r"
      | other => escaped.push other)
    ""

/-- A line's fields, in order, their values unescaped. -/
abbrev Fields :=
  List (String × String)

/-- A reader of a line's fields, front to back. -/
abbrev Reader :=
  StateT Fields (Except String)

/-- A line's kind word and its fields, or why it does not read. -/
def split (line : String) : Except String (String × Fields) := do
  match line.splitOn "\t" with
  | [] =>
    throw "an empty line"
  | kind :: parts =>
    let fields ←
      parts.mapM fun part =>
          match part.splitOn "=" with
          | name :: value => return (name, ← unescape ("=".intercalate value))
          | [] => throw s!"a field with no name in {repr line}"
    if parts.any (!·.contains '=') then
      throw s!"a field with no value in {repr line}"
    return (kind, fields)

/-- The field `name`, which must come next. -/
def field (name : String) : Reader String := do
  match ← get with
  | (next, value) :: rest =>
    if next == name then
      set rest
      return value
    else
      throw s!"expected {name}, found {next}"
  | [] =>
    throw s!"expected {name}, found the line's end"

/-- The field `name` if it comes next, and otherwise nothing. -/
def optional (name : String) : Reader (Option String) := do
  match ← get with
  | (next, value) :: rest =>
    if next == name then
      set rest
      return some value
    else
      return none
  | [] =>
    return none

/-- `text` as a natural number. -/
def natOf (name text : String) : Reader Nat :=
  match text.toNat? with
  | some value => pure value
  | none => throw s!"{name} is no number: {repr text}"

/-- The field `name`, a natural number, which must come next. -/
def nat (name : String) : Reader Nat := do
  natOf name (← field name)

/-- The field `name`, a natural number, if it comes next. -/
def optionalNat (name : String) : Reader (Option Nat) := do
  match ← optional name with
  | some text =>
    return some (← natOf name text)
  | none =>
    return none

/-- The field `name`, an integer, which must come next. -/
def int (name : String) : Reader Int := do
  let text ← field name
  match text.toInt? with
  | some value =>
    return value
  | none =>
    throw s!"{name} is no number: {repr text}"

/-- Whether the next field is `name`. -/
def startsWith (name : String) : Reader Bool := do
  return match ← get with
    | (next, _) :: _ => next == name
    | [] => false

/-- Items read by `item` while the next field is `name`, the field each item
starts with. -/
def many {α : Type} (name : String) (item : Reader α) : Reader (Array α) := do
  let mut items := #[]
  -- Each item takes at least its first field, so the line's fields bound
  -- the loop.
  for _ in [0:(← get).length] do
    unless ← startsWith name do
      break
    items := items.push (← item)
  return items

/-- That no field is left. -/
def done : Reader Unit := do
  match ← get with
  | [] =>
    pure ()
  | (next, _) :: _ =>
    throw s!"a field left over: {next}"

/-- An encoding's word. -/
def encoding : Reader Encoding := do
  match ← field "encoding" with
  | "utf8" =>
    return .utf8
  | "utf16" =>
    return .utf16
  | other =>
    throw s!"no such encoding: {other}"

/-- A range's four fields, each name after `prefix`. -/
def range («prefix» : String) : Reader LspApi.Range := do
  let line ← nat s!"{«prefix»}startLine"
  let character ← nat s!"{«prefix»}startCharacter"
  let stopLine ← nat s!"{«prefix»}stopLine"
  let stopCharacter ← nat s!"{«prefix»}stopCharacter"
  return { start := { line, character }, stop := { line := stopLine, character := stopCharacter } }

/-- A diagnostic's severity word. -/
def severity : Reader Severity := do
  match ← field "item.severity" with
  | "error" =>
    return .error
  | "warning" =>
    return .warning
  | "information" =>
    return .information
  | "hint" =>
    return .hint
  | other =>
    throw s!"no such severity: {other}"

/-- One diagnostic's fields. -/
def diagnostic : Reader Diagnostic := do
  let severity ← severity
  let range ← range "item."
  let message ← field "item.message"
  let source ← optional "item.source"
  let code ← optional "item.code"
  return { range, severity, message, source, code }

/-- Why a session stopped. -/
def stop : Reader Stop := do
  match ← field "how" with
  | "shutDown" =>
    return .shutDown
  | "exited" =>
    return .exited (← int "code")
  | "signalled" =>
    return .signalled (← int "signal")
  | "messageTooLong" =>
    return .messageTooLong
  | "failed" =>
    return .failed (← field "words")
  | "protocolError" =>
    return .protocolError (← field "words")
  | other =>
    throw s!"no such end: {other}"

/-- A documentation's `format` field, `markdown` or `plaintext`, then its
text in the field `text`, each name after `prefix`; nothing when no format
comes next. -/
def documentation («prefix» : String) : Reader (Option Editor.Completion.Documentation) := do
  match ← optional s!"{«prefix»}format" with
  | none =>
    return none
  | some "markdown" =>
    return some (.markdown (← field s!"{«prefix»}documentation"))
  | some "plaintext" =>
    return some (.plain (← field s!"{«prefix»}documentation"))
  | some other =>
    throw s!"no such documentation format: {other}"

/-- One completion item's fields. -/
def completionItem : Reader LspApi.Completion.Item := do
  let label ← field "item.label"
  let kind ←
    match ← optionalNat "item.kind" with
    | none =>
      pure none
    | some number =>
      match LspApi.Completion.Kind.ofNumber? number with
      | some kind =>
        pure (some kind)
      | none =>
        throw s!"no such completion kind: {number}"
  let detail ← optional "item.detail"
  let documentation ← documentation "item."
  let text ← field "item.text"
  if ← startsWith "item.startLine" then
    return { label, kind, detail, documentation, text, edit := some (← range "item.") }
  else
    return { label, kind, detail, documentation, text }

/-- The event a line of kind `kind` says. -/
def eventOf (kind : String) : Reader LspApi.Event := do
  match kind with
  | "diagnostics" =>
    let path ← field "path"
    let version ← optionalNat "version"
    let encoding ← encoding
    return .diagnostics path version encoding (← many "item.severity" diagnostic)
  | "hover" =>
    let request ← nat "request"
    let encoding ← encoding
    let contents ← field "contents"
    if ← startsWith "startLine" then
      return .hover request encoding contents (some (← range ""))
    else
      return .hover request encoding contents none
  | "completion" =>
    let ticket ← nat "ticket"
    let encoding ← encoding
    let incomplete ←
      match ← field "incomplete" with
      | "true" =>
        pure true
      | "false" =>
        pure false
      | other =>
        throw s!"incomplete is no flag: {repr other}"
    let items ← many "item.label" completionItem
    return .completion ticket encoding { incomplete, items }
  | "resolved" =>
    let ticket ← nat "ticket"
    return .resolved ticket (← documentation "")
  | "state" =>
    match ← field "progress" with
    | "checking" =>
      return .state .checking
    | "checked" =>
      return .state .checked
    | other =>
      throw s!"no such progress: {other}"
  | "stopped" =>
    return .ended (← stop)
  | other =>
    throw s!"no such event: {other}"

/-- `reader` over the fields of `line`, which must leave no field over. -/
def read {α : Type} (line : String) (reader : String → Reader α) : Except String α := do
  let (kind, fields) ← split line
  let (value, _) ←
    (do
            let value ← reader kind
            done
            return value).run
        fields
  return value

/-- `reader` over the fields of `line`, which must be of the kind `kind`. -/
def readKind {α : Type} (wanted : String) (line : String) (reader : Reader α) : Except String α :=
  read line fun kind => do
    unless kind == wanted do
      throw s!"not {wanted}: {kind}"
    reader

/-- The event `line` says. -/
def event? (line : String) : Except String LspApi.Event :=
  read line eventOf

/-- The events of a batch's text: its lines, at least one. -/
def batch? (text : String) : Except String Batch := do
  if text.isEmpty then
    throw "an empty batch"
  return { events := ← (text.splitOn "\n").toArray.mapM event? }

/-- The session a `started` line says. -/
def started? (line : String) : Except String Started :=
  readKind "started" line do
    let session ← nat "session"
    let encoding ← encoding
    match ← field "sync" with
    | "full" =>
      return { session, encoding, sync := .full }
    | "incremental" =>
      return { session, encoding, sync := .incremental }
    | other =>
      throw s!"no such sync: {other}"

/-- What a `sent` line says. -/
def sent? (line : String) : Except String Sent :=
  readKind "sent" line (pure {})

/-- The request's number an `asked` line says: a hover's, a completion's or
a resolve's. -/
def asked? (line : String) : Except String Asked :=
  readKind "asked" line do
    return { request := ← nat "request" }

/-- What an `ended` line says. -/
def ended? (line : String) : Except String Ended :=
  readKind "ended" line (pure {})

/-- The reason a `refused` line gives, if it is one. -/
def refusal? (line : String) : Option String :=
  (readKind "refused" line (field "reason")).toOption

/-- The reply `text` is to `request`: the request's own reply type, or a
refusal, the crate's or one for text that does not read. -/
def reply (request : Request) (text : String) : Editor.PackageReply :=
  match refusal? text with
  | some reason => .error (.refused reason)
  | none =>
    let typed : Except String Dynamic :=
      match request with
      | .start .. => (started? text).map .mk
      | .next _ => (batch? text).map .mk
      | .send .. => (sent? text).map .mk
      | .hover .. | .complete .. | .resolve .. => (asked? text).map .mk
      | .«end» _ => (ended? text).map .mk
    typed.mapError fun reason => .refused s!"lsp answered with text it could not read: {reason}"

/-- One change as a line of the crate's. -/
def changeLine : Change → String
  | .whole text => s!"whole\ttext={escape text}"
  | .edit range text =>
    s!"edit\tstartLine={range.start.line}\tstartCharacter={range.start.character}\tstopLine={range.stop.line}\tstopCharacter={range.stop.character}\ttext={escape text}"

/-- A change's list, one change a line, as the crate reads it. -/
def changesText (changes : Array Change) : String :=
  "\n".intercalate (changes.toList.map changeLine)

end Lsp.Codec
