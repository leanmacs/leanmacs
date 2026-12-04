import KillRingApiTest.Contract
import KillRingApiTest.Fake

/-!
# Model tests: `KillRingApi.lean`

The tests of the interface package's names, its fake and its contract
check. The test driver's root, `KillRingApiTest/Model.lean`, runs them.
-/

namespace KillRingApiTest

open Editor

/-- Whether every check of the contract over `package` holds. -/
def keeps (package : Package) : Bool :=
  (contractChecks package).all (·.2)

/-- The checks of `kill-ring-api`, each with what must hold as a sentence. -/
def killRingApiChecks : List (String × Bool) :=
  [("the names the interface declares: kill-line, kill-region, kill-ring-save, yank and yank-pop, in that order",
      KillRingApi.names == #["kill-line", "kill-region", "kill-ring-save", "yank", "yank-pop"]),
    ("the names that count as a kill for appending are the three kill names, and neither yank nor yank-pop is one",
      KillRingApi.kills == #["kill-line", "kill-region", "kill-ring-save"] &&
        !KillRingApi.kills.contains "yank" &&
        !KillRingApi.kills.contains "yank-pop"),
    ("the fake keeps the contract: every check of it holds", keeps fake),
    ("a package that registers nothing fails the contract, with the check for `kill-line` false",
      let missing : Package := { name := "missing", setup := pure () }
      !keeps missing &&
        (contractChecks missing).any fun (sentence, held) =>
          !held && (sentence.splitOn "`kill-line`").length > 1),
    ("a package that registers only the three kill names fails the contract, with the check for `yank` false",
      let kills : Package :=
        { name := "kills"
          setup :=
            for name in KillRingApi.kills do
              Editor.command name (Editor.message "kills") }
      !keeps kills &&
        (contractChecks kills).any fun (sentence, held) =>
          !held && (sentence.splitOn "`yank`").length > 1),
    ("a package that registers another name alone fails the contract",
      !keeps { name := "other", setup := Editor.command "kill-word" (Editor.message "other") })]

end KillRingApiTest
