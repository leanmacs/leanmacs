import Editor.Api
import Editor.Jumps
import Editor.Mode
import Editor.SyntaxTree
import Repl
import Repl.Route
import Repl.Source
import ReplApi.Backend

/-!
# Send to the REPL

The commands that send a source buffer's text to a REPL, as Emacs's
send-region commands do for an inferior process (docs/design/repl.md, "Send
to the REPL"). They live here, not in a backend: each takes its text, finds
the REPL that serves the buffer by the backends' data (`Repl/Route.lean`),
and hands the text to its session as an input, shown in the transcript as
if typed.

## The commands

- `repl-send-region` (localleader `r` of the mode `repl-source`, ex): the
  primary view's selection, when it is a region (`Source.isRegion`): what
  each range covers (`TextId.extents`), in order, a line break between two
  (a block's rows). Otherwise `repl-send-region: no region`.
- `repl-send-line` (localleader `l`, ex): the head's row, from its start to
  its content's end.
- `repl-send-declaration` (localleader `d`, ex): the top-level declaration
  at the primary range's head (`Declaration.send`, over `Declaration.at`), from the syntax tree's text objects query:
  the outermost `declaration.outer` capture that holds the head's byte
  (`Declaration.choose`). Every refusal of the syntax tree port is none, and
  with none it says `repl-send-declaration: no declaration at point`.

Each trims its text, and a blank one is refused
`<command>: nothing to send`, routing nothing.

## The route

The sending command reads the source (`sourceOf`): the buffer's language
(`Buffer.language`, else `languageOf` of its file), its file's directory and
the config directory (`EditorState.packageSet.config`, none when empty). It
finds the candidates (`Route.candidates`) among the registered backends and
the context each would start a session in from the buffer, with
`contextFor`, as `repl` does, or its refusal; and asks `Route.plan`:

- `.chosen` is settled at once with its backend;
- `.unserved` says `<command>: no REPL serves <buffer>`, and nothing changes;
- `.search` starts the job `repl-route` (`routeWork`), which runs
  `Process.firstStamped` over each row's paths in order and finishes with
  `routed`: the send settled with the first row a marker is found for, or
  as served by none when none is. A start of the job that is refused
  settles the send as refused.

## Send order

A send that is chosen or searched for takes a ticket (`ticket`), in the
order the commands ran, kept in the unscoped store `repl-send-order`
(`orderStore`, a `Route.Order`). It is settled under that ticket with where
it came to (`settle`), and only the run of settled sends at the front is
finished (`finish`), oldest first: a delivery (`deliver`), `<command>: no
REPL serves <buffer>`, or `<command>: <refusal>`. So two sends reach a
REPL in the order they were sent, though the second's search job finishes
first: jobs run in parallel (docs/design/concurrency.md). A send waits for
every earlier one, to whichever REPL. A search job that never posts (one
whose owner, `repl`, is unloaded, or cancelled as the host ends) holds the
sends after it.

## The delivery (`deliver`)

- **A live session**: the latest REPL (its highest number) of the backend
  and the context whose session has not ended, a starting one included,
  takes the text as `Record.deliver` says: queued on a starting record,
  sent once its session starts; otherwise a send of the text, queued
  mid-turn. The text is recorded in the backend's history, as a typed
  input is, the walk dropped, the record written again, and the input to
  order now ordered (`dispatch`). No landing is made: no REPL view sent it.
- **None**: a REPL is opened with no prompt (`openNew`), the text its first
  input, sent once its session starts; the text is recorded in the history
  and the echo area says `<command>: started <buffer>`.
- **Shown** either way, by the display rules for the sending command,
  without taking the focus (`focus := false`): a window already showing
  the buffer is reused and keeps its cursor, and a new one has its cursor
  at the region's start, so it follows the output.

## The keys

The minor mode `repl-source` binds the three under the localleader: `r`,
`l` and `d`. The hook `repl-source` at `files-api`'s `FilesApi.Opened`
(`opened`) adds it to a buffer whose file's language is served by a
registered backend (`Registration.serves`, of that `language`): data, so
the hook names no language. A file opened before such a backend is
registered gets no keys; the commands still run by name.

Pinned by `ReplTest.sendModeChecks`, `ReplTest.routeChecks` (the order) and
`ReplTest.Linked.sendChecks`.
-/

namespace Repl.Send

open Editor
open ReplApi

/-- The command that sends the region. -/
def regionName : String :=
  "repl-send-region"

/-- The command that sends the head's line. -/
def lineName : String :=
  "repl-send-line"

/-- The command that sends the declaration at point. -/
def declarationName : String :=
  "repl-send-declaration"

/-- The job that searches for a marker. -/
def routeJob : String :=
  "repl-route"

/-- The minor mode of a source buffer a backend serves. -/
def modeName : String :=
  "repl-source"

/-- The live REPL of `backend` in `context`: the latest whose session has
not ended (the module docs). -/
def live? (backend : String) (context : Context) : EditorM (Option Record) := do
  return (← records).foldl
      (fun latest record =>
        if
            record.backend == backend && record.context == context &&
              !(record.phase matches .ended _) &&
              latest.all (·.number < record.number) then
          some record
        else latest)
      none

/-- Records `text` in the history of `backend`, as a typed input is. -/
def remember (backend text : String) : EditorM Unit := do
  Workspace.setUnscoped History.historyStore
      (History.recorded ((← editorState).workspaces.getUnscoped History.historyStore) backend text)

/-- Shows the REPL buffer `id` for `sender`, acting on `view`, without taking
the focus: a window already showing it keeps its cursor, and a new one has
it at the region's start. -/
def reveal (id : BufferId) (view : ViewId) (sender : String) : EditorM Unit := do
  let shown := (← editorState).windows.any (·.buffer == id)
  let .ok placed ← id.display view sender (focus := false) | return
  if shown then
    return
  let .ok text ← id.text | return
  Jumps.placeCursor placed (← id.generatedEnd text)

/-- Hands `text` to the REPL of `backend` in `context`, sent by `sender` from
`view` (the module docs). -/
def deliver (sender : String) (view : ViewId) (backend : Backend) (context : Context)
    (text : String) : EditorM Unit := do
  match ← live? backend.name context with
  | some record =>
    match record.deliver text with
    | .error refused =>
      message s!"{sender}: {refused.words}"
    | .ok (sent, now) =>
      remember record.backend text
      dropWalk record.number
      redraw sent
      if let some ordered := now then
        dispatch sent ordered
      reveal ⟨record.buffer⟩ view sender
  | none =>
    match ← openNew backend context (input := some text) with
    | .error refusal =>
      message s!"{sender}: {refusal.describe}"
    | .ok id =>
      remember backend.name text
      reveal id view sender
      let name := ((← editorState).buffer? id).map (·.name)
      message s!"{sender}: started {name.getD "a REPL"}"

/-- Hands `text` to the backend named `name` in `context` (`deliver`), or says
there is none of that name. -/
def deliverNamed (sender : String) (view : ViewId) (name : String) (context : Context)
    (text : String) : EditorM Unit := do
  match ← Backend.named name with
  | some backend =>
    deliver sender view backend context text
  | none =>
    message s!"{sender}: no backend named {name}"

/-- What a send whose route is known does: a delivery to the backend it came
to, or, with none, that no REPL serves the buffer, or the refusal of its
search's job. -/
def finish (job : Route.Job) : Route.Delivery → EditorM Unit
  | .to name context => deliverNamed job.sender ⟨job.view⟩ name context job.text
  | .unserved => message s!"{job.sender}: no REPL serves {job.buffer}"
  | .refused words => message s!"{job.sender}: {words}"

/-- A send's job and where it came to, as arguments. -/
def settledArguments (settled : Route.Job × Route.Delivery) : List Argument :=
  settled.1.toArguments ++ settled.2.toArguments

/-- A send's job and where it came to, off the front of `arguments`. -/
def settledTake? (arguments : List Argument) :
    Option ((Route.Job × Route.Delivery) × List Argument) := do
  let (job, rest) ← Route.Job.take? arguments
  let (delivery, rest) ← Route.Delivery.take? rest
  return ((job, delivery), rest)

/-- The sends waiting to be delivered, in the order they were sent
(`Route.Order`), in the unscoped store `repl-send-order`, not kept across a
restart. -/
def orderStore : Store (Route.Order (Route.Job × Route.Delivery)) :=
  { name := "repl-send-order", version := 1, initial := {}
    encode := fun order => .list ((order.toArguments settledArguments).map argumentValue)
    decode := fun
      | .list values => do
        ReplApi.Arguments.whole (Route.Order.take? settledTake?) (← values.mapM valueArgument?)
      | _ => none }

/-- A ticket for the next send (`Route.Order.take`). -/
def ticket : EditorM Nat := do
  let (taken, order) := ((← editorState).workspaces.getUnscoped orderStore).take
  Workspace.setUnscoped orderStore order
  return taken

/-- Settles `job`'s ticket with `delivery`, and finishes every send it
releases, in the order they were sent (`Route.Order.settle`). -/
def settle (job : Route.Job) (delivery : Route.Delivery) : EditorM Unit := do
  let (released, order) :=
    ((← editorState).workspaces.getUnscoped orderStore).settle job.ticket (job, delivery)
  Workspace.setUnscoped orderStore order
  for (held, came) in released do
    finish held came

/-- What the job `repl-route` finishes with: the send settled with the
backend it found, or, with none, as served by none. -/
def routed (job : Route.Job) : Option (String × Context) → EditorM Unit
  | some (name, context) => settle job (.to name context)
  | none => settle job .unserved

/-- The job `repl-route` (the module docs): the first row a marker is found
for, in order. -/
def routeWork (arguments : List Argument) : Work := fun _ => do
  let some job := Route.Job.ofArguments? arguments
    | throw s!"{routeJob}: its arguments are not a route"
  for row in job.rows do
    if (← Process.firstStamped (row.paths.map System.FilePath.mk)).isSome then
      return routed job (some (row.name, row.context))
  return routed job none

/-- The source buffer of `call`, as the route reads it (the module docs), its
contexts not yet found. -/
def sourceOf (call : Call) : EditorM Route.Source := do
  let state ← editorState
  let file := (state.buffer? call.target.window.buffer).bind (·.file)
  let path := file.map (·.path)
  let language ←
    match (state.buffer? call.target.window.buffer).bind (·.language), path with
    | some language, _ =>
      pure (some language)
    | none, some path =>
      languageOf path
    | none, none =>
      pure none
  let directory := (path.bind (·.parent)).map (·.toString)
  let config := state.packageSet.config
  return { language, directory, config := if config.isEmpty then none else some config }

/-- Sends `text` from `call`'s buffer to the REPL that serves it, under the
command `sender` (the module docs). -/
def route (sender : String) (call : Call) (text : String) : EditorM Unit := do
  let text := text.trimAscii.toString
  if text.isEmpty then
    message s!"{sender}: nothing to send"
    return
  let backends ← Backend.registered
  let registrations := backends.map (·.toRegistration)
  let source ← sourceOf call
  let mut contexts := #[]
  for candidate in Route.candidates registrations source do
    if let some backend := backends.find? (·.name == candidate.name) then
      let found ← contextFor backend call.target.window.buffer
      contexts := contexts.push (candidate.name, found.map (·.1))
  let view := call.target.window.id
  let buffer := call.target.buffer.name
  match Route.plan registrations { source with contexts } with
  | .chosen name context =>
    let job : Route.Job :=
      { sender, view := view.index, buffer, text, ticket := ← ticket, rows := #[] }
    settle job (.to name context)
  | .unserved =>
    message s!"{sender}: no REPL serves {buffer}"
  | .search rows =>
    let job : Route.Job := { sender, view := view.index, buffer, text, ticket := ← ticket, rows }
    if let .error refusal← startJob routeJob job.toArguments then
      settle job (.refused refusal.describe)

/-- The primary range of `call`'s view's selection, and the selection. -/
def primary (call : Call) : EditorM (Option (Selection × SelectionRange)) := do
  let .ok selection ← call.target.window.id.selection | return none
  return (selection.ranges[selection.primary]?).map (selection, ·)

/-- `repl-send-region` (the module docs). -/
def regionCommand (call : Call) : EditorM Unit := do
  let some (selection, _) ← primary call | message s!"{regionName}: no region"
  unless Source.isRegion selection do
    message s!"{regionName}: no region"
    return
  let text := call.target.buffer.text
  let mut parts := #[]
  for extent in ← text.extents selection do
    parts := parts.push (← text.slice extent.start extent.stop)
  route regionName call ("\n".intercalate parts.toList)

/-- `repl-send-line` (the module docs). -/
def lineCommand (call : Call) : EditorM Unit := do
  let some (_, range) ← primary call | message s!"{lineName}: no cursor"
  let text := call.target.buffer.text
  let start ← text.motion .lineStart range.head
  let stop ← text.motion .lineEnd range.head
  route lineName call (← text.slice start stop)

/-- The declaration at `head` in `text` (the module docs), or none. -/
def Declaration.at (text : TextId) (head : Nat) : EditorM (Option String) :=
  text.withSnapshot fun snapshot => do
    let length ← text.byteLength
    let past ←
      if head < length then
        text.motion .nextCell head
      else
        pure head
    let .ok kept ←
      (SyntaxTree.lift (SyntaxTree.capturesOf snapshot .textObjects head past) :
          EditorM _) | return none
    let rows :=
      kept.captures.filterMap fun capture =>
        (kept.names[capture.capture]?).map fun name =>
          { name, start := capture.start, stop := capture.stop : Repl.Declaration.Row }
    let some (start, stop) := Repl.Declaration.choose rows head | return none
    return some (← text.slice start stop)

/-- What `repl-send-declaration` does with `selection` over `text` (the
module docs): the declaration at its primary range's head, handed to
`send`; with no selection or no declaration there, it says there is none
and hands on nothing. -/
def Declaration.send (text : TextId) (selection : Option Selection) (send : String → EditorM Unit) :
    EditorM Unit := do
  let some range := selection.bind fun held => held.ranges[held.primary]?
    | message s!"{declarationName}: no declaration at point"
  match ← Declaration.at text range.head with
  | some found =>
    send found
  | none =>
    message s!"{declarationName}: no declaration at point"

/-- `repl-send-declaration` (the module docs): `Declaration.send` over the
view's selection, handing the declaration to `route`. -/
def declarationCommand (call : Call) : EditorM Unit := do
  let selection := (← call.target.window.id.selection).toOption
  Declaration.send call.target.buffer.text selection (route declarationName call)

/-- What a file's open does: a buffer whose file's language a registered
backend serves gets the minor mode `repl-source` (the module docs). -/
def opened (id : BufferId) (path : System.FilePath) : EditorM Unit := do
  let some language ← languageOf path | return
  if
      (← Backend.registered).any fun backend =>
        backend.serves.isSome && backend.language == language then
    discard <| id.addMinorMode modeName

/-- The minor mode `repl-source` (the module docs): the localleader's `r`,
`l` and `d` send the region, the line and the declaration at point. -/
def mode : Editor.Mode :=
  { name := modeName
    locals := [("r", regionName), ("l", lineName), ("d", declarationName)]
    localDescs :=
      [("r", "send the region to the REPL"), ("l", "send the line to the REPL"),
        ("d", "send the declaration to the REPL")] }

end Repl.Send
