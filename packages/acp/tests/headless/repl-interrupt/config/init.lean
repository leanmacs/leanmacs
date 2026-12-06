import Editor
open Editor

-- A config that registers nothing, so the REPL's backend is acp's own for
-- Claude Code, drawn by the default view.
def setup : SetupM Unit :=
  pure ()
