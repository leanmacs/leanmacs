import Editor.Store
import Lsp.Session.Follow

/-!
# Where the sessions are kept

Everything the package `lsp` follows (`Followed`: the sessions, the buffers
under no root, those whose root is being found) in one unscoped store,
`lsp-sessions`, version 1 (`store`), as `acp` keeps its conversations: so
it survives a reload of config, and not a restart, after which the shown
buffers are followed again.

The tree is a list of leaves, the arguments `Followed.toArguments` writes:
each value is its fields in order, an array its count and then each item,
and an order or a started session as `lsp-api`'s arguments write them
(`LspApi/Arguments.lean`). A tree that is not one written here is none.

Pinned by `LspTest.storeChecks`.
-/

namespace Lsp.Session

open Editor (Argument Value)
open LspApi
open LspApi.Arguments

/-- An argument as a leaf of a tree. -/
def leaf : Argument → Value
  | .nat value => .nat value
  | .int value => .int value
  | .str value => .str value
  | .bool value => .bool value

/-- The argument a leaf is. -/
def ofLeaf? : Value → Option Argument
  | .nat value => some (.nat value)
  | .int value => some (.int value)
  | .str value => some (.str value)
  | .bool value => some (.bool value)
  | _ => none

/-- A key as arguments: its language and its root. -/
def Key.toArguments (key : Key) : List Argument :=
  [.str key.language, .str key.root]

/-- A key off the front of `arguments`, and the rest. -/
def Key.take? : List Argument → Option (Key × List Argument)
  | .str language :: .str root :: rest => some ({ language, root }, rest)
  | _ => none

/-- A sent version as arguments. -/
def Sent.toArguments (sent : Sent) : List Argument :=
  [.nat sent.version, .nat sent.revision, .nat sent.snapshot]

/-- A sent version off the front of `arguments`, and the rest. -/
def Sent.take? : List Argument → Option (Sent × List Argument)
  | .nat version :: .nat revision :: .nat snapshot :: rest =>
    some ({ version, revision, snapshot }, rest)
  | _ => none

/-- A document as arguments: its buffer, path, version and revision, then
its sent versions after their count. -/
def Document.toArguments (document : Document) : List Argument :=
  [.nat document.buffer, .str document.path, .nat document.version, .nat document.revision,
      .nat document.sent.size] ++
    document.sent.toList.flatMap Sent.toArguments

/-- A document off the front of `arguments`, and the rest. -/
def Document.take? : List Argument → Option (Document × List Argument)
  | .nat buffer :: .str path :: .nat version :: .nat revision :: .nat count :: rest => do
    let (sent, rest) ← many Sent.take? count rest #[]
    return ({ buffer, path, version, revision, sent }, rest)
  | _ => none

/-- A phase as arguments: its word, then its fields. -/
def Phase.toArguments : Phase → List Argument
  | .starting => [.str "starting"]
  | .started answered => .str "started" :: answered.toArguments
  | .ending answered => .str "ending" :: answered.toArguments
  | .stopped words => [.str "stopped", .str words]

/-- A phase off the front of `arguments`, and the rest. -/
def Phase.take? : List Argument → Option (Phase × List Argument)
  | .str "starting" :: rest => some (.starting, rest)
  | .str "started" :: rest => do
    let (answered, rest) ← Started.take? rest
    return (.started answered, rest)
  | .str "ending" :: rest => do
    let (answered, rest) ← Started.take? rest
    return (.ending answered, rest)
  | .str "stopped" :: .str words :: rest => some (.stopped words, rest)
  | _ => none

/-- A session's progress as arguments: its word, and a stop's after
`stopped`. -/
def progressArguments : SessionState → List Argument
  | .stopped why => .str "stopped" :: why.toArguments
  | state => [.str state.name]

/-- A session's progress off the front of `arguments`, and the rest. -/
def progress? : List Argument → Option (SessionState × List Argument)
  | .str "starting" :: rest => some (.starting, rest)
  | .str "checking" :: rest => some (.checking, rest)
  | .str "checked" :: rest => some (.checked, rest)
  | .str "stopped" :: rest => do
    let (why, rest) ← Stop.take? rest
    return (.stopped why, rest)
  | _ => none

/-- A session's record as arguments. -/
def Record.toArguments (record : Record) : List Argument :=
  record.key.toArguments ++ [.nat record.run] ++ record.phase.toArguments ++
    progressArguments record.progress ++
    [.nat record.crashes, .nat record.documents.size] ++
    record.documents.toList.flatMap Document.toArguments ++
    Order.listArguments record.outbox ++
    [.bool record.sending]

/-- A session's record off the front of `arguments`, and the rest. -/
def Record.take? (arguments : List Argument) : Option (Record × List Argument) := do
  let (key, rest) ← Key.take? arguments
  let .nat run :: rest := rest | none
  let (phase, rest) ← Phase.take? rest
  let (progress, rest) ← progress? rest
  let .nat crashes :: .nat count :: rest := rest | none
  let (documents, rest) ← many Document.take? count rest #[]
  let .nat orders :: rest := rest | none
  let (outbox, rest) ← many Order.take? orders rest #[]
  let .bool sending :: rest := rest | none
  return ({ key, run, phase, progress, crashes, documents, outbox, sending }, rest)

/-- A pending buffer as arguments. -/
def Pending.toArguments (pending : Pending) : List Argument :=
  [.nat pending.buffer, .str pending.path, .str pending.language]

/-- A pending buffer off the front of `arguments`, and the rest. -/
def Pending.take? : List Argument → Option (Pending × List Argument)
  | .nat buffer :: .str path :: .str language :: rest => some ({ buffer, path, language }, rest)
  | _ => none

/-- Everything followed as arguments: the sessions, the unrooted buffers and
those being found, each after its count. -/
def Followed.toArguments (followed : Followed) : List Argument :=
  [.nat followed.sessions.size] ++ followed.sessions.toList.flatMap Record.toArguments ++
    [.nat followed.unrooted.size] ++
    followed.unrooted.toList.flatMap Pending.toArguments ++
    [.nat followed.finding.size] ++
    followed.finding.toList.flatMap Pending.toArguments

/-- Everything followed off the front of `arguments`, and the rest. -/
def Followed.take? (arguments : List Argument) : Option (Followed × List Argument) := do
  let .nat sessions :: rest := arguments | none
  let (sessions, rest) ← many Record.take? sessions rest #[]
  let .nat unrooted :: rest := rest | none
  let (unrooted, rest) ← many Pending.take? unrooted rest #[]
  let .nat finding :: rest := rest | none
  let (finding, rest) ← many Pending.take? finding rest #[]
  return ({ sessions, unrooted, finding }, rest)

/-- Everything followed as a tree: a list of the leaves of its arguments. -/
def Followed.encode (followed : Followed) : Value :=
  .list (followed.toArguments.map leaf)

/-- Everything followed a tree is (`Followed.encode`), if it is. -/
def Followed.decode : Value → Option Followed
  | .list items => do
    whole Followed.take? (← items.mapM ofLeaf?)
  | _ => none

/-- Everything the package follows, in the unscoped store. -/
def store : Editor.Store Followed :=
  { name := "lsp-sessions", version := 1, initial := {}, encode := Followed.encode
    decode := Followed.decode }

end Lsp.Session
