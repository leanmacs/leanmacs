import Editor.Link

/-!
# Link targets of rendered Markdown

What a Markdown link's destination, and a bare reference in rendered text,
names to follow (`LinkTarget`, `Editor/Link.lean`), for the rendered view
(`docs/design/text-and-display.md`, "Rendered markdown, as built"). Pure.

## A destination (`targetOf`)

- **As written**: a destination in angle brackets (`<a b.md>`) is read
  without them, and a backslash before an ASCII punctuation character is
  that character (`a\_b.md` is `a_b.md`). Percent-encoding is not decoded.
- **A web scheme** (`http`, `https`, `mailto`, `ftp`, `file`, in any case)
  is a URL, as it is; a rendered document follows a `file:` one as its
  options say ("A `file:` URL", below).
- **A path with a line** is a location: `path:line` or
  `path:line:column`, the path holding a `/` or a `.` and no `:`, the line
  (and the column, if given) whole numbers of at least 1. Its row is
  `line - 1` and its column `column - 1`, or 0.
- **Any other scheme** (a letter, then letters, digits, `+`, `-` or `.`,
  and a colon, as `Link.urlScheme?` reads one) is a reference in that
  scheme: `rdm:task/x` is `.reference "rdm" "task/x"`, which the scheme's
  resolver follows.
- **Anything else is a path**, at its first row and column.
- **A path's fragment and query are left out**: everything from its first
  `#` or `?` is dropped before its line is read, so `x.md:3#sec` is row 2
  of `x.md`. A URL and a reference keep theirs, for whatever follows them.
- **A path is absolute or resolved against the root**: an absolute one is
  used as it is, a relative one is joined to `root`, and with no root it is
  not linked.
- An empty destination, and one that starts with `#` (a heading in the
  same document), are not linked.

## A reference in text (`references`)

In rendered prose and inside code spans (never in fenced code), a *token*
is a run of characters that are not blanks and not one of `()[]<>"'` or a
backtick, with any trailing `.,;:!?` dropped. A token is a link when it is:

- a URL: it starts with `http://` or `https://` and has more after;
- a location: `path:line` or `path:line:column`, by the rule above, its
  path resolved against the root as above;
- a location followed by text: `path:line:text` or
  `path:line:column:text`, the longest prefix of the token cut at a colon
  that is a location by the rule above, when the rest after that colon is
  not empty and does not start with a whole number that runs to its end or
  to its next colon. The link is over the prefix alone. This is the shape
  of a grep or ripgrep `-n` line (`src/a.rs:12:fn main()`,
  `app.log:120:2026-11-29 ...`), which tool output in a conversation is
  full of. A rest that starts with a whole number reads as a column or a
  further number: `x/y:3:0` is a column that is not at least 1, and
  `a.rs:3:5:6` one number too many, and both stay unlinked. Text that only
  starts with a digit (`2026-11-29`, `3.14`, `0z`) is no column.

Each is answered as its byte range in the text and its target. A token is
gathered in time linear in its length, so a long line of output (base64,
minified JSON) costs no more than its length.

## A `file:` URL (`FileUrls`)

A link to a `file:` URL, inline, an autolink or an image's, is followed as
the render's options say (`Options.fileUrls`), the document keeping it for
its later appends:

- **As a URL** (`.url`, the default): handed to the system opener, as any
  web scheme's is. For a document the user keeps, such as a README.
- **As a location** (`.location`): the location of its path, opened in the
  editor and never handed to the system opener (`FileUrls.follow`). For text
  an agent wrote: the system opener can start a program or run a script a
  `file:` URL names, and a link's text hides its destination, so a
  prompt-injected agent's `[README.md](file:///tmp/x.command)` would run the
  script on a follow. A REPL renders its Markdown items so, an agent chat's
  among them (`repl`'s `Repl/Rendered.lean`).

A `file:` URL names a location (`fileLocation?`) when, after the scheme, in
any case, it has either no authority or an empty or `localhost` one
(`file:///a`, `file://localhost/a`, `file:/a`) and an absolute path; the
path is read as a path destination's is (`pathTarget`, its fragment and
query left out and its line read), percent-encoding not decoded. Any other
(another host, a relative path) is not linked when followed as a location:
its text stays, with no link.

## Where an addition goes

| Addition | Where |
|---|---|
| A scheme followed as a URL | `webSchemes` |
| Another kind of bare reference | `referenceOf?`, and a check |
| Another way to follow a `file:` URL | A constructor of `FileUrls`, its case of `FileUrls.follow`, and a check |

Pinned by `ModelTest.markdownTargetChecks`.
-/

namespace Editor.Markdown

/-- The schemes a destination is followed as a URL in, lower case. -/
def webSchemes : List String :=
  ["http", "https", "mailto", "ftp", "file"]

/-- `path` resolved against `root`: as it is when absolute, joined to
`root` when relative, and `none` when relative with no root. -/
def resolve (root : Option System.FilePath) (path : String) : Option System.FilePath :=
  if path.startsWith "/" then some path else root.map (· / path)

/-- The whole number `text` spells, when it is one of at least 1. -/
private def positive? (text : String) : Option Nat :=
  if !text.isEmpty && text.all Char.isDigit then
    match text.toNat? with
    | some number => if number ≥ 1 then some number else none
    | none => none
  else none

/-- The path, row and column of `text` when it is `path:line` or
`path:line:column` ("A destination", in the module docs), before the path
is resolved. -/
def lineOf? (text : String) : Option (String × Nat × Nat) :=
  let pathOk (path : String) : Bool := (path.any (· == '/') || path.any (· == '.'))
  match text.splitOn ":" with
  | [path, line] =>
    if pathOk path then (positive? line).map fun line => (path, line - 1, 0) else none
  | [path, line, column] =>
    if pathOk path then do
      let line ← positive? line
      let column ← positive? column
      return (path, line - 1, column - 1)
    else none
  | _ => none

/-- The location `text` names when it is `path:line` or
`path:line:column`, its path resolved against `root`. -/
def locationOf? (root : Option System.FilePath) (text : String) : Option LinkTarget := do
  let (path, row, column) ← lineOf? text
  let file ← resolve root path
  return .location file row column

/-- `text` with each backslash before an ASCII punctuation character made
that character ("A destination", in the module docs); any other backslash
is kept. -/
def unescape (text : String) : String :=
  let punctuation := "!\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~"
  let (chars, escaping) :=
    text.toList.foldl
      (fun (chars, escaping) c =>
        if escaping then
          if punctuation.any (· == c) then (chars.push c, false)
          else ((chars.push '\\').push c, false)
        else if c == '\\' then (chars, true) else (chars.push c, false))
      ((#[] : Array Char), false)
  String.ofList (if escaping then chars.push '\\' else chars).toList

/-- `destination` as written ("A destination", in the module docs): its
blanks at either end and one pair of enclosing angle brackets left out, and
its backslash escapes decoded. -/
def written (destination : String) : String :=
  let destination := destination.trimAscii.toString
  let bare :=
    if destination.length ≥ 2 && destination.startsWith "<" && destination.endsWith ">" then
      String.ofList (destination.toList.drop 1).dropLast
    else destination
  unescape bare

/-- The path of a path destination: everything from its first `#` or `?`
left out. -/
def pathPart (destination : String) : String :=
  String.ofList (destination.toList.takeWhile fun c => c != '#' && c != '?')

/-- The location the path destination `destination` names, its fragment
and query left out, resolved against `root`: at its line, if it has one,
or at its first row. -/
def pathTarget (root : Option System.FilePath) (destination : String) : Option LinkTarget :=
  let path := pathPart destination
  if path.isEmpty then none
  else
    match lineOf? path with
    | some _ => locationOf? root path
    | none => (resolve root path).map fun file => .location file 0 0

/-- What the destination `destination` of a link names ("A destination",
in the module docs), resolved against `root`; `none` when it is not
linked. -/
def targetOf (root : Option System.FilePath) (destination : String) : Option LinkTarget :=
  let destination := written destination
  if destination.isEmpty || destination.startsWith "#" then none
  else
    match Link.urlScheme? destination with
    | some scheme =>
      if webSchemes.contains scheme.toLower then some (.url destination)
      else
        match lineOf? (pathPart destination) with
        | some _ => pathTarget root destination
        | none => some (.reference scheme (destination.drop (scheme.length + 1)).toString)
    | none => pathTarget root destination

/-- How a rendered document follows a link to a `file:` URL ("A `file:`
URL", in the module docs). -/
inductive FileUrls where
  /-- As a URL, handed to the system opener as any web scheme's is: for a
  document the user keeps, the default. -/
  | url
  /-- As the location of its path, opened in the editor and never handed to
  the system opener: for text an agent wrote. -/
  | location
  deriving DecidableEq, Repr, Inhabited

/-- The location the `file:` URL `url` names ("A `file:` URL", in the
module docs); `none` for another host, a path that is not absolute, and a
URL in another scheme. -/
def fileLocation? (url : String) : Option LinkTarget := do
  let scheme ← Link.urlScheme? url
  guard (scheme.toLower == "file")
  let rest := (url.drop (scheme.length + 1)).toString
  let path ←
    if rest.startsWith "//" then
      let authority := (rest.drop 2).toString
      let host := String.ofList (authority.toList.takeWhile (· != '/'))
      if host.isEmpty || host.toLower == "localhost" then
        some (authority.drop host.length).toString
      else
        none
    else
      some rest
  guard (path.startsWith "/")
  pathTarget none path

/-- Whether `url` is in the `file` scheme, in any case. -/
def isFileUrl (url : String) : Bool :=
  url.toLower.startsWith "file:"

/-- `target` as a document that follows `file:` URLs as `fileUrls` says
follows it ("A `file:` URL", in the module docs); `none` when it is not
linked. -/
def FileUrls.follow (fileUrls : FileUrls) (target : LinkTarget) : Option LinkTarget :=
  match fileUrls, target with
  | .location, .url address => if isFileUrl address then fileLocation? address else some target
  | _, _ => some target

/-- Whether `c` ends a token ("A reference in text", in the module docs). -/
private def delimits (c : Char) : Bool :=
  c.isWhitespace || "()[]<>\"'`".any (· == c)

/-- What the token `token` names as a bare reference, resolved against
`root`: a URL or a location; `none` for any other token. -/
def referenceOf? (root : Option System.FilePath) (token : String) : Option LinkTarget :=
  let web :=
    ["http://", "https://"].any fun scheme =>
      token.startsWith scheme && token.length > scheme.length
  if web then some (.url token) else locationOf? root token

/-- The location a token `token` that is no reference names over a prefix
of it, `path:line:text` or `path:line:column:text` ("A reference in text",
in the module docs), resolved against `root`: the prefix's byte length and
its target, for the longest prefix cut at a colon that is a location whose
rest is not empty and does not start with a whole number up to its end or
its next colon. Only a prefix of two or three colon-separated parts can be
a location, so at most two are tried. -/
def prefixLocation? (root : Option System.FilePath) (token : String) : Option (Nat × LinkTarget) :=
  let parts := token.splitOn ":"
  let tryCut (count : Nat) : Option (Nat × LinkTarget) :=
    if parts.length ≤ count then none
    else
      let pathPart := ":".intercalate (parts.take count)
      let rest := ":".intercalate (parts.drop count)
      let next := (parts.drop count).headD ""
      if rest.isEmpty || (!next.isEmpty && next.all Char.isDigit) then none
      else (locationOf? root pathPart).map fun target => (pathPart.utf8ByteSize, target)
  (tryCut 3).orElse fun _ => tryCut 2

/-- The bare references of `text` ("A reference in text", in the module
docs), each as its byte range and its target, in order. A token is
gathered in reverse and turned round once when it ends, so each costs time
linear in its length. -/
def references (root : Option System.FilePath) (text : String) : Array (Nat × Nat × LinkTarget) :=
  let close (found : Array (Nat × Nat × LinkTarget)) (reversed : List Char) (stop : Nat) :
    Array (Nat × Nat × LinkTarget) :=
    let size := reversed.foldl (fun size c => size + c.utf8Size) 0
    let keptReversed := reversed.dropWhile fun c => ".,;:!?".any (· == c)
    let dropped := size - keptReversed.foldl (fun size c => size + c.utf8Size) 0
    let word := String.ofList keptReversed.reverse
    let start := stop - size
    if keptReversed.isEmpty then found
    else
      match referenceOf? root word with
      | some target => found.push (start, stop - dropped, target)
      | none =>
        match prefixLocation? root word with
        | some (length, target) => found.push (start, start + length, target)
        | none => found
  let (found, token, offset) :=
    text.toList.foldl
      (fun (found, token, offset) c =>
        if delimits c then (close found token offset, [], offset + c.utf8Size)
        else (found, c :: token, offset + c.utf8Size))
      (#[], [], 0)
  close found token offset

end Editor.Markdown
