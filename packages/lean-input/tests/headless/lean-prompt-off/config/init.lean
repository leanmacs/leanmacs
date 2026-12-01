-- No config: the table's shipped entry, the language `lean` to the method
-- `lean`, which the package `lean-input` registers, decides.
import Editor

open Editor

def setup : SetupM Unit :=
  pure ()
