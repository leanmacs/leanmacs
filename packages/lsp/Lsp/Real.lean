import Editor.PackageLibrary
import Lsp.Service

/-!
# The Rust-backed binding of the service `lsp`

lsp's library (`rust/src/ffi.rs`), through the package's glue
(`ffi/glue.c`), as `Lsp.Binding`. This module is a library of its own,
`LspReal`, whose `moreLinkObjs` is the glue, so every executable that
imports it links the glue. The crate is not linked: it is a library of its
own, which the package-set build stages beside every executable it links,
from the package's `editorLibrary` target, and records in
`<executable>.libraries`; this module's initialiser finds the library
there through the core's edge (`Editor.PackageLibrary.staged "lsp" "lsp"`)
and asks the glue to load it from there (docs/design/packages.md, "A
package's library, staged and loaded, as built"). The package's test
driver does not import it, so it links no glue and needs no Rust.

**The load is a `builtin_initialize`**, as acp's is (`Acp/Real.lean`): it
runs before `main` in each executable that links this module natively, and
never when a module that imports it is compiled or imported. The glue hands
the core the interface version it was compiled for (`interface`, the
glue's `LSP_INTERFACE`), and the core refuses a library that declares
another, or a newer runtime, before it calls anything of it. A refused
load throws its sentence, read back through the core's
`Editor.PackageLibrary.LoadRefusal` and naming lsp (`loadLibrary`).

A request's completion is posted by the library through the package
runtime on the editor's completion queue, with the request's id as its
code, so a request started under an id from the editor's table of waits
(`Editor.Job.Completions`) completes when the editor's pump ends that wait.
`Lsp.Real.service` is the binding as the runner's package service
(`Lsp.jobService`), which the package registers (`Lsp/Packages.lean`).

## Where the checks of the library on real children go

This is the port's real adapter, with a module of its own, so the checks
that run it on real threads and real children are in the mirror of it
(`docs/dev-practices/real-thread-checks.md`, "Where a module of the wiring
set goes"), `LspTest/Linked/Lsp/Real/<Subject>.lean`, under the linked
test's root `LspTest/Linked.lean`:

- `Load.lean`, a plain group: the library loads from where the build
  staged it, and a load for another interface is refused naming lsp;
- `Contract.lean`, of the wiring set (`.contract`): `lsp-api`'s contract
  on the library, each property on a scripted server
  (`LspTest/ScriptedServer.lean`), a real child of the process service;
- `LakeServe.lean`, of the wiring set (`.wiring`): the library on the real
  `lake serve` the toolchain ships, through the process service, on a copy
  of the fixture Lake project `tests/lake-project/`.

A new check of the library on a real child goes in a module of its own
there, of the wiring set, and joins the linked test's check set.
-/

namespace Lsp.Real

/-- The interface version the glue was compiled for, `LSP_INTERFACE`: the
shape of the table it mirrors, which the library declares too
(`package! { interface 2; … }`): 2 since the table gained `complete` and
`resolve`. -/
@[extern "lsp_glue_interface"]
opaque interface : IO UInt32

/-- Asks the core to load the library at `path` for a glue of interface
`interface`, keeping its table in the glue when it loads, and answers the
core's status, 0 or a refusal, with the two numbers it wrote for a newer
runtime or another interface (`Editor.PackageLibrary.LoadRefusal.of?`). -/
@[extern "lsp_glue_load_library"]
opaque loadLibraryFrom (path : @& String) (interface : UInt32) : IO (UInt32 × UInt64 × UInt64)

/-- Loads the library at `path` for a glue of interface `interface`, or
throws the refusal's sentence, naming lsp: the initialiser's body with the
version a check can vary. -/
def loadLibraryExpecting (path : String) (interface : UInt32) : IO Unit := do
  let (status, first, second) ← loadLibraryFrom path interface
  if let some refusal := Editor.PackageLibrary.LoadRefusal.of? status first second then
    throw (IO.userError (refusal.describe "lsp" path))

/-- Loads the library at `path` for the glue's own interface, or throws the
refusal's sentence: the body of the module's initialiser. -/
def loadLibrary (path : String) : IO Unit := do
  loadLibraryExpecting path (← interface)

/- Loads lsp's library before `main`, from where the build staged it beside
the executable (the core's edge, `Editor.PackageLibrary.staged`, which
throws its sentence when none is staged), in an executable that links this
module natively, and never at an import (the module docs). -/
builtin_initialize
  loadLibrary (← Editor.PackageLibrary.staged "lsp" "lsp")

/-- Starts a session of `language` in `root` on the streaming child
`child`, which a job opened in the core's process service with
`Content-Length` framing and the library takes over through the package
runtime alone. -/
@[extern "lsp_glue_start"]
opaque start (request child : UInt64) (root language : @& String) : IO Bool

/-- Waits for the session `session`'s next events. -/
@[extern "lsp_glue_next"]
opaque next (request session : UInt64) : IO Bool

/-- Opens the session's document `path` at `version` with `text`. -/
@[extern "lsp_glue_open"]
opaque «open» (request session : UInt64) (path : @& String) (version : UInt64) (text : @& String) :
    IO Bool

/-- Changes the session's document `path` to `version` by `changes`, as
`Lsp.Codec.changesText` writes them. -/
@[extern "lsp_glue_change"]
opaque change (request session : UInt64) (path : @& String) (version : UInt64)
    (changes : @& String) : IO Bool

/-- Saves the session's document `path`. -/
@[extern "lsp_glue_save"]
opaque save (request session : UInt64) (path : @& String) : IO Bool

/-- Closes the session's document `path`. -/
@[extern "lsp_glue_close"]
opaque close (request session : UInt64) (path : @& String) : IO Bool

/-- Asks the session what is at `line` and `character` of its document
`path`. -/
@[extern "lsp_glue_hover"]
opaque hover (request session : UInt64) (path : @& String) (line character : UInt64) : IO Bool

/-- Asks the session, with `ticket`, what completes `line` and `character` of
its document `path`. -/
@[extern "lsp_glue_complete"]
opaque complete (request session ticket : UInt64) (path : @& String) (line character : UInt64) :
    IO Bool

/-- Asks the session, with `ticket`, for more of the item `index` of the
completion answered with the ticket `completion`. -/
@[extern "lsp_glue_resolve"]
opaque resolve (request session ticket completion index : UInt64) : IO Bool

/-- Ends the session `session`. -/
@[extern "lsp_glue_end"]
opaque «end» (request session : UInt64) : IO Bool

/-- The text of the reply to `request`, once it has completed, taken once. -/
@[extern "lsp_glue_take"]
opaque take (request : UInt64) : IO (Option String)

/-- Withdraws `request`: whether it was in use. -/
@[extern "lsp_glue_withdraw"]
opaque withdraw (request : UInt64) : IO Bool

/-- Asks the library to complete `request` on the completion queue once every
start and order started before has completed or been withdrawn. -/
@[extern "lsp_glue_flush"]
opaque flush (request : UInt64) : IO Unit

/-- The library's table, through the glue, as the binding. -/
def real : Binding where
  start := start
  next := next
  «open» := «open»
  change := change
  save := save
  close := close
  hover := hover
  complete := complete
  resolve := resolve
  «end» := «end»
  take := take
  withdraw := withdraw
  flush := flush

/-- The library's service as the job runner's package service, which the
package registers. -/
def service : Editor.PackageService :=
  Lsp.jobService real

end Lsp.Real
