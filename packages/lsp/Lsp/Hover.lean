import Editor.Scene
import Editor.Store
import Lsp.Float
import Lsp.Session.State

/-!
# The type under the cursor, pure

Every rule of the hover the package `lsp` asks for the cursor
(`docs/design/language-servers.md`, "The type under the cursor, as
built"), as pure functions the editor side (`Lsp/Hover/Shown.lean` and
`lsp-hover` in `Lsp/Session.lean`) calls.

## The request

`lsp-hover` (`commandName`, `K` in normal state) syncs the buffer's
document and queues the order `hover <ticket> <path> <position>` in its
session's outbox (`Lsp.Session.Order.hover`), so `lsp-send` asks it after
the `didChange` of every edit before it, at a position in the version the
server holds. The sender hands the ticket back with the hover's number
(`LspApi.Asked`) when its send ends.

## What the request carries

The protocol's request cannot carry the buffer's revision, so lsp keeps it:
the unscoped store `lsp-hover`, version 1 (`store`), holds the next ticket
and the hover pending (`Kept`, `Pending`), with the session's key and run,
the window's view, its buffer, the cursor's offset and the revision of the
text then. Each `K` replaces the pending hover with a new ticket; the
service withdraws the older one anyway.

## Matching an answer to its hover

`lsp-send`'s end, which tells the number, and `lsp-events`, which brings
the answer, are two jobs' commands, and either may be delivered first:

- **The number** (`Pending.asked`): one of another ticket changes nothing,
  its hover replaced. Otherwise it is kept, and an answer of that number
  kept early is taken now; the other early answers are dropped.
- **The answer** (`Pending.answered`): one of another session's key or run
  changes nothing. Once the number is known, the answer of that number is
  taken and any other dropped, a withdrawn hover's. Before it, the answer is
  kept early, at most the last `earlyBound`.

## What a matched answer comes to

`verdict`: dropped when the window of the hover no longer shows the same
buffer, cursor and revision, so an answer that arrives after the cursor
moved or the text changed says nothing, even an empty one; `nothing` when
the float's text is empty, which says `lsp-hover: no information`; and a
float of the text otherwise. The pending hover is cleared in every case.

## The float's text

`floatText`: a hover's markdown, its code fences (CommonMark's: up to three
spaces, at least three backticks or tildes and an info string, which is
ignored; closed by up to three spaces and at least as many of the same
character, alone; an unclosed fence runs to the end) dropped and each line
inside drawn in `text.code-block` (`codeFace`), from its start to before
its line break, an empty line with no span. Everything else is kept as
written, `***` included. Blank lines at the start and the end are dropped.
Offsets count bytes.

Pinned by `LspTest.hoverChecks` and `LspTest.Linked.hoverShownChecks`.
-/

namespace Lsp.Hover

open Editor

/-- The name of the command that asks the hover at the cursor. -/
def commandName : String :=
  "lsp-hover"

/-- What an answer with nothing to show says. -/
def noInformation : String :=
  s!"{commandName}: no information"

/-- The face a code fence's lines are drawn in: the core's code block. -/
def codeFace : FaceName :=
  ⟨"text.code-block"⟩

/-- The most answers kept before their hover's number is known. -/
def earlyBound : Nat :=
  4

/-- The hover pending: what it was asked for and of (the module docs, "What
the request carries"). -/
structure Pending where
  /-- Its ticket. -/
  ticket : Nat
  /-- The session it was asked of. -/
  key : Session.Key
  /-- That session's run. -/
  run : Nat
  /-- The window's view it was asked from. -/
  view : Nat
  /-- The buffer that window showed. -/
  buffer : Nat
  /-- The cursor's offset. -/
  offset : Nat
  /-- The revision of the buffer's text. -/
  revision : Nat
  /-- The hover's number, once the sender told it. -/
  request : Option Nat := none
  /-- The answers that came before the number, each with its number, oldest
  first. -/
  early : Array (Nat × String) := #[]
  deriving DecidableEq, Repr, Inhabited

/-- What the store keeps: the next ticket and the hover pending. -/
structure Kept where
  /-- The next ticket. -/
  next : Nat := 1
  /-- The hover pending, if one is. -/
  pending : Option Pending := none
  deriving DecidableEq, Repr, Inhabited

/-- `pending` once the sender told the hover of `ticket` is the number
`request` (the module docs, "Matching an answer to its hover"), and the
contents taken, if an early answer of that number was kept. -/
def Pending.asked (pending : Pending) (ticket request : Nat) : Pending × Option String :=
  if ticket != pending.ticket then (pending, none)
  else
    ({ pending with
        request := some request, early := #[] },
      (pending.early.find? (·.1 == request)).map (·.2))

/-- `pending` once the answer `contents` of the hover `request` of the run
`run` of `key`'s session came (the module docs, "Matching an answer to its
hover"), and the contents taken, if they are its hover's. -/
def Pending.answered (pending : Pending) (key : Session.Key) (run request : Nat)
    (contents : String) : Pending × Option String :=
  if key != pending.key || run != pending.run then (pending, none)
  else
    match pending.request with
    | some number => (pending, if number == request then some contents else none)
    | none =>
      let early := pending.early.push (request, contents)
      ({ pending with early := early.extract (early.size - earlyBound) early.size }, none)

/-- What a matched answer comes to. -/
inductive Verdict where
  /-- Nothing: the cursor moved, or the text changed, since it was asked. -/
  | drop
  /-- `lsp-hover: no information`. -/
  | nothing
  /-- A float of `text`, with `spans` its own spans. -/
  | float (text : String) (spans : Array Decoration)
  deriving DecidableEq, Repr

/-- Whether `line` is blank: only spaces and tabs. -/
def blank (line : String) : Bool :=
  line.all fun char => char == ' ' || char == '\t'

/-- `line` with up to three spaces taken off its start, if it has no more
than three. -/
def indented? (line : String) : Option String :=
  let spaces := (line.takeWhile (· == ' ')).toString
  if spaces.length > 3 then none else some (line.drop spaces.length).toString

/-- The fence `line` opens, its character and its length, if it opens one
(the module docs, "The float's text"). -/
def opens? (line : String) : Option (Char × Nat) := do
  let rest ← indented? line
  let char ← rest.front?
  guard (char == '`' || char == '~')
  let run := (rest.takeWhile (· == char)).toString.length
  guard (run ≥ 3)
  return (char, run)

/-- Whether `line` closes the fence of `char` and length `run`. -/
def closes (line : String) (char : Char) (run : Nat) : Bool :=
  match indented? line with
  | none => false
  | some rest =>
    let length := (rest.takeWhile (· == char)).toString.length
    length ≥ run && blank (rest.drop length).toString

/-- The float's text of a hover's `markdown`, and its spans in `codeFace`
(the module docs, "The float's text"). -/
def floatText (markdown : String) : String × Array Decoration :=
  Id.run do
    let mut lines : Array (String × Bool) := #[]
    let mut fence : Option (Char × Nat) := none
    for line in markdown.splitOn "\n" do
      match fence with
      | none =>
        match opens? line with
        | some opened =>
          fence := some opened
        | none =>
          lines := lines.push (line, false)
      | some (char, run) =>
        if closes line char run then
          fence := none
        else
          lines := lines.push (line, true)
    let leading := (lines.findIdx? fun (line, _) => !blank line).getD lines.size
    let kept := lines.extract leading lines.size
    let trailing := (kept.reverse.findIdx? fun (line, _) => !blank line).getD kept.size
    let kept := kept.extract 0 (kept.size - trailing)
    let mut text := ""
    let mut spans : Array Decoration := #[]
    let mut first := true
    for (line, code) in kept do
      unless first do
        text := text ++ "\n"
      first := false
      let start := text.utf8ByteSize
      if code && !line.isEmpty then
        spans := spans.push { start, stop := start + line.utf8ByteSize, face := codeFace }
      text := text ++ line
    return (text, spans)

/-- What the answer `contents` to `pending` comes to, with the window of its
view showing `source` now (the module docs, "What a matched answer comes
to"). -/
def verdict (pending : Pending) (source : Option Float.Source) (contents : String) : Verdict :=
  if
      source !=
        some
          { buffer := pending.buffer, offset := pending.offset, revision := pending.revision } then
    .drop
  else
    let (text, spans) := floatText contents
    if text.isEmpty then .nothing else .float text spans

/-- An answer kept early, as a tree. -/
def encodeEarly (early : Nat × String) : Value :=
  .list [.nat early.1, .str early.2]

/-- The answer kept early a tree is, if it is one. -/
def decodeEarly : Value → Option (Nat × String)
  | .list [.nat request, .str contents] => some (request, contents)
  | _ => none

/-- The hover pending, as a tree. -/
def Pending.encode (pending : Pending) : Value :=
  .list
    [.nat pending.ticket, .str pending.key.language, .str pending.key.root, .nat pending.run,
      .nat pending.view, .nat pending.buffer, .nat pending.offset, .nat pending.revision,
      (pending.request.map Value.nat).getD .null, .list (pending.early.toList.map encodeEarly)]

/-- The hover pending a tree is (`Pending.encode`), if it is one. -/
def Pending.decode : Value → Option Pending
  |
  .list
      [.nat ticket, .str language, .str root, .nat run, .nat view, .nat buffer, .nat offset,
        .nat revision, request, .list early] =>
    do
    let request ←
      match request with
      | .null =>
        some none
      | .nat number =>
        some (some number)
      | _ =>
        none
    let early ← early.mapM decodeEarly
    return {
        ticket, key := { language, root }, run, view, buffer, offset, revision, request
        early := early.toArray }
  | _ => none

/-- What is kept of the hovers, in the unscoped store. -/
def store : Editor.Store Kept :=
  { name := "lsp-hover", version := 1, initial := {}
    encode := fun kept => .list [.nat kept.next, (kept.pending.map Pending.encode).getD .null]
    decode := fun tree =>
      match tree with
      | .list [.nat next, .null] => some { next }
      | .list [.nat next, pending] =>
        (Pending.decode pending).map fun held => { next, pending := some held }
      | _ => none }

end Lsp.Hover
