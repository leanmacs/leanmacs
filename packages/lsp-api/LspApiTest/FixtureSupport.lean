import Editor.Test.Fixture.Support
import LspApiTest.Fake

/-!
# The fixture support of `lsp-api`

What `lsp-api` brings to the stepped fixture harness of a set that holds it
(`Editor.Test.Fixture.Support`, `lean/Editor/Test/Fixture/Support.lean`):
the fake of its service `lsp`, made afresh for each run over the contract's
script (`Fake.fresh Fake.canonical`), so a package's stepped fixture whose
job starts a session talks to the fake as a stepped check does. The
package-set build finds this module by its name and only the fixture
harness's root imports it, so no editor links the fake.
-/

namespace LspApiTest.FixtureSupport

/-- The fake of `lsp`, over the canonical script, for each run. -/
def support : Editor.Test.Fixture.Support :=
  { name := "lsp-api", fakes := #[Fake.fresh Fake.canonical] }

end LspApiTest.FixtureSupport
