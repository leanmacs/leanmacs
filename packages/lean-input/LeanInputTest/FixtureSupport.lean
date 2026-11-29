import Editor.Test.Fixture.Support

/-!
# The fixture support of `lean-input`

What `lean-input` brings to the stepped fixture harness of a set that holds
it (`Editor.Test.Fixture.Support`, `lean/Editor/Test/Fixture/Support.lean`):
the setups of its fixtures of which buffers and prompts start with a method
on, each with `@DIR@` the model directory `/fixture` and that fixture's
checked-in files copied there, so its script opens `@DIR@/<file>`. Each
drops its `job ` lines (`Setup.dropJobLines`): the fixtures run on the
harness of the default set and of the fixture set, and in the fixture set
`lsp` follows a shown `.lean` file with a job `lsp-root` of its own, which
the default set has not, so the two runs differ in their job lines alone.
What a fixture shows of its method is in its scenes. The package-set build finds this module by its name and only the fixture
harness's root imports it.
-/

namespace LeanInputTest.FixtureSupport

open Editor.Test.Fixture

/-- The setup of the fixture `fixture` of this package, with each of
`files`, checked in beside its script, copied to `/fixture/<file>`: its
script's path from the repository's root, and the setup. -/
def seeded (fixture : String) (files : Array String) : String × Setup :=
  let directory := s!"packages/lean-input/tests/headless/{fixture}"
  (s!"{directory}/script",
    { directory := some fixtureDirectory
      seeds := files.map fun file => .file s!"{directory}/{file}" s!"{fixtureDirectory}/{file}"
      dropJobLines := true })

/-- The setups of the package's fixtures that open files. -/
def support : Support :=
  { name := "lean-input"
    setups :=
      #[seeded "lean-on" #["arrows.lean", "notes.rs"], seeded "lean-search" #["arrows.lean"],
        seeded "lean-prompt-off" #["arrows.lean"],
        seeded "activation-config" #["notes.md", "arrows.lean"]] }

end LeanInputTest.FixtureSupport
