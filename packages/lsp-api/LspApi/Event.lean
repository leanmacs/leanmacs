import LspApi.Completion

/-!
# What a session with a language server produces: its plain events

The events a session produces, as plain data in the editor's own terms
(`docs/design/language-servers.md`, "The events, the state and its fold"),
whatever protocol the implementation speaks:

- **`diagnostics`**: a document's diagnostics at a version. They replace
  the document's previous set whole, and an empty set clears it. The
  version is the server's, none when it gave none.
- **`hover`**: the answer to a hover the client asked, by the request's
  number. Its contents are markdown, the server's markup and marked strings
  flattened into it, and empty when the server had no information.
- **`completion`**: the answer to a completion the client asked, by the
  ticket it was asked with: whether it is incomplete, and its items
  (`LspApi/Completion.lean`), their ranges in the event's encoding. A
  server's error is an empty, complete answer.
- **`resolved`**: the answer to a resolve of a completion's item, by the
  ticket it was asked with: the item's documentation, none when the server
  gave none.
- **`state`**: the session's progress: some open document's check is in
  progress, or every open document's check has finished.
- **`ended`**: the session's end, and why: always its last event.

Every event that holds a position carries the encoding its positions are in,
so a consumer converts an event with nothing else in hand.

A diagnostic the server sent with no severity is an `error`, as most
clients read it. A diagnostic's related information and tags are not
carried.
-/

namespace LspApi

/-- How severe a diagnostic is: the protocol's four. -/
inductive Severity where
  /-- An error. -/
  | error
  /-- A warning. -/
  | warning
  /-- Information. -/
  | information
  /-- A hint. -/
  | hint
  deriving DecidableEq, Repr, Inhabited

/-- One diagnostic of a document. -/
structure Diagnostic where
  /-- The span it is about, in its event's encoding. -/
  range : Range
  /-- How severe it is; an `error` when the server gave no severity. -/
  severity : Severity := .error
  /-- What it says. -/
  message : String
  /-- Who produced it, when the server says. -/
  source : Option String := none
  /-- Its code, the protocol's integer or string as text, when the server
  gave one. -/
  code : Option String := none
  deriving DecidableEq, Repr, Inhabited

/-- How far the session's checks are. -/
inductive Progress where
  /-- Some open document's check is in progress. -/
  | checking
  /-- Every open document's check has finished. -/
  | checked
  deriving DecidableEq, Repr, Inhabited

/-- Why a session stopped. Every case but `shutDown` is a crash. -/
inductive Stop where
  /-- The client ended it (`Request.end`). -/
  | shutDown
  /-- The server exited with this status. -/
  | exited (code : Int)
  /-- The server was ended by this signal. -/
  | signalled (signal : Int)
  /-- A message of the server's was longer than the session's bound
  (`LspApi.messageBound`), and its group was killed. -/
  | messageTooLong
  /-- A read of the server failed, with the platform's words. -/
  | failed (words : String)
  /-- The server broke the protocol, as the implementation says. -/
  | protocolError (words : String)
  deriving DecidableEq, Repr, Inhabited

/-- Why a session stopped, in words. -/
def Stop.describe : Stop → String
  | .shutDown => "the session was shut down"
  | .exited code => s!"the language server exited {code}"
  | .signalled signal => s!"the language server was ended by signal {signal}"
  | .messageTooLong => "a message of the language server's was too long"
  | .failed words => s!"a read of the language server failed: {words}"
  | .protocolError words => s!"the language server broke the protocol: {words}"

/-- One thing a session produced. -/
inductive Event where
  /-- The diagnostics of the document at `path`, at the server's `version`,
  their positions in `encoding`: they replace its previous set whole. -/
  |
  diagnostics (path : String) (version : Option Nat) (encoding : Encoding)
    (items : Array Diagnostic)
  /-- The answer to the hover `request`: its markdown `contents`, empty when
  the server had no information, and the span it is about, its positions in
  `encoding`. -/
  | hover (request : Nat) (encoding : Encoding) (contents : String) (range : Option Range)
  /-- The answer to the completion asked with `ticket`, its items' ranges in
  `encoding`. -/
  | completion (ticket : Nat) (encoding : Encoding) (answer : Completion.Answer)
  /-- The answer to the resolve asked with `ticket`: the item's
  documentation, if the server gave it. -/
  | resolved (ticket : Nat) (documentation : Option Editor.Completion.Documentation)
  /-- The session's progress. -/
  | state (progress : Progress)
  /-- The session ended: its last event. -/
  | ended (why : Stop)
  deriving DecidableEq, Repr, Inhabited

end LspApi
