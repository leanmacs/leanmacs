import Editor.Api

/-!
# The quit rule

What asks the editor to quit, and the name the quit command is registered
under. Both are the core's, because the loop runs both whether or not any
package registers a command (`Editor/Loop.lean`, "Quit"):

- **A window's close request runs the rule itself** (`closeRequested`): it
  asks the editor to quit (`quit`, `Editor/Api.lean`) and says a refusal in
  the echo area (`notQuitting`). So a host that registers no command still
  closes, and config's `quit` does not replace the close button's rule.
- **The system's quit runs the command named `quit`** (`name`), so config's
  command of that name runs in its place. The frame commands bind
  Command-Q to that name, and `window-quit` runs it on the last window.
  Each calls it with no arguments.
- **The quit command reads its call** (`command`): with `true` first it
  asks the editor to quit discarding (`forceQuit`, `Editor/Api.lean`);
  with anything else it runs the rule (`closeRequested`). So nothing that does not pass `true` can force a
  quit, and the ex package and the test kit's `quitPackage` share the one
  rule.

The command registered under the name is a package's: the ex line's
(`packages/ex/Ex.lean`, "Quit"), whose `quit` is `command`. Its ex names
`q` and `q!` run its own `quit-buffer` instead, which closes the window's
buffer and runs this rule (or `forceQuit`, for `q!`) only when that buffer
is the last open one (`packages/ex/Ex.lean`, "Quit a buffer"). A set with no such package has no
command `quit`: the system's quit then says so, and the close button still
quits. This is a
name the core itself must offer every implementation
(`docs/design/extension-points.md`, "Reaches by name"), as the clipboard
names are (`Editor/Clipboard.lean`).

Pinned by `ModelTest.quitChecks`, and by the loop's checks of a close
request and of the system's quit (`ModelTest.dispatchQuitChecks`,
`ModelTest.systemQuitChecks`, `ModelTest/Editor/Loop.lean`).
-/

namespace Editor.Quit

/-- The name the quit command is registered under. -/
def name : String :=
  "quit"

/-- What the echo area says when a quit was refused: the command's name,
then why. -/
def notQuitting : QuitRefusal → String
  | .unsaved buffer => s!"{name}: {buffer} has unsaved changes"

/-- The quit rule, as the quit command and a window's close request run it:
asks the editor to quit (`quit`, `Editor/Api.lean`), and says a refusal in
the echo area (`notQuitting`). The loop runs it for a close request
(`Editor/Loop.lean`, "Quit"). -/
def closeRequested : EditorM Unit := do
  if let .error refusal← quit then
    message (notQuitting refusal)

/-- The quit command as it is called: with `true` first it asks the editor
to quit discarding (`forceQuit`, `Editor/Api.lean`); with anything else, no arguments among them, it runs the rule a
close request runs (`closeRequested`). -/
def command (call : Call) : EditorM Unit :=
  match call.arguments with
  | .bool true :: _ => forceQuit
  | _ => closeRequested

end Editor.Quit
