import Editor.Job.Contract.Stepped
import Editor.PackageService

/-!
# Model tests: support: Packages

A package's service as the model tests run it: a reply type of a
package's own (`CountReply`), the model of a service that counts
(`countModel`), and its fake's spec (`countSpec`), which the stepped runner
over the fake (`JobContract.PackageStepped`,
`Editor/Job/Contract/Stepped.lean`) runs. Its two users
are the model tests of the runner (`ModelTest/Editor/Job/Runner.lean`,
`packageServiceChecks`) and those of the protocol contract
(`ModelTest/Editor/Job/ProtocolContract.lean`), whose package runs replay
on the protocol's model.
-/

namespace ModelTest

open Editor
open Editor.Test

/-- A package's reply type: a count. Every package reply is a named type
of the package's that derives `TypeName`. -/
structure CountReply where
  /-- The count. -/
  value : Nat
  deriving TypeName, DecidableEq, Repr

/-- The name of the service that counts. -/
def countService : String :=
  "count"

/-- The request that asks the service that counts for the count after `n`. -/
def countAfter (n : Nat) : PackageRequest :=
  { service := countService, operation := "next", arguments := [.nat n] }

/-- The model of the service that counts: `next` of `n` answers `n + 1`,
any other request of it is refused, and it knows no other service. -/
def countModel : PackageModel := fun request =>
  if request.service == countService then
    match request.operation, request.arguments with
    | "next", [.nat n] => some (.ok (.mk (CountReply.mk (n + 1))))
    | _, _ => some (.error (.refused "the count takes next of a number"))
  else none

/-- The fake's spec of the service that counts. -/
def countSpec : Job.FakePackageService.Spec :=
  { name := countService, model := countModel }

/-- Whether `reply` is the count `n`. -/
def countIs (n : Nat) (reply : Dynamic) : Bool :=
  (reply.get? CountReply).any (·.value == n)

end ModelTest
