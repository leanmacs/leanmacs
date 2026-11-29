import Editor.State

/-!
# Which buffers a method starts on

The table that decides which input method a buffer starts with when its
major mode is entered (`docs/design/keymaps-and-modes.md`, "Which buffers
and prompts start with a method on"): the extension point `Activation`,
each value a scope and the method it turns on there, or none.

## The scope

There is no Lean major mode: every buffer with a language has the major
mode `code`, and a `.lean` file is `code` of the language `lean`. So a
scope is typed (`Scope`):

- `.mode m` matches a buffer whose major mode (`Buffer.major`) is `m`;
- `.language l` matches a buffer whose language (`Buffer.language`) is `l`.

A mode's lineage is not matched: `.mode m` does not match a mode derived
from `m`.

## The rule

It is a **hook where the latest match wins** (`Activation.chosen`): every
value is read, in registration order, and the latest whose scope matches
the buffer decides. Its method, which may be none, is the answer; with no
match the answer is none. Config's values come after every package's, so
config's entry wins over a package's, and a later config call over an
earlier one. An entry of none is how config removes a package's: it is the
latest match, so it decides none.

`Activation.decide` (`InputMethodsApi.lean`, beside `Method.resolve`, which
it resolves the chosen name with) is the whole decision: a buffer's toggle,
when it has one, wins over the table.

Pinned by `InputMethodsApiTest.activationChecks`.
-/

namespace InputMethodsApi

/-- Where an entry of the table applies: buffers of a major mode, or of a
language. -/
inductive Scope where
  /-- The buffers whose major mode is `name`. -/
  | mode (name : String)
  /-- The buffers whose language is `name`. -/
  | language (name : String)
  deriving BEq, Repr

/-- The name the scope matches by. -/
def Scope.name : Scope → String
  | .mode name | .language name => name

/-- The scope as config writes it, its name quoted: `language "lean"`,
`mode "x"`. -/
def Scope.describe : Scope → String
  | .mode name => s!"mode {name.quote}"
  | .language name => s!"language {name.quote}"

/-- An entry of the table: in buffers of `scope`, the method `method` is
on when the buffer's mode is entered, or none is. -/
structure Activation where
  /-- Where it applies. -/
  scope : Scope
  /-- The name of the method it turns on, or none for no method. -/
  method : Option String
  deriving BEq, Repr, TypeName

/-- What the table reads of a buffer: its major mode and its language. -/
structure Activation.Facts where
  /-- The buffer's major mode, if it has one. -/
  major : Option String
  /-- The buffer's language, if it has one. -/
  language : Option String
  deriving BEq, Repr

/-- The facts of `buffer`. -/
def Activation.Facts.of (buffer : Editor.Buffer) : Activation.Facts :=
  { major := buffer.major, language := buffer.language }

/-- Whether `scope` matches a buffer of `facts`. -/
def Scope.matches (scope : Scope) (facts : Activation.Facts) : Bool :=
  match scope with
  | .mode name => facts.major == some name
  | .language name => facts.language == some name

/-- The name of the method the table turns on for a buffer of `facts`
("The rule", in the module docs): the method of the latest entry whose
scope matches, which may be none; none with no match. -/
def Activation.chosen (table : Array Activation) (facts : Activation.Facts) : Option String :=
  (table.findRev? (·.scope.matches facts)).bind (·.method)

end InputMethodsApi
