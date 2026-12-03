import Editor.Scene

/-!
# A language server's markdown as a float's text

The one rule by which a float shows the markdown a language server sends,
pure: hover's float (`packages/lsp/Lsp/Hover.lean`) and a session at
point's documentation float (`Completion.Documentation.shown?`,
`Editor/Completion/Candidate.lean`) both show their text through it, so
the two render markdown alike.

`floatText`: the markdown's code fences (CommonMark's: up to three spaces,
at least three backticks or tildes and an info string, which is ignored;
closed by up to three spaces and at least as many of the same character,
alone; an unclosed fence runs to the end) dropped and each line inside
drawn in `text.code-block` (`codeFace`), from its start to before its line
break, an empty line with no span. Everything else is kept as written,
`***` included. Blank lines at the start and the end are dropped. Offsets
count bytes.

It is not the full rendered-markdown view (`Editor/Markdown/View.lean`):
that needs a syntax-tree parse and a buffer write, which a float drawn at
every publish does not make (`docs/design/language-servers.md`, "The
float's text").

Pinned by `ModelTest.fencedChecks`.
-/

namespace Editor.Markdown.Fenced

/-- The face a code fence's lines are drawn in: the core's code block. -/
def codeFace : FaceName :=
  ⟨"text.code-block"⟩

/-- Whether `line` is blank: only spaces and tabs. -/
def blank (line : String) : Bool :=
  line.all fun char => char == ' ' || char == '\t'

/-- `line` with up to three spaces taken off its start, if it has no more
than three. -/
def indented? (line : String) : Option String :=
  let spaces := (line.takeWhile (· == ' ')).toString
  if spaces.length > 3 then none else some (line.drop spaces.length).toString

/-- The fence `line` opens, its character and its length, if it opens one
(the module docs). -/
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

/-- The float's text of `markdown`, and its spans in `codeFace` (the module
docs). -/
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

end Editor.Markdown.Fenced
