import Editor.Extension
import Editor.InputMethod.Composing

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
its keys print, with one or more translations. It is a **hook, merged by
name** (`Method.resolve`): every value of a name contributes, in
registration order, a later value's entry for the same keys replacing an
earlier one, and the short name is the latest value's. So a package's
method can be extended or overridden by config with no new mechanism.

## The names

The two names `input-methods` registers commands under (`names`), which the
contract check holds an implementation to:

- `keyName`, the core's `InputMethod.keyCommand` (`input-method-key`): the
  command the loop runs for each key routed to the buffer's method;
- `toggleName` (`toggle-input-method`): turns the latest method registered
  on in the buffer, or turns the buffer's method off.

Its test library publishes a fake (`InputMethodsApiTest.fake`), a package
that registers a small method (`InputMethodsApiTest.table`), and the
contract check every implementation runs (`InputMethodsApiTest.contract`).
-/

namespace InputMethodsApi

/-- An entry of a method's table: the key sequence, as the text its keys
print (`\to`), and its translations, the first the one committed by
default. -/
structure Entry where
  /-- The keys, as the text they print. -/
  keys : String
  /-- The translations, in the order they are offered. -/
  translations : Array String
  deriving BEq, Repr

/-- An input method, as registered at its extension point: a hook merged by
name (`resolve`). -/
structure Method where
  /-- The method's name, by which a buffer turns it on. -/
  name : String
  /-- Its short name, which the mode line shows while it is on. -/
  short : String
  /-- Its table. -/
  entries : Array Entry
  deriving BEq, Repr, TypeName

/-- The method of `name` the registered `values` make, in registration
order ("The extension point", in the module docs): every value of the name
contributes its entries, a later entry for the same keys replacing an
earlier one where that stood, and the short name is the latest value's.
None when no value has the name. -/
def Method.resolve (values : Array Method) (name : String) : Option Method :=
  let named := values.filter (·.name == name)
  named.back?.map fun latest =>
    { latest with
      entries :=
        named.foldl
          (fun (entries : Array Entry) method =>
            method.entries.foldl
              (fun entries entry =>
                match entries.findIdx? (·.keys == entry.keys) with
                | some index => entries.set! index entry
                | none => entries.push entry)
              entries)
          #[] }

/-- The method of the name registered last, resolved over every value of
that name (`resolve`): what the toggle turns on. None with none
registered. -/
def Method.latest? (values : Array Method) : Option Method :=
  values.back?.bind fun latest => Method.resolve values latest.name

/-- The name of the command the loop runs for a key routed to the buffer's
input method: the core's (`Editor.InputMethod.keyCommand`). -/
def keyName : String :=
  Editor.InputMethod.keyCommand

/-- The name of the command that turns the latest method on in the buffer,
or turns the buffer's method off. -/
def toggleName : String :=
  "toggle-input-method"

/-- Every name this interface declares, in the order the implementation
registers them: the names an implementation must register a command
under, which the contract check holds it to. -/
def names : Array String :=
  #[keyName, toggleName]

end InputMethodsApi
