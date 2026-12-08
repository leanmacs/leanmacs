import Lake
open Lake DSL

-- A Lake project whose module `Fixture` defines `foo`, requiring the repl at
-- the tag of the Lean pin (docs/design/repl.md, "The real repl").
package fixture

require repl from git "https://github.com/leanprover-community/repl" @ "v4.35.0"

@[default_target]
lean_lib Fixture
