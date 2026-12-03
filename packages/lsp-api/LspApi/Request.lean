import Editor.PackageService
import Editor.Process
import LspApi.Event

/-!
# The service `lsp`: its requests and its replies

A running job reaches an implementation of language sessions through one
package service, `lsp` (`LspApi.serviceName`; `docs/design/packages.md`,
"Behind a port, so it stays replaceable"), in the vocabulary this package
owns: a request is plain `Argument`s (`Request.toPackage`, read back with
`Request.ofPackage?`), and each reply is a type of this package's, which
derives `TypeName` (`Started`, `Batch`, `Sent`, `Asked`, `Ended`), so no
other service's reply can pass for one.

These rules are the interface. The implementation and the fake
(`LspApiTest/Fake.lean`) keep them, and the contract
(`LspApiTest/Contract.lean`) holds both to them.

## The requests

- **`start child root language`** hands the service a streaming child the
  job opened with `Content-Length` framing (`LspApi.Job.start`), the server
  of `language` run in `root`. It is answered once the implementation has
  sent `initialize`, had its answer and sent `initialized`: the
  implementation's number for the session (which every other request
  names), the encoding the session's positions are in, and how documents
  are synced. A session is `starting` (`SessionState.initial`) until its
  first progress event.
- **`next session`** waits for the session's next events, a batch of at
  least one. It is a long poll: a flush of the service does not wait for
  it. A second `next` of a session while one is pending is refused at its
  start, and one after the session's last event (`Event.ended`) is
  refused.
- **`send session notice`** hands the session a document's notice: its
  open, at a version with its text; a change, at a greater version with its
  changes; its save; or its close. It is answered once the notice is on its
  way. An open of a document already open is refused; a change, save or
  close of a document not open is refused; and a change whose version is
  not greater than the document's last is refused.
- **`hover session path position`** asks the server what is at `position`
  of the open document `path`. It is answered at once with the hover's
  number, and its answer arrives later as an event (`Event.hover`) of that
  number. A hover of a document not open is refused.
- **`complete session ticket path position`** asks the server what
  completes `position` of the open document `path`, with `ticket`, a number
  the client chose. It is answered at once with the request's number, and
  its answer arrives later as an event (`Event.completion`) carrying that
  ticket back, so the client matches it by ticket alone. A completion of a
  document not open is refused.
- **`resolve session ticket completion item`** asks the server for more of
  the item `item` (counted from 0) of the completion answered with the
  ticket `completion`, with `ticket`; its documentation arrives later as an
  event (`Event.resolved`) carrying `ticket` back. The items it can name are
  those of the completion answer a `next` last handed over in the session;
  a resolve of another completion, or of an item past its last, is
  refused, and so is one once that completion's document is closed.
- **`end session`** ends the session: the implementation sends `shutdown`,
  has its answer and sends `exit`. It is answered once `exit` is on its
  way, and the session's last event is `ended .shutDown`.

A request naming a session the service does not hold, or one that has
ended, is refused.

## Which requests are withdrawn

- Asking a hover withdraws every earlier hover of the same session that is
  still outstanding; asking a completion, every earlier completion; and
  asking a resolve, every earlier resolve.
- Closing a document withdraws every outstanding request of that document,
  a resolve of a completion of it among them.

The implementation sends `$/cancelRequest` for each withdrawn request and
drops its answer. An event reaches Lean when a `next` takes it, so an
answer, or a closed document's diagnostics, that the implementation has
received and Lean has not yet taken is dropped too.

## Positions

A position crosses as the server gave it (`LspApi/Position.lean`): every
event that holds one carries its encoding, and the client sends its own,
a hover's and an edit's range, in the session's encoding, as `start`
answered it.

A document is named by its absolute path, and the implementation converts
it to and from a `file:` URI; a server's notification about any other URI
is no event. The session's language is each document's language id.
-/

namespace LspApi

/-- The service's name, as a request names it. -/
def serviceName : String :=
  "lsp"

/-- How many bytes of each of the server's streams may wait to be read, a
message in progress among them: sixteen mebibytes. A message past it ends
the session (`Stop.messageTooLong`). -/
def messageBound : Nat :=
  16 * 1024 * 1024

/-- How the server takes a document's changes. A server that offers no sync
is taken as `full`. -/
inductive Sync where
  /-- Each change is the document's whole text. -/
  | full
  /-- A change may be an edit of a range. -/
  | incremental
  deriving DecidableEq, Repr, Inhabited

/-- A notice of a document a client sends. -/
inductive Notice where
  /-- The document at `path` is open, at `version`, with `text`. -/
  | «open» (path : String) (version : Nat) (text : String)
  /-- The document at `path` changed, to `version`, by `changes` in order. -/
  | change (path : String) (version : Nat) (changes : Array Change)
  /-- The document at `path` was saved. -/
  | save (path : String)
  /-- The document at `path` is closed. -/
  | close (path : String)
  deriving DecidableEq, Repr, Inhabited

/-- What `start` answers: the session. -/
structure Started where
  /-- The implementation's number for the session, which every other request
  names. -/
  session : Nat
  /-- The encoding the session's positions are in. -/
  encoding : Encoding
  /-- How the server takes a document's changes. -/
  sync : Sync
  deriving DecidableEq, Repr, Inhabited, TypeName

/-- What `next` answers: the session's events since the last `next`, at
least one, oldest first. -/
structure Batch where
  /-- The events. -/
  events : Array Event
  deriving DecidableEq, Repr, Inhabited, TypeName

/-- What `send` answers: that the notice is on its way. -/
structure Sent where
  deriving DecidableEq, Repr, Inhabited, TypeName

/-- What `hover`, `complete` and `resolve` answer: the request's number. A
hover's answer event names it; a completion's and a resolve's name their
ticket instead. -/
structure Asked where
  /-- The request's number. -/
  request : Nat
  deriving DecidableEq, Repr, Inhabited, TypeName

/-- What `end` answers: that `exit` is on its way. -/
structure Ended where
  deriving DecidableEq, Repr, Inhabited, TypeName

/-- A request of the service `lsp`. -/
inductive Request where
  /-- Hand over the streaming child `child`, the server of `language` run in
  `root`. -/
  | start (child : Nat) (root : String) (language : String)
  /-- Wait for the session's next events. -/
  | next (session : Nat)
  /-- Hand the session a document's notice. -/
  | send (session : Nat) (notice : Notice)
  /-- Ask what is at `position` of the open document `path`. -/
  | hover (session : Nat) (path : String) (position : Position)
  /-- Ask, with `ticket`, what completes `position` of the open document
  `path`. -/
  | complete (session : Nat) (ticket : Nat) (path : String) (position : Position)
  /-- Ask, with `ticket`, for more of the item `item` of the completion
  answered with the ticket `completion`. -/
  | resolve (session : Nat) (ticket : Nat) (completion : Nat) (item : Nat)
  /-- End the session. -/
  | «end» (session : Nat)
  deriving DecidableEq, Repr, Inhabited

/-- Why a session's request was not answered. -/
inductive Refusal where
  /-- The server's child could not be started. -/
  | child (error : Editor.ProcessError)
  /-- The service refused the request, or there was none. -/
  | service (error : Editor.PackageError)
  deriving DecidableEq, Repr, Inhabited

/-- Why a session's request was not answered, in words: a child's start by
the process error's own words, a service's refusal with its reason, and a
missing service by its name. -/
def Refusal.describe : Refusal → String
  | .child error => error.describe
  | .service (.refused reason) => s!"refused: {reason}"
  | .service (.noSuchService name) => s!"no service {name}"

namespace Request

/-- A position as arguments: its line and its character. -/
def positionArguments (position : Position) : List Editor.Argument :=
  [.nat position.line, .nat position.character]

/-- A change as arguments: `whole` and its text, or `edit`, its range's four
numbers and its text. -/
def changeArguments : Change → List Editor.Argument
  | .whole text => [.str "whole", .str text]
  | .edit range text =>
    [.str "edit"] ++ positionArguments range.start ++ positionArguments range.stop ++ [.str text]

/-- A notice as arguments: its kind's word, then its fields; a change's
changes after their count. -/
def noticeArguments : Notice → List Editor.Argument
  | .open path version text => [.str "open", .str path, .nat version, .str text]
  | .change path version changes =>
    [.str "change", .str path, .nat version, .nat changes.size] ++
      changes.toList.flatMap changeArguments
  | .save path => [.str "save", .str path]
  | .close path => [.str "close", .str path]

/-- The request as the job port carries it. -/
def toPackage : Request → Editor.PackageRequest
  | .start child root language =>
    { service := serviceName, operation := "start"
      arguments := [.nat child, .str root, .str language] }
  | .next session => { service := serviceName, operation := "next", arguments := [.nat session] }
  | .send session notice =>
    { service := serviceName, operation := "send",
      arguments := .nat session :: noticeArguments notice }
  | .hover session path position =>
    { service := serviceName, operation := "hover",
      arguments := [.nat session, .str path] ++ positionArguments position }
  | .complete session ticket path position =>
    { service := serviceName, operation := "complete",
      arguments := [.nat session, .nat ticket, .str path] ++ positionArguments position }
  | .resolve session ticket completion item =>
    { service := serviceName, operation := "resolve",
      arguments := [.nat session, .nat ticket, .nat completion, .nat item] }
  | .end session => { service := serviceName, operation := "end", arguments := [.nat session] }

/-- `count` changes off the front of `arguments`, which must hold nothing
after them. -/
def changes? : Nat → List Editor.Argument → Option (Array Change)
  | 0, [] => some #[]
  | 0, _ :: _ => none
  | count + 1, .str "whole" :: .str text :: rest => do
    return #[.whole text] ++ (← changes? count rest)
  | count + 1,
    .str "edit" ::
      .nat line :: .nat character :: .nat stopLine :: .nat stopCharacter :: .str text :: rest =>
    do
    let range : Range :=
      { start := { line, character }, stop := { line := stopLine, character := stopCharacter } }
    return #[.edit range text] ++ (← changes? count rest)
  | _ + 1, _ => none

/-- The notice `arguments` say. -/
def notice? : List Editor.Argument → Option Notice
  | [.str "open", .str path, .nat version, .str text] => some (.open path version text)
  | .str "change" :: .str path :: .nat version :: .nat count :: rest => do
    return .change path version (← changes? count rest)
  | [.str "save", .str path] => some (.save path)
  | [.str "close", .str path] => some (.close path)
  | _ => none

/-- The request `request` carries, if it is one of the service `lsp` written
as `toPackage` writes it. -/
def ofPackage? (request : Editor.PackageRequest) : Option Request :=
  if request.service != serviceName then none
  else
    match request.operation, request.arguments with
    | "start", [.nat child, .str root, .str language] => some (.start child root language)
    | "next", [.nat session] => some (.next session)
    | "send", .nat session :: notice => do
      return .send session (← notice? notice)
    | "hover", [.nat session, .str path, .nat line, .nat character] =>
      some (.hover session path { line, character })
    | "complete", [.nat session, .nat ticket, .str path, .nat line, .nat character] =>
      some (.complete session ticket path { line, character })
    | "resolve", [.nat session, .nat ticket, .nat completion, .nat item] =>
      some (.resolve session ticket completion item)
    | "end", [.nat session] => some (.end session)
    | _, _ => none

end Request

end LspApi
