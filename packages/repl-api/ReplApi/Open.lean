import Editor.Api
import Editor.Command.Call
import Editor.Store
import ReplApi.Arguments

/-!
# The open request, and the names of the REPL's commands

How another package asks the REPL for a buffer (docs/design/repl.md, "The
open request"): an open request (`Open`), the backend to start, the context
its session starts in, the earlier session to resume, if any, the opener's
opaque tag, handed to the backend's start unchanged (`Start.tag`), the
buffer's name, if it gives one, a first input, if it gives one, whether the
buffer is shown (`visit`), and the command whose display rules show it
(`opener`); and `ReplApi.open`, which runs the REPL's `repl-open` by name
(`openName`) with the request as its arguments, as `AgentsApi.start` runs
`agent-start`, and answers with data: the buffer the REPL made, or why it
made none (`OpenRefusal`). A backend package cannot import the REPL, an
implementation package, so it asks through this.

The REPL registers `repl-open`. It reads a request back with
`Open.ofArguments?`, and anything else is no request. It always makes a new
buffer and starts a new session in it; a buffer of the context's workspace
when the context is a workspace or a directory, the workspace at that root
(`workspaceAt`), refused when the context is a workspace and none is at its
root; it puts the first input in the new buffer's send queue, sent once the
session has started, never before and once; and it shows the buffer where
the display rules say for `opener` when `visit`, the cursor at the input
region's start, and otherwise makes it and shows nothing.

**The answer.** A command answers its runner only whether it ran
(`runCommand`), so `repl-open` hands its answer back through repl-api's
unscoped store `repl-api-open-answer` (`answerStore`): it ends every run
with `answerOpen`, the buffer it made or its refusal, which also says a
refusal in the echo area with `OpenRefusal.describe`, so the words are one
function's. `ReplApi.open` empties the store, runs `repl-open`, and reads
the answer back within the same command, emptying the store again; with no
REPL registered it answers `noRepl`, and a `repl-open` that answered
nothing `unanswered`. The open contract holds the REPL and the open fake to
answering alike.

A request's arguments are its kind's word, `open`, then its fields, as
`ReplApi/Arguments.lean` lays out a value: its backend, its context, its
resume, tag, name and input, each an optional, then `visit` and the opener.
They are read wholly. They are never persisted: `open` writes them and
`repl-open` reads them within one command.

The names of the REPL's commands another package runs (`sendName` and the
others below, all of them listed by `runNames`) are this package's, so a
backend's minor mode can run them as aliases with no import of the REPL.
`repl-send` takes a text: with a non-blank one it sends that text, queued
mid-turn as any send, and leaves the input region alone; with none it sends
the region.

Pinned by `ReplApiTest.openChecks` (the codecs, the words, and the answer
with no REPL); the open contract
(`ReplApiTest/Linked/OpenContract.lean`) holds the REPL and the open fake
(`ReplApiTest/OpenFake.lean`) to the same properties.
-/

namespace ReplApi

open Editor

/-- The command an open request runs, which the REPL registers. -/
def openName : String :=
  "repl-open"

/-- The REPL's command that sends a text, or the input region. -/
def sendName : String :=
  "repl-send"

/-- The REPL buffer's `activate`: send in the input area, go to it
elsewhere. -/
def activateName : String :=
  "repl-activate"

/-- The REPL's command that interrupts the turn in flight. -/
def interruptName : String :=
  "repl-interrupt"

/-- The REPL's command that walks the history back. -/
def previousInputName : String :=
  "repl-previous-input"

/-- The REPL's command that walks the history forward. -/
def nextInputName : String :=
  "repl-next-input"

/-- The REPL's command that moves to the next turn. -/
def nextTurnName : String :=
  "repl-next-turn"

/-- The REPL's command that moves to the previous turn. -/
def previousTurnName : String :=
  "repl-previous-turn"

/-- The names of the REPL's commands another package runs (the module
docs), each of which the REPL registers. -/
def runNames : List String :=
  [sendName, activateName, interruptName, previousInputName, nextInputName, nextTurnName,
    previousTurnName]

/-- A request for a REPL buffer (the module docs). -/
structure Open where
  /-- The name of the backend to start, as registered at `ReplApi.Backend`. -/
  backend : String
  /-- What its session is started in. -/
  context : Context
  /-- The id of an earlier session of the backend to resume; none for a
  fresh one. -/
  resume : Option String := none
  /-- The opener's opaque tag, handed to the backend's start unchanged
  (`Start.tag`). -/
  tag : Option String := none
  /-- The buffer's name, made free; none for the REPL's own. -/
  name : Option String := none
  /-- The first input, sent once the session has started. -/
  input : Option String := none
  /-- Whether the buffer is shown; with false it is made and nothing is
  shown. -/
  visit : Bool := true
  /-- The command whose display rules show the buffer. -/
  opener : String := openName
  deriving DecidableEq, Repr, Inhabited

/-- An open request as command arguments: its kind's word, `open`, then its
fields (the module docs). -/
def Open.toArguments (request : Open) : List Argument :=
  [.str "open", .str request.backend] ++ request.context.toArguments ++
    Arguments.optionalString request.resume ++
    Arguments.optionalString request.tag ++
    Arguments.optionalString request.name ++
    Arguments.optionalString request.input ++
    [.bool request.visit, .str request.opener]

/-- An open request off the front of `arguments` (`Open.toArguments`), and
the rest. -/
def Open.take? : List Argument → Option (Open × List Argument)
  | .str "open" :: .str backend :: rest => do
    let (context, rest) ← Context.take? rest
    let (resume, rest) ← Arguments.optionalString? rest
    let (tag, rest) ← Arguments.optionalString? rest
    let (name, rest) ← Arguments.optionalString? rest
    let (input, rest) ← Arguments.optionalString? rest
    let .bool visit :: .str opener :: rest := rest | none
    some ({ backend, context, resume, tag, name, input, visit, opener }, rest)
  | _ => none

/-- The open request `arguments` are, wholly (`Open.toArguments`): none for
any other list. -/
def Open.ofArguments? (arguments : List Argument) : Option Open :=
  Arguments.whole Open.take? arguments

/-- Why an open request opens nothing. -/
inductive OpenRefusal where
  /-- Its arguments are no open request. -/
  | notARequest
  /-- No backend is registered under `name`. -/
  | noBackend (name : String)
  /-- The context is a workspace and no workspace is at `root`. -/
  | noWorkspaceAt (root : String)
  /-- The REPL could not make the buffer. -/
  | notMade
  /-- No REPL is registered: no command `repl-open` ran. -/
  | noRepl
  /-- `repl-open` ran and answered nothing. -/
  | unanswered
  deriving DecidableEq, Repr, Inhabited

/-- What is said of a refusal, under `repl-open`. -/
def OpenRefusal.describe : OpenRefusal → String
  | .notARequest => s!"{openName}: give an open request"
  | .noBackend name => s!"{openName}: no backend named {name}"
  | .noWorkspaceAt root => s!"{openName}: no workspace at {root}"
  | .notMade => s!"{openName}: the REPL buffer could not be made"
  | .noRepl => s!"{openName}: no such command"
  | .unanswered => s!"{openName}: gave no answer"

/-- A refusal as a plain tree. -/
def OpenRefusal.encode : OpenRefusal → Value
  | .notARequest => .list [.str "not-a-request"]
  | .noBackend name => .list [.str "no-backend", .str name]
  | .noWorkspaceAt root => .list [.str "no-workspace-at", .str root]
  | .notMade => .list [.str "not-made"]
  | .noRepl => .list [.str "no-repl"]
  | .unanswered => .list [.str "unanswered"]

/-- The refusal a plain tree is (`OpenRefusal.encode`), if any. -/
def OpenRefusal.decode? : Value → Option OpenRefusal
  | .list [.str "not-a-request"] => some .notARequest
  | .list [.str "no-backend", .str name] => some (.noBackend name)
  | .list [.str "no-workspace-at", .str root] => some (.noWorkspaceAt root)
  | .list [.str "not-made"] => some .notMade
  | .list [.str "no-repl"] => some .noRepl
  | .list [.str "unanswered"] => some .unanswered
  | _ => none

/-- What an open request answers: the number of the buffer the REPL made,
or why it made none. -/
abbrev OpenAnswer :=
  Except OpenRefusal Nat

/-- An answer as a plain tree: `.null` for none yet. -/
def OpenAnswer.encode : Option OpenAnswer → Value
  | none => .null
  | some (.ok buffer) => .list [.str "made", .nat buffer]
  | some (.error refusal) => .list [.str "refused", refusal.encode]

/-- The answer a plain tree is (`OpenAnswer.encode`); none for none yet. -/
def OpenAnswer.decode? : Value → Option (Option OpenAnswer)
  | .null => some none
  | .list [.str "made", .nat buffer] => some (some (.ok buffer))
  | .list [.str "refused", refusal] => (OpenRefusal.decode? refusal).map (some ∘ .error)
  | _ => none

/-- The cell `repl-open` hands its answer back in (the module docs, "The
answer"): none outside a run of `ReplApi.open`. -/
def answerStore : Store (Option OpenAnswer) :=
  { name := "repl-api-open-answer", version := 1, initial := none
    encode := OpenAnswer.encode, decode := OpenAnswer.decode? }

/-- Ends a run of `repl-open` with its answer (the module docs, "The
answer"): the buffer it made, or its refusal, which is also said in the
echo area. Every implementation of `repl-open` answers each run with it. -/
def answerOpen (answer : Except OpenRefusal BufferId) : EditorM Unit := do
  if let .error refusal := answer then
    message refusal.describe
  Workspace.setUnscoped answerStore (some (answer.map (·.index)))

/-- The first workspace whose root is `root`, if any. -/
def workspaceAt (root : String) : EditorM (Option Workspace) := do
  let all : Array Workspace := (← editorState).workspaces.workspaces.map Prod.fst
  return all.find? fun workspace =>
      (workspace.location.root?.map System.FilePath.toString) == some root

/-- The workspace a buffer opened in `context` is in (the module docs):
none in the editor; the workspace at a directory's path, if any; the
workspace at a workspace's root, refused when none is. -/
def openingWorkspace : Context → EditorM (Except OpenRefusal (Option Workspace))
  | .editor => return .ok none
  | .directory path => return .ok (← workspaceAt path)
  | .workspace root => do
    match ← workspaceAt root with
    | some workspace =>
      return .ok (some workspace)
    | none =>
      return .error (.noWorkspaceAt root)

/-- Asks for the REPL buffer `request` describes, from `target`: runs the
REPL's `repl-open` (`openName`) with the request's arguments, as part of
this command, and answers with the buffer it made or why it made none
(the module docs, "The answer"). With no REPL registered it says
`repl-open: no such command` and answers `noRepl`. The REPL says its own
refusals. -/
def «open» (target : Target) (request : Open) : EditorM (Except OpenRefusal BufferId) := do
  Workspace.setUnscoped answerStore none
  let ran ← runCommand openName { target, arguments := request.toArguments }
  let answer := (← editorState).workspaces.getUnscoped answerStore
  Workspace.setUnscoped answerStore none
  unless ran do
    message OpenRefusal.noRepl.describe
    return .error .noRepl
  match answer with
  | some (.ok buffer) =>
    return .ok ⟨buffer⟩
  | some (.error refusal) =>
    return .error refusal
  | none =>
    return .error .unanswered

end ReplApi
