/-!
# Positions, as a language server gives them

A position crosses the interface as the server gave it, a line and a
character, with the encoding its characters are counted in
(`docs/design/language-servers.md`, "Positions and their encoding"):
converting it to a point of the editor's text is the consumer's
(`docs/design/text-and-display.md`, "Positions"), with nothing else in hand
than the event that carries it.

- `Encoding`: what a position's character counts, UTF-8 bytes or UTF-16
  code units. The implementation offers UTF-8 first, and never UTF-32, so
  that has no case.
- `Position` and `Range`, zero-based, as the protocol counts them.
- `Change`: one change of a document a client sends, its whole text or an
  edit of a range, in the session's encoding.
-/

namespace LspApi

/-- What a position's character counts. -/
inductive Encoding where
  /-- UTF-8 bytes. -/
  | utf8
  /-- UTF-16 code units, the protocol's default. -/
  | utf16
  deriving DecidableEq, Repr, Inhabited

/-- A place in a document, as the protocol gives it: a zero-based line and a
zero-based character within it, counted in the session's encoding. -/
structure Position where
  /-- The line, from 0. -/
  line : Nat
  /-- The character within the line, from 0, in the session's encoding. -/
  character : Nat
  deriving DecidableEq, Repr, Inhabited

/-- A span of a document, from `start` up to `stop`, which it does not
hold. -/
structure Range where
  /-- Where it starts. -/
  start : Position
  /-- Where it ends, past its last character. -/
  stop : Position
  deriving DecidableEq, Repr, Inhabited

/-- One change of a document a client sends. -/
inductive Change where
  /-- The document's whole text. -/
  | whole (text : String)
  /-- The text of `range` replaced by `text`. -/
  | edit (range : Range) (text : String)
  deriving DecidableEq, Repr, Inhabited

end LspApi
