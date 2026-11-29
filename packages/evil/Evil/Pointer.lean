import Evil

/-!
# Evil: a click

What a press of the pointer's primary button does under the Vim scheme, as
evil's command `pointer-set-cursor`, the one the scheme's default tables
bind `<PrimaryPress>` to in each state (`Evil/Vim/Default.lean`), as Emacs
binds `down-mouse-1` to `mouse-set-point`. The loop steps the press as that
key for the window under the pointer, and calls the command with that
window as its target and the position under the pointer
(`Call.pressedAt`, `Editor/Loop.lean`, "A pointer press"); it focuses
nothing and moves no cursor itself.

The command focuses the call's window and rests its cursor at the
position by the rule its report says (`Evil.settle`), as any command that
places a cursor does. It reads only its report, never a state's name, so
what a click does in each Vim state follows from the binding there:

- **Normal state**: the cursor rests off the line break, so a click past a
  line's end lands on its last character, and one on an empty line at its
  start.
- **Insert state**: the selection is exclusive, so a click past a line's
  end stays after its last character, and the view stays in insert state.
  The binding restarts the last change as `i` (`Command.restarts`), as
  insert state's arrow keys do: text typed after the click is what `.`
  replays.
- **The visual states**: the binding enters normal state, so the report is
  normal's, and the selection collapses to one cell at the click.
- **A state that inserts text** binds it as insert state does: no state
  is entered.

The click is no jump: it records nothing in the jump list. It keeps no
wanted column: a vertical move after it starts from the clicked column. It
changes no text, so it is never the last change. A click on a fold's
placeholder lands on the fold's start, which is where the display answers
the placeholder is (`Display.positionAt`), and leaves the fold folded.

Run with no press, by name, from a key string or from the command prompt,
it gives up (`noPress`), and nothing changes.

Pinned by `EvilTest.evilPointerChecks`, on the models, and its bindings by
`EvilTest.vimDefaultChecks`.
-/

namespace Editor.Evil

/-- The name evil's command for a click is registered under
(`Evil/Compiled.lean`), the one the Vim scheme's default tables bind
`<PrimaryPress>` to. -/
def pointerSetCursorName : String :=
  "pointer-set-cursor"

/-- What `pointer-set-cursor` gives up with when it is called with no
position under the pointer: run by its name, not by a press. -/
def noPress : String :=
  "no pointer press to place the cursor at"

/-- `pointer-set-cursor` (the module docs): focuses the call's window and
rests its cursor at the position under the pointer by the rule of the
call's report (`settle`), clearing its wanted column; it records no jump
and changes no text. It gives up (`noPress`) when the call carries no
position. -/
def pointerSetCursor (call : Call) : EditorM Unit := do
  let some position := call.pressedAt | giveUp noPress
  orGiveUp (← call.target.window.id.focus)
  settle call position
  discard <| call.target.window.id.setWanted none

end Editor.Evil
