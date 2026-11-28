import Lsp.Session.State

/-!
# Following buffers, pure

Which buffers the package `lsp` follows, and what each publish asks of
them (`docs/design/language-servers.md`, "Sessions from Lean, as built"):
the plan its reconciler carries out after each publish (`Lsp/Session.lean`),
pure over the facts of each buffer and what is followed (`Followed`), and
pinned by `LspTest.followChecks`.

- **Start.** A buffer is followed once it is shown in a window, has a file
  and a language, and a server is registered for its language: its root is
  then asked for (a find). It is synced while it is open, shown or not.
- **A root is found off the editor thread**, so a buffer whose root is
  being found is not asked again (`Followed.finding`); and a file under no
  root is remembered as unrooted (`Followed.unrooted`), so it is not asked
  again at each publish, and gets no session.
- **A close** comes for each document whose buffer is gone, or whose path
  or language changed: the last two are a close, then a new find.
- **A change** comes for each opened document of a started session whose
  buffer's text moved past the revision of its last version: one a publish,
  so one step of edits gives exactly one version more.
- What is found or remembered of a buffer that is gone, or whose path or
  language changed, is dropped.
-/

namespace Lsp.Session

/-- A buffer whose root is asked for, or was and has none: its index, its
file's path and its language, as they were then. -/
structure Pending where
  /-- The buffer's index. -/
  buffer : Nat
  /-- Its file's path. -/
  path : String
  /-- Its language. -/
  language : String
  deriving DecidableEq, Repr, Inhabited

/-- Everything the package follows: the sessions, the buffers under no
root, and those whose root is being found. -/
structure Followed where
  /-- Every session, oldest first. -/
  sessions : Array Record := #[]
  /-- The buffers whose file is under no root. -/
  unrooted : Array Pending := #[]
  /-- The buffers whose root is being found. -/
  finding : Array Pending := #[]
  deriving DecidableEq, Repr, Inhabited

/-- What a publish shows of a buffer. -/
structure Facts where
  /-- Its index. -/
  buffer : Nat
  /-- Its file's path, when it has a file. -/
  path : Option String := none
  /-- Its language, when it has one. -/
  language : Option String := none
  /-- Whether a window shows it. -/
  shown : Bool := false
  /-- The revision its text is at. -/
  revision : Nat := 0
  deriving DecidableEq, Repr, Inhabited

/-- What a publish asks of the followed buffers (the module docs). -/
structure Plan where
  /-- The documents to close: each session's key and the buffer. -/
  closes : Array (Key × Nat) := #[]
  /-- The buffers whose root to find. -/
  finds : Array Pending := #[]
  /-- The opened documents of started sessions to change: each session's key
  and the buffer. -/
  changes : Array (Key × Nat) := #[]
  /-- What is followed, with what is pending of a buffer gone or moved
  dropped. -/
  followed : Followed
  deriving DecidableEq, Repr, Inhabited

/-- Whether `facts` still has the path and the language `path` and
`language`. -/
def Facts.holds (facts : Facts) (path language : String) : Bool :=
  facts.path == some path && facts.language == some language

/-- The plan of a publish (the module docs), over `facts`, each present
buffer's, and `served`, whether a server is registered for a language. -/
def plan (followed : Followed) (facts : Array Facts) (served : String → Bool) : Plan :=
  let factsOf (buffer : Nat) : Option Facts := facts.find? (·.buffer == buffer)
  let still (pending : Pending) : Bool :=
    (factsOf pending.buffer).any (·.holds pending.path pending.language)
  let followedNow : Followed :=
    { followed with
      unrooted := followed.unrooted.filter still, finding := followed.finding.filter still }
  let closes : Array (Key × Nat) :=
    followed.sessions.flatMap fun record =>
      (record.documents.filter fun document =>
            !(factsOf document.buffer).any (·.holds document.path record.key.language)).map
        fun document => (record.key, document.buffer)
  let kept (buffer : Nat) (path language : String) : Bool :=
    followed.sessions.any fun record =>
      record.key.language == language &&
        record.documents.any fun document => document.buffer == buffer && document.path == path
  let finds : Array Pending :=
    facts.filterMap fun facts => do
      let path ← facts.path
      let language ← facts.language
      if !facts.shown || !served language then
        none
      let pending : Pending := { buffer := facts.buffer, path, language }
      if
          kept facts.buffer path language || followedNow.unrooted.contains pending ||
            followedNow.finding.contains pending then
        none
      some pending
  let changes : Array (Key × Nat) :=
    followed.sessions.flatMap fun record =>
      match record.phase with
      | .started _ =>
        (record.documents.filter fun document =>
              document.opened &&
                (factsOf document.buffer).any fun facts =>
                  facts.holds document.path record.key.language &&
                    facts.revision != document.revision).map
          fun document => (record.key, document.buffer)
      | _ => #[]
  { closes, finds, changes, followed := followedNow }

/-- The session of `key`, if there is one. -/
def Followed.session? (followed : Followed) (key : Key) : Option Record :=
  followed.sessions.find? (·.key == key)

/-- `followed` with `record` in place of the session of its key, or added. -/
def Followed.put (followed : Followed) (record : Record) : Followed :=
  if followed.sessions.any (·.key == record.key) then
    { followed with
      sessions :=
        followed.sessions.map fun held => if held.key == record.key then record else held }
  else { followed with sessions := followed.sessions.push record }

/-- `followed` without the session of `key`. -/
def Followed.drop (followed : Followed) (key : Key) : Followed :=
  { followed with sessions := followed.sessions.filter (·.key != key) }

/-- Whether nothing is followed. -/
def Followed.isEmpty (followed : Followed) : Bool :=
  followed.sessions.isEmpty && followed.unrooted.isEmpty && followed.finding.isEmpty

end Lsp.Session
