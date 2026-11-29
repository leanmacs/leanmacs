-- A config abbreviation of the method `lean` with empty keys, which
-- `inputMethodAbbrev` refuses, and so the reload.
import Editor
import InputMethodsApi

open Editor

def setup : SetupM Unit :=
  inputMethodAbbrev "lean" "" "ℕ"
