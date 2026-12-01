-- Config's entries of the table of which buffers start with a method on:
-- Markdown buffers start with `lean`, and the shipped entry for Lean
-- buffers is removed, by a later entry of none.
import Editor
import InputMethodsApi

open Editor

def setup : SetupM Unit := do
  inputMethodIn (.language "markdown") "lean"
  noInputMethodIn (.language "lean")
