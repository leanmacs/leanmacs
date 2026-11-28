import Editor.Extension
import Editor.Package
import Editor.Test.Hosted
import Lsp.Session
import LspTest.Check

/-!
# Model tests: `Lsp/Lean.lean`

`leanChecks`: the package's setup (`Lsp.setup`), read as a host installs
it (`Config.State.ofPackages`, through the kit's `hostedRegistry`),
registers Lean's `lake serve` at `LspApi.Server`, which the choice finds for
`lean`; a later package's `lean` server replaces it, and its `toml` server
is the one chosen for `toml`. The test driver's root, `LspTest/Model.lean`,
runs them.
-/

namespace LspTest

open Editor
open Editor.Test
open LspApi

/-- The servers `packages` register, in registration order, installed as a
host installs them. -/
def serversOf (packages : Array Package) : Array Server :=
  ((hostedRegistry packages).extensionsAt (TypeName.typeName Server)).filterMap (·.get? Server)

/-- The package `lsp`'s setup, with no service: the library alone. -/
def lspSetup : Package :=
  { name := "lsp", setup := Lsp.setup }

/-- A server of `language` running `program`, rooted at `marker`. -/
def serverOf (language program marker : String) : Server :=
  { language, program, root := { markers := #[marker] } }

/-- A package that registers a `lean` server of its own and a `toml` one,
after `lsp`, as config's are. -/
def laterServers : Package :=
  { name := "later"
    setup := do
      Extension.add (serverOf "lean" "/opt/lean/bin/lake" "lakefile.toml")
      Extension.add (serverOf "toml" "taplo" "taplo.toml") }

/-- The checks of the shipped server (`Lsp/Lean.lean`). -/
def leanChecks : List Check :=
  [{  name :=
        "lsp's setup registers lake serve, rooted at lakefile.toml or lakefile.lean, and the choice finds it for lean and nothing for toml"
      run :=
        pure <|
          let servers := serversOf #[lspSetup]
          servers == #[Lsp.leanServer] &&
            (Server.choose servers "lean").map (·.command "/work/example") ==
              some { program := "lake", arguments := #["serve"], directory := "/work/example" } &&
            Lsp.leanServer.root.markers == #["lakefile.toml", "lakefile.lean"] &&
            (Server.choose servers "toml").isNone },
    { name :=
        "a later package's lean server replaces lake serve, and its toml server is the one chosen for toml"
      run :=
        pure <|
          let servers := serversOf #[lspSetup, laterServers]
          (Server.choose servers "lean").map (·.program) == some "/opt/lean/bin/lake" &&
            (Server.choose servers "toml").map (·.program) == some "taplo" }]

end LspTest
