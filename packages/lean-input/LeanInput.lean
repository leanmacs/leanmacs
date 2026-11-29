import Editor.Json
import InputMethodsApi
import LeanInput.Abbreviations

/-!
# The input method `lean`

Lean's abbreviation table as an input method
(`docs/design/keymaps-and-modes.md`, "Input methods"): the method `lean`
(`name`), shown as `λ` (`short`), whose entries are the members of the
vendored abbreviations file (`LeanInput/Abbreviations.lean`), each name
with the leader `\` in front (`leader`) and its value the one translation.
`\to` gives `→`, `\la` `λ`, and `\l` `←`, as upstream maps them. A value
may hold the cursor marker `$CURSOR` (`⟨$CURSOR⟩` for `\<>`), which the
engine reads (`InputMethodsApi.Translation.ofText`).

- **Reading the file** (`entriesOf`): with the core's `Editor.Json`, since
  `Lean.Data.Json` is outside config's closure. A document that does not
  parse or is not an object is refused, and so is a member that is not a
  string, by its name.
- **When** (`parsed`, `method`): both are top-level constants, so the parse
  and the trie are made once, when the module is initialised. A refusal
  leaves the method with no entry, which the checks catch.

Pinned by `LeanInputTest.leanInputChecks`, and the vendored table as
registered by `LeanInputTest.abbreviationsChecks`.
-/

namespace LeanInput

open Editor

/-- The method's name, by which a buffer turns it on. -/
def name : String :=
  "lean"

/-- The method's short name, which the mode line shows while it is on. -/
def short : String :=
  "λ"

/-- The leader, typed before every abbreviation. -/
def leader : String :=
  "\\"

/-- Why an abbreviations file that is not a JSON object is refused. -/
def notAnObject : String :=
  "the abbreviations file is not a JSON object"

/-- Why the abbreviation `member` of an abbreviations file is refused when
its value is not a string. -/
def notAString (member : String) : String :=
  s!"the abbreviation {member.quote} is not a string"

/-- The entries of the abbreviations file `source`, in order: each member's
name with the leader in front, and its value the one translation. Refused
for a document that does not parse or is not an object, and for a member
that is not a string, by its name. -/
def entriesOf (source : String) : Except String (Array InputMethodsApi.Entry) := do
  let document ←
    match Json.parse source.toUTF8 with
    | .ok document =>
      pure document
    | .error reason =>
      throw s!"the abbreviations file does not parse: {reason}"
  let .object members := document | throw notAnObject
  members.mapM fun (member, value) =>
      match value with
      | .string translation => pure { keys := leader ++ member, translations := #[translation] }
      | _ => throw (notAString member)

/-- The entries of the vendored file, or why it gives none. -/
def parsed : Except String (Array InputMethodsApi.Entry) :=
  entriesOf Abbreviations.source

/-- The method `lean`, its trie built once from the vendored file's
entries; no entry when the file is refused, which the checks catch. -/
def method : InputMethodsApi.Method :=
  { name, short, entries := parsed.toOption.getD #[] }

/-- The shipped entry of the table of which buffers a method starts on:
buffers of the language `lean` start with the method `lean` on. Config's
`noInputMethodIn (.language "lean")` turns that off. -/
def leanActivation : InputMethodsApi.Activation :=
  { scope := .language "lean", method := some name }

end LeanInput
