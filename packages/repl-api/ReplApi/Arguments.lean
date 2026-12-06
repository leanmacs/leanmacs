import Editor.Invocation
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

Rich content (`Content.rich`) is written whole, every part of the core's
rich-text description (`RichText.toArguments`): its face spans, its align-to
stops, its links with each kind of target, a command's arguments as
themselves, its folds with their placeholders and their faces, and its wrap
indents. It is the description's one serialisation.

The layout is agents-api's (`AgentsApi/Arguments.lean`), written again here
since this package imports no other interface: each value is its kind's
word, then its fields; an optional one is written `false`, or `true` and the
value; an array is its count, then each item. A list that is not one
written here, a truncated one, one of an unknown kind and one with an
argument left over among them, is read as none, never as part of a value.

Pinned by `ReplApiTest.argumentsChecks`.
-/

namespace ReplApi

open Editor (Argument RichText)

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

/-- A face span as arguments: its range and its face's name. -/
def decoration (span : Editor.Decoration) : List Argument :=
  [.nat span.start, .nat span.stop, .str span.face.name]

/-- A face span off the front of `arguments`, and the rest. -/
def decoration? : List Argument → Option (Editor.Decoration × List Argument)
  | .nat start :: .nat stop :: .str face :: rest => some ({ start, stop, face := ⟨face⟩ }, rest)
  | _ => none

/-- An align-to stop as arguments: its offset and its x. -/
def alignStop (stop : Editor.AlignStop) : List Argument :=
  [.nat stop.offset, .nat stop.x]

/-- An align-to stop off the front of `arguments`, and the rest. -/
def alignStop? : List Argument → Option (Editor.AlignStop × List Argument)
  | .nat offset :: .nat x :: rest => some ({ offset, x }, rest)
  | _ => none

/-- A link's target as arguments: its kind's word, then its fields; a
command's arguments counted, each as itself. -/
def linkTarget : Editor.LinkTarget → List Argument
  | .location path row column => [.str "location", .str path.toString, .nat row, .nat column]
  | .url url => [.str "url", .str url]
  | .reference scheme rest => [.str "reference", .str scheme, .str rest]
  | .command invocation =>
    [.str "command", .str invocation.command, .nat invocation.arguments.length] ++
      invocation.arguments

/-- One argument as itself, off the front of `arguments`, and the rest. -/
def argument? : List Argument → Option (Argument × List Argument)
  | first :: rest => some (first, rest)
  | [] => none

/-- A link's target off the front of `arguments`, and the rest. -/
def linkTarget? : List Argument → Option (Editor.LinkTarget × List Argument)
  | .str "location" :: .str path :: .nat row :: .nat column :: rest =>
    some (.location ⟨path⟩ row column, rest)
  | .str "url" :: .str url :: rest => some (.url url, rest)
  | .str "reference" :: .str scheme :: .str more :: rest => some (.reference scheme more, rest)
  | .str "command" :: .str command :: .nat count :: rest => do
    let (arguments, rest) ← many argument? count rest #[]
    return (.command { command, arguments := arguments.toList }, rest)
  | _ => none

/-- A link as arguments: its range, then its target. -/
def link (link : Editor.Link) : List Argument :=
  [.nat link.start, .nat link.stop] ++ linkTarget link.target

/-- A link off the front of `arguments`, and the rest. -/
def link? : List Argument → Option (Editor.Link × List Argument)
  | .nat start :: .nat stop :: rest => do
    let (target, rest) ← linkTarget? rest
    return ({ start, stop, target }, rest)
  | _ => none

/-- A fold as arguments: its range, its key, its placeholder's text, its
placeholder's face spans, counted, and whether it is folded. -/
def foldable (fold : Editor.Foldable) : List Argument :=
  [.nat fold.start, .nat fold.stop, .str fold.key, .str fold.text] ++
    array decoration fold.decorations ++
    [.bool fold.folded]

/-- A fold off the front of `arguments`, and the rest. -/
def foldable? : List Argument → Option (Editor.Foldable × List Argument)
  | .nat start :: .nat stop :: .str key :: .str text :: rest => do
    let (decorations, rest) ← array? decoration? rest
    let .bool folded :: rest := rest | none
    return ({ start, stop, key, text, decorations, folded }, rest)
  | _ => none

/-- A wrap indent's continuation as arguments: its kind's word, then its
number. -/
def continuation : Editor.ContinuationIndent → List Argument
  | .points x => [.str "points", .nat x]
  | .lead bytes => [.str "lead", .nat bytes]

/-- A wrap indent's continuation off the front of `arguments`, and the
rest. -/
def continuation? : List Argument → Option (Editor.ContinuationIndent × List Argument)
  | .str "points" :: .nat x :: rest => some (.points x, rest)
  | .str "lead" :: .nat bytes :: rest => some (.lead bytes, rest)
  | _ => none

/-- A wrap indent as arguments: its range, its first-line indent, then its
continuation. -/
def wrapIndent (indent : Editor.WrapIndent) : List Argument :=
  [.nat indent.start, .nat indent.stop, .nat indent.first] ++ continuation indent.rest

/-- A wrap indent off the front of `arguments`, and the rest. -/
def wrapIndent? : List Argument → Option (Editor.WrapIndent × List Argument)
  | .nat start :: .nat stop :: .nat first :: rest => do
    let (continued, rest) ← continuation? rest
    return ({ start, stop, first, rest := continued }, rest)
  | _ => none

end Arguments

open Arguments

/-- A rich-text description as arguments: its text, then each kind of part,
counted, in the order the description declares them. -/
def RichText.toArguments (rich : RichText) : List Argument :=
  .str rich.text :: array decoration rich.spans ++ array alignStop rich.stops ++
    array link rich.links ++
    array foldable rich.folds ++
    array wrapIndent rich.indents

/-- A rich-text description off the front of `arguments`, and the rest. -/
def RichText.take? : List Argument → Option (RichText × List Argument)
  | .str text :: rest => do
    let (spans, rest) ← array? decoration? rest
    let (stops, rest) ← array? alignStop? rest
    let (links, rest) ← array? link? rest
    let (folds, rest) ← array? foldable? rest
    let (indents, rest) ← array? wrapIndent? rest
    return ({ text, spans, stops, links, folds, indents }, rest)
  | _ => none

/-- The description `arguments` are, wholly. -/
def RichText.ofArguments? (arguments : List Argument) : Option RichText :=
  whole RichText.take? arguments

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
  | .rich description => .str "rich" :: RichText.toArguments description

/-- Content off the front of `arguments`, and the rest. -/
def Content.take? : List Argument → Option (Content × List Argument)
  | .str "plain" :: .str text :: rest => some (.plain text, rest)
  | .str "markdown" :: .str source :: rest => some (.markdown source, rest)
  | .str "rich" :: rest => do
    let (description, rest) ← RichText.take? rest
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
