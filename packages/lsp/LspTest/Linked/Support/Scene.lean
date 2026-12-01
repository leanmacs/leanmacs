import Editor.Test.Linked.Host
import LspTest.Linked.Support.Stage

/-!
# Linked tests' support: what the scene prints

What the stepped checks of the diagnostics shown
(`LspTest/Linked/Lsp/Diagnostics.lean`) and of the hover
(`LspTest/Linked/Lsp/Hover.lean`), and the hover's check on the real
`lake serve` (`LspTest/Linked/Lsp/Real/LakeServe.lean`), read of the scene
the headless host prints, on the stage of
`LspTest/Linked/Support/Stage.lean`:

- `lineOf`: the line of the scene that starts with a head, such as
  `decorations 2: `, or `(no <head>line)`;
- `focusedLines`: view 0's decorations line, its marks line and its status
  line;
- `viewLines`: the scene's view lines, `view <id> <x>,<y> <w>x<h>: <quoted
  text>, …`, one a view, the float among them while it is open;
- `floatId`: the float's view's id, read from the second view line;
- `floatProbe`: the echo area's text after the stage's `test-float-probe`,
  whether `*lsp-float*` is there, the focused buffer's minor modes and
  whether a float is kept.
-/

namespace LspTest.Linked

open Editor
open Editor.Test
open Editor.Test.Linked

/-- The line of `lines` that starts with `head`, if there is one. -/
def lineOf (lines : Array String) (head : String) : String :=
  (lines.find? (·.startsWith head)).getD s!"(no {head}line)"

/-- What the scene prints of view 0: its decorations line, its marks line and
its status line, each `(no …)` when it has none. -/
def focusedLines (session : Session) : IO (String × String × String) := do
  let lines ← session.sceneLines
  return (lineOf lines "decorations 0: ", lineOf lines "marks 0: ", lineOf lines "status 0 ")

/-- The view lines of the scene. -/
def viewLines (session : Session) : IO (Array String) := do
  return (← session.sceneLines).filter (·.startsWith "view ")

/-- The id of the float's view, read from the second view line, `view <id>
…`, or `?` with none. -/
def floatId (views : Array String) : String :=
  match views[1]? with
  | some line => ((line.drop 5).takeWhile (· != ' ')).toString
  | none => "?"

/-- The echo area's text after `test-float-probe`. -/
def floatProbe (session : Session) : IO String := do
  session.ask [.run floatProbeName]
  session.echo

end LspTest.Linked
