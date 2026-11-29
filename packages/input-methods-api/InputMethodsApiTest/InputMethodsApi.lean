import Editor.Extension
import Editor.InputMethod.Composing
import Editor.Package
import Editor.Setup
import Editor.Test.Hosted
import InputMethodsApi
import InputMethodsApiTest.Contract
import InputMethodsApiTest.Fake

/-!
# Model tests: `InputMethodsApi.lean`

The tests of the interface package's extension point readers, its names,
its fake and its contract check. The test driver's root,
`InputMethodsApiTest/Model.lean`, runs them.
-/

namespace InputMethodsApiTest

open Editor
open Editor.Test

/-- Whether every check of the contract over `package` holds. -/
def keeps (package : Package) : Bool :=
  (contract package).all (·.2)

/-- A package named `name` that registers a command, saying nothing, under
each of `names`. -/
def registering (name : String) (names : Array String) : Package :=
  { name
    setup :=
      for command in names do
        Editor.command command (pure ()) }

/-- A method named `name`, shown as `short`, of the entries `entries`, each
keys with one translation. -/
def methodOf (name short : String) (entries : List (String × String)) : InputMethodsApi.Method :=
  { name, short
    entries :=
      entries.toArray.map fun (keys, translation) => { keys, translations := #[translation] } }

/-- The merge of the values of `name` among `values` that phase 2 made of
them, the model the layered lookups are held to: every value of the name
contributes its entries in registration order, a later entry of the same
keys replacing an earlier one where it stood. -/
def merged (values : Array InputMethodsApi.Method) (name : String) : Array InputMethodsApi.Entry :=
  (values.filter (·.name == name)).foldl
    (fun (entries : Array InputMethodsApi.Entry) method =>
      method.entries.foldl
        (fun entries entry =>
          match entries.findIdx? (·.keys == entry.keys) with
          | some index => entries.set! index entry
          | none => entries.push entry)
        entries)
    #[]

/-- Every prefix of every key of `values`' entries, with keys no entry
starts: what the layered lookups are probed at. -/
def probes (values : Array InputMethodsApi.Method) : List String :=
  let keys := values.toList.flatMap fun method => method.entries.toList.map (·.keys)
  (keys.flatMap fun keys =>
      (List.range (keys.length + 1)).map fun n => String.ofList (keys.toList.take n)) ++
    ["\\zz", "q"]

/-- Whether the lookups over `resolved`'s layers agree, at every probe, with
a table of `merged values name`. -/
def agrees (values : Array InputMethodsApi.Method) (name : String) : Bool :=
  match InputMethodsApi.Method.resolve values name with
  | none => false
  | some resolved =>
    let table := InputMethodsApi.Table.ofEntries (merged values name)
    (probes values).all fun keys =>
      resolved.complete? keys == table.complete? keys &&
        resolved.extends? keys == table.extends? keys

/-- An entries-only value of `name`, as config's `inputMethodAbbrev` registers
one: no short name, one entry. -/
def additionOf (name keys translation : String) : InputMethodsApi.Method :=
  { name, short := "", entries := #[{ keys, translations := #[translation] }] }

/-- The values at `InputMethodsApi.Method` once config's `setup` is installed
as a reload installs it, over no package. -/
def registeredBy (setup : SetupM Unit) : Option (Array InputMethodsApi.Method) :=
  hostedAsked (hostedRegistry #[] setup) (Extension.values InputMethodsApi.Method)

/-- The checks of `input-methods-api`, each with what must hold as a
sentence. -/
def inputMethodsApiChecks : List (String × Bool) :=
  let first := methodOf "tex" "1" [("\\a", "α"), ("\\b", "β")]
  let other := methodOf "other" "O" [("\\a", "a")]
  let second := methodOf "tex" "2" [("\\a", "A"), ("\\c", "γ"), ("\\bb", "ββ")]
  let empty : InputMethodsApi.Method :=
    { name := "tex", short := "3", entries := #[{ keys := "\\b", translations := #[] }] }
  [("a value's table is its entries' trie, and resolving builds none: the resolved layers are the values' own tables of that name, latest first",
      first.table == InputMethodsApi.Table.ofEntries first.entries &&
        (InputMethodsApi.Method.resolve #[first, other, second] "tex").map (·.layers) ==
          some #[second.table, first.table]),
    ("a method resolves to the latest value's short name and name, and a name no value has resolves to none",
      (InputMethodsApi.Method.resolve #[first, other, second] "tex").map
            (fun r => (r.name, r.short)) ==
          some ("tex", "2") &&
        (InputMethodsApi.Method.resolve #[first, other] "gone").isNone),
    ("the layered lookups agree with a table of the merged entries: a later entry of the same keys replaces an earlier one, new keys join, other names are left out, and an entry with no translations replaces one that had some",
      agrees #[first, other, second] "tex" && agrees #[first, other, second, empty] "tex" &&
        agrees #[first, other] "other" &&
        (InputMethodsApi.Method.resolve #[first, other, second, empty] "tex").bind
            (·.complete? "\\b") ==
          some #[]),
    ("an entries-only value keeps the latest non-empty short name, and latest? passes over it",
      (InputMethodsApi.Method.resolve #[first, other, additionOf "tex" "\\n" "ℕ"] "tex").map
            (·.short) ==
          some "1" &&
        (InputMethodsApi.Method.latest? #[first, other, additionOf "tex" "\\n" "ℕ"]).map (·.name) ==
          some "other" &&
        (InputMethodsApi.Method.resolve #[additionOf "lean" "\\n" "ℕ"] "lean").map (·.short) ==
          some "" &&
        (InputMethodsApi.Method.latest? #[additionOf "lean" "\\n" "ℕ"]).isNone),
    ("the latest method is the one of the name registered last, resolved over every value of that name; none with none registered",
      InputMethodsApi.Method.latest? #[first, other, second] ==
          InputMethodsApi.Method.resolve #[first, other, second] "tex" &&
        (InputMethodsApi.Method.latest? #[first, other]).map (·.name) == some "other" &&
        (InputMethodsApi.Method.latest? #[]).isNone),
    ("inputMethodAbbrev registers one entries-only value of its method",
      registeredBy (inputMethodAbbrev "lean" "\\N" "ℕ") == some #[additionOf "lean" "\\N" "ℕ"]),
    ("inputMethodAbbrev with empty keys is refused with a message naming the entry",
      hostedRefusal (inputMethodAbbrev "lean" "" "ℕ") ==
        some "the input method abbreviation lean \"\" \"ℕ\" is refused: its keys are empty"),
    ("inputMethodAbbrev with an empty method name, a translation that is empty without its marker, or one with two markers is refused with a message naming the entry",
      hostedRefusal (inputMethodAbbrev "" "\\N" "ℕ") ==
          some
            "the input method abbreviation  \"\\\\N\" \"ℕ\" is refused: its method's name is empty" &&
        hostedRefusal (inputMethodAbbrev "lean" "\\c" "$CURSOR") ==
          some
            "the input method abbreviation lean \"\\\\c\" \"$CURSOR\" is refused: its translation is empty" &&
        hostedRefusal (inputMethodAbbrev "lean" "\\c" "a$CURSORb$CURSOR") ==
          some
            "the input method abbreviation lean \"\\\\c\" \"a$CURSORb$CURSOR\" is refused: its translation holds the cursor marker more than once"),
    ("inputMethodIn registers one Activation with its scope and method, and noInputMethodIn one with its scope and none",
      hostedAsked
          (hostedRegistry #[]
            (do
              inputMethodIn (.language "markdown") "lean"
              noInputMethodIn (.language "lean")))
          (Extension.values InputMethodsApi.Activation) ==
        some
          #[{ scope := .language "markdown", method := some "lean" },
            { scope := .language "lean", method := none }]),
    ("an empty scope name, and inputMethodIn with an empty method name, are refused with a message naming the entry",
      hostedRefusal (inputMethodIn (.language "") "lean") ==
          some
            "the input method entry language \"\" \"lean\" is refused: its scope names nothing" &&
        hostedRefusal (inputMethodIn (.mode "") "lean") ==
          some "the input method entry mode \"\" \"lean\" is refused: its scope names nothing" &&
        hostedRefusal (noInputMethodIn (.language "")) ==
          some "the input method entry language \"\" is refused: its scope names nothing" &&
        hostedRefusal (inputMethodIn (.language "markdown") "") ==
          some
            "the input method entry language \"markdown\" \"\" is refused: its method's name is empty"),
    ("the names the interface declares are the core's input-method-key and toggle-input-method, in that order",
      InputMethodsApi.names == #["input-method-key", "toggle-input-method"] &&
        InputMethodsApi.keyName == InputMethod.keyCommand),
    ("the fake keeps the contract: every check of it holds", keeps fake),
    ("a package that registers nothing fails the contract, with every check false",
      (contract (registering "missing" #[])).all fun (_, held) => !held),
    ("a package whose toggle does nothing fails the contract on the toggle and keeps it on the names",
      let idle := registering "idle" InputMethodsApi.names
      let checks := contract idle
      !keeps idle && (checks.take InputMethodsApi.names.size).all (·.2) &&
        (checks.drop InputMethodsApi.names.size).all fun (_, held) => !held)]

end InputMethodsApiTest
