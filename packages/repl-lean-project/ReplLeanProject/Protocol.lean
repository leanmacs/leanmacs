import Editor.Json

/-!
# The repl's wire format

What leanprover-community/repl reads and prints on its standard streams
(docs/design/repl.md, "The Lean project backend"), pure, over the core's
JSON reader (`Editor.Json`), so that `Lean` stays out of every config's
base, which a default package's imports join.

- **A command** (`command`) is one JSON object, `{"cmd": <text>}` or
  `{"cmd": <text>, "env": <n>}`, written compact on one line (a line feed
  in the text is escaped), then a blank line, which ends it: the repl reads
  a command as the lines up to a blank one. A command with no `env` starts
  from a fresh environment, and only such a command may `import`.
- **The probe** (`probe`) is the empty command with no `env`, written once
  to every new child: its answer says the repl is up.
- **An answer** is printed as `Json.pretty` of an object, possibly over
  several lines and never holding a blank one, since a string escapes its
  line feeds, followed by a blank line. The framer (`Framer`) is fed the
  standard output lines of each delivery and answers the whole blocks, the
  lines before a blank line joined by line feeds, keeping the rest: a block
  split across deliveries is joined, two in one delivery are two, and a
  blank line with nothing before it makes none.
- **A reply** (`decode`) is `{"env": n, "messages": [...]}` (an empty list
  left out), answered as `Reply.answered`, or the repl's refusal
  `{"message": text}`, answered as `Reply.refused`. `sorries` is ignored:
  Lean's own `declaration uses 'sorry'` warning is among the messages. A
  message is `{"severity": "info" | "warning" | "error", "pos": {"line": l,
  "column": c}, "data": text}`, `l` from 1 and `c` from 0, in codepoints; a
  message with no `pos` is read at 1:0. Anything else is an error whose
  words quote the block's first 200 characters.
- **The tail** (`Tail`) keeps the last 20 lines of the child's standard
  error, for the words a failure ends a session with.

Pinned by `ReplLeanProjectTest.protocolChecks`.
-/

namespace ReplLeanProject.Protocol

open Editor

/-- The command that evaluates `text`, on the environment `env` when one is
given and on a fresh one otherwise: one compact JSON line, then the blank
line that ends it. -/
def command (text : String) (env : Option Nat) : String :=
  let members : Array (String × Json.Value) :=
    match env with
    | some env => #[("cmd", .string text), ("env", .number (toString env))]
    | none => #[("cmd", .string text)]
  Json.render (.object members) ++ "\n\n"

/-- The command written once to every new child, whose answer says the
repl is up: the empty command, with no environment. -/
def probe : String :=
  command "" none

/-- What the framer holds: the lines of a block not yet ended. -/
structure Framer where
  /-- The lines read since the last blank line. -/
  pending : Array String := #[]
  deriving Inhabited

/-- `framer` fed `lines`, a delivery's standard output: the whole blocks
they end, each its lines joined by line feeds, and the framer after them. -/
def Framer.feed (framer : Framer) (lines : Array String) : Array String × Framer :=
  let (blocks, pending) :=
    lines.foldl (init := (#[], framer.pending)) fun (blocks, pending) line =>
      if line.isEmpty then
        if pending.isEmpty then (blocks, pending)
        else (blocks.push ("\n".intercalate pending.toList), #[])
      else (blocks, pending.push line)
  (blocks, { pending })

/-- How severe a message is. -/
inductive Severity where
  /-- Information: what `#eval` prints. -/
  | info
  /-- A warning. -/
  | warning
  /-- An error. -/
  | error
  deriving DecidableEq, Repr, Inhabited

/-- One message of an answer. -/
structure Message where
  /-- How severe it is. -/
  severity : Severity
  /-- The line it starts on, from 1. -/
  line : Nat
  /-- The column it starts at, from 0, in codepoints. -/
  column : Nat
  /-- What it says. -/
  text : String
  deriving DecidableEq, Repr, Inhabited

/-- What the repl answered a command. -/
inductive Reply where
  /-- The command was elaborated into the environment `env`, with
  `messages`. -/
  | answered (env : Nat) (messages : Array Message)
  /-- The repl refused the command, saying `message`. -/
  | refused (message : String)
  deriving DecidableEq, Repr, Inhabited

/-- The words of a block that is not a reply: it quotes the block's first
200 characters. -/
def notReply (block : String) (why : String) : String :=
  s!"the repl answered what is not a reply ({why}): {(block.take 200).toString}"

/-- The natural number a JSON value is, if it is one. -/
def natOf? : Json.Value → Option Nat
  | .number text => text.toNat?
  | _ => none

/-- The severity a word names. -/
def severity? : String → Option Severity
  | "info" => some .info
  | "warning" => some .warning
  | "error" => some .error
  | _ => none

/-- The message `value` is, or why it is not one. -/
def message (value : Json.Value) : Except String Message := do
  let some (.string word) := value.field? "severity" | throw "a message has no severity"
  let some severity := severity? word | throw s!"a message's severity is {word}"
  let some (.string text) := value.field? "data" | throw "a message has no data"
  let (line, column) ←
    match value.field? "pos" with
    | none | some .null =>
      pure (1, 0)
    | some pos =>
      match (pos.field? "line").bind natOf?, (pos.field? "column").bind natOf? with
      | some line, some column =>
        pure (line, column)
      | _, _ =>
        throw "a message's position is not a line and a column"
  return { severity, line, column, text }

/-- The reply `block` is, a block the framer answered; or the words of an
error quoting it. -/
def decode (block : String) : Except String Reply := do
  let value ←
    match Json.parse block.toUTF8 with
    | .ok value =>
      pure value
    | .error _ =>
      throw (notReply block "it is not JSON")
  if let some (.string text) := value.field? "message" then
    if (value.field? "env").isNone then
      return .refused text
  let some env := (value.field? "env").bind natOf? | throw (notReply block "it has no env")
  let messages ←
    match value.field? "messages" with
    | none =>
      pure #[]
    | some (.array items) =>
      match items.mapM message with
      | .ok messages =>
        pure messages
      | .error why =>
        throw (notReply block why)
    | some _ =>
      throw (notReply block "its messages are not a list")
  return .answered env messages

/-- How many lines of standard error a tail keeps. -/
def tailLines : Nat :=
  20

/-- The last lines of a child's standard error. -/
structure Tail where
  /-- The lines, oldest first, at most `tailLines`. -/
  lines : Array String := #[]
  deriving Inhabited

/-- `tail` with `lines` written after it, the oldest dropped past
`tailLines`. -/
def Tail.push (tail : Tail) (lines : Array String) : Tail :=
  let all := tail.lines ++ lines
  { lines := all.extract (all.size - tailLines) all.size }

/-- The tail in words, for a failure. -/
def Tail.text (tail : Tail) : String :=
  if tail.lines.isEmpty then "it wrote nothing to its standard error"
  else s!"its standard error ended: {"\n".intercalate tail.lines.toList}"

end ReplLeanProject.Protocol
