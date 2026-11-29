import Editor.Value
import Lsp.Reported
import Lsp.Session.State

/-!
# A session's state, published as data

What a buffer a session follows shows of its session, as the buffer's value
`lsp-session` (`localName`, `docs/design/language-servers.md`, "Sessions
from Lean, as built"): the session's language and root, its state's word
(`Record.stateName`: `lsp-api`'s `starting`, `checking` and `checked`, or
`stopped`), and, once stopped, why. The package `lsp` writes it to each of a
session's buffers whenever it changes and when a buffer joins; phase 6's
mode-line segment reads it from the buffer's locals, as version control's
review segment reads its own.

Pinned by `LspTest.storeChecks`.
-/

namespace Lsp.Session

open Editor (Value)

/-- The name of the buffer value that holds a buffer's session's state. -/
def Status.localName : String :=
  "lsp-session"

/-- A session's state, as its buffers show it. -/
structure Status where
  /-- The session's language. -/
  language : String
  /-- The session's root. -/
  root : String
  /-- The state's word. -/
  state : String
  /-- Why it stopped, once it stopped. -/
  words : Option String := none
  deriving DecidableEq, Repr, Inhabited

/-- What `record`'s buffers show of it. -/
def Record.status (record : Record) : Status :=
  { language := record.key.language, root := record.key.root, state := record.stateName
    words := record.words? }

/-- A status as a tree. -/
def Status.encode (status : Status) : Value :=
  .record
    [("language", .str status.language), ("root", .str status.root), ("state", .str status.state),
      ("words", Reported.optional status.words)]

/-- The status a tree is (`Status.encode`), if it is one. -/
def Status.decode : Value → Option Status
  | .record fields => do
    let .str language := Reported.field fields "language" | none
    let .str root := Reported.field fields "root" | none
    let .str state := Reported.field fields "state" | none
    let words ← Reported.optional? (Reported.field fields "words")
    return { language, root, state, words }
  | _ => none

end Lsp.Session
