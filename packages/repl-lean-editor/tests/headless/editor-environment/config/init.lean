import Editor
open Editor

-- The fixture's config declares nothing the REPL needs: the backend
-- `lean-editor` evaluates on the environment of this config, so
-- `fromConfig` is visible to an input.
def fromConfig : Nat := 40

def setup : SetupM Unit :=
  pure ()
