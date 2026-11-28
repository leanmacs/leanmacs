import LspApi.Server

/-!
# Lean's language server, the shipped entry

The server the package `lsp` registers at `lsp-api`'s point `LspApi.Server`
(`Lsp.setup`, `Lsp/Session.lean`): Lean's, `lake serve`, rooted at the
nearest directory that holds `lakefile.toml` or `lakefile.lean`
(`docs/design/language-servers.md`, "Sessions from Lean, as built").

- **`lake`** is a bare name, looked up on the `PATH` the child gets, so
  elan's proxy runs the toolchain the project pins.
- **Config replaces it** by registering its own server of the language
  `lean`, and adds a language by registering a server of another: the
  point is a choice by language, the latest registered winning
  (`LspApi.Server.choose`).

Pinned by `LspTest.leanChecks`.
-/

namespace Lsp

/-- Lean's language server: `lake serve`, rooted at the nearest directory
holding `lakefile.toml` or `lakefile.lean`. -/
def leanServer : LspApi.Server :=
  { language := "lean", program := "lake", arguments := #["serve"]
    root := { markers := #["lakefile.toml", "lakefile.lean"] } }

end Lsp
