-- No config: the method `lean` the package `lean-input` registers is the
-- latest method registered, so `toggle-input-method` turns it on.
import Editor

open Editor

def setup : SetupM Unit :=
  pure ()
