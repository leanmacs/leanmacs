import Editor.RichText

/-!
# An item of a session's output

What a session shows is a sequence of items (docs/design/repl.md, "The item
vocabulary"), each with an id its backend chooses, unique in its session, a
kind the REPL buffer gives a face to, and content.

- **The kinds** (`Kind`): the input as the session took it, output, an
  error, a result, a diagnostic at a line and column of the turn's input,
  and a note.
- **The content** (`Content`) is plain text, Markdown source, which the
  REPL renders, or the core's rich-text description (`Editor.RichText`),
  for a backend that draws its own: face spans, folds with a placeholder,
  and span targets, among them one that runs a named command with
  arguments. Plain text and Markdown are appendable (`Content.appendable`):
  a stream appends to them (`Content.append`). Rich text is replaced whole,
  never appended to, since its parts are offsets of its text.

Pure, plain data: every type derives `DecidableEq` and `Repr`.
-/

namespace ReplApi

/-- What an item is, which the REPL buffer gives a face to. -/
inductive Kind where
  /-- An input as the session took it: a replayed one, or the one a turn
  answers. -/
  | input
  /-- What the evaluation printed. -/
  | output
  /-- An error the evaluation raised. -/
  | error
  /-- The evaluation's value. -/
  | result
  /-- A diagnostic at `line`, from 1, and `column`, from 0 in characters, of
  the turn's input. -/
  | diagnostic (line column : Nat)
  /-- Anything else the backend says: a tool call's status, a hint. -/
  | note
  deriving DecidableEq, Repr, Inhabited

/-- What an item holds. -/
inductive Content where
  /-- Plain text. -/
  | plain (text : String)
  /-- Markdown source, which the REPL renders. -/
  | markdown (source : String)
  /-- A rich-text description the backend drew itself. -/
  | rich (description : Editor.RichText)
  deriving DecidableEq, Repr, Inhabited

namespace Content

/-- Whether a stream may append to the content: plain text and Markdown. -/
def appendable : Content → Bool
  | .plain _ | .markdown _ => true
  | .rich _ => false

/-- The content with `text` appended to its text or its source; rich text
as it was, since it is never appended to. -/
def append : Content → String → Content
  | .plain text, more => .plain (text ++ more)
  | .markdown source, more => .markdown (source ++ more)
  | .rich description, _ => .rich description

end Content

/-- One item of a session's output. -/
structure Item where
  /-- The id its backend chose for it, unique in its session: what an append
  or a replace names it by. -/
  id : String
  /-- What it is. -/
  kind : Kind
  /-- What it holds. -/
  content : Content
  deriving DecidableEq, Repr, Inhabited

end ReplApi
