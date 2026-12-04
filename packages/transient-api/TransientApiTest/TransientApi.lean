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

/-- `twoGroups` with a long description on its switch `- s` and on its
suffix `x`, which stays open. -/
def helpedGroups : Transient :=
  { twoGroups with
    groups :=
      (twoGroups.groups.modify 0 fun group =>
            { group with
              infixes :=
                group.infixes.modify 0 fun declared =>
                  { declared with help := some "S, longer" } }).modify
        1 fun group =>
        { group with
          suffixes :=
            group.suffixes.modify 0 fun suffix =>
              { suffix with
                stayOpen := true, help := some "X, longer" } } }

/-- `twoGroups` with its option given words for two values and a
placeholder. -/
def labelledGroups : Transient :=
  { twoGroups with
    groups :=
      twoGroups.groups.modify 0 fun group =>
        { group with
          infixes :=
            group.infixes.modify 1 fun declared =>
              { declared with
                labels := #[{ value := "a", text := "first" }, { value := "b", text := "second" }]
                placeholder := some "none yet" } } }

/-- A choice `- c` (`--c=`) of the candidates `red`, `green` and `blue`,
with the words `Blue` for `blue`, forced to cycle. -/
def choiceInfix : Infix :=
  { key := "- c", description := "C", argument := "--c=", kind := .choice
    candidates := #["red", "green", "blue"], labels := #[{ value := "blue", text := "Blue" }]
    pick := .cycle }

/-- `twoGroups` with its option given the candidates `main` and `topic`, and
`choiceInfix` after the switch `- v` in its second group: the choice is the
infix of index 3. -/
def choiceGroups : Transient :=
  { twoGroups with
    groups :=
      (twoGroups.groups.modify 0 fun group =>
            { group with
              infixes :=
                group.infixes.modify 1 fun declared =>
                  { declared with candidates := #["main", "topic"] } }).modify
        1 fun group => { group with infixes := group.infixes.push choiceInfix } }

/-- `choiceGroups` with its choice offering `candidates` instead. -/
def choiceOffering (candidates : Array String) : Transient :=
  { choiceGroups with
    groups :=
      choiceGroups.groups.modify 1 fun group =>
        { group with
          infixes := group.infixes.modify 1 fun declared => { declared with candidates } } }

/-- `choiceGroups` with its option offering `candidates` instead. -/
def optionOffering (candidates : Array String) : Transient :=
  { choiceGroups with
    groups :=
      choiceGroups.groups.modify 0 fun group =>
        { group with
          infixes := group.infixes.modify 1 fun declared => { declared with candidates } } }

/-- `twoGroups` with conditional rows: `- v` applies while `- o` is `w`,
hidden otherwise; a switch `- c` (`--c`, the infix of index 3) after it
applies while `- v` is on, inactive otherwise, a chain; and a suffix `y`
applies while `- s` is on, hidden otherwise. -/
def conditionalGroups : Transient :=
  { twoGroups with
    groups :=
      twoGroups.groups.modify 1 fun group =>
        { group with
          infixes :=
            (group.infixes.modify 0 fun declared =>
                  { declared with condition := some { key := "- o", test := .equals "w" } }).push
              { key := "- c", description := "C", argument := "--c", kind := .switch
                condition := some { key := "- v", unmet := .inactive } }
          suffixes :=
            group.suffixes.push
              { key := "y", description := "Y", command := "run"
                condition := some { key := "- s" } } } }

/-- `conditionalGroups` with the condition of its infix `key` replaced by
`condition`. -/
def conditioningInfix (key : String) (condition : Option Condition) : Transient :=
  { conditionalGroups with
    groups :=
      conditionalGroups.groups.map fun group =>
        { group with
          infixes :=
            group.infixes.map fun declared =>
              if declared.key == key then { declared with condition } else declared } }

/-- `conditionalGroups` with the condition of its suffix `key` replaced by
`condition`. -/
def conditioningSuffix (key : String) (condition : Option Condition) : Transient :=
  { conditionalGroups with
    groups :=
      conditionalGroups.groups.map fun group =>
        { group with
          suffixes :=
            group.suffixes.map fun suffix =>
              if suffix.key == key then { suffix with condition } else suffix } }

/-- The name of `gatedTransient`. -/
def gatedName : String :=
  "gated"

/-- A transient whose rows, but one, apply only while its switch `- g`
(`--g`) is on, hidden otherwise: the switch `- s` (`--s`), the choice `- c`
(`--c=`), forced to cycle through `a` and `b`, the option `- o` (`--o=`)
and the suffix `x`, which runs the contract probe's recorder. -/
def gatedTransient : Transient :=
  let gated : Option Condition := some { key := "- g" }
  { name := gatedName, title := "Gated"
    groups :=
      #[{ title := "Gated"
          infixes :=
            #[{ key := "- g", description := "G", argument := "--g", kind := .switch },
              { key := "- s", description := "S", argument := "--s", kind := .switch
                condition := gated },
              { key := "- c", description := "C", argument := "--c=", kind := .choice
                candidates := #["a", "b"], pick := .cycle, condition := gated },
              { key := "- o", description := "O", argument := "--o=", kind := .option
                condition := gated }]
          suffixes :=
            #[{ key := "x", description := "X", command := recorderName, condition := gated }] }] }

/-- The driver of the fake beside the contract probe and a package that
defines `gatedTransient`, `C-t` opening it, once the keys `text` are
pressed, every job settled. -/
def gatedOnFake (text : String) : Option TestDriver :=
  let gating : Package := { name := "gating", setup := define gatedTransient }
  (hostedDriver #[fake, probe, gating] [("C-t", invoke gatedName)]).map fun driver =>
    hostedSettled (fedTo driver (presses text)).1

/-- A provider that ignores the state: it adds a group holding the suffix
`y` and opens with the option `--o=` set to `i`. -/
def addingProvider : Provider :=
  { name := "adding"
    compute := fun _ t =>
      pure
        { transient :=
            { t with
              groups :=
                t.groups.push
                  { title := "Added",
                    suffixes := #[{ key := "y", description := "Y", command := "run" }] } }
          initial := { arguments := #["--o=i"] } } }

/-- A provider that renames the transient it is handed and drops its
provider: the name and the provider are forced back. -/
def renamingProvider : Provider :=
  { name := "renaming",
    compute := fun _ t =>
      pure
        {
          transient :=
            { t with
              name := "other", provider := none } } }

/-- A provider that adds a second suffix `x`, a malformed transient. -/
def doublingProvider : Provider :=
  { name := "doubling"
    compute := fun _ t =>
      pure
        {
          transient :=
            { t with
              groups :=
                t.groups.push
                  { title := "Again",
                    suffixes := #[{ key := "x", description := "X", command := "run" }] } } } }

/-- A package that registers the test providers at the point. -/
def providing : Package :=
  { name := "providing"
    setup := do
      Extension.add addingProvider
      Extension.add renamingProvider
      Extension.add doublingProvider }

/-- The values `quitRemembering` kept when a quit key closed each
transient, by name: unscoped, for the session. -/
def quitRememberedStore : Store (Array (String × Array String)) :=
  { name := "transient-quit-remembered", version := 1, initial := #[]
    encode := fun entries =>
      .list
        (entries.toList.map fun (name, arguments) =>
          .list [.str name, .list (arguments.toList.map Value.str)])
    decode := fun
      | .list entries =>
        entries.toArray.mapM fun (entry : Value) =>
          match entry with
          | .list [.str name, .list arguments] =>
            (arguments.toArray.mapM fun (argument : Value) =>
                  match argument with
                  | .str text => some text
                  | _ => none).map
              (name, ·)
          | _ => none
      | _ => none }

/-- An implementation that remembers what the contract forbids: the fake,
but its quit keys keep the values chosen for the transient's name
(`quitRememberedStore`), and a transient opened again starts with them. -/
def quitRemembering : Package :=
  let remembered : EditorM (Array (String × Array String)) := do
    return (← editorState).workspaces.getUnscoped quitRememberedStore
  { name := "quit-remembering"
    setup := do
      commandWith openName fun call => do
          fakeOpen call
          let some opened := (← editorState).workspaces.getUnscoped fakeStore | return
          if let some (_, arguments) := (← remembered).find? (·.1 == opened.name) then
            Workspace.setUnscoped fakeStore (some { opened with chosen := { arguments } })
      commandWith recomputeName fakeRecompute
      commandWith fakeToggleName fakeToggle
      commandWith fakeCycleName fakeCycle
      commandWith fakeAskName fakeAsk
      commandWith fakeSetName fakeSet
      commandWith fakeRunName (fakeRunWith fun t chosen => (chosen.handed t).callArguments)
      commandWith fakeQuitName fun call => do
          if let some opened := (← editorState).workspaces.getUnscoped fakeStore then
            Workspace.setUnscoped quitRememberedStore
                (((← remembered).filter (·.1 != opened.name)).push
                  (opened.name, opened.chosen.arguments))
          fakeQuit call }

/-- An implementation that closes what the contract keeps open: the fake,
but every suffix closes the transient, a stay-open one included. -/
def stayClosing : Package :=
  { name := "stay-closing"
    setup := do
      commandWith openName fakeOpen
      commandWith recomputeName fakeRecompute
      commandWith fakeToggleName fakeToggle
      commandWith fakeCycleName fakeCycle
      commandWith fakeAskName fakeAsk
      commandWith fakeSetName fakeSet
      commandWith fakeRunName fun call => do
          if let some opened := (← editorState).workspaces.getUnscoped fakeStore then
            let closing : Transient :=
              { opened.transient with
                groups :=
                  opened.transient.groups.map fun group =>
                    { group with
                      suffixes :=
                        group.suffixes.map fun suffix => { suffix with stayOpen := false } } }
            Workspace.setUnscoped fakeStore (some { opened with transient := closing })
          fakeRunWith (fun t chosen => (chosen.handed t).callArguments) call
      commandWith fakeQuitName fakeQuit }

/-- A call handed `arguments`. -/
def callWith (arguments : List Argument) : Option Call :=
  (onTextModel (EditorState.initial ⟨640, 480⟩)).bind fun state =>
    (state.focusedTarget?).map fun target => { target, arguments }

/-- The checks of `transient-api`, each with what must hold as a sentence. -/
def transientApiChecks : List (String × Bool) :=
  let empty : Chosen := {}
  [("the names the interface declares are transient-open and transient-recompute, the quit keys are Escape and q, the save key is C-x C-s and the help key is ?",
      names == #["transient-open", "transient-recompute"] && openName == "transient-open" &&
        recomputeName == "transient-recompute" &&
        quitKeys == ["<Escape>", "q"] &&
        saveKeys == ["C-x C-s"] &&
        helpKeys == ["?"]),
    ("a transient, its provider's name, its options' words and placeholders, its infixes' candidates, how a choice is picked, its rows' conditions, each test and each unmet, its suffixes that stay open and its rows' long descriptions included, is the transient its tree decodes to; a tree of another shape decodes to none",
      [twoGroups, { twoGroups with provider := some "p" }, contractTransient, labelledGroups,
              helpedGroups, choiceGroups, choiceOffering #[], conditionalGroups,
              conditioningSuffix "y"
                (some { key := "- o", test := .equals "w", unmet := .inactive }),
              { choiceGroups with
                groups :=
                  choiceGroups.groups.modify 1 fun group =>
                    { group with
                      infixes :=
                        group.infixes.modify 1 fun declared => { declared with pick := .auto } } },
              { choiceGroups with
                groups :=
                  choiceGroups.groups.modify 1 fun group =>
                    { group with
                      infixes :=
                        group.infixes.modify 1 fun declared =>
                          { declared with pick := .complete } } }].all
          (fun t => Transient.decode? t.encode == some t) &&
        Transient.decode? (.nat 1) == none),
    ("values carried to a recomputed transient keep those its infixes still declare, in its order",
      let fewer : Transient :=
        { twoGroups with
          groups :=
            twoGroups.groups.modify 0 fun group => { group with infixes := group.infixes.take 1 } }
      (({ arguments := #["--s", "--o=w", "--v"] } : Chosen).keptFor fewer).arguments ==
        #["--s", "--v"]),
    ("define with a provider registers the transient naming it and the provider under the transient's name; without one the transient names none",
      let defining : Package :=
        { name := "defining", setup := define twoGroups (provider := some addingProvider) }
      let registry := hostedRegistry #[defining]
      twoGroups.provider == none &&
        hostedAsked registry (Extension.named Transient (·.name) "two") ==
          some (some { twoGroups with provider := some "two" }) &&
        hostedAsked registry ((·.map (·.name)) <$> Extension.named Provider (·.name) "two") ==
          some (some "two") &&
        hostedAsked registry ((·.map (·.name)) <$> Extension.named Provider (·.name) "adding") ==
          some none),
    ("computing a transient: with no provider it is the declaration with no values; with a registered provider it is what the provider computed, its name kept; a provider named but not registered, and a computed transient that is malformed, are refused with the problem",
      match callWith [] with
      | some call =>
        let registry := hostedRegistry #[providing]
        let computed (provider : Option String) : Option (Option Provided × Option String) :=
          (hostedAsked registry (({ twoGroups with provider } : Transient).computeIn call)).map fun
            | .ok provided => (some provided, none)
            | .error problem => (none, some problem)
        let added : Transient :=
          { twoGroups with
            provider := some "adding"
            groups :=
              twoGroups.groups.push
                { title := "Added",
                  suffixes := #[{ key := "y", description := "Y", command := "run" }] } }
        computed none == some (some { transient := twoGroups }, none) &&
          computed (some "adding") ==
            some (some { transient := added, initial := { arguments := #["--o=i"] } }, none) &&
          computed (some "renaming") ==
            some (some { transient := { twoGroups with provider := some "renaming" } }, none) &&
          computed (some "absent") == some (none, some "two: no provider named absent") &&
          computed (some "doubling") == some (none, some "two: the key `x` is used twice")
      | none => false),
    ("an option's words for a value are the first label of that value; a value no label names has none",
      let declared : Infix :=
        { key := "- o", description := "O", argument := "--o=", kind := .option
          labels :=
            #[{ value := "a", text := "first" }, { value := "b", text := "second" },
              { value := "a", text := "again" }] }
      declared.label? "a" == some "first" && declared.label? "b" == some "second" &&
        declared.label? "c" == none &&
        ({ declared with labels := #[] } : Infix).label? "a" == none),
    ("a choice cycles from unset to its first candidate, through each, and from its last to unset; a value it does not offer goes to the first; a choice with no candidates, or an index of no choice, is unchanged",
      let t := choiceGroups
      let one := empty.cycle t 3
      let two := one.cycle t 3
      let three := two.cycle t 3
      let four := three.cycle t 3
      let stray : Chosen := { arguments := #["--c=purple"] }
      one.value? t 3 == some "red" && one.arguments == #["--c=red"] &&
        two.value? t 3 == some "green" &&
        three.value? t 3 == some "blue" &&
        four.value? t 3 == none &&
        four.arguments == #[] &&
        (four.cycle t 3).value? t 3 == some "red" &&
        (stray.cycle t 3).value? t 3 == some "red" &&
        empty.cycle (choiceOffering #[]) 3 == empty &&
        stray.cycle (choiceOffering #[]) 3 == stray &&
        empty.cycle t 0 == empty &&
        empty.cycle t 1 == empty &&
        empty.cycle t 9 == empty),
    ("a choice set to one of its candidates holds it, handed as --choice=<value>; set to a value it does not offer is unchanged; set to nothing is unset; an option set to any text holds it",
      let t := choiceGroups
      let green := empty.set t 3 "green"
      green.arguments == #["--c=green"] && green.value? t 3 == some "green" &&
        empty.set t 3 "purple" == empty &&
        green.set t 3 "purple" == green &&
        (green.set t 3 "").arguments == #[] &&
        (empty.set t 1 "other").arguments == #["--o=other"] &&
        choiceInfix.accepts "red" &&
        choiceInfix.accepts "" &&
        !choiceInfix.accepts "purple" &&
        ({ choiceInfix with kind := .option } : Infix).accepts "purple" &&
        ({ choiceInfix with kind := .switch } : Infix).accepts "purple" &&
        Infix.Kind.valued .option &&
        Infix.Kind.valued .choice &&
        !Infix.Kind.valued .switch),
    ("a choice cycles when forced to, completes when forced to, and with auto cycles up to the implementation's limit; a switch or option never cycles",
      choiceInfix.cycles 2 && choiceInfix.cycles 3 &&
        !({ choiceInfix with pick := .complete } : Infix).cycles 3 &&
        !({ choiceInfix with pick := .complete } : Infix).cycles 10 &&
        ({ choiceInfix with pick := .auto } : Infix).cycles 3 &&
        !({ choiceInfix with pick := .auto } : Infix).cycles 2 &&
        !({ choiceInfix with
                  kind := .option, pick := .cycle } :
                Infix).cycles
            10 &&
        !({ choiceInfix with
                  kind := .switch, pick := .cycle } :
                Infix).cycles
            10),
    ("an infix's completion candidates are its candidates in order, each with the words of its value as its annotation; an infix with no candidates is asked with no source",
      choiceInfix.completionCandidates ==
          #[{ text := "red" }, { text := "green" },
            { text := "blue", annotation := some "Blue" }] &&
        (match choiceInfix.sources with
        | [.given source] =>
          source.name == choiceInfix.description && source.category == transientValueCategory
        | _ => false) &&
        ({ choiceInfix with candidates := #[] } : Infix).completionCandidates.isEmpty &&
        ({ choiceInfix with candidates := #[] } : Infix).sources.isEmpty &&
        transientValueCategory == "transient-value"),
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
    ("a well-formed transient has no problem; each malformed one names its first: an empty name, a key that is not keys, a key string naming no keys, a key used twice, a key that is a prefix of another, a quit key, an infix that offers an empty value and one that offers a value twice; a choice with no candidates has no problem",
      choiceGroups.problem? == none && (choiceOffering #[]).problem? == none &&
        (optionOffering #["a", ""]).problem? == some "two: the infix `- o` offers an empty value" &&
        (choiceOffering #[""]).problem? == some "two: the infix `- c` offers an empty value" &&
        (optionOffering #["a", "b", "a"]).problem? ==
          some "two: the infix `- o` offers the value `a` twice" &&
        (choiceOffering #["red", "red"]).problem? ==
          some "two: the infix `- c` offers the value `red` twice" &&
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
    ("a key that is a save key, a prefix of one or begins with one is refused, since it saves a transient's values; a key that only shares a save key's first stroke is not",
      let refused (key : String) : Bool :=
        (withSuffixKey key).problem? ==
          some s!"two: the key `{key}` saves a transient's values and cannot be bound in one"
      refused "C-x C-s" && refused "C-x" && refused "C-x C-s a" &&
        (withSuffixKey "C-x a").problem? == none),
    ("a key that is the help key, a prefix of it or begins with it is refused, since it shows a transient's help; a key whose later stroke is the help key is not",
      let refused (key : String) : Bool :=
        (withSuffixKey key).problem? ==
          some s!"two: the key `{key}` shows a transient's help and cannot be bound in one"
      refused "?" && refused "? a" && (withSuffixKey "- ?").problem? == none),
    ("the choice of a name is the latest transient of that name",
      let later := { twoGroups with title := "Later" }
      Transient.choose #[twoGroups, contractTransient, later] "two" == some later &&
        Transient.choose #[twoGroups] "none" == none),
    ("a row with no condition always applies; one conditioned on an infix being set applies while it is on or has any value; one conditioned on a value applies only while the infix has exactly that value; one conditioned on a row that does not apply does not apply, whatever that row's value; an index of no row does not apply",
      let t := conditionalGroups
      let all : Chosen := { arguments := #["--s", "--o=w", "--v"] }
      let otherValue : Chosen := { arguments := #["--o=x", "--v"] }
      let valueAlone : Chosen := { arguments := #["--o=w"] }
      let onO : Condition := { key := "- o" }
      t.applying empty == #[true, true, false, false] &&
        t.applying all == #[true, true, true, true] &&
        t.applying otherValue == #[true, true, false, false] &&
        t.applying valueAlone == #[true, true, true, false] &&
        t.applying ({ arguments := #["--o=w", "--v"] } : Chosen) == #[true, true, true, true] &&
        t.infixApplies all 3 &&
        !t.infixApplies otherValue 3 &&
        !t.infixApplies all 9 &&
        t.suffixApplies empty 0 &&
        !t.suffixApplies empty 1 &&
        t.suffixApplies all 1 &&
        !t.suffixApplies all 9 &&
        onO.holdsOver twoGroups { arguments := #["--o=x"] } #[true, true, true] &&
        !onO.holdsOver twoGroups empty #[true, true, true] &&
        !onO.holdsOver twoGroups { arguments := #["--o=x"] } #[true, false, true] &&
        ({ key := "- s" } : Condition).holdsOver twoGroups { arguments := #["--s"] }
          #[true, true, true] &&
        !({ key := "- s", test := .equals "--s" } : Condition).holdsOver twoGroups
            { arguments := #["--s"] } #[true, true, true] &&
        twoGroups.applying all == #[true, true, true]),
    ("a row that does not apply is shown when its condition says inactive and not when it says hide; a row that applies is shown; an index of no row is not",
      let t := conditionalGroups
      t.infixShown empty 0 && !t.infixShown empty 2 && t.infixShown empty 3 &&
        !t.infixApplies empty 3 &&
        t.suffixShown empty 0 &&
        !t.suffixShown empty 1 &&
        t.suffixShown { arguments := #["--s"] } 1 &&
        t.infixShown { arguments := #["--o=w"] } 2 &&
        !t.infixShown empty 9 &&
        !t.suffixShown empty 9 &&
        (conditioningSuffix "y" (some { key := "- s", unmet := .inactive })).suffixShown empty 1),
    ("the arguments handed on are those of the infixes that apply, in declaration order; the values of those that do not stay chosen; with no conditions the arguments handed are the arguments chosen",
      let t := conditionalGroups
      let chosen : Chosen := { arguments := #["--s", "--o=x", "--v"] }
      let worktree : Chosen := { arguments := #["--o=w", "--v", "--c"] }
      (chosen.handed t).arguments == #["--s", "--o=x"] &&
        chosen.arguments == #["--s", "--o=x", "--v"] &&
        (worktree.handed t).arguments == #["--o=w", "--v", "--c"] &&
        (({ arguments := #["--o=x", "--v", "--c"] } : Chosen).handed t).arguments == #["--o=x"] &&
        chosen.handed twoGroups == chosen.keptFor twoGroups &&
        (({ arguments := #["--v", "--s"] } : Chosen).handed twoGroups).arguments ==
          #["--s", "--v"]),
    ("a chain of conditions each on an earlier infix, and a suffix's on any infix, has no problem; a condition on a key that is no infix's, a suffix's among them, on its own row, on an infix declared after it, on a switch having a value, or on the empty value, is a problem, named",
      conditionalGroups.problem? == none &&
        (conditioningSuffix "y" (some { key := "- c" })).problem? == none &&
        (conditioningInfix "- v" (some { key := "- z" })).problem? ==
          some "two: the infix `- v` is conditioned on `- z`, which is no infix" &&
        (conditioningSuffix "y" (some { key := "x" })).problem? ==
          some "two: the suffix `y` is conditioned on `x`, which is no infix" &&
        (conditioningInfix "- v" (some { key := "- v" })).problem? ==
          some "two: the infix `- v` is conditioned on itself" &&
        (conditioningInfix "- s" (some { key := "- o" })).problem? ==
          some "two: the infix `- s` is conditioned on `- o`, declared after it" &&
        (conditioningInfix "- v" (some { key := "- s", test := .equals "a" })).problem? ==
          some "two: the infix `- v` is conditioned on the switch `- s` having a value" &&
        (conditioningSuffix "y" (some { key := "- s", test := .equals "a" })).problem? ==
          some "two: the suffix `y` is conditioned on the switch `- s` having a value" &&
        (conditioningInfix "- v" (some { key := "- o", test := .equals "" })).problem? ==
          some "two: the infix `- v` is conditioned on `- o` having the empty value"),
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
    ("the fake's key of a row that does not apply says so as its command and changes nothing: a switch's, a cycling choice's, an option's and a suffix's, the transient open and its values as they were, the keys still captured and no prompt open; once the row applies, the same keys toggle, cycle and run",
      let opened? (driver : TestDriver) : Option Opened :=
        driver.loop.state.workspaces.getUnscoped fakeStore
      match gatedOnFake "C-t", gatedOnFake "C-t - s", gatedOnFake "C-t - c", gatedOnFake "C-t - o",
        gatedOnFake "C-t x", gatedOnFake "C-t - g - s - c x" with
      | some opened, some toggled, some cycled, some asked, some ran, some applied =>
        (opened? opened).map (·.chosen) == some {} &&
          toggled.loop.state.echo == s!"{fakeToggleName}: S does not apply" &&
          cycled.loop.state.echo == s!"{fakeCycleName}: C does not apply" &&
          asked.loop.state.echo == s!"{fakeAskName}: O does not apply" &&
          ran.loop.state.echo == s!"{fakeRunName}: X does not apply" &&
          [toggled, cycled, asked, ran].all
            (fun driver =>
              opened? driver == opened? opened && captured driver &&
                driver.loop.state.prompt.isNone) &&
          applied.loop.state.echo == "recorded [--g, --s, --c=a] in 0"
      | _, _, _, _, _, _ => false),
    ("a package that registers nothing fails the contract, with the check for transient-open false",
      let missing : Package := { name := "missing", setup := pure () }
      !keeps missing &&
        (contractChecks missing).any fun (sentence, held) =>
          !held && (sentence.splitOn "`transient-open`, a name").length > 1),
    ("a package whose suffixes are handed no arguments fails the contract on the checks that hand arguments to a suffix, the switch's, the option's, the provider's four, the labelled option's, the choices' three, the conditional rows' two and the stay-open suffix's, and no other",
      let argumentless := fakeWith "argumentless" fun _ _ => []
      (failing argumentless).length == 13 &&
        (failing argumentless).all fun sentence => (sentence.splitOn "handed to").length > 1),
    ("a package that remembers the values chosen when a quit key closes the transient fails the contract, on the quit check alone",
      (failing quitRemembering).length == 1 &&
        (failing quitRemembering).all fun sentence => (sentence.splitOn "quit key").length > 1),
    ("a package whose stay-open suffixes close the transient fails the contract, on the stay-open check alone",
      (failing stayClosing).length == 1 &&
        (failing stayClosing).all fun sentence => (sentence.splitOn "stay-open suffix").length > 1),
    ("a config that defines a transient under a package's name replaces it, provider included: the transient opened is config's, the provider's row is not bound and no read is started",
      match
        hostedDriver #[fake, probe] [("C-u", invoke providedName)] (config :=
          define { providedTransient with title := "Config" }) with
      | some driver =>
        let opened := (fedTo driver (presses "C-u")).1
        let refused := hostedSettled (fedTo opened (presses "y")).1
        let ran := hostedSettled (fedTo opened (presses "x")).1
        hostedAsked
              (hostedRegistry #[fake, probe] (define { providedTransient with title := "Config" }))
              (Extension.named Transient (·.name) providedName) ==
            some (some { providedTransient with title := "Config" }) &&
          captured refused &&
          !refused.loop.state.echo.startsWith "recorded" &&
          !opened.pending.any (·.name == probeReadName) &&
          ran.loop.state.echo == "recorded [] in 0"
      | none => false)]

end TransientApiTest
