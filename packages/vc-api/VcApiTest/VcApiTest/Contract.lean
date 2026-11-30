import VcApi
import VcApiTest.Check
import VcApiTest.Contract
import VcApiTest.Fake

/-!
# Model tests: `VcApiTest/Contract.lean`

The model tests of the contract of the interface library `vc-api`
(`VcApiTest/Contract.lean`): `versionControlContractFailures`, the
version-control contract run against the model of a repository, `vc-api`'s
fake, each failure with what its property saw; and
`versionControlContractReportChecks`, what a property that does not hold
says (`Property.seen`, `Property.failure`). The git implementation's status read of each property's repository on
the job model is version control's (`VersionControlTest.versionControlGitChecks`),
and the contract over real git `VersionControlTest.Linked.versionControlContractChecks`. The
test driver's root, `VcApiTest/Model.lean`, runs them; its module doc says
what each shows.
-/

namespace VcApiTest

open Editor

/-- The names of the version-control contract's properties
(`VcApiTest/Contract.lean`) that do not hold of the model
(`Model.handle`), each with what it saw (`Property.seen`). -/
def versionControlContractFailures : IO (List String) :=
  pure <|
    VersionControlContract.properties.flatMap fun property =>
      let (held, saw) := (property.seen.run VersionControl.Model.handle property.repository).1
      if held then [] else [s!"the version-control model: {property.failure saw}"]

/-- Whether `part` occurs in `text`. -/
def saysPart (text part : String) : Bool :=
  (text.splitOn part).length > 1

/-- The checks of what the contract's properties say when they do not hold
(`Property.seen`, `Property.failure`). -/
def versionControlContractReportChecks : List Check :=
  [{  name :=
        "the hook refusal, run on a model whose hook says something else, does not hold and says the commit's exit and whole message, HEAD's a.txt and the index's a.txt"
      run := do
        let repository :=
          { VersionControlContract.hookRefusalRepository with
            hook := some "the hook says something else\n" }
        let (held, saw) :=
          (VersionControlContract.hookRefusalSeen.run VersionControl.Model.handle repository).1
        let head : Except VersionControl.Error (Option String) := .ok (some "one\n")
        let index : Option String := some "two\n"
        unless
          !held && saysPart saw "the hook says something else" && saysPart saw "code 1" &&
            saysPart saw s!"{repr head}" &&
            saysPart saw s!"{repr index}" do
          throw (IO.userError s!"held {held}, saw {saw}")
        return true },
    { name :=
        "a property that does not hold is named with what it saw, and one that saw nothing by its name alone"
      run := do
        let property : VersionControlContract.Property :=
          { name := "p", repository := VersionControlContract.hookRefusalRepository
            holds := pure false }
        return property.failure "it saw x" == "p: it saw x" && property.failure "" == "p" &&
            (property.seen.run VersionControl.Model.handle property.repository).1 == (false, "") }]

end VcApiTest
