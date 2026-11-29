-- The method `test`, whose one entry `\to` gives `→`, registered at the
-- input-method extension point, for the fixture of `.` and `u` after a
-- composed commit under the Vim scheme.
import Editor
import InputMethodsApi

open Editor

def setup : SetupM Unit := do
  Extension.add
    ({ name := "test", short := "T", entries := #[{ keys := "\\to", translations := #["→"] }] } :
      InputMethodsApi.Method)
