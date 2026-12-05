import Evil.SearchOptions
import EvilTest.Check
import EvilTest.Evil.SearchHighlight
import EvilTest.Support.Evil

/-!
# Model tests: `Evil/SearchOptions.lean`

The model tests of `Evil/SearchOptions.lean`: `evilSearchOptionsChecks`.
They assert the state evil's commands set (`EditorState.ignoreCase`,
`EditorState.smartCase`) and that a search reads it when it runs; how the
text port folds is the core's, pinned by its contract's case rows
(`TextContract.caseSearchAnswers`).
-/

namespace EvilTest

open Editor
open Editor.Test

/-- `exHanded` with config's case settings `case`. -/
def caseExHanded (case : SearchCase) : Loop.Keys Vim.Default.scheme :=
  { exHanded with registered := { exHanded.registered with searchCase := case } }

/-- The choices `typed` leaves on `|foo` under config's case settings
`case`: `ignorecase`'s and `smartcase`'s. -/
def caseChoices (typed : String) (case : SearchCase := {}) : Option (Option Bool × Option Bool) :=
  (highlightFed "|foo" typed (caseExHanded case)).map fun driver =>
    (driver.loop.state.ignoreCase, driver.loop.state.smartCase)

/-- `driver` with the command `name` run with `arguments`, as an invocation
no key yielded. -/
def invokedWith (driver : EvilDriver) (name : String) (arguments : List Argument) : EvilDriver :=
  (driver.stepped (driver.loop.invoke driver.handed { command := name, arguments })).1

/-- The checks of `:ignorecase`, `:smartcase` and their commands
(`Evil/SearchOptions.lean`), on the loop's driver over the editor's models,
under the Vim scheme that ships with evil's commands and the kit's ex line
(`exHanded`). -/
def evilSearchOptionsChecks : List Check :=
  [{  name :=
        ":ignorecase and :noignorecase choose ignorecase on and off, :ignorecase! toggles what is in effect, from none and from config's setting, and each says nothing"
      run :=
        pure <|
          caseChoices (exTyped "ignorecase") == some (some true, none) &&
            caseChoices (exTyped "noignorecase") == some (some false, none) &&
            caseChoices (exTyped "ignorecase!") == some (some true, none) &&
            caseChoices (exTyped "ignorecase!") { ignoreCase := true } == some (some false, none) &&
            caseChoices s!"{exTyped "ignorecase"} {exTyped "ignorecase!"}" ==
              some (some false, none) &&
            (highlightFed "|foo" (exTyped "ignorecase")).map (·.loop.state.echo) == some "" },
    { name :=
        ":smartcase and :nosmartcase choose smartcase on and off, and :smartcase! toggles what is in effect, from none and from config's setting"
      run :=
        pure <|
          caseChoices (exTyped "smartcase") == some (none, some true) &&
            caseChoices (exTyped "nosmartcase") == some (none, some false) &&
            caseChoices (exTyped "smartcase!") == some (none, some true) &&
            caseChoices (exTyped "smartcase!") { smartCase := true } == some (none, some false) },
    { name := "ignore-case-mode and smart-case-mode choose by a leading bool and toggle with none"
      run :=
        pure <|
          ((evilDriver "|foo" exHanded).map fun driver =>
              let chosen := invokedWith driver Evil.ignoreCaseModeName [.bool false]
              let toggled := invokedWith chosen Evil.ignoreCaseModeName []
              let smart := invokedWith toggled Evil.smartCaseModeName [.bool true]
              let back := invokedWith smart Evil.smartCaseModeName []
              (chosen.loop.state.ignoreCase, toggled.loop.state.ignoreCase,
                smart.loop.state.smartCase, back.loop.state.smartCase)) ==
            some (some false, some true, some true, some false) },
    { name :=
        "a search reads the settings when it runs, as Vim 9.1 does: in foo Foo foo, /foo then :ignorecase then N lands on Foo, where N without it lands on the first foo"
      run :=
        pure <|
          (highlightFed "|foo Foo foo" s!"/ f o o RET {exTyped "ignorecase"} N").map evilShown ==
              some "foo |Foo foo" &&
            (highlightFed "|foo Foo foo" "/ f o o RET N").map evilShown == some "|foo Foo foo" }]

end EvilTest
