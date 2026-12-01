import Editor
open Editor

-- Nothing of config's own: the default layout and the Vim scheme that
-- ships, whose tables bind `<PrimaryPress>` in each state to evil's
-- `pointer-set-cursor`.

def setup : SetupM Unit := do
  pure ()
