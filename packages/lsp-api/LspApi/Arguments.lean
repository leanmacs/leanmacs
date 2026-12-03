import LspApi.Request

/-!
# A session's values as command arguments

What a job that runs a session posts to a command of the editor thread
(`Editor.post`), or is started with (`Editor.startJob`): the plain
`Argument`s of an event (`Event.toArguments`), of a batch
(`Batch.toArguments`), of a started session (`Started.toArguments`), of a
stop (`Stop.toArguments`) and of a list of a document's notices
(`Arguments.notices`), and each read back. A job's post and its start carry
`Argument`s only, so a consumer that runs a session in a job and handles
its events on the editor thread writes them with this, and reads them back
in its command. The encoding is this package's, neutral of any protocol:
each value is its kind's word, then its fields; an optional one written
`false`, or `true` and the value; an array its count and then each item.

A notice is written as the service's request writes it
(`Request.noticeArguments`, read back with `Request.notice?`), so a list of
notices is its count, then each notice as the count of its arguments and
the arguments.

A list that is not one written here, a truncated one or one of an unknown
kind among them, is read as none, never as part of a value.
-/

namespace LspApi

open Editor (Argument)

namespace Arguments

/-- An optional string: `false`, or `true` and the string. -/
def optionalString : Option String → List Argument
  | none => [.bool false]
  | some text => [.bool true, .str text]

/-- An optional number: `false`, or `true` and the number. -/
def optionalNat : Option Nat → List Argument
  | none => [.bool false]
  | some value => [.bool true, .nat value]

/-- An optional string off the front of `arguments`, and the rest. -/
def optionalString? : List Argument → Option (Option String × List Argument)
  | .bool false :: rest => some (none, rest)
  | .bool true :: .str text :: rest => some (some text, rest)
  | _ => none

/-- An optional number off the front of `arguments`, and the rest. -/
def optionalNat? : List Argument → Option (Option Nat × List Argument)
  | .bool false :: rest => some (none, rest)
  | .bool true :: .nat value :: rest => some (some value, rest)
  | _ => none

/-- `count` items off the front of `arguments`, each read by `item?`, oldest
first, and the rest: an accumulating loop, so a batch of thousands of events
reads in constant stack. -/
def many {α : Type} (item? : List Argument → Option (α × List Argument)) :
    Nat → List Argument → Array α → Option (Array α × List Argument)
  | 0, rest, done => some (done, rest)
  | count + 1, arguments, done => do
    let (value, rest) ← item? arguments
    many item? count rest (done.push value)

/-- `arguments`, read wholly by `read?`: none when anything is left over. -/
def whole {α : Type} (read? : List Argument → Option (α × List Argument))
    (arguments : List Argument) : Option α := do
  let (value, rest) ← read? arguments
  if rest.isEmpty then
    some value
  else
    none

/-- A notice as arguments: the count of its arguments, then the arguments
the service's request writes it with (`Request.noticeArguments`). -/
def notice (notice : Notice) : List Argument :=
  let written := Request.noticeArguments notice
  .nat written.length :: written

/-- A notice off the front of `arguments`, and the rest. -/
def notice? : List Argument → Option (Notice × List Argument)
  | .nat count :: rest =>
    if rest.length < count then none
    else do
      let read ← Request.notice? (rest.take count)
      return (read, rest.drop count)
  | _ => none

/-- A list of notices as arguments: its count, then each notice. -/
def notices (notices : Array Notice) : List Argument :=
  .nat notices.size :: notices.toList.flatMap notice

/-- A list of notices off the front of `arguments`, and the rest. -/
def notices? : List Argument → Option (Array Notice × List Argument)
  | .nat count :: rest => many notice? count rest #[]
  | _ => none

/-- The list of notices `arguments` are, wholly (`notices`). -/
def ofNotices? (arguments : List Argument) : Option (Array Notice) :=
  whole notices? arguments

end Arguments

open Arguments

/-- An encoding as an argument: its word. -/
def Encoding.toArgument : Encoding → Argument
  | .utf8 => .str "utf8"
  | .utf16 => .str "utf16"

/-- An encoding off the front of `arguments`, and the rest. -/
def Encoding.take? : List Argument → Option (Encoding × List Argument)
  | .str "utf8" :: rest => some (.utf8, rest)
  | .str "utf16" :: rest => some (.utf16, rest)
  | _ => none

/-- A sync as an argument: its word. -/
def Sync.toArgument : Sync → Argument
  | .full => .str "full"
  | .incremental => .str "incremental"

/-- A sync off the front of `arguments`, and the rest. -/
def Sync.take? : List Argument → Option (Sync × List Argument)
  | .str "full" :: rest => some (.full, rest)
  | .str "incremental" :: rest => some (.incremental, rest)
  | _ => none

/-- A range as arguments: its four numbers. -/
def Range.toArguments (range : Range) : List Argument :=
  Request.positionArguments range.start ++ Request.positionArguments range.stop

/-- A range off the front of `arguments`, and the rest. -/
def Range.take? : List Argument → Option (Range × List Argument)
  | .nat line :: .nat character :: .nat stopLine :: .nat stopCharacter :: rest =>
    some
      ({ start := { line, character }, stop := { line := stopLine, character := stopCharacter } },
        rest)
  | _ => none

/-- A severity as an argument: its word. -/
def Severity.toArgument : Severity → Argument
  | .error => .str "error"
  | .warning => .str "warning"
  | .information => .str "information"
  | .hint => .str "hint"

/-- A severity off the front of `arguments`, and the rest. -/
def Severity.take? : List Argument → Option (Severity × List Argument)
  | .str "error" :: rest => some (.error, rest)
  | .str "warning" :: rest => some (.warning, rest)
  | .str "information" :: rest => some (.information, rest)
  | .str "hint" :: rest => some (.hint, rest)
  | _ => none

/-- A diagnostic as arguments: its range, its severity and its message, then
its source and its code, each optional. -/
def Diagnostic.toArguments (diagnostic : Diagnostic) : List Argument :=
  diagnostic.range.toArguments ++ [diagnostic.severity.toArgument, .str diagnostic.message] ++
    optionalString diagnostic.source ++
    optionalString diagnostic.code

/-- A diagnostic off the front of `arguments`, and the rest. -/
def Diagnostic.take? (arguments : List Argument) : Option (Diagnostic × List Argument) := do
  let (range, rest) ← Range.take? arguments
  let (severity, rest) ← Severity.take? rest
  let .str message :: rest := rest | none
  let (source, rest) ← optionalString? rest
  let (code, rest) ← optionalString? rest
  return ({ range, severity, message, source, code }, rest)

/-- Why a session stopped, as arguments: its kind's word, then its field. -/
def Stop.toArguments : Stop → List Argument
  | .shutDown => [.str "shutDown"]
  | .exited code => [.str "exited", .int code]
  | .signalled signal => [.str "signalled", .int signal]
  | .messageTooLong => [.str "messageTooLong"]
  | .failed words => [.str "failed", .str words]
  | .protocolError words => [.str "protocolError", .str words]

/-- A stop off the front of `arguments`, and the rest. -/
def Stop.take? : List Argument → Option (Stop × List Argument)
  | .str "shutDown" :: rest => some (.shutDown, rest)
  | .str "exited" :: .int code :: rest => some (.exited code, rest)
  | .str "signalled" :: .int signal :: rest => some (.signalled signal, rest)
  | .str "messageTooLong" :: rest => some (.messageTooLong, rest)
  | .str "failed" :: .str words :: rest => some (.failed words, rest)
  | .str "protocolError" :: .str words :: rest => some (.protocolError words, rest)
  | _ => none

/-- The stop `arguments` are, wholly (`Stop.toArguments`). -/
def Stop.ofArguments? (arguments : List Argument) : Option Stop :=
  whole Stop.take? arguments

/-- Optional documentation as arguments: `false`, or its format's word,
`markdown` or `plain`, and its text. -/
def documentationArguments : Option Editor.Completion.Documentation → List Argument
  | none => [.bool false]
  | some (.markdown text) => [.str "markdown", .str text]
  | some (.plain text) => [.str "plain", .str text]

/-- Optional documentation off the front of `arguments`, and the rest. -/
def documentation? : List Argument → Option (Option Editor.Completion.Documentation × List Argument)
  | .bool false :: rest => some (none, rest)
  | .str "markdown" :: .str text :: rest => some (some (.markdown text), rest)
  | .str "plain" :: .str text :: rest => some (some (.plain text), rest)
  | _ => none

/-- A completion's item as arguments: its label, its kind's number, its
detail and its documentation, each optional, its text, and its edit's range,
`false` or `true` and the range. -/
def Completion.Item.toArguments (item : Completion.Item) : List Argument :=
  [.str item.label] ++ optionalNat (item.kind.map Completion.Kind.number) ++
    optionalString item.detail ++
    documentationArguments item.documentation ++
    [.str item.text] ++
    match item.edit with
    | none => [.bool false]
    | some range => .bool true :: range.toArguments

/-- A completion's item off the front of `arguments`, and the rest. -/
def Completion.Item.take? (arguments : List Argument) : Option (Completion.Item × List Argument) :=
  do
  let .str label :: rest := arguments | none
  let (number, rest) ← optionalNat? rest
  let kind ←
    match number with
    | none =>
      some none
    | some number =>
      (Completion.Kind.ofNumber? number).map some
  let (detail, rest) ← optionalString? rest
  let (documentation, rest) ← documentation? rest
  let .str text :: rest := rest | none
  match rest with
  | .bool false :: rest =>
    return ({ label, kind, detail, documentation, text }, rest)
  | .bool true :: rest =>
    let (range, rest) ← Range.take? rest
    return ({ label, kind, detail, documentation, text, edit := some range }, rest)
  | _ =>
    none

/-- An event as arguments: its kind's word, then its fields; a diagnostics
event's items after their count, and a completion's. -/
def Event.toArguments : Event → List Argument
  | .diagnostics path version encoding items =>
    [.str "diagnostics", .str path] ++ optionalNat version ++
      [encoding.toArgument, .nat items.size] ++
      items.toList.flatMap Diagnostic.toArguments
  | .hover request encoding contents range =>
    [.str "hover", .nat request, encoding.toArgument, .str contents] ++
      match range with
      | none => [.bool false]
      | some range => .bool true :: range.toArguments
  | .completion ticket encoding answer =>
    [.str "completion", .nat ticket, encoding.toArgument, .bool answer.incomplete,
        .nat answer.items.size] ++
      answer.items.toList.flatMap Completion.Item.toArguments
  | .resolved ticket documentation =>
    [.str "resolved", .nat ticket] ++ documentationArguments documentation
  | .state .checking => [.str "checking"]
  | .state .checked => [.str "checked"]
  | .ended why => .str "ended" :: why.toArguments

/-- An event off the front of `arguments`, and the rest. -/
def Event.take? : List Argument → Option (Event × List Argument)
  | .str "diagnostics" :: .str path :: rest => do
    let (version, rest) ← optionalNat? rest
    let (encoding, rest) ← Encoding.take? rest
    let .nat count :: rest := rest | none
    let (items, rest) ← many Diagnostic.take? count rest #[]
    return (.diagnostics path version encoding items, rest)
  | .str "hover" :: .nat request :: rest => do
    let (encoding, rest) ← Encoding.take? rest
    let .str contents :: rest := rest | none
    match rest with
    | .bool false :: rest =>
      return (.hover request encoding contents none, rest)
    | .bool true :: rest =>
      let (range, rest) ← Range.take? rest
      return (.hover request encoding contents (some range), rest)
    | _ =>
      none
  | .str "completion" :: .nat ticket :: rest => do
    let (encoding, rest) ← Encoding.take? rest
    let .bool incomplete :: .nat count :: rest := rest | none
    let (items, rest) ← many Completion.Item.take? count rest #[]
    return (.completion ticket encoding { incomplete, items }, rest)
  | .str "resolved" :: .nat ticket :: rest => do
    let (documentation, rest) ← documentation? rest
    return (.resolved ticket documentation, rest)
  | .str "checking" :: rest => some (.state .checking, rest)
  | .str "checked" :: rest => some (.state .checked, rest)
  | .str "ended" :: rest => do
    let (why, rest) ← Stop.take? rest
    return (.ended why, rest)
  | _ => none

/-- The event `arguments` are, wholly (`Event.toArguments`). -/
def Event.ofArguments? (arguments : List Argument) : Option Event :=
  whole Event.take? arguments

/-- A batch as arguments: the count of its events, then each. -/
def Batch.toArguments (batch : Batch) : List Argument :=
  .nat batch.events.size :: batch.events.toList.flatMap Event.toArguments

/-- A batch off the front of `arguments`, and the rest. -/
def Batch.take? : List Argument → Option (Batch × List Argument)
  | .nat count :: rest => do
    let (events, rest) ← many Event.take? count rest #[]
    return ({ events }, rest)
  | _ => none

/-- The batch `arguments` are, wholly (`Batch.toArguments`). -/
def Batch.ofArguments? (arguments : List Argument) : Option Batch :=
  whole Batch.take? arguments

/-- A started session as arguments: its number, its encoding and its
sync. -/
def Started.toArguments (started : Started) : List Argument :=
  [.nat started.session, started.encoding.toArgument, started.sync.toArgument]

/-- A started session off the front of `arguments`, and the rest. -/
def Started.take? : List Argument → Option (Started × List Argument)
  | .nat session :: rest => do
    let (encoding, rest) ← Encoding.take? rest
    let (sync, rest) ← Sync.take? rest
    return ({ session, encoding, sync }, rest)
  | _ => none

/-- The started session `arguments` are, wholly (`Started.toArguments`). -/
def Started.ofArguments? (arguments : List Argument) : Option Started :=
  whole Started.take? arguments

end LspApi
