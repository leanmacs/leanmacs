import Lsp.Session.Follow
import LspTest.Check
import LspTest.Support.Session

/-!
# Model tests: `Lsp/Session/Follow.lean`

`followChecks`: the plan of a publish, pure: a newly shown buffer of a
served language gets a find, a hidden one and one of a language with no
server do not; a buffer being found, or known to be under no root, is not
asked again; a moved buffer gives one change, at the next version once
taken in; a gone buffer gives its close, and the last also its session's
end; a stopped session plans no change; a path change is a close and a
find; and a session not started is cancelled at its last close. The test
driver's root, `LspTest/Model.lean`, runs them.
-/

namespace LspTest

open Lsp.Session

/-- Whether a server is registered for `language`: Lean's alone. -/
def leanServed (language : String) : Bool :=
  language == "lean"

/-- The facts of the buffer 1, `Main.lean`, shown, at `revision`. -/
def mainFacts (revision : Nat := 3) (shown : Bool := true) : Facts :=
  { buffer := 1, path := some mainPath, language := some "lean", shown, revision }

/-- What is followed when the session of `startedRecord` is. -/
def followingMain : Followed :=
  { sessions := #[startedRecord] }

/-- The pending find of `Main.lean`. -/
def mainPending : Pending :=
  { buffer := 1, path := mainPath, language := "lean" }

/-- The checks of the plan of a publish. -/
def followChecks : List Check :=
  [{  name :=
        "a newly shown buffer with a file, a language and a server gets a find; a hidden one, one with no file and one of a language with no server do not"
      run :=
        pure <|
          let facts : Array Facts :=
            #[mainFacts,
              { mainFacts with
                buffer := 2, shown := false },
              { buffer := 3, language := some "lean", shown := true },
              { buffer := 4, path := some "/work/notes.toml", language := some "toml",
                shown := true }]
          let planned := plan {} facts leanServed
          planned.finds == #[mainPending] && planned.closes.isEmpty && planned.changes.isEmpty },
    { name := "a buffer whose root is being found, or known to be under no root, is not asked again"
      run :=
        pure <|
          (plan { finding := #[mainPending] } #[mainFacts] leanServed).finds.isEmpty &&
            (plan { unrooted := #[mainPending] } #[mainFacts] leanServed).finds.isEmpty &&
            (plan { unrooted := #[mainPending] } #[mainFacts] leanServed).followed.unrooted ==
              #[mainPending] },
    { name :=
        "a followed buffer whose text moved gives one change, at the next version once taken in; one that did not, none"
      run :=
        pure <|
          let moved := plan followingMain #[mainFacts 5] leanServed
          let still := plan followingMain #[mainFacts 3 (shown := false)] leanServed
          let (record, _) := startedRecord.changed 1 5 8 #[.whole "x"]
          moved.changes == #[(leanKey, 1)] && moved.finds.isEmpty && still.changes.isEmpty &&
            still.closes.isEmpty &&
            ((record.document? 1).map (·.version)) == some 2 },
    { name := "a gone buffer gives its close, and the last of a started session also the end"
      run :=
        pure <|
          let planned := plan followingMain #[] leanServed
          let (record, closed, _) := startedRecord.close 1
          planned.closes == #[(leanKey, 1)] && closed == .ending &&
            record.outbox == #[.notice (.close mainPath), .end] },
    { name := "a stopped session plans no change of its moved buffers"
      run :=
        pure <|
          let stopped := { startedRecord with phase := .stopped "the language server exited 1" }
          (plan { sessions := #[stopped] } #[mainFacts 9] leanServed).changes.isEmpty },
    { name := "a path change is a close and a find; so is a change of language"
      run :=
        pure <|
          let moved := { mainFacts with path := some "/work/example/Renamed.lean" }
          let planned := plan followingMain #[moved] leanServed
          let other :=
            plan followingMain #[{ mainFacts with language := some "toml" }] fun _ => true
          planned.closes == #[(leanKey, 1)] &&
            planned.finds == #[{ mainPending with path := "/work/example/Renamed.lean" }] &&
            other.closes == #[(leanKey, 1)] &&
            other.finds == #[{ mainPending with language := "toml" }] },
    { name := "what is pending of a buffer that is gone, or whose path changed, is dropped"
      run :=
        pure <|
          let followed : Followed :=
            { finding := #[mainPending], unrooted := #[{ mainPending with buffer := 2 }] }
          (plan followed #[{ mainFacts with path := some "/elsewhere.lean" }]
                leanServed).followed ==
            {} },
    { name := "a session not started is cancelled at its last close, queuing nothing"
      run :=
        pure <|
          let starting : Record :=
            { key := leanKey, documents := #[{ buffer := 1, path := mainPath }] }
          let planned := plan { sessions := #[starting] } #[] leanServed
          let (record, closed, _) := starting.close 1
          planned.closes == #[(leanKey, 1)] && closed == .cancel && record.outbox.isEmpty }]

end LspTest
