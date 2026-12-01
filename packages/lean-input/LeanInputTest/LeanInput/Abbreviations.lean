import Editor.Extension
import Editor.Json
import Editor.Setup
import Editor.Test.Hosted
import InputMethodsApi
import LeanInput.Compiled
import LeanInputTest.Check

/-!
# Model tests: `LeanInput/Abbreviations.lean`

The tests of the vendored table as the package registers it:
`abbreviationsChecks`. They read the vendored file themselves, with their
own `include_str`, resolved at build time against this module's path, so
they read nothing at run time and depend on no working directory. The
registered table is the one a host makes of the package, read through the
kit's hosted registry (`Editor.Test.hostedRegistry`), with config installed
after it as a reload installs it. The test driver's root,
`LeanInputTest/Model.lean`, runs them.
-/

namespace LeanInputTest

open Editor
open Editor.Test

/-- The vendored file, as this module reads it. -/
def vendored : String :=
  include_str "../../upstream/abbreviations.json"

/-- The members of the vendored file, as `Editor.Json` reads it; none when
it is no object. -/
def members : Option (Array (String × Json.Value)) :=
  match Json.parse vendored.toUTF8 with
  | .ok (.object members) => some members
  | _ => none

/-- The method `lean` as the values registered by the package, then by
`config`, make it. -/
def resolvedLean (config : SetupM Unit := pure ()) : Option InputMethodsApi.Method.Resolved :=
  (hostedAsked (hostedRegistry #[LeanInput.package] config)
        (Extension.values InputMethodsApi.Method)).bind
    fun values => InputMethodsApi.Method.resolve values "lean"

/-- The text of the first translation of `keys` in `resolved`. -/
def firstOf (resolved : Option InputMethodsApi.Method.Resolved) (keys : String) : Option String :=
  (resolved.bind (·.complete? keys)).bind fun translations => (translations[0]?).map (·.text)

/-- The checks of the vendored table (`LeanInput/Abbreviations.lean`). -/
def abbreviationsChecks : List Check :=
  [{  name :=
        "the vendored file is one object of 1,865 members, every one a string, none holding the cursor marker twice, and the package parses it"
      run :=
        pure <|
          (members.any fun members =>
              members.size == 1865 &&
                members.all fun
                  | (_, .string value) => (value.splitOn InputMethodsApi.cursorMarker).length ≤ 2
                  | _ => false) &&
            LeanInput.parsed.toOption.isSome },
    { name :=
        "every member of the vendored file is an entry of the registered lean table, its keys the leader and the member's name and its translation the member's value, and the table has no other entry"
      run :=
        pure <|
          match members, resolvedLean with
          | some members, some resolved =>
            resolved.layers.size == 1 && (resolved.layers.map (·.size)) == #[members.size] &&
              members.all fun
                | (name, .string value) =>
                  resolved.complete? (LeanInput.leader ++ name) ==
                    some #[InputMethodsApi.Translation.ofText value]
                | _ => false
          | _, _ => false },
    { name := "the registered lean table gives \\to → →, \\la → λ, \\. → ·, \\x → × and \\l → ←"
      run :=
        let lean := resolvedLean
        pure
          (firstOf lean "\\to" == some "→" && firstOf lean "\\la" == some "λ" &&
            firstOf lean "\\." == some "·" &&
            firstOf lean "\\x" == some "×" &&
            firstOf lean "\\l" == some "←") },
    { name := "\\<> is ⟨⟩ with the cursor 1 character back, between the brackets"
      run :=
        pure ((resolvedLean.bind (·.complete? "\\<>")) == some #[{ text := "⟨⟩", back := 1 }]) },
    { name :=
        "with config's inputMethodAbbrev \"lean\" \"\\\\to\" \"⟶\" and inputMethodAbbrev \"lean\" \"\\\\ok\" \"✓\", the resolved lean table gives \\to → ⟶ and \\ok → ✓, while \\N keeps ℕ, the short name stays λ, and the shipped table alone has no \\ok"
      run :=
        let config : SetupM Unit := do
          inputMethodAbbrev "lean" "\\to" "⟶"
          inputMethodAbbrev "lean" "\\ok" "✓"
        let configured := resolvedLean config
        pure
          (firstOf configured "\\to" == some "⟶" && firstOf configured "\\ok" == some "✓" &&
            firstOf configured "\\N" == some "ℕ" &&
            configured.map (·.short) == some "λ" &&
            firstOf resolvedLean "\\ok" == none &&
            firstOf resolvedLean "\\to" == some "→") }]

end LeanInputTest
