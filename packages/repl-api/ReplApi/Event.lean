import ReplApi.Item

/-!
# What a session sends back

A session's events (docs/design/repl.md, "The item vocabulary"), taken in
batches by the long poll (`Backend.next`): items added, appended to as a
stream, or replaced whole by their id; the start and end of each turn, the
evaluation of one input; a status of named fields for the buffer's header
and mode line; and the session's end, which is its last event.

A new kind of output is a new `Event` variant, never a method of the port
(`ReplApi.lean`, "Where an addition goes"). The rules the events keep are
the protocol's (`ReplApiTest/Protocol.lean`).
-/

namespace ReplApi

/-- How a turn ended. -/
inductive TurnEnding where
  /-- The evaluation ran to its end. -/
  | completed
  /-- An interrupt ended it. -/
  | interrupted
  /-- The backend failed to evaluate it, for the reason `words`. -/
  | failed (words : String)
  deriving DecidableEq, Repr, Inhabited

/-- How a session ended. -/
inductive Ending where
  /-- A stop ended it. -/
  | stopped
  /-- What ran it exited by itself, with `code`. -/
  | exited (code : Int)
  /-- The backend failed, for the reason `words`. -/
  | failed (words : String)
  deriving DecidableEq, Repr, Inhabited

/-- One named field of a session's status, such as a conversation's title,
its usage or its mode. -/
structure Field where
  /-- Its name: a field of a later status replaces the earlier one of its
  name. -/
  name : String
  /-- What it reads. -/
  value : String
  deriving DecidableEq, Repr, Inhabited

/-- One thing a session sends back. -/
inductive Event where
  /-- A new item, its id not added before in the session. -/
  | add (item : Item)
  /-- `text` appended to the item `id`, plain text or Markdown, as a stream. -/
  | append (id : String) (text : String)
  /-- The item of `item`'s id replaced whole by `item`, such as a tool call
  whose status changed. -/
  | replace (item : Item)
  /-- A turn began: the session took the input it answers. -/
  | turnStarted
  /-- The turn ended, as `ending` says. -/
  | turnEnded (ending : TurnEnding)
  /-- The session's status: each field replaces the earlier field of its
  name. -/
  | status (fields : Array Field)
  /-- The session ended, as `ending` says: its last event. -/
  | ended (ending : Ending)
  deriving DecidableEq, Repr, Inhabited

/-- What the long poll answers: a session's events since the last one, at
least one, oldest first. -/
structure Batch where
  /-- The events. -/
  events : Array Event
  deriving DecidableEq, Repr, Inhabited, TypeName

end ReplApi
