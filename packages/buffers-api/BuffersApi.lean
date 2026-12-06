import Editor.Extension
import Editor.State

/-!
# The interface library `buffers-api`

The interface package `buffers-api` (`packages/buffers-api/`), staged in
the core's Lake package until features-as-packages phase 8, when its last
user in the core, the ex line, moved out, and moved here with a `git mv`
and a lakefile, no import line in it changed: the contract between the
buffer commands (`packages/buffers/Buffers.lean`), which implement it, and
what others ask of closing a buffer. It imports only the
core's API, and its test library (`BuffersApiTest`) only that, this
library and the core's test kit.

## Its extension points

- **`Closing`, a hook**: every value, in order, is run (`runClosing`) when
  a buffer is about to close, after the core's `Jumps.detach` and before any
  window is switched off it and it is removed. The working sets detach the
  ranges it holds and free the drifted quotes of a set's buffer here.
- **`Buffers`, a choice** under `implementationName`, `buffers`, read with
  `buffers?`: what the buffer commands do for others, `close` (every window
  that showed the buffer shows another, and it is removed). The latest value
  of the name wins. With none a caller says so.

## Which buffers count as open

- **An open buffer counts when it holds a file** (`counts`): its
  `Buffer.file` is `some`, a new file an open made included. Every other
  buffer does not: the scratch buffer, the buffer list, compilation and
  shell output, version control's views, and the minibuffer's, which
  `EditorState.openBuffers` already leaves out.
- **A buffer is the last** (`isLast`) when no other open buffer counts,
  whether or not it counts itself. So the scratch buffer with a file's
  buffer open is not the last, and the only file's buffer is the last
  however many special buffers are open.
- This is Doom Emacs's "real buffer" rule as it applies here: no command
  makes a buffer of the person's own with no file but the scratch. It is
  the set the quit rule guards (`packages/ex/Ex.lean`, "Quit": a buffer with
  no file never blocks it), and a special buffer can always be closed, or
  made again, so it never keeps the editor open. The ex line's `q`, `q!`
  and `wq` read it to decide whether closing a buffer quits the editor
  (`packages/ex/Ex.lean`, "Quit a buffer").

The rule is the interface's, a pure function over the state, so a package
that may import only interfaces reads it; the buffer commands' own rules
(`close-buffer`) do not use it.

## Its names

`switch-buffer`, `list-buffers` and `close-buffer` (`names`), which the ex
names `b`, `ls` and `bd` and the default config reach.

Pinned by `BuffersApiTest.buffersApiChecks`. Its test library publishes a fake (`BuffersApiTest.fake`, a close written
over the core's API) and the contract check every implementation runs
(`BuffersApiTest.contractChecks`).
-/

namespace BuffersApi

open Editor

/-- What is run when a buffer is about to close: a hook. -/
structure Closing where
  /-- The value's name. -/
  name : String
  /-- Run with the buffer, while it is still there. -/
  closing : BufferId → EditorM Unit
  deriving TypeName

/-- What the buffer commands do for others: a choice, under
`implementationName`. -/
structure Buffers where
  /-- The value's name. -/
  name : String
  /-- Closes the buffer, whatever it holds: every window that showed it
  shows another, and it is removed. -/
  close : BufferId → EditorM Unit
  deriving TypeName

/-- The name the buffer commands register their `Buffers` value under. -/
def implementationName : String :=
  "buffers"

/-- Runs every `Closing` value, in registration order, with `id`. -/
def runClosing (id : BufferId) : EditorM Unit := do
  for value in ← Extension.values Closing do
    value.closing id

/-- The `Buffers` value of the implementation's name, the latest registered;
`none` when there is none. -/
def buffers? : EditorM (Option Buffers) :=
  Extension.named Buffers (·.name) implementationName

/-- What a caller named `name` says when there is no `Buffers` value. -/
def noImplementation (name : String) : String :=
  s!"{name}: no buffers implementation"

/-- Whether the buffer `id` counts as open ("Which buffers count as open",
in the module docs): it is one of `state`'s open buffers
(`EditorState.openBuffers`) and holds a file. -/
def counts (state : EditorState) (id : BufferId) : Bool :=
  state.openBuffers.contains id && (state.buffer? id).any (·.file.isSome)

/-- Whether the buffer `id` is the last of `state`'s open buffers ("Which
buffers count as open", in the module docs): no open buffer other than it
counts (`counts`). -/
def isLast (state : EditorState) (id : BufferId) : Bool :=
  state.openBuffers.all fun other => other == id || !counts state other

/-- The name of the command that shows another buffer in a window. -/
def switchName : String :=
  "switch-buffer"

/-- The name of the command that lists the open buffers. -/
def listName : String :=
  "list-buffers"

/-- The name of the command that closes a buffer. -/
def closeName : String :=
  "close-buffer"

/-- Every command name this interface declares, in the order the buffer
commands register them. -/
def names : Array String :=
  #[switchName, listName, closeName]

end BuffersApi
