import Editor.Invocation
import Editor.RichText
import ReplApi.Session

/-!
# A session's values as command arguments

What a job that runs a session posts to a command of the editor thread
(`Editor.post`), and what the REPL keeps of a session in a store: the plain
`Argument`s of an event (`Event.toArguments`), of a batch
(`Batch.toArguments`), of a start's answer (`Started.toArguments`), of a
context and of an order, each read back (`ofArguments?`, and `take?` off the
front of a longer list). A job's post carries `Argument`s only, so the
REPL's session job writes each batch with this and its command reads it
back (docs/design/repl.md, "The REPL buffer").

Rich content (`Content.rich`) is written whole by the core's codec of the
rich-text description (`Editor.RichText.toArguments`, `Editor/RichText.lean`,
"As command arguments"), which owns every part's layout; this module writes
only the content form's word before it.

The layout is agents-api's (`AgentsApi/Arguments.lean`), written again here
since this package imports no other interface: each value is its kind's
word, then its fields; an optional one is written `false`, or `true` and the
value; an array is its count, then each item. A list that is not one
written here, a truncated one, one of an unknown kind and one with an
argument left over among them, is read as none, never as part of a value.

Pinned by `ReplApiTest.argumentsChecks`.
-/

namespace ReplApi

open Editor (Argument)

namespace Arguments

/-- An optional string: `false`, or `true` and the string. -/
def optionalString : Option String → List Argument
  | none => [.bool false]
  | some text => [.bool true, .str text]

/-- An optional string off the front of `arguments`, and the rest. -/
def optionalString? : List Argument → Option (Option String × List Argument)
  | .bool false :: rest => some (none, rest)
  | .bool true :: .str text :: rest => some (some text, rest)
  | _ => none

/-- `items` as their count, then each written by `write`. -/
def array {α : Type} (write : α → List Argument) (items : Array α) : List Argument :=
  .nat items.size :: items.toList.flatMap write

/-- `count` items off the front of `arguments`, each read by `item?`, oldest
first, and the rest: an accumulating loop, so a batch of thousands of
events reads in constant stack. -/
def many {α : Type} (item? : List Argument → Option (α × List Argument)) :
    Nat → List Argument → Array α → Option (Array α × List Argument)
  | 0, rest, done => some (done, rest)
  | count + 1, arguments, done => do
    let (value, rest) ← item? arguments
    many item? count rest (done.push value)

/-- An array written by `array` off the front of `arguments`, each item read
by `item?`, and the rest. -/
def array? {α : Type} (item? : List Argument → Option (α × List Argument)) :
    List Argument → Option (Array α × List Argument)
  | .nat count :: rest => many item? count rest #[]
  | _ => none

/-- `arguments`, read wholly by `read?`: none when anything is left over. -/
def whole {α : Type} (read? : List Argument → Option (α × List Argument))
    (arguments : List Argument) : Option α := do
  let (value, rest) ← read? arguments
  if rest.isEmpty then
    some value
  else
    none

end Arguments

open Arguments

/-- A kind as arguments: its word, and a diagnostic's line and column. -/
def Kind.toArguments : Kind → List Argument
  | .input => [.str "input"]
  | .output => [.str "output"]
  | .error => [.str "error"]
  | .result => [.str "result"]
  | .diagnostic line column => [.str "diagnostic", .nat line, .nat column]
  | .note => [.str "note"]

/-- A kind off the front of `arguments`, and the rest. -/
def Kind.take? : List Argument → Option (Kind × List Argument)
  | .str "input" :: rest => some (.input, rest)
  | .str "output" :: rest => some (.output, rest)
  | .str "error" :: rest => some (.error, rest)
  | .str "result" :: rest => some (.result, rest)
  | .str "diagnostic" :: .nat line :: .nat column :: rest => some (.diagnostic line column, rest)
  | .str "note" :: rest => some (.note, rest)
  | _ => none

/-- Content as arguments: its form's word, then its text, its source or its
description. -/
def Content.toArguments : Content → List Argument
  | .plain text => [.str "plain", .str text]
  | .markdown source => [.str "markdown", .str source]
  | .rich description => .str "rich" :: description.toArguments

/-- Content off the front of `arguments`, and the rest. -/
def Content.take? : List Argument → Option (Content × List Argument)
  | .str "plain" :: .str text :: rest => some (.plain text, rest)
  | .str "markdown" :: .str source :: rest => some (.markdown source, rest)
  | .str "rich" :: rest => do
    let (description, rest) ← Editor.RichText.take? rest
    return (.rich description, rest)
  | _ => none

/-- An item as arguments: its id, its kind, then its content. -/
def Item.toArguments (item : Item) : List Argument :=
  .str item.id :: item.kind.toArguments ++ item.content.toArguments

/-- An item off the front of `arguments`, and the rest. -/
def Item.take? : List Argument → Option (Item × List Argument)
  | .str id :: rest => do
    let (kind, rest) ← Kind.take? rest
    let (content, rest) ← Content.take? rest
    return ({ id, kind, content }, rest)
  | _ => none

/-- A turn's ending as arguments: its word, and a failure's words. -/
def TurnEnding.toArguments : TurnEnding → List Argument
  | .completed => [.str "completed"]
  | .interrupted => [.str "interrupted"]
  | .failed words => [.str "failed", .str words]

/-- A turn's ending off the front of `arguments`, and the rest. -/
def TurnEnding.take? : List Argument → Option (TurnEnding × List Argument)
  | .str "completed" :: rest => some (.completed, rest)
  | .str "interrupted" :: rest => some (.interrupted, rest)
  | .str "failed" :: .str words :: rest => some (.failed words, rest)
  | _ => none

/-- A session's ending as arguments: its word, and an exit's code or a
failure's words. -/
def Ending.toArguments : Ending → List Argument
  | .stopped => [.str "stopped"]
  | .exited code => [.str "exited", .int code]
  | .failed words => [.str "failed", .str words]

/-- A session's ending off the front of `arguments`, and the rest. -/
def Ending.take? : List Argument → Option (Ending × List Argument)
  | .str "stopped" :: rest => some (.stopped, rest)
  | .str "exited" :: .int code :: rest => some (.exited code, rest)
  | .str "failed" :: .str words :: rest => some (.failed words, rest)
  | _ => none

/-- A status's field as arguments: its name, then its value. -/
def Field.toArguments (field : Field) : List Argument :=
  [.str field.name, .str field.value]

/-- A status's field off the front of `arguments`, and the rest. -/
def Field.take? : List Argument → Option (Field × List Argument)
  | .str name :: .str value :: rest => some ({ name, value }, rest)
  | _ => none

/-- A status's fields as arguments: their count, then each. -/
def Field.arrayToArguments (fields : Array Field) : List Argument :=
  array Field.toArguments fields

/-- A status's fields `arguments` are, wholly. -/
def Field.arrayOfArguments? (arguments : List Argument) : Option (Array Field) :=
  whole (array? Field.take?) arguments

/-- An event as arguments: its word, then its fields. -/
def Event.toArguments : Event → List Argument
  | .add item => .str "add" :: item.toArguments
  | .append id text => [.str "append", .str id, .str text]
  | .replace item => .str "replace" :: item.toArguments
  | .turnStarted => [.str "turnStarted"]
  | .turnEnded ending => .str "turnEnded" :: ending.toArguments
  | .status fields => .str "status" :: Field.arrayToArguments fields
  | .ended ending => .str "ended" :: ending.toArguments

/-- An event off the front of `arguments`, and the rest. -/
def Event.take? : List Argument → Option (Event × List Argument)
  | .str "add" :: rest => do
    let (item, rest) ← Item.take? rest
    return (.add item, rest)
  | .str "append" :: .str id :: .str text :: rest => some (.append id text, rest)
  | .str "replace" :: rest => do
    let (item, rest) ← Item.take? rest
    return (.replace item, rest)
  | .str "turnStarted" :: rest => some (.turnStarted, rest)
  | .str "turnEnded" :: rest => do
    let (ending, rest) ← TurnEnding.take? rest
    return (.turnEnded ending, rest)
  | .str "status" :: rest => do
    let (fields, rest) ← array? Field.take? rest
    return (.status fields, rest)
  | .str "ended" :: rest => do
    let (ending, rest) ← Ending.take? rest
    return (.ended ending, rest)
  | _ => none

/-- A batch as arguments: its events' count, then each. -/
def Batch.toArguments (batch : Batch) : List Argument :=
  array Event.toArguments batch.events

/-- A batch off the front of `arguments`, and the rest. -/
def Batch.take? (arguments : List Argument) : Option (Batch × List Argument) := do
  let (events, rest) ← array? Event.take? arguments
  return ({ events }, rest)

/-- The batch `arguments` are, wholly. -/
def Batch.ofArguments? (arguments : List Argument) : Option Batch :=
  whole Batch.take? arguments

/-- A start's answer as arguments: the session's number, then its resume
id, if any. -/
def Started.toArguments (started : Started) : List Argument :=
  .nat started.session :: optionalString started.resumeId

/-- A start's answer off the front of `arguments`, and the rest. -/
def Started.take? : List Argument → Option (Started × List Argument)
  | .nat session :: rest => do
    let (resumeId, rest) ← optionalString? rest
    return ({ session, resumeId }, rest)
  | _ => none

/-- The start's answer `arguments` are, wholly. -/
def Started.ofArguments? (arguments : List Argument) : Option Started :=
  whole Started.take? arguments

/-- A context as arguments: its kind's word, then its place. -/
def Context.toArguments : Context → List Argument
  | .editor => [.str "editor"]
  | .directory path => [.str "directory", .str path]
  | .workspace root => [.str "workspace", .str root]

/-- A context off the front of `arguments`, and the rest. -/
def Context.take? : List Argument → Option (Context × List Argument)
  | .str "editor" :: rest => some (.editor, rest)
  | .str "directory" :: .str path :: rest => some (.directory path, rest)
  | .str "workspace" :: .str root :: rest => some (.workspace root, rest)
  | _ => none

/-- The context `arguments` are, wholly. -/
def Context.ofArguments? (arguments : List Argument) : Option Context :=
  whole Context.take? arguments

/-- An order as arguments: its kind's word, then its text. -/
def Order.toArguments : Order → List Argument
  | .input text => [.str "input", .str text]
  | .interrupt => [.str "interrupt"]
  | .stop => [.str "stop"]

/-- An order off the front of `arguments`, and the rest. -/
def Order.take? : List Argument → Option (Order × List Argument)
  | .str "input" :: .str text :: rest => some (.input text, rest)
  | .str "interrupt" :: rest => some (.interrupt, rest)
  | .str "stop" :: rest => some (.stop, rest)
  | _ => none

/-- The order `arguments` are, wholly. -/
def Order.ofArguments? (arguments : List Argument) : Option Order :=
  whole Order.take? arguments

end ReplApi
