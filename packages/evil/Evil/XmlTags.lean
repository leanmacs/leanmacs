/-!
# XML and HTML tags, for `it` and `at`

The tag scanner the objects `it` and `at` stand on (`Evil/Objects.lean`,
`currentTag`): which `<...>` of a text are tags (`scanTags`), how they pair
into elements (`pairTags`), and which elements are round a range
(`enclosingTags`). Each is a pure function of a string, so it is tested
without an editor (`EvilTest/Evil/XmlTags.lean`). Every byte the scanner
tests is ASCII (`<`, `>`, `/`, `!`, `?`, `"`, `'`, blanks), so an offset
here is the text's byte offset with no conversion.

The bar is evil's `evil-select-xml-tag`, whose tags are the regex of
`evil-up-xml-tag`; where this rule departs from it, or from Vim 9.1's
`current_tagblock`, the departure is recorded in
`docs/design/keymaps-and-modes.md` ("Text objects as built").

## What a tag is

- **An opening tag** is `<`, then a name of one or more bytes that are not a
  blank (space, tab, carriage return, line feed), `>`, `/` or `<`, whose
  first byte is not `!` or `?`; then `>`, or a blank or `/` and attribute
  text running to the first `>` that is not inside a `"..."` or `'...'`
  quoted value. Attributes may span lines. A quote that never closes makes
  it no tag.
- **A self-closing tag** is an opening tag whose last non-blank byte before
  its `>` is `/` (`<br/>`, `<br />`, `<img src="a/b" />`). It is read and
  skipped: it makes no element. A `/` elsewhere in the tag
  (`<a href=x/y>`) does not make it self-closing.
- **A closing tag** is `</`, a name as above, any blanks, then `>`.
- **Anything else at a `<` is no tag** (`a < b`, `<>`, `</>`, `<!-- -->`,
  `<!DOCTYPE html>`, `<?xml ...?>`), and scanning goes on from the next
  byte. After a tag scanning goes on after its `>`, so a `<` inside a quoted
  value is not read as a tag.
- **Comments are not parsed**: a tag inside `<!-- ... -->` or inside a
  string counts, as in evil and Vim.

## How tags pair

One walk over the tags from the text's start, with a stack of open tags. A
closing tag closes the nearest open tag of its name, names compared ASCII
case-insensitively, and the open tags above it, which never closed, are
dropped (evil's "free openers"); a closing tag with no open tag of its name
is passed over (evil's "free closing tag"). So the elements are properly
nested.

## Why here, and what it costs

No library: the objects work in any buffer, HTML, XML, JSX, Markdown or
plain text, with no grammar attached, and the rule is a few dozen lines. No
primitive of the text port: which `<...>` is a tag and which tags pair is a
decision, which belongs above the port, and the port's `search` answers
only literal patterns on its model, so a regex port of evil's rule could not
be tested there. The object reads the text once (`TextId.slice`) and scans
it in one pass; a `<` whose attribute text holds a quote that never closes
is read to the text's end before it is found to be no tag, so a text of
many such is read more than once. The scan is one request of the port, so
the interrupt cannot stop it part-way: a known limit, with no task unless a
measured problem appears.
-/

namespace Editor.Evil

/-- A tag: where it starts (its `<`) and stops (after its `>`), in bytes,
its name as written, and whether it is a closing tag. -/
structure XmlTag where
  /-- The offset of its `<`. -/
  start : Nat
  /-- The offset after its `>`. -/
  stop : Nat
  /-- Its name, as written. -/
  name : String
  /-- Whether it is a closing tag, `</name>`. -/
  closing : Bool
  deriving DecidableEq, Repr

/-- An element: an opening tag and the closing tag that pairs with it. -/
structure XmlElement where
  /-- The opening tag. -/
  opening : XmlTag
  /-- The closing tag. -/
  closing : XmlTag
  deriving DecidableEq, Repr

/-- The element with its tags: from the opening tag's `<` to after the
closing tag's `>`. -/
def XmlElement.outer (element : XmlElement) : Nat × Nat :=
  (element.opening.start, element.closing.stop)

/-- The element between its tags: from after the opening tag's `>` to the
closing tag's `<`. -/
def XmlElement.inner (element : XmlElement) : Nat × Nat :=
  (element.opening.stop, element.closing.start)

/-- Whether `byte` is a blank: a space, a tab, a carriage return or a line
feed. -/
private def blankByte (byte : UInt8) : Bool :=
  byte == 32 || byte == 9 || byte == 13 || byte == 10

/-- `<`, `>`, `/`, `!`, `?`, `"` and `'`. -/
private def lessThan : UInt8 :=
  60

private def greaterThan : UInt8 :=
  62

private def slash : UInt8 :=
  47

private def bang : UInt8 :=
  33

private def question : UInt8 :=
  63

private def doubleQuote : UInt8 :=
  34

private def singleQuote : UInt8 :=
  39

/-- Whether `byte` may be in a tag's name: not a blank, `>`, `/` or `<`. -/
private def nameByte (byte : UInt8) : Bool :=
  !blankByte byte && byte != greaterThan && byte != slash && byte != lessThan

/-- The tag whose `<` is at `start` in `bytes`, and whether it closes
itself, if the bytes there are one ("What a tag is", in the module docs). -/
def readTag (bytes : ByteArray) (start : Nat) : Option (XmlTag × Bool) :=
  Id.run do
    let size := bytes.size
    if start ≥ size || bytes.get! start != lessThan then
      return none
    let mut i := start + 1
    let closing := i < size && bytes.get! i == slash
    if closing then
      i := i + 1
    let nameStart := i
    while i < size && nameByte (bytes.get! i) do
      i := i + 1
    if i == nameStart || i ≥ size then
      return none
    let first := bytes.get! nameStart
    if first == bang || first == question then
      return none
    let name := (String.fromUTF8? (bytes.extract nameStart i)).getD ""
    if closing then
      while i < size && blankByte (bytes.get! i) do
        i := i + 1
      if i < size && bytes.get! i == greaterThan then
        return some ({ start, stop := i + 1, name, closing := true }, false)
      return none
    let after := bytes.get! i
    if after == greaterThan then
      return some ({ start, stop := i + 1, name, closing := false }, false)
    if !(blankByte after || after == slash) then
      return none
    -- Attribute text, to the first `>` outside a quoted value.
    let mut quote : Option UInt8 := none
    let mut lastNonBlank : UInt8 := 0
    while i < size do
      let byte := bytes.get! i
      match quote with
      | some opened =>
        if byte == opened then
          quote := none
      | none =>
        if byte == greaterThan then
          return some ({ start, stop := i + 1, name, closing := false }, lastNonBlank == slash)
        if byte == doubleQuote || byte == singleQuote then
          quote := some byte
      if !blankByte byte then
        lastNonBlank := byte
      i := i + 1
    return none

/-- The tags of `contents`, in order, self-closing tags left out ("What a
tag is", in the module docs). -/
def scanTags (contents : String) : Array XmlTag :=
  Id.run do
    let bytes := contents.toUTF8
    let mut tags := #[]
    let mut i := 0
    while i < bytes.size do
      if bytes.get! i == lessThan then
        match readTag bytes i with
        | some (tag, selfClosing) =>
          unless selfClosing do
            tags := tags.push tag
          i := tag.stop
        | none =>
          i := i + 1
      else
        i := i + 1
    return tags

/-- The elements the tags `tags` pair into, each when its closing tag is
read ("How tags pair", in the module docs). -/
def pairTags (tags : Array XmlTag) : Array XmlElement :=
  Id.run do
    let mut opened : Array XmlTag := #[]
    let mut elements := #[]
    for tag in tags do
      if !tag.closing then
        opened := opened.push tag
      else
        let name := tag.name.toLower
        let nearest :=
          (List.range opened.size).reverse.find? fun at_ =>
            (opened[at_]?.map (·.name.toLower)) == some name
        if let some at_ := nearest then
          if let some opening := opened[at_]? then
            elements := elements.push { opening, closing := tag }
            opened := opened.extract 0 at_
    return elements

/-- The elements of `elements` whose outer range holds the range from `lo`
up to `hi` and the cell at `lo`, innermost first. -/
def enclosingTags (elements : Array XmlElement) (lo hi : Nat) : List XmlElement :=
  let holding :=
    elements.filter fun element =>
      element.opening.start ≤ lo && lo < element.closing.stop && hi ≤ element.closing.stop
  (holding.qsort fun a b => a.opening.start > b.opening.start).toList

end Editor.Evil
