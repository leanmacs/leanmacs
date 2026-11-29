import Editor.Extension
import Editor.InputMethod.Composing
import Editor.Setup
import InputMethodsApi.Activation
import InputMethodsApi.Table

/-!
# The interface package `input-methods-api`

The interface package of the input methods the editor runs itself
(`docs/design/extension-points.md`, "Three layers";
`docs/design/keymaps-and-modes.md`, "Input methods"): the contract between
the default package `input-methods`, which implements it, and whatever
registers a method or reaches one of its commands by name.

## The extension point

A method is registered at the extension point `Method`
(`Editor/Extension.lean`, `Extension.add`): its name, its short name, which
the mode line shows, and its table, each entry a key sequence, as the text
its keys print, with one or more translations (`InputMethodsApi/Table.lean`;
a translation may hold the cursor marker `$CURSOR`). Each value carries the
trie of its entries (`Method.table`), built once, when the value is made:
at a package's registration, or at the config reload that runs the
`setup`.

It is a **hook, merged by name** (`Method.resolve`): every value of a name
contributes, a later value's entry for the same keys replacing an earlier
one and new keys joining. Resolving builds nothing: it layers the values'
tries, latest first (`Method.Resolved`), and a lookup asks the first layer
with an entry of the keys (`Resolved.complete?`), or whether any layer has a
longer one (`Resolved.extends?`), which is that merge. So a package's method
can be extended or overridden by config with no new mechanism.

A value with an empty short name is **entries-only**: it adds to a method
and names none. The resolved short name is the latest non-empty one, and
`Method.latest?`, what the toggle turns on, passes over entries-only
values, so an abbreviation in config neither blanks the mode line nor
changes which method the toggle turns on. A name that has only
entries-only values resolves, with the short name `""`, but the toggle never
picks it.

## Config's entries

`Editor.inputMethodAbbrev method keys translation`, a setup operation,
registers one entries-only value of `method` with one entry, its `keys` the
full key sequence, leader included (`inputMethodAbbrev "lean" "\\N" "ℕ"`).
Config's values come after every package's, so its entry overrides the
shipped one of the same keys, and a later call for the same keys replaces
an earlier one. It refuses the `setup`, and so the reload, with a message
naming the entry (`abbrevRefused`) for an empty method name, empty keys, a
translation that is empty once its marker is removed, and one holding the
marker more than once.

`Editor.inputMethodIn scope method` registers an entry of the table that
turns `method` on in buffers of `scope` (`inputMethodIn (.language
"markdown") "lean"`), and `Editor.noInputMethodIn scope` one that turns
none on there, which removes a package's entry: it is the latest match.
Each refuses the `setup` with a message naming the entry
(`activationRefused`) for an empty scope name, and `inputMethodIn` also for
an empty method name.

## Which buffers a method starts on

A buffer's method is decided when its major mode is entered, by the table
at the extension point `Activation` (`InputMethodsApi/Activation.lean`):
each value a scope, a major mode or a language, and the method it turns on
there, or none. It is a hook where the latest match wins
(`Activation.chosen`), so config's entry wins over a package's. The whole
decision is `Activation.decide`: a buffer's toggle, when it has one, wins
over the table, and the chosen name is resolved over the registered
methods (`Method.resolve`). The default package `input-methods` applies it
when a mode is entered, writing the buffer's value only while it is unset,
and its toggle turns the table's method on before the latest one.

## The names

The two names `input-methods` registers commands under (`names`), which the
contract check holds an implementation to:

- `keyName`, the core's `InputMethod.keyCommand` (`input-method-key`): the
  command the loop runs for each key routed to the buffer's method;
- `toggleName` (`toggle-input-method`): turns on in the buffer the method
  the table chooses for it, else the latest method registered, or turns
  the buffer's method off.

Its test library publishes a fake (`InputMethodsApiTest.fake`), a package
that registers a small method (`InputMethodsApiTest.table`), and the
contract check every implementation runs (`InputMethodsApiTest.contract`).
-/

namespace InputMethodsApi

/-- An input method, as registered at its extension point: a hook merged by
name (`resolve`). -/
structure Method where
  /-- The method's name, by which a buffer turns it on. -/
  name : String
  /-- Its short name, which the mode line shows while it is on; empty for a
  value that only adds entries to the method ("The extension point", in the
  module docs). -/
  short : String
  /-- Its table. -/
  entries : Array Entry
  /-- The trie of `entries`, built once, when the value is made. -/
  table : Table := Table.ofEntries entries
  deriving BEq, Repr, TypeName

/-- A method as the values of its name make it ("The extension point", in
the module docs): its name, the latest non-empty short name, and the tries
of those values, latest first. -/
structure Method.Resolved where
  /-- The method's name. -/
  name : String
  /-- The latest non-empty short name of the values of the name; empty when
  every value is entries-only. -/
  short : String
  /-- The tries of the values of the name, the latest first. -/
  layers : Array Table
  deriving BEq, Repr

/-- The method of `name` the registered `values` make ("The extension
point", in the module docs): the tries of every value of the name, latest
first, and the latest non-empty short name. It builds nothing. None when no
value has the name. -/
def Method.resolve (values : Array Method) (name : String) : Option Method.Resolved :=
  let named := (values.filter (·.name == name)).reverse
  if named.isEmpty then none
  else
    some
      { name
        short := ((named.find? (!·.short.isEmpty)).map (·.short)).getD ""
        layers := named.map (·.table) }

/-- The method of the latest value registered with a non-empty short name,
resolved over every value of that name (`resolve`): what the toggle turns
on. None with none registered. -/
def Method.latest? (values : Array Method) : Option Method.Resolved :=
  (values.reverse.find? (!·.short.isEmpty)).bind fun latest => Method.resolve values latest.name

/-- The translations of the entry of exactly `keys` in the first layer that
has one, which may have none: a later value's entry replaces an earlier
one's. -/
def Method.Resolved.complete? (resolved : Method.Resolved) (keys : String) :
    Option (Array Translation) :=
  resolved.layers.findSome? (·.complete? keys)

/-- Whether an entry longer than `keys` starts with them, in any layer. -/
def Method.Resolved.extends? (resolved : Method.Resolved) (keys : String) : Bool :=
  resolved.layers.any (·.extends? keys)

/-- The input method a buffer of `facts` has on ("Which buffers a method
starts on", in the module docs): with a toggle's value, `toggle`, what it
says (`Value.null`, turned off, is none), and the table is not read;
with none, the method `Activation.chosen` names, resolved over `methods`,
with its resolved short name. A name that resolves to no method is
none. -/
def Activation.decide (table : Array Activation) (methods : Array Method) (facts : Activation.Facts)
    (toggle : Option Editor.Value) : Option Editor.InputMethod.Active :=
  match toggle with
  | some value => Editor.InputMethod.Active.decode? value
  | none =>
    (Activation.chosen table facts).bind fun name =>
      (Method.resolve methods name).map fun resolved => { name, short := resolved.short }

/-- What config's entry of the table for `scope`, of the method `method` or
none, is refused with, for `reason`: `the input method entry language ""
"lean" is refused: its scope names nothing`, the names quoted, and the
method left out for an entry of none. -/
def activationRefused (scope : Scope) (method : Option String) (reason : String) : String :=
  let entry :=
    match method with
    | some method => s!"{scope.describe} {method.quote}"
    | none => scope.describe
  s!"the input method entry {entry} is refused: {reason}"

/-- Why an entry of the table whose scope has an empty name is refused. -/
def emptyScope : String :=
  "its scope names nothing"

/-- Why an entry of the table with an empty method name is refused. -/
def emptyMethod : String :=
  "its method's name is empty"

/-- What config's abbreviation `method` `keys` `translation` is refused with,
for `reason`: `the input method abbreviation lean "" "ℕ" is refused: its
keys are empty`, the keys and the translation quoted. -/
def abbrevRefused (method keys translation reason : String) : String :=
  s!"the input method abbreviation {method} {keys.quote} {translation.quote} is refused: {reason}"

/-- Why an abbreviation with an empty method name is refused. -/
def emptyMethodName : String :=
  "its method's name is empty"

/-- Why an abbreviation with empty keys is refused. -/
def emptyKeys : String :=
  "its keys are empty"

/-- Why an abbreviation whose translation is empty once its marker is
removed is refused. -/
def emptyTranslation : String :=
  "its translation is empty"

/-- Why an abbreviation whose translation holds the cursor marker more than
once is refused. -/
def markerTwice : String :=
  "its translation holds the cursor marker more than once"

/-- The name of the command the loop runs for a key routed to the buffer's
input method: the core's (`Editor.InputMethod.keyCommand`). -/
def keyName : String :=
  Editor.InputMethod.keyCommand

/-- The name of the command that turns on in the buffer the method the
table chooses for it, else the latest method registered, or turns the
buffer's method off. -/
def toggleName : String :=
  "toggle-input-method"

/-- Every name this interface declares, in the order the implementation
registers them: the names an implementation must register a command
under, which the contract check holds it to. -/
def names : Array String :=
  #[keyName, toggleName]

end InputMethodsApi

namespace Editor

/-- Adds to the input method `method` the entry of `keys`, the full key
sequence, leader included, giving `translation`, which may hold the cursor
marker once ("Config's entries", in the module docs): an entries-only value
at `InputMethodsApi.Method`. Config's entry overrides a package's of the
same keys, and a later call of the same keys an earlier one. Refuses the
`setup` for an empty method name, empty keys, a translation empty once its
marker is removed and one holding the marker more than once, with a message
naming the entry (`InputMethodsApi.abbrevRefused`). -/
def inputMethodAbbrev (method keys translation : String) : SetupM Unit := do
  let refused (reason : String) : SetupM Unit :=
    throw (InputMethodsApi.abbrevRefused method keys translation reason)
  if method.isEmpty then
    refused InputMethodsApi.emptyMethodName
  else
    if keys.isEmpty then
      refused InputMethodsApi.emptyKeys
    else
      if (translation.splitOn InputMethodsApi.cursorMarker).length > 2 then
        refused InputMethodsApi.markerTwice
      else
        if (InputMethodsApi.Translation.ofText translation).text.isEmpty then
          refused InputMethodsApi.emptyTranslation
        else
          Extension.add
              ({  name := method, short := ""
                  entries := #[{ keys, translations := #[translation] }] } : InputMethodsApi.Method)

end Editor

namespace Editor

/-- Turns the input method `method` on in buffers of `scope` when their
major mode is entered ("Config's entries", in the module docs): a value at
`InputMethodsApi.Activation`. Config's entry wins over a package's that
matches the same buffer, and a later call over an earlier one. Refuses the
`setup` for an empty scope name and an empty method name, with a message
naming the entry (`InputMethodsApi.activationRefused`). -/
def inputMethodIn (scope : InputMethodsApi.Scope) (method : String) : SetupM Unit :=
  if scope.name.isEmpty then
    throw (InputMethodsApi.activationRefused scope (some method) InputMethodsApi.emptyScope)
  else
    if method.isEmpty then
      throw (InputMethodsApi.activationRefused scope (some method) InputMethodsApi.emptyMethod)
    else Extension.add ({ scope, method := some method } : InputMethodsApi.Activation)

/-- Turns no input method on in buffers of `scope` when their major mode is
entered ("Config's entries", in the module docs): a value of none at
`InputMethodsApi.Activation`, which, being the latest match, removes a
package's entry for them. Refuses the `setup` for an empty scope name, with
a message naming the entry (`InputMethodsApi.activationRefused`). -/
def noInputMethodIn (scope : InputMethodsApi.Scope) : SetupM Unit :=
  if scope.name.isEmpty then
    throw (InputMethodsApi.activationRefused scope none InputMethodsApi.emptyScope)
  else Extension.add ({ scope, method := none } : InputMethodsApi.Activation)

end Editor
