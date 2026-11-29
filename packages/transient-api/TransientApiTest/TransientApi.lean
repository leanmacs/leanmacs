import Editor.Command.Call
import Editor.Config.Packages
import Editor.Extension
import Editor.Package
import Editor.Test.Driver
import Editor.Test.Hosted
import Editor.Test.Keys
import TransientApi
import TransientApiTest.Contract
import TransientApiTest.Fake

/-!
# Model tests: `TransientApi.lean`

The tests of the interface package's data and codec, its `define`, its fake
and its contract check. The test driver's root, `TransientApiTest/Model.lean`,
runs them.
-/

namespace TransientApiTest

open Editor
open Editor.Test
open TransientApi

/-- Whether every check of the contract over `package` holds. -/
def keeps (package : Package) : Bool :=
  (contractChecks package).all (·.2)

/-- The sentences of the contract over `package` that do not hold. -/
def failing (package : Package) : List String :=
  ((contractChecks package).filter (!·.2)).map (·.1)

/-- A transient of two groups: the switch `- s` and the option `- o` in
the first, the switch `- v` and the suffix `x` in the second. -/
def twoGroups : Transient :=
  { name := "two", title := "Two"
    groups :=
      #[{ title := "First"
          infixes :=
            #[{ key := "- s", description := "S", argument := "--s", kind := .switch },
              { key := "- o", description := "O", argument := "--o=", kind := .option }] },
        { title := "Second"
          infixes := #[{ key := "- v", description := "V", argument := "--v", kind := .switch }]
          suffixes := #[{ key := "x", description := "X", command := "run" }] }] }

/-- `twoGroups` with its suffix's key replaced by `key`. -/
def withSuffixKey (key : String) : Transient :=
  { twoGroups with
    groups :=
      twoGroups.groups.modify 1 fun group =>
        { group with suffixes := #[{ key, description := "X", command := "run" }] } }

/-- A call handed `arguments`. -/
def callWith (arguments : List Argument) : Option Call :=
  (onTextModel (EditorState.initial ⟨640, 480⟩)).bind fun state =>
    (state.focusedTarget?).map fun target => { target, arguments }

/-- The checks of `transient-api`, each with what must hold as a sentence. -/
def transientApiChecks : List (String × Bool) :=
  let empty : Chosen := {}
  [("the name the interface declares is transient-open, and the quit keys are Escape and q",
      names == #["transient-open"] && openName == "transient-open" &&
        quitKeys == ["<Escape>", "q"]),
    ("a transient's infixes and suffixes are every group's, in order",
      twoGroups.infixes.map (·.key) == #["- s", "- o", "- v"] &&
        twoGroups.suffixes.map (·.key) == #["x"]),
    ("a switch toggled is on, its argument handed, and toggled again is off; an option set holds its value after its argument, and set to nothing is unset",
      let on := empty.toggle twoGroups 0
      let set := empty.set twoGroups 1 "v"
      on.arguments == #["--s"] && (on.toggle twoGroups 0).arguments == #[] &&
        on.value? twoGroups 0 == some "--s" &&
        empty.value? twoGroups 0 == none &&
        set.arguments == #["--o=v"] &&
        set.value? twoGroups 1 == some "v" &&
        (set.set twoGroups 1 "").arguments == #[]),
    ("the arguments chosen keep the order the infixes are declared in, whatever order they were chosen in; an index of the wrong kind or of no infix changes nothing",
      let chosen := ((empty.toggle twoGroups 2).set twoGroups 1 "w").toggle twoGroups 0
      chosen.arguments == #["--s", "--o=w", "--v"] &&
        chosen.callArguments == [.str "--s", .str "--o=w", .str "--v"] &&
        empty.toggle twoGroups 1 == empty &&
        empty.set twoGroups 0 "x" == empty &&
        empty.toggle twoGroups 9 == empty),
    ("a suffix decodes its call: the strings of its arguments in order, whether a switch was on, and an option's value",
      match callWith [.str "--s", .nat 3, .str "--o=w"] with
      | some call =>
        (Chosen.ofCall call).arguments == #["--s", "--o=w"] && Chosen.switchOn call "--s" &&
          !Chosen.switchOn call "--v" &&
          Chosen.optionValue? call "--o=" == some "w" &&
          Chosen.optionValue? call "--x=" == none
      | none => false),
    ("a well-formed transient has no problem; each malformed one names its first: an empty name, a key that is not keys, a key string naming no keys, a key used twice, a key that is a prefix of another, and a quit key",
      twoGroups.problem? == none &&
        ({ twoGroups with name := "" } : Transient).problem? == some "a transient has no name" &&
        (withSuffixKey "C-").problem?.map (·.startsWith "two: the key `C-` is not keys") ==
          some true &&
        (withSuffixKey "").problem? == some "two: a key string names no keys" &&
        (withSuffixKey "- s").problem? == some "two: the key `- s` is used twice" &&
        (withSuffixKey "-").problem? == some "two: the key `-` is a prefix of the key `- s`" &&
        (withSuffixKey "q").problem? ==
          some "two: the key `q` closes a transient and cannot be bound in one" &&
        (withSuffixKey "<Escape>").problem? ==
          some "two: the key `<Escape>` closes a transient and cannot be bound in one"),
    ("the choice of a name is the latest transient of that name",
      let later := { twoGroups with title := "Later" }
      Transient.choose #[twoGroups, contractTransient, later] "two" == some later &&
        Transient.choose #[twoGroups] "none" == none),
    ("define registers the transient at the point and a command under its name; a malformed transient is refused, with its problem",
      let defining : Package := { name := "defining", setup := define twoGroups }
      (Package.registered defining).commands.map (·.name) == #["two"] &&
        hostedAsked (hostedRegistry #[defining]) (Extension.named Transient (·.name) "two") ==
          some (some twoGroups) &&
        hostedRefusal (define { twoGroups with name := "" }) == some "a transient has no name"),
    ("a transient's command with no implementation registered says so, and captures nothing",
      match hostedDriver #[probe] with
      | some driver =>
        let ran := hostedRan driver (invoke contractName)
        ran.loop.state.echo == s!"{contractName}: no transient implementation" &&
          ran.loop.state.capture == none
      | none => false),
    ("the fake keeps the contract: every check of it holds", keeps fake),
    ("a package that registers nothing fails the contract, with the check for transient-open false",
      let missing : Package := { name := "missing", setup := pure () }
      !keeps missing &&
        (contractChecks missing).any fun (sentence, held) =>
          !held && (sentence.splitOn "`transient-open`, a name").length > 1),
    ("a package whose suffixes are handed no arguments fails the contract on the switch's and the option's checks and no other",
      let argumentless := fakeWith "argumentless" fun _ => []
      (failing argumentless).length == 2 &&
        (failing argumentless).all fun sentence =>
          (sentence.splitOn "is handed to the suffix").length > 1)]

end TransientApiTest
