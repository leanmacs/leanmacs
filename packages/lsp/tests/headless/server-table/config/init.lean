import Editor
import LspApi
open Editor

-- A config that adds a language server for TOML, `taplo lsp stdio`, rooted
-- at the nearest directory holding `taplo.toml`, beside the Lean server the
-- package lsp ships: the language-to-server table is read from config.
def setup : SetupM Unit :=
  Extension.add
    ({ language := "toml", program := "taplo", arguments := #["lsp", "stdio"]
       root := { markers := #["taplo.toml"] } } : LspApi.Server)
