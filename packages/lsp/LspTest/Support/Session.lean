import Lsp.Session.State

/-!
# The tests of `lsp`: a session's records

What the model tests of `Lsp/Session/State.lean` and `Lsp/Session/Follow.lean`
both build on: a started session of Lean's at `/work/example` following
`Main.lean` (`startedRecord`), its key, its document's path, a second
document's path of its root and what its service answered.
-/

namespace LspTest

open LspApi
open Lsp.Session

/-- The session the checks use. -/
def leanKey : Key :=
  { language := "lean", root := "/work/example" }

/-- What its service answered. -/
def answered : Started :=
  { session := 1, encoding := .utf16, sync := .incremental }

/-- The path of its document. -/
def mainPath : String :=
  "/work/example/Main.lean"

/-- The path of a second document of its root. -/
def otherPath : String :=
  "/work/example/Other.lean"

/-- A started session following the buffer 1 at version 1, of revision 3,
whose snapshot is 7. -/
def startedRecord : Record :=
  { key := leanKey, phase := .started answered
    documents :=
      #[{ buffer := 1, path := mainPath, version := 1, revision := 3
          sent := #[{ version := 1, revision := 3, snapshot := 7 }] }] }

end LspTest
