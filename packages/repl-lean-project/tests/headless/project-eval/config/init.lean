import Editor
open Editor

-- The fixture's config declares nothing the REPL needs: the backend
-- `lean-project` runs its repl in the project beside this config.
def setup : SetupM Unit :=
  pure ()
