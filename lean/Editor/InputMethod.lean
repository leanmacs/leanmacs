import Editor.Command
import Editor.InputMethod.Composing
import Editor.InputScheme
import Editor.State

/-!
# Input methods: the rules and the call

The core's stage for an input method the editor runs itself, in front of
the input scheme, as Emacs's command loop calls `input-method-function`
(`docs/design/keymaps-and-modes.md`, "Input methods"). The core knows no
table and no Quail rule: it decides which keys go to the buffer's method
(`routes?`), runs the command a package registers under
`InputMethod.keyCommand` for each, and carries out what the command
answers (`compose`) through the paths the editor already has
(`Editor/Loop.lean`, "Input methods"). The data the state holds of it is
in `Editor/InputMethod/Composing.lean`, below `Editor.State`.

## Which method a buffer has on

`active?` reads the buffer-local value `InputMethod.bufferLocal`: an
`Active` when one is on, and none when it was never set or was turned off
(`Value.null`). A toggle writes it (`BufferId.setValue`), and so does the
decision made when a buffer's major mode is entered, but only into a value
never set (`packages/input-methods`); a prompt's minibuffer buffer starts
with its asker's, copied as it is (`EditorState.openPrompt`). The routing
and the mode line's segment read it here.

## Which keys go to the method

`routes?` is pure. A key for the focused view goes to the method only when
all of these hold:

- the view's buffer has a method on (`active?`);
- the scheme reports that the view takes text, in its state before the
  key (`InputScheme.Report.takesText`);
- the scheme has nothing pending;
- a command is registered under `InputMethod.keyCommand` (`registered`,
  which the loop works out from its keys: the registry is not the state's);
- the key prints (`Key.printed?`), or the method is composing in the view,
  when every key goes to it.

So a key that prints nothing reaches the scheme as before while nothing is
composing, and without a package that registers the method's command
every key does.

## The call

`compose outcome` is the one state request a method's command makes
(`StateRequest.compose`): what it answers the key with
(`InputMethod.Outcome`). The loop carries it out once the command has run
to its end. An answer whose commit leaves the cursor inside it
(`Outcome.cursorBack`) has each cursor moved back by `backBytes`, the
bytes of that many of the commit's last characters.

## Where an addition goes

| Addition | Where |
|---|---|
| A new fact the state holds of a composition | `Composing`, `Editor/InputMethod/Composing.lean` |
| A new part of a method's answer | `Outcome`, `Editor/InputMethod/Composing.lean`, and its step in `Loop.composeKey` |
| A new rule over a composition, or a new call | Here |

Pinned by `ModelTest.inputMethodChecks`; what the loop does with a routed
key by `ModelTest.inputMethodLoopChecks`.
-/

namespace Editor

namespace InputMethod

/-- The input method `buffer` has on, if it has one: its buffer-local value
`bufferLocal`, read as an `Active`. None for a value never set, for one
turned off (`Value.null`) and for one that is no method. -/
def active? (buffer : Buffer) : Option Active :=
  (buffer.locals.find? (·.1 == bufferLocal)).bind fun (_, value) => Active.decode? value

/-- Whether `key`, pressed for `state`'s focused view, goes to the buffer's
input method ("Which keys go to the method", in the module docs):
`report` is what the scheme says of the view before the key, `pending` the
keys it has pending and `registered` whether a command is registered under
`keyCommand`. -/
def routes? (state : EditorState) (report : InputScheme.Report) (pending : List Key)
    (registered : Bool) (key : Key) : Bool :=
  let focused := state.frame.focused
  let on := (state.target? focused).any fun target => (active? target.buffer).isSome
  let composing := state.composing.any (·.view == focused)
  on && report.takesText && pending.isEmpty && registered && (key.printed?.isSome || composing)

/-- `state` with the method's composition dropped, if it was composing: its
pending keys are discarded with nothing of them committed, the preedit it
owned is cleared, and its guidance is cleared from the echo area. A state
composing nothing is as it was. -/
def dropped (state : EditorState) : EditorState :=
  if state.composing.isSome then
    { state with
      composing := none, preedit := none, echo := "" }
  else state

/-- The UTF-8 bytes of the last `back` characters of `text`, the whole of it
when `back` is past its length: how far the loop moves each cursor back
after a commit of `text` with `Outcome.cursorBack` `back`, since a
selection's ends are byte offsets. -/
def backBytes (text : String) (back : Nat) : Nat :=
  (String.ofList (text.toList.drop (text.length - min back text.length))).utf8ByteSize

/-- Records what the input method's command answers the key it was handed
with ("The call", in the module docs): the loop carries it out once the
command has run to its end. A later call replaces an earlier one. -/
def compose (outcome : Outcome) : EditorM Unit :=
  ExceptT.lift (Program.request (port := editorPort) (.state (.compose outcome)))

end InputMethod

end Editor
