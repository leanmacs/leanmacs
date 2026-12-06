import ReplApi.Event

/-!
# A session: its start, its orders and its query

What the REPL hands a backend (docs/design/repl.md, "A session"):

- **A start** (`Start`) names what the session is started in (`Context`:
  the editor, a directory or a workspace) and, to resume, the opaque id of
  an earlier session of the same backend, which a backend that cannot
  resume refuses (`Refusal.cannotResume`); the REPL buffer it is shown
  in; and the opener's opaque tag, handed over unchanged
  (`ReplApi/Open.lean`). It is answered with the
  backend's number for the session and the id it can later be resumed by
  (`Started`).
- **An order** (`Order`): an input to evaluate, an interrupt of the turn in
  flight, or a stop. A new action is a new variant.
- **A query** (`Query`): a question a backend answers with no event and no
  change to the session, its reply's type given by the query
  (`Query.Reply`). The one question now is the completion of the input
  region's text at a cursor offset: candidates, each with its replacement
  range, the text inserted, a label and an annotation (`Completion`), or
  none. A new question is a new variant.
- **A refusal** (`Refusal`): why a request was not answered.

A reply type that travels in a `Dynamic` derives `TypeName`.
-/

namespace ReplApi

/-- What a backend's session is started in, as its registration says
(`Backend.startsIn`). -/
inductive StartsIn where
  /-- The running editor. -/
  | editor
  /-- A directory. -/
  | directory
  /-- A workspace. -/
  | workspace
  deriving DecidableEq, Repr, Inhabited

/-- What one session is started in. -/
inductive Context where
  /-- The running editor. -/
  | editor
  /-- The directory at `path`. -/
  | directory (path : String)
  /-- The workspace whose root is `root`. -/
  | workspace (root : String)
  deriving DecidableEq, Repr, Inhabited

/-- What kind of place `context` is. -/
def Context.startsIn : Context → StartsIn
  | .editor => .editor
  | .directory _ => .directory
  | .workspace _ => .workspace

/-- How a session is started. -/
structure Start where
  /-- What it is started in. -/
  context : Context
  /-- The id of an earlier session of the same backend to resume, as its
  start answered it (`Started.resumeId`); none for a fresh session. -/
  resume : Option String := none
  /-- The REPL buffer the session is shown in, by its number, when the REPL
  says it; none when it does not. -/
  buffer : Option Nat := none
  /-- The opener's opaque tag (`ReplApi.Open.tag`), handed over unchanged:
  what a backend that opened the REPL itself knows the session by; none for
  a session opened untagged. -/
  tag : Option String := none
  deriving DecidableEq, Repr, Inhabited

/-- What a start answers: the session. -/
structure Started where
  /-- The backend's number for the session, which every later request
  names. -/
  session : Nat
  /-- The id the session can later be resumed by, or none for a backend that
  cannot resume. -/
  resumeId : Option String := none
  deriving DecidableEq, Repr, Inhabited, TypeName

/-- What a session is told to do. -/
inductive Order where
  /-- Evaluate `text`, in a turn of its own. -/
  | input (text : String)
  /-- End the turn in flight. -/
  | interrupt
  /-- End the session. -/
  | stop
  deriving DecidableEq, Repr, Inhabited

/-- One completion candidate. The names follow the core's completion
candidate (`Editor.Completion.Candidate`). -/
structure Candidate where
  /-- Where the range it replaces starts: an offset of the input region's
  text, in characters. -/
  start : Nat
  /-- Where that range stops, not included. -/
  stop : Nat
  /-- The text it inserts. -/
  text : String
  /-- What it shows, when not its text. -/
  label : Option String := none
  /-- A word beside it, such as its type. -/
  annotation : Option String := none
  deriving DecidableEq, Repr, Inhabited

/-- A completion query's answer. -/
structure Completion where
  /-- The candidates, best first. -/
  candidates : Array Candidate
  deriving DecidableEq, Repr, Inhabited, TypeName

/-- A question a backend answers about a session, sending no event. -/
inductive Query where
  /-- The candidates for `text`, the input region's, at the cursor `offset`,
  in characters. -/
  | complete (text : String) (offset : Nat)
  deriving DecidableEq, Repr, Inhabited

/-- The type of `query`'s answer: for a completion, its candidates, or none
from a backend that does not complete. -/
def Query.Reply : Query → Type
  | .complete .. => Option Completion

/-- Why a request of a session was not answered. -/
inductive Refusal where
  /-- The backend holds no earlier session `id` to resume, or resumes
  none. -/
  | cannotResume (id : String)
  /-- The backend has no session `session`. -/
  | noSession (session : Nat)
  /-- The session has ended. -/
  | ended
  /-- The backend refused it, for the reason `words`. -/
  | refused (words : String)
  deriving DecidableEq, Repr, Inhabited

/-- Why a request was refused, in words. -/
def Refusal.describe : Refusal → String
  | .cannotResume id => s!"cannot resume the session {id}"
  | .noSession session => s!"no session {session}"
  | .ended => "the session has ended"
  | .refused words => s!"refused: {words}"

end ReplApi
