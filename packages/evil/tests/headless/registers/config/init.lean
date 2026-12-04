import Editor
open Editor

-- A config that registers nothing, so the registers the scripts beside it
-- put from are evil's own, read off the editor's kill ring.
def setup : SetupM Unit :=
  pure ()
