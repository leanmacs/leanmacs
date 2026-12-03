import Editor.PackageService
import Lsp.Codec

/-!
# The service `lsp`, as the runner reaches it, over the crate's binding

`lsp-api`'s service (`LspApi/Request.lean`) as the job runner's package
service (`Editor.PackageService`), over a binding of the crate
(`Lsp.Binding`): `Lsp.jobService`, one function over the binding, as
`Acp.jobService` is. A request is read with `lsp-api`'s vocabulary
(`LspApi.Request.ofPackage?`), handed to the binding, and its reply, the
crate's text, read back into `lsp-api`'s own reply type
(`Lsp.Codec.reply`). The package registers it over the Rust-backed binding
(`Lsp.Real.service`, `Lsp/Packages.lean`); its tests hand it a binding of
their own. So a consumer imports `lsp-api` alone, never `lsp`.
-/

namespace Lsp

/-- The crate's C functions, as Lean sees them: the port the service is
made over. Each request is named by the wait id the runner chose. -/
structure Binding where
  /-- Starts a session of a language in a root on the streaming child:
  whether it started. -/
  start : (request child : UInt64) → (root language : String) → IO Bool
  /-- Waits for a session's next events. -/
  next : (request session : UInt64) → IO Bool
  /-- Opens a session's document at a version with its text. -/
  «open» :
    (request session : UInt64) → (path : String) → (version : UInt64) → (text : String) → IO Bool
  /-- Changes a session's document to a version by changes, as
  `Codec.changesText` writes them. -/
  change :
    (request session : UInt64) → (path : String) → (version : UInt64) → (changes : String) → IO Bool
  /-- Saves a session's document. -/
  save : (request session : UInt64) → (path : String) → IO Bool
  /-- Closes a session's document. -/
  close : (request session : UInt64) → (path : String) → IO Bool
  /-- Asks a session what is at a line and character of a document. -/
  hover : (request session : UInt64) → (path : String) → (line character : UInt64) → IO Bool
  /-- Asks a session, with a ticket, what completes a line and character of a
  document. -/
  complete :
    (request session ticket : UInt64) → (path : String) → (line character : UInt64) → IO Bool
  /-- Asks a session, with a ticket, for more of an item of the completion
  answered with another ticket. -/
  resolve : (request session ticket completion index : UInt64) → IO Bool
  /-- Ends a session. -/
  «end» : (request session : UInt64) → IO Bool
  /-- The reply's text, once the request has completed. -/
  take : (request : UInt64) → IO (Option String)
  /-- Withdraws a request: whether it was in use. -/
  withdraw : (request : UInt64) → IO Bool
  /-- Completes a request once every start and order before it has been. -/
  flush : (request : UInt64) → IO Unit

/-- `action`'s value, or `otherwise` when it throws: the runner's port is
`BaseIO`, and the binding's is `IO`. -/
private def orElse {α : Type} (action : IO α) (otherwise : α) : BaseIO α := do
  match ← action.toBaseIO with
  | .ok value =>
    return value
  | .error _ =>
    return otherwise

/-- Hands `request` to `binding` as the wait `id`: whether it started. -/
def started (binding : Binding) (id : UInt64) : LspApi.Request → IO Bool
  | .start child root language => binding.start id child.toUInt64 root language
  | .next session => binding.next id session.toUInt64
  | .send session (.open path version text) =>
    binding.open id session.toUInt64 path version.toUInt64 text
  | .send session (.change path version changes) =>
    binding.change id session.toUInt64 path version.toUInt64 (Codec.changesText changes)
  | .send session (.save path) => binding.save id session.toUInt64 path
  | .send session (.close path) => binding.close id session.toUInt64 path
  | .hover session path position =>
    binding.hover id session.toUInt64 path position.line.toUInt64 position.character.toUInt64
  | .complete session ticket path position =>
    binding.complete id session.toUInt64 ticket.toUInt64 path position.line.toUInt64
      position.character.toUInt64
  | .resolve session ticket completion item =>
    binding.resolve id session.toUInt64 ticket.toUInt64 completion.toUInt64 item.toUInt64
  | .«end» session => binding.«end» id session.toUInt64

/-- The service `lsp` over `binding`: a request of `lsp-api`'s vocabulary is
handed to the binding, and its reply read back as `lsp-api`'s reply type;
any other request is not taken. -/
def jobService (binding : Binding) : Editor.PackageService where
  name := LspApi.serviceName
  start id request :=
    match LspApi.Request.ofPackage? request with
    | some request => orElse (started binding id request) false
    | none => pure false
  take id request := do
    match LspApi.Request.ofPackage? request with
    | none =>
      return .error (.refused "not a request of the service lsp")
    | some typed =>
      match ← orElse (binding.take id) none with
      | some text =>
        return Codec.reply typed text
      | none =>
        return .error (.refused "lsp had no reply for the request")
  cancel id := discard <| orElse (binding.withdraw id) false
  flush id := orElse (binding.flush id) ()

end Lsp
