import TransientApi
import TransientApiTest.Contract
import TransientMenu.Menu
import TransientMenuTest.Check

/-!
# Model tests: `TransientMenu/Menu.lean`

The model tests of the menu's text and spans: `menuChecks`. The test driver's root,
`TransientMenuTest/Model.lean`, runs them.
-/

namespace TransientMenuTest

open TransientApi
open TransientMenu

/-- A transient of two groups, the first with a switch, an option and a
suffix, the second with a suffix whose key is a named key. -/
def twoGroups : Transient :=
  { name := "two", title := "Two groups"
    groups :=
      #[{ title := "Arguments"
          infixes :=
            #[{ key := "- s", description := "A switch", argument := "--switch", kind := .switch },
              { key := "- o", description := "An option", argument := "--option=",
                kind := .option }]
          suffixes := #[{ key := "x", description := "Run", command := "run" }] },
        { title := "More",
          suffixes := #[{ key := "TAB", description := "Tab", command := "tab" }] }] }

/-- `twoGroups` with its switch described in multibyte text, `Ünïcode`,
wider in bytes than in characters. -/
def multibyte : Transient :=
  { twoGroups with
    groups :=
      twoGroups.groups.modify 0 fun group =>
        { group with
          infixes :=
            group.infixes.modify 0 fun declared => { declared with description := "Ünïcode" } } }

/-- `twoGroups` with its option given the words `the words` for the value
`v` and the placeholder `nothing typed`. -/
def labelled : Transient :=
  { twoGroups with
    groups :=
      twoGroups.groups.modify 0 fun group =>
        { group with
          infixes :=
            group.infixes.modify 1 fun declared =>
              { declared with
                labels := #[{ value := "v", text := "the words" }]
                placeholder := some "nothing typed" } } }

/-- An option `- c` (`--c=`) of the candidates `v` and `w`, with the words
`the words` for `v` and the placeholder `nothing typed`. -/
def offeringOption : Infix :=
  { key := "- c", description := "Offering", argument := "--c=", kind := .option
    candidates := #["v", "w"], labels := #[{ value := "v", text := "the words" }]
    placeholder := some "nothing typed" }

/-- A transient whose one infix is `declared`. -/
def holding (declared : Infix) : Transient :=
  { name := "holding", title := "Holding",
    groups := #[{ title := "Arguments", infixes := #[declared] }] }

/-- `labelled` with its switch also given the words `switch words` for
the value `--switch` and the placeholder `switch placeholder`, neither of
which a switch shows. -/
def labelledSwitch : Transient :=
  { labelled with
    groups :=
      labelled.groups.modify 0 fun group =>
        { group with
          infixes :=
            group.infixes.modify 0 fun declared =>
              { declared with
                labels := #[{ value := "--switch", text := "switch words" }]
                placeholder := some "switch placeholder" } } }

/-- A transient of two groups whose option is in the second, the last
column side by side. -/
def lastOption : Transient :=
  { name := "last", title := "Last"
    groups :=
      #[{ title := "Run", suffixes := #[{ key := "x", description := "Run", command := "run" }] },
        { title := "Arguments"
          infixes :=
            #[{ key := "- o", description := "An option", argument := "--option=",
                kind := .option }] }] }

/-- A transient of two groups whose rows apply only while its switch `- s`
is on, hidden otherwise: the option `- o` in the first, beside the switch,
and the suffix `y`, the second group's only row. -/
def conditionalMenu : Transient :=
  { name := "conditional", title := "Conditional"
    groups :=
      #[{ title := "Arguments"
          infixes :=
            #[{ key := "- s", description := "A switch", argument := "--switch", kind := .switch },
              { key := "- o", description := "An option", argument := "--option=", kind := .option
                condition := some { key := "- s" } }] },
        { title := "Extra"
          suffixes :=
            #[{ key := "y", description := "Run", command := "run"
                condition := some { key := "- s" } }] }] }

/-- A transient whose rows after its switch `- w` apply only while it is
on, and are drawn inactive otherwise: the switch `- f`, the option `- o`
and the suffix `y`. -/
def inactiveMenu : Transient :=
  { name := "inactive", title := "Inactive"
    groups :=
      #[{ title := "Arguments"
          infixes :=
            #[{ key := "- w", description := "Where", argument := "--where", kind := .switch },
              { key := "- f", description := "Fresh", argument := "--fresh", kind := .switch
                condition := some { key := "- w", unmet := .inactive } },
              { key := "- o", description := "An option", argument := "--option=", kind := .option
                condition := some { key := "- w", unmet := .inactive } }]
          suffixes :=
            #[{ key := "y", description := "Run", command := "run"
                condition := some { key := "- w", unmet := .inactive } }] }] }

/-- `twoGroups` with long descriptions: `Hands --switch on` on its switch
`- s`, `Runs it` on its suffix `x`, and `Hidden` on a suffix `y` after it,
which applies while `- s` is on and is hidden otherwise. -/
def helped : Transient :=
  { twoGroups with
    groups :=
      twoGroups.groups.modify 0 fun group =>
        { group with
          infixes :=
            group.infixes.modify 0 fun declared =>
              { declared with help := some "Hands --switch on" }
          suffixes :=
            (group.suffixes.modify 0 fun suffix => { suffix with help := some "Runs it" }).push
              { key := "y", description := "Why", command := "run", help := some "Hidden"
                condition := some { key := "- s" } } } }

/-- `inactiveMenu` with the long description `Starts afresh` on its
inactive switch `- f`. -/
def inactiveHelped : Transient :=
  { inactiveMenu with
    groups :=
      inactiveMenu.groups.modify 0 fun group =>
        { group with
          infixes :=
            group.infixes.modify 1 fun declared =>
              { declared with help := some "Starts afresh" } } }

/-- The texts under the spans of `drawn` in the face `face`, in order, each
cut from the text by its bytes. -/
def faced (drawn : Drawn) (face : String) : List String :=
  (drawn.spans.filter (·.face == ⟨face⟩)).toList.map fun span =>
    (String.fromUTF8? (drawn.text.toUTF8.extract span.start span.stop)).getD "<not text>"

/-- Whether the spans of `drawn` are in text order, none overlapping the
next, none empty, none past the text's end and none over a line break. -/
def wellFormed (drawn : Drawn) : Bool :=
  let spans := drawn.spans.toList
  (spans.zip (spans.drop 1)).all (fun (span, next) => span.stop ≤ next.start) &&
    spans.all fun span =>
      span.start < span.stop && span.stop ≤ drawn.text.utf8ByteSize &&
        !(faced { drawn with spans := #[span] } span.face.name).any (·.contains '\n')

/-- The checks of the menu's text and spans (`TransientMenu/Menu.lean`),
pure. -/
def menuChecks : List Check :=
  [{  name :=
        "with nothing chosen, the menu is the title, then each group's title and its rows: each infix's key, description and argument, then each suffix's key and description, the keys in notation and padded to the widest"
      run :=
        pure <|
          render twoGroups {} ==
            "Two groups\n" ++ "Arguments\n" ++ "  - s    A switch   --switch\n" ++
                    "  - o    An option  --option=\n" ++
                  "  x      Run\n" ++
                "More\n" ++
              "  <Tab>  Tab\n" },
    { name := "a switch on reads its argument alone, as off does, and an option set reads its argument and its value"
      run :=
        pure <|
          let chosen := (({} : Chosen).toggle twoGroups 0).set twoGroups 1 "v"
          (render twoGroups chosen).splitOn "\n" |>.drop 2 |>.take 2 ==
            ["  - s    A switch   --switch", "  - o    An option  --option=v"] },
    { name := "a suffix's row has no value, and the rows follow the groups' order"
      run :=
        pure <|
          let run : Suffix := { key := "x", description := "Run", command := "run" }
          let switch : Infix :=
            { key := "- s", description := "A switch", argument := "--switch", kind := .switch }
          (suffixRow twoGroups run).1 == "  x      Run" &&
            ((render twoGroups {}).splitOn "\n").take 6 ==
              ["Two groups", "Arguments", (infixRow twoGroups {} 0 switch).1,
                "  - o    An option  --option=", (suffixRow twoGroups run).1, "More"] },
    { name :=
        "criterion 4: groups side by side: the title, then each group's title on one line, then their rows side by side, each group's cell padded to its widest line and two spaces, the last unpadded, a shorter group's cell blank, and no line ending in spaces"
      run :=
        pure <|
          render twoGroups {} (columns := true) ==
            "Two groups\n" ++ "Arguments                      More\n" ++
                  "  - s    A switch   --switch     <Tab>  Tab\n" ++
                "  - o    An option  --option=\n" ++
              "  x      Run\n" },
    { name :=
        "the row count is the number of lines render writes, in either layout, and does not change with the values chosen: 5 side by side and 7 stacked for two groups of three rows and one"
      run :=
        pure <|
          let set := (({} : Chosen).toggle twoGroups 0).set twoGroups 1 ("".pushn 'v' 300)
          let lines (text : String) : Nat :=
            (text.splitOn "\n").length - 1
          rowCount twoGroups {} true == 5 && rowCount twoGroups {} false == 7 &&
            [({} : Chosen), set].all fun chosen =>
              [true, false].all fun columns =>
                lines (render twoGroups chosen columns) == rowCount twoGroups chosen columns },
    { name := "a transient of one group draws the same text in either layout, and so does one of none"
      run :=
        pure <|
          let empty : Transient := { name := "none", title := "None", groups := #[] }
          render TransientApiTest.contractTransient {} true ==
              render TransientApiTest.contractTransient {} false &&
            rowCount TransientApiTest.contractTransient {} true ==
              rowCount TransientApiTest.contractTransient {} false &&
            render empty {} true == "None\n" && render empty {} false == "None\n" &&
            rowCount empty {} true == 1 && rowCount empty {} false == 1 },
    { name := "the contract's transient, as its menu opens: its three rows"
      run :=
        pure <|
          render TransientApiTest.contractTransient {} ==
            "Contract\n" ++ "Arguments\n" ++ "  - s  A switch   --switch\n" ++
                "  - o  An option  --option=\n" ++
              "  x    Record\n" },
    { name :=
        "criterion 1: every suffix's and infix's key is drawn in transient.key, over its notation alone, in either layout"
      run :=
        pure <|
          faced (draw twoGroups {}) "transient.key" == ["- s", "- o", "x", "<Tab>"] &&
            faced (draw twoGroups {} (columns := true)) "transient.key" ==
              ["- s", "<Tab>", "- o", "x"] },
    { name :=
        "criterion 1: side by side, a later column's spans count the bytes before them, so a multibyte description in the first column leaves the second column's key span over its key"
      run :=
        pure <|
          let drawn := draw multibyte {} (columns := true)
          (((render multibyte {} true).splitOn "\n").drop 2).take 1 ==
              ["  - s    Ünïcode    --switch     <Tab>  Tab"] &&
            faced drawn "transient.key" == ["- s", "<Tab>", "- o", "x"] &&
            faced drawn "transient.inactive-argument" == ["--switch", "--option="] },
    { name :=
        "the spans are in text order, none overlapping, none empty, none past the text and none over a line break, in either layout, chosen or not, with help or without"
      run :=
        pure <|
          let chosen := (({} : Chosen).toggle twoGroups 0).set twoGroups 1 "vé"
          [twoGroups, multibyte, helped].all fun t =>
            [({} : Chosen), chosen].all fun chosen =>
              [true, false].all fun columns =>
                [true, false].all fun help =>
                  wellFormed (draw t chosen columns help) &&
                    (draw t chosen columns help).text == render t chosen columns help &&
                    (draw t chosen columns help).spans == spans t chosen columns help },
    { name :=
        "criterion 3: with help, each drawn row that has a long description is followed by a line of it, indented under the descriptions and unfaced, in either layout; a hidden row and a row with none add no line; the row count is the lines written; without help the menu is what it was"
      run :=
        pure <|
          let on := ({} : Chosen).toggle helped 0
          let lines (text : String) : Nat :=
            (text.splitOn "\n").length - 1
          render helped {} false true ==
              "Two groups\n" ++ "Arguments\n" ++ "  - s    A switch   --switch\n" ++
                          "         Hands --switch on\n" ++
                        "  - o    An option  --option=\n" ++
                      "  x      Run\n" ++
                    "         Runs it\n" ++
                  "More\n" ++
                "  <Tab>  Tab\n" &&
            render helped {} true true ==
              "Two groups\n" ++ "Arguments                      More\n" ++
                      "  - s    A switch   --switch     <Tab>  Tab\n" ++
                    "         Hands --switch on\n" ++
                  "  - o    An option  --option=\n" ++
                "  x      Run\n" ++
              "         Runs it\n" &&
            (((render helped on false true).splitOn "\n").drop 7).take 2 ==
              ["  y      Why", "         Hidden"] &&
            rowCount helped {} false true == 9 && rowCount helped {} true true == 7 &&
            [({} : Chosen), on].all (fun chosen =>
                [true, false].all fun columns =>
                  lines (render helped chosen columns true) == rowCount helped chosen columns true &&
                    lines (render helped chosen columns) == rowCount helped chosen columns &&
                    ["transient.key", "transient.argument", "transient.inactive-argument"].all
                      fun face =>
                      faced (draw helped chosen columns true) face ==
                        faced (draw helped chosen columns) face) &&
            render helped {} false == render twoGroups {} false &&
            render helped {} true == render twoGroups {} true &&
            rowCount helped {} false == rowCount twoGroups {} false &&
            ((render inactiveHelped {} false true).splitOn "\n").contains "       Starts afresh" &&
            faced (draw inactiveHelped {} false true) "transient.inactive-argument" ==
              faced (draw inactiveMenu {} false) "transient.inactive-argument" },
    { name :=
        "criterion 2: a switch that is off is drawn in transient.inactive-argument and one that is on in transient.argument, its row's text the same either way"
      run :=
        pure <|
          let on := ({} : Chosen).toggle twoGroups 0
          [true, false].all fun columns =>
            (faced (draw twoGroups {} columns) "transient.inactive-argument").contains "--switch" &&
              !(faced (draw twoGroups {} columns) "transient.argument").contains "--switch" &&
              (faced (draw twoGroups on columns) "transient.argument").contains "--switch" &&
              !(faced (draw twoGroups on columns) "transient.inactive-argument").contains
                  "--switch" &&
              render twoGroups on columns == render twoGroups {} columns },
    { name :=
        "criterion 3: an option that is set draws its argument in transient.argument and its value in transient.value; one that is unset draws its argument in transient.inactive-argument and no value"
      run :=
        pure <|
          let set := ({} : Chosen).set twoGroups 1 "v"
          [true, false].all fun columns =>
            faced (draw twoGroups set columns) "transient.argument" == ["--option="] &&
              faced (draw twoGroups set columns) "transient.value" == ["v"] &&
              faced (draw twoGroups {} columns) "transient.inactive-argument" ==
                ["--switch", "--option="] &&
              faced (draw twoGroups {} columns) "transient.value" == [] },
    { name :=
        "criterion 3: a set value ending in spaces in the last column side by side has its span stop where its line's trimmed text ends"
      run :=
        pure <|
          let drawn := draw lastOption (({} : Chosen).set lastOption 0 "v  ") (columns := true)
          faced drawn "transient.value" == ["v"] && wellFormed drawn },
    { name :=
        "an option set to a labelled value reads its words in place of --option=<value>, in transient.value, in either layout, and a value no label names reads --option=<value> as before"
      run :=
        pure <|
          let labelledSet := ({} : Chosen).set labelled 1 "v"
          let unnamed := ({} : Chosen).set labelled 1 "w"
          [true, false].all fun columns =>
            let lines (chosen : Chosen) : List String :=
              (render labelled chosen columns).splitOn "\n"
            (lines labelledSet).contains "  - o    An option  the words" &&
              !(((render labelled labelledSet columns).splitOn "--option=").length > 1) &&
              faced (draw labelled labelledSet columns) "transient.value" == ["the words"] &&
              faced (draw labelled labelledSet columns) "transient.argument" == [] &&
              (lines unnamed).contains "  - o    An option  --option=w" &&
              faced (draw labelled unnamed columns) "transient.argument" == ["--option="] &&
              faced (draw labelled unnamed columns) "transient.value" == ["w"] },
    { name :=
        "an unset option with a placeholder reads the placeholder in transient.inactive-argument and no --option=, in either layout"
      run :=
        pure <|
          [true, false].all fun columns =>
            ((render labelled {} columns).splitOn "\n").contains
                "  - o    An option  nothing typed" &&
              !(((render labelled {} columns).splitOn "--option=").length > 1) &&
              faced (draw labelled {} columns) "transient.inactive-argument" ==
                ["--switch", "nothing typed"] &&
              faced (draw labelled {} columns) "transient.value" == [] },
    { name :=
        "the spans stay well formed and the row count unchanged with words and a placeholder, in either layout, set or not"
      run :=
        pure <|
          let lines (text : String) : Nat :=
            (text.splitOn "\n").length - 1
          [({} : Chosen), ({} : Chosen).set labelled 1 "v", ({} : Chosen).set labelled 1 "w"].all
            fun chosen =>
            [true, false].all fun columns =>
              wellFormed (draw labelled chosen columns) &&
                lines (render labelled chosen columns) == rowCount labelled chosen columns &&
                rowCount labelled chosen columns == rowCount twoGroups {} columns },
    { name :=
        "a switch carrying labels and a placeholder shows neither: its row reads --switch in transient.inactive-argument when off and in transient.argument when on, in either layout"
      run :=
        pure <|
          let on := ({} : Chosen).toggle labelledSwitch 0
          [true, false].all fun columns =>
            let lines (chosen : Chosen) : List String :=
              (render labelledSwitch chosen columns).splitOn "\n"
            [({} : Chosen), on].all (fun chosen =>
                (lines chosen).any (·.startsWith "  - s    A switch   --switch") &&
                  !(((render labelledSwitch chosen columns).splitOn "switch words").length > 1) &&
                  !(((render labelledSwitch chosen columns).splitOn "switch placeholder").length >
                      1)) &&
              (faced (draw labelledSwitch {} columns) "transient.inactive-argument").contains
                  "--switch" &&
              !(faced (draw labelledSwitch {} columns) "transient.argument").contains "--switch" &&
              (faced (draw labelledSwitch on columns) "transient.argument").contains "--switch" &&
              !(faced (draw labelledSwitch on columns) "transient.inactive-argument").contains
                  "--switch" &&
              faced (draw labelledSwitch on columns) "transient.value" == [] },
    { name :=
        "a choice's row reads as an option's: --choice=<value> set, its words for a labelled value, its placeholder or --choice= unset, in the same faces"
      run :=
        pure <|
          let bare : Infix := { offeringOption with placeholder := none }
          [offeringOption, bare].all fun option =>
            let choice : Infix := { option with kind := .choice }
            let t := holding choice
            let states : List Chosen := [{}, ({} : Chosen).set t 0 "v", ({} : Chosen).set t 0 "w"]
            (({} : Chosen).set t 0 "w").arguments == #["--c=w"] &&
              states.all fun chosen =>
                infixRow t chosen 0 choice == infixRow (holding option) chosen 0 option &&
                  argumentPieces t chosen 0 choice ==
                    argumentPieces (holding option) chosen 0 option },
    { name :=
        "criterion 1: a row whose condition does not hold and hides is not drawn, and a group whose rows are all hidden is not drawn, its title neither; the row count is the lines written and counts the rows drawn, in either layout; the keys and descriptions keep the widths of every row declared"
      run :=
        pure <|
          let t := conditionalMenu
          let on := ({} : Chosen).toggle t 0
          let lines (text : String) : Nat :=
            (text.splitOn "\n").length - 1
          let has (chosen : Chosen) (columns : Bool) (part : String) : Bool :=
            ((render t chosen columns).splitOn part).length > 1
          [true, false].all (fun columns =>
              !has {} columns "An option" && !has {} columns "Extra" &&
                has on columns "An option" &&
                has on columns "Extra" &&
                rowCount t {} columns < rowCount t on columns &&
                [({} : Chosen), on].all fun chosen =>
                  lines (render t chosen columns) == rowCount t chosen columns &&
                    wellFormed (draw t chosen columns)) &&
            ((render t {}).splitOn "\n")[2]? == some "  - s  A switch   --switch" &&
            ((render t on).splitOn "\n")[2]? == some "  - s  A switch   --switch" &&
            rowCount t {} false == 3 &&
            rowCount t on false == 6 },
    { name :=
        "criterion 1: an inactive row is drawn with the text it has when it applies, its key, description and argument (or value) in transient.inactive-argument and its padding unfaced; when it applies it is drawn in the usual faces"
      run :=
        pure <|
          let t := inactiveMenu
          let fresh : Chosen := { arguments := #["--fresh"] }
          let set : Chosen := { arguments := #["--option=v"] }
          let met (chosen : Chosen) : Chosen :=
            chosen.toggle t 0
          [true, false].all fun columns =>
            faced (draw t {} columns) "transient.inactive-argument" ==
                ["--where", "- f", "Fresh", "--fresh", "- o", "An option", "--option=", "y", "Run"] &&
              faced (draw t {} columns) "transient.key" == ["- w"] &&
              faced (draw t fresh columns) "transient.inactive-argument" ==
                ["--where", "- f", "Fresh", "--fresh", "- o", "An option", "--option=", "y", "Run"] &&
              faced (draw t fresh columns) "transient.argument" == [] &&
              faced (draw t set columns) "transient.inactive-argument" ==
                ["--where", "- f", "Fresh", "--fresh", "- o", "An option", "--option=", "v", "y",
                  "Run"] &&
              faced (draw t set columns) "transient.value" == [] &&
              [({} : Chosen), fresh, set].all fun chosen =>
                render t chosen columns == render t (met chosen) columns &&
                  wellFormed (draw t chosen columns) &&
                  faced (draw t (met chosen) columns) "transient.key" == ["- w", "- f", "- o", "y"] &&
                  faced (draw t (met chosen) columns) "transient.inactive-argument" ==
                    (if chosen == fresh then ["--option="]
                    else if chosen == set then ["--fresh"] else ["--fresh", "--option="]) }]

end TransientMenuTest
