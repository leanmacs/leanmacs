import Editor.Completion.Candidate
import LspApi.Position

/-!
# A completion's answer, and its items as candidates

What a session's completion answers (`docs/design/language-servers.md`,
"Completions at point, as built"), in the editor's own terms, and the pure
mapping of its items to the editor's completion candidates
(`Editor.Completion.Candidate`):

- **`Kind`**: the protocol's 25 `CompletionItemKind`s, each by its number
  (`Kind.ofNumber?`, 1 to 25, `Kind.number`) and as the word a candidate's
  `kind` holds (`Kind.word`), lowercase and hyphenated (`enum-member`).
- **`Item`**: an item as an implementation hands it over: its label, its
  kind, its detail and its documentation when the server gave them, the
  text it inserts (its edit's new text, else its insert text, else its
  label) and its edit's range when it has one, in the event's encoding.
- **`Answer`**: whether the server said the answer is incomplete, so it is
  asked again as the text changes, and the items in the server's order.

## The region an item replaces

A completion is asked at the cursor, and the at-point source completes the
identifier before it (`identifierBytes`): the letters, digits, `_`, `'`,
`!`, `?` and every non-ASCII character that is not whitespace, ending at
the cursor, so never a `.`: after `Array.fo` it is `fo`, after `Array.`
nothing. `identifierBefore` gives it as a range in a session's encoding.
An item replaces its edit's range when it has one, and that identifier
otherwise (`Item.replaces`).

## An item as a candidate

`Item.candidate` maps an item to the candidate that replaces the region
asked for, the identifier before the cursor, as data: its label when it
differs from its text, its kind's word, its detail as its annotation and
its documentation. Its text is what the region must hold:

- the item's text, when it replaces the region;
- the region's text up to the range's start, then the item's text, when the
  range starts inside the region and ends at the cursor;
- the item's text with the line's text between the range's start and the
  region's taken off its front, when the range starts before the region and
  ends at the cursor, and the item's text starts with it.

Any other range, one that ends elsewhere than the cursor or spans lines,
or one before the region whose text does not start with what it replaces
there, gives no candidate.
-/

namespace LspApi.Completion

/-- What a completion item is: the protocol's `CompletionItemKind`, 1 to 25
in this order. -/
inductive Kind where
  /-- 1. -/
  | text
  /-- 2. -/
  | method
  /-- 3. -/
  | function
  /-- 4. -/
  | constructor
  /-- 5. -/
  | field
  /-- 6. -/
  | variable
  /-- 7. -/
  | «class»
  /-- 8. -/
  | interface
  /-- 9. -/
  | module
  /-- 10. -/
  | property
  /-- 11. -/
  | unit
  /-- 12. -/
  | value
  /-- 13. -/
  | enum
  /-- 14. -/
  | keyword
  /-- 15. -/
  | snippet
  /-- 16. -/
  | color
  /-- 17. -/
  | file
  /-- 18. -/
  | reference
  /-- 19. -/
  | folder
  /-- 20. -/
  | enumMember
  /-- 21. -/
  | constant
  /-- 22. -/
  | struct
  /-- 23. -/
  | event
  /-- 24. -/
  | operator
  /-- 25. -/
  | typeParameter
  deriving DecidableEq, Repr, Inhabited

/-- Every kind, in the protocol's order, from 1. -/
def Kind.all : List Kind :=
  [.text, .method, .function, .constructor, .field, .variable, .class, .interface, .module,
    .property, .unit, .value, .enum, .keyword, .snippet, .color, .file, .reference, .folder,
    .enumMember, .constant, .struct, .event, .operator, .typeParameter]

/-- The kind of the protocol's number `number`; none for a number it does
not name. -/
def Kind.ofNumber? (number : Nat) : Option Kind :=
  if number == 0 then none else Kind.all[number - 1]?

/-- The kind's number in the protocol. -/
def Kind.number (kind : Kind) : Nat :=
  ((Kind.all.findIdx? (· == kind)).getD 0) + 1

/-- The word a candidate's `kind` holds for the kind. -/
def Kind.word : Kind → String
  | .text => "text"
  | .method => "method"
  | .function => "function"
  | .constructor => "constructor"
  | .field => "field"
  | .variable => "variable"
  | .class => "class"
  | .interface => "interface"
  | .module => "module"
  | .property => "property"
  | .unit => "unit"
  | .value => "value"
  | .enum => "enum"
  | .keyword => "keyword"
  | .snippet => "snippet"
  | .color => "color"
  | .file => "file"
  | .reference => "reference"
  | .folder => "folder"
  | .enumMember => "enum-member"
  | .constant => "constant"
  | .struct => "struct"
  | .event => "event"
  | .operator => "operator"
  | .typeParameter => "type-parameter"

/-- One item of a completion's answer. -/
structure Item where
  /-- What the server shows for it. -/
  label : String
  /-- What it is, when the server said. -/
  kind : Option Kind := none
  /-- A detail, a type or a signature, when the server gave one. -/
  detail : Option String := none
  /-- Its documentation, when the server gave it. -/
  documentation : Option Editor.Completion.Documentation := none
  /-- The text it inserts: its edit's new text, else its insert text, else
  its label. -/
  text : String
  /-- The range its edit replaces, in its event's encoding, when it has
  one. -/
  edit : Option Range := none
  deriving DecidableEq, Repr, Inhabited

/-- What a completion answers. -/
structure Answer where
  /-- Whether the server said the answer is incomplete: asked again as the
  text changes. -/
  incomplete : Bool := false
  /-- The items, in the server's order. -/
  items : Array Item := #[]
  deriving DecidableEq, Repr, Inhabited

/-- Whether `char` is part of an identifier ("The region an item replaces",
in the module docs). -/
def identifierChar (char : Char) : Bool :=
  char.isAlphanum || char == '_' || char == '\'' || char == '!' || char == '?' ||
    (char.val ≥ 128 && !char.isWhitespace)

/-- The characters of the identifier that ends `before`, in order. -/
def identifierChars (before : String) : List Char :=
  (before.toList.reverse.takeWhile identifierChar).reverse

/-- The byte length of the identifier that ends `before`. -/
def identifierBytes (before : String) : Nat :=
  (identifierChars before).foldl (fun bytes char => bytes + char.utf8Size) 0

/-- How many of `encoding`'s units `char` is. -/
def units (encoding : Encoding) (char : Char) : Nat :=
  match encoding with
  | .utf8 => char.utf8Size
  | .utf16 => if char.val < 0x10000 then 1 else 2

/-- The identifier that ends `before`, the line's text before `cursor`, as a
range in `encoding`, ending at `cursor`. -/
def identifierBefore (before : String) (cursor : Position) (encoding : Encoding) : Range :=
  let length := (identifierChars before).foldl (fun count char => count + units encoding char) 0
  { start := { cursor with character := cursor.character - length }, stop := cursor }

/-- The range the item replaces: its edit's, or `identifier`. -/
def Item.replaces (item : Item) (identifier : Range) : Range :=
  item.edit.getD identifier

/-- The text of `line` from the character `start` up to `stop`, both
counted in `encoding` from the line's start. -/
def slice (line : String) (encoding : Encoding) (start stop : Nat) : String :=
  let (kept, _) :=
    line.toList.foldl
      (fun (kept, offset) char =>
        let next := offset + units encoding char
        if start ≤ offset && next ≤ stop then (kept.push char, next) else (kept, next))
      ("", 0)
  kept

/-- The candidate `item` comes to, completing `region`, the identifier
before the cursor, as a range in `encoding`, after `before`, the line's
text before the cursor ("An item as a candidate", in the module docs);
none for a range it cannot replace the region by. -/
def Item.candidate (item : Item) (region : Range) (before : String) (encoding : Encoding) :
    Option Editor.Completion.Candidate := do
  let range := item.replaces region
  guard (range.start.line == range.stop.line && range.stop == region.stop)
  let text ←
    if range.start == region.start then
      some item.text
    else if region.start.character < range.start.character then
      some (slice before encoding region.start.character range.start.character ++ item.text)
    else
      let replaced := slice before encoding range.start.character region.start.character
      if item.text.startsWith replaced then
        some (item.text.drop replaced.length).toString
      else
        none
  return {
      text, label := if item.label == text then none else some item.label
      kind := item.kind.map Kind.word, annotation := item.detail
      documentation := item.documentation }

end LspApi.Completion
