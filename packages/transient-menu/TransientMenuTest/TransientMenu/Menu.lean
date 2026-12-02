import TransientApi
import TransientApiTest.Contract
import TransientMenu.Menu
import TransientMenuTest.Check

/-!
# Model tests: `TransientMenu/Menu.lean`

The model tests of the menu's text: `menuChecks`. The test driver's root,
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

/-- The checks of the menu's text (`TransientMenu/Menu.lean`), pure. -/
def menuChecks : List Check :=
  [{  name :=
        "with nothing chosen, the menu is the title, then each group's title and its rows: each infix's key, description and value, off or unset, then each suffix's key and description, the keys in notation and padded to the widest"
      run :=
        pure <|
          render twoGroups {} ==
            "Two groups\n" ++ "Arguments\n" ++ "  - s    A switch   --switch (off)\n" ++
                    "  - o    An option  --option= (unset)\n" ++
                  "  x      Run\n" ++
                "More\n" ++
              "  <Tab>  Tab\n" },
    { name := "a switch on reads on, and an option set reads its argument and its value"
      run :=
        pure <|
          let chosen := (({} : Chosen).toggle twoGroups 0).set twoGroups 1 "v"
          (render twoGroups chosen).splitOn "\n" |>.drop 2 |>.take 2 ==
            ["  - s    A switch   --switch (on)", "  - o    An option  --option=v"] },
    { name := "a suffix's row has no value, and the rows follow the groups' order"
      run :=
        pure <|
          let run : Suffix := { key := "x", description := "Run", command := "run" }
          let switch : Infix :=
            { key := "- s", description := "A switch", argument := "--switch", kind := .switch }
          suffixRow twoGroups run == "  x      Run" &&
            ((render twoGroups {}).splitOn "\n").take 6 ==
              ["Two groups", "Arguments", infixRow twoGroups {} 0 switch,
                "  - o    An option  --option= (unset)", suffixRow twoGroups run, "More"] },
    { name :=
        "criterion 4: groups side by side: the title, then each group's title on one line, then their rows side by side, each group's cell padded to its widest line and two spaces, the last unpadded, a shorter group's cell blank, and no line ending in spaces"
      run :=
        pure <|
          render twoGroups {} (columns := true) ==
            "Two groups\n" ++ "Arguments                              More\n" ++
                  "  - s    A switch   --switch (off)       <Tab>  Tab\n" ++
                "  - o    An option  --option= (unset)\n" ++
              "  x      Run\n" },
    { name :=
        "the row count is the number of lines render writes, in either layout, and does not change with the values chosen: 5 side by side and 7 stacked for two groups of three rows and one"
      run :=
        pure <|
          let set := (({} : Chosen).toggle twoGroups 0).set twoGroups 1 ("".pushn 'v' 300)
          let lines (text : String) : Nat :=
            (text.splitOn "\n").length - 1
          rowCount twoGroups true == 5 && rowCount twoGroups false == 7 &&
            [({} : Chosen), set].all fun chosen =>
              [true, false].all fun columns =>
                lines (render twoGroups chosen columns) == rowCount twoGroups columns },
    { name := "a transient of one group draws the same text in either layout, and so does one of none"
      run :=
        pure <|
          let empty : Transient := { name := "none", title := "None", groups := #[] }
          render TransientApiTest.contractTransient {} true ==
              render TransientApiTest.contractTransient {} false &&
            rowCount TransientApiTest.contractTransient true ==
              rowCount TransientApiTest.contractTransient false &&
            render empty {} true == "None\n" && render empty {} false == "None\n" &&
            rowCount empty true == 1 && rowCount empty false == 1 },
    { name := "the contract's transient, as its menu opens: its three rows"
      run :=
        pure <|
          render TransientApiTest.contractTransient {} ==
            "Contract\n" ++ "Arguments\n" ++ "  - s  A switch   --switch (off)\n" ++
                "  - o  An option  --option= (unset)\n" ++
              "  x    Record\n" }]

end TransientMenuTest
