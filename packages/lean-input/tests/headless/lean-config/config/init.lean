-- Config's additions to the method `lean`: `\to` overrides the shipped
-- `→` with `⟶`, and `\ok`, a key the shipped table has not, gives `✓`.
import Editor
import InputMethodsApi

open Editor

def setup : SetupM Unit := do
  inputMethodAbbrev "lean" "\\to" "⟶"
  inputMethodAbbrev "lean" "\\ok" "✓"
