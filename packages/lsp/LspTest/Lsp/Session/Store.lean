import Lsp.Session.Locals
import Lsp.Session.Store
import LspTest.Check
import LspTest.Support.Session

/-!
# Model tests: `Lsp/Session/Store.lean` and `Lsp/Session/Locals.lean`

`storeChecks`: everything followed, as the store's tree, read back as it was
written: a session of each phase, with documents, sent versions, every
order queued and every progress; and the unrooted buffers and those being
found. A session's status, as its buffers' value, read back too, stopped
with its words and not. A tree that is not one written is none. The test
driver's root, `LspTest/Model.lean`, runs them.
-/

namespace LspTest

open LspApi
open Lsp.Session

/-- Everything followed, with a session of each phase and each progress,
every order queued, and buffers pending of both kinds. -/
def everyFollowed : Followed :=
  { sessions :=
      #[{ startedRecord with
          progress := .checked, crashes := 1, sending := true
          outbox :=
            #[.notice (.open mainPath 1 "def x := 1\n"),
              .notice
                (.change mainPath 2
                  #[.whole "a",
                    .edit
                      { start := { line := 0, character := 1 },
                        stop := { line := 1, character := 0 } }
                      "b"]),
              .notice (.save mainPath), .hover 3 mainPath { line := 1, character := 2 },
              .notice (.close mainPath), .end] },
        { key := { language := "toml", root := "/work/toml" }, run := 3, progress := .checking },
        { key := { language := "lean", root := "/a" }, phase := .ending answered,
          progress := .stopped (.exited 1) },
        { key := { language := "lean", root := "/b" },
          phase := .stopped "the language server exited 1"
          documents := #[{ buffer := 4, path := "/b/X.lean" }] }]
    unrooted := #[{ buffer := 5, path := "/scratch/Loose.lean", language := "lean" }]
    finding := #[{ buffer := 6, path := "/work/example/Other.lean", language := "lean" }] }

/-- The checks of the store and of a session's status. -/
def storeChecks : List Check :=
  [{  name :=
        "everything followed is read back as it was written: each phase, each progress, every order, the documents and both kinds of pending buffer"
      run :=
        pure <|
          Followed.decode everyFollowed.encode == some everyFollowed &&
            Followed.decode ({} : Followed).encode == some {} &&
            store.decode (store.encode everyFollowed) == some everyFollowed },
    { name := "a tree that is not one the store writes is none"
      run :=
        pure <|
          let written := everyFollowed.encode
          let truncated :=
            match written with
            | .list items => Editor.Value.list items.dropLast
            | tree => tree
          Followed.decode truncated == none && Followed.decode .null == none &&
            Followed.decode (.list [.nat 0, .nat 0, .nat 0, .nat 0]) == none },
    { name := "a session's status is read back as it was written, stopped with its words and not"
      run :=
        pure <|
          let stopped := (everyFollowed.sessions.map (·.status)).toList
          stopped.all (fun status => Status.decode status.encode == some status) &&
            (everyFollowed.sessions[3]?.map (·.status)) ==
              some
                { language := "lean", root := "/b", state := "stopped"
                  words := some "the language server exited 1" } &&
            (everyFollowed.sessions[0]?.map (·.status.state)) == some "checked" &&
            Status.decode (.record [("language", .str "lean")]) == none }]

end LspTest
