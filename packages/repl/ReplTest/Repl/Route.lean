import Repl.Route
import ReplTest.Check

/-!
# Model tests: `Repl/Route.lean`

`routeChecks`: where a send from a source buffer goes, over hand-made
registrations shaped like the real ones: `editor-like`, serving the config
directory, and `project-like`, serving directories under a lakefile, both of
the language `lean`; beside them a `lean` backend that serves no source
buffer and one of another language. A file under the config directory is
sent to the config directory's backend, though it holds a lakefile and
though the project's backend is registered first, with no search (the
precedence rule); a file elsewhere is searched for a lakefile from its
context's directory up to `/`; a buffer of another language, of none or
with no file goes nowhere; a candidate whose context the sending command
could not find is skipped; an empty config directory holds nothing; a
search's job reads back as itself through its arguments; and sends are
released in the order their tickets were taken (`Order`), whatever order
they are settled in, an order reading back as itself through its
arguments.
The test driver's root, `ReplTest/Model.lean`, runs them.
-/

namespace ReplTest

open ReplApi
open Repl.Route
open Editor (Argument)

/-- The markers of a Lake project, as `lean-project` names them. -/
private def lakefiles : Array String :=
  #["lakefile.lean", "lakefile.toml"]

/-- A backend shaped like `lean-editor`: Lean, in the editor, serving the
config directory. -/
private def editorLike : Registration :=
  { name := "editor-like", language := "lean", startsIn := .editor,
    serves := some .configDirectory }

/-- A backend shaped like `lean-project`: Lean, in a directory, serving the
directories under a lakefile. -/
private def projectLike : Registration :=
  { name := "project-like", language := "lean", startsIn := .directory
    serves := some (.marked lakefiles) }

/-- A Lean backend that serves no source buffer. -/
private def unserving : Registration :=
  { name := "unserving", language := "lean", startsIn := .editor }

/-- A backend of another language, serving the config directory. -/
private def python : Registration :=
  { name := "python-like", language := "python", startsIn := .editor
    serves := some .configDirectory }

/-- Every registration, the project's first. -/
private def all : Array Registration :=
  #[projectLike, unserving, python, editorLike]

/-- A Lean file in `directory`, with the config directory `/config` and the
contexts the real backends' would have: the editor's, and the workspace
root `/work/example`'s. -/
private def leanIn (directory : String) : Source :=
  { language := some "lean", directory := some directory, config := some "/config"
    contexts :=
      #[("editor-like", .ok .editor), ("project-like", .ok (.directory "/work/example")),
        ("unserving", .ok .editor), ("python-like", .ok .editor)] }

/-- The checks of the routing rule. -/
def routeChecks : List Check :=
  [{  name :=
        "the candidates are the Lean backends that serve a source buffer, the config directory's first, though the project's is registered first"
      run := do
        let found := (candidates all (leanIn "/work/example/src")).map (·.name)
        saw (found == #["editor-like", "project-like"]) (repr found).pretty },
    { name :=
        "repl-mode phase 10 criteria 3 and 4: a file under the config directory, which holds a generated lakefile, is sent to the config directory's backend in its context, with no search, though the project's backend is registered first"
      run := do
        let atRoot := plan all (leanIn "/config")
        let below := plan all (leanIn "/config/Config")
        saw (atRoot == .chosen "editor-like" .editor && below == .chosen "editor-like" .editor)
            s!"{(repr atRoot).pretty}, {(repr below).pretty}" },
    { name :=
        "repl-mode phase 10 criterion 3: a file outside the config directory is searched for a lakefile from its context's directory up to /, nearest first, lakefile.lean before lakefile.toml"
      run := do
        let planned := plan all (leanIn "/work/example/src")
        saw
            (planned ==
              .search
                #[{ name := "project-like", context := .directory "/work/example"
                    paths :=
                      #["/work/example/lakefile.lean", "/work/example/lakefile.toml",
                        "/work/lakefile.lean", "/work/lakefile.toml", "/lakefile.lean",
                        "/lakefile.toml"] }])
            (repr planned).pretty },
    { name :=
        "a marked backend whose session starts in the editor is searched for from the file's own directory"
      run := do
        let editorMarked : Registration :=
          { projectLike with
            name := "editor-marked", startsIn := .editor }
        let source := { leanIn "/a/b" with contexts := #[("editor-marked", .ok .editor)] }
        let planned := plan #[editorMarked] source
        saw
            (planned ==
              .search
                #[{ name := "editor-marked", context := .editor
                    paths :=
                      #["/a/b/lakefile.lean", "/a/b/lakefile.toml", "/a/lakefile.lean",
                        "/a/lakefile.toml", "/lakefile.lean", "/lakefile.toml"] }])
            (repr planned).pretty },
    { name :=
        "repl-mode phase 10 criterion 5: a buffer of another language, of no language, or with no file is sent nowhere, and a backend that serves no source buffer is never a candidate"
      run := do
        let rust := plan all { leanIn "/work/example/src" with language := some "rust" }
        let none' := plan all { leanIn "/work/example/src" with language := none }
        let noFile := plan all { leanIn "/work/example/src" with directory := none }
        let onlyUnserving := plan #[unserving] (leanIn "/config")
        saw
            (rust == .unserved && none' == .unserved && noFile == .unserved &&
              onlyUnserving == .unserved &&
              !(candidates all (leanIn "/config")).any (·.name == "unserving"))
            s!"{(repr rust).pretty}, {(repr none').pretty}, {(repr noFile).pretty}, {(repr onlyUnserving).pretty}" },
    { name :=
        "a candidate whose context the sending command could not find is skipped: the config directory's then leaves the project's search, and the project's leaves nothing"
      run := do
        let editorRefused :=
          plan all
            { leanIn "/config" with
              contexts :=
                #[("editor-like", .error "repl: refused"),
                  ("project-like", .ok (.directory "/config"))] }
        let projectRefused :=
          plan all
            { leanIn "/work/example/src" with
              contexts := #[("project-like", .error "repl: init.lean is in no workspace")] }
        saw
            (editorRefused ==
                .search
                  #[{ name := "project-like", context := .directory "/config"
                      paths :=
                        #["/config/lakefile.lean", "/config/lakefile.toml", "/lakefile.lean",
                          "/lakefile.toml"] }] &&
              projectRefused == .unserved)
            s!"{(repr editorRefused).pretty}, {(repr projectRefused).pretty}" },
    { name :=
        "an empty config directory holds no file, and a directory beside the config directory is not under it"
      run := do
        let empty := plan #[editorLike] { leanIn "/config" with config := some "" }
        let noConfig := plan #[editorLike] { leanIn "/config" with config := none }
        let beside := plan #[editorLike] (leanIn "/config-old")
        saw (empty == .unserved && noConfig == .unserved && beside == .unserved)
            s!"{(repr empty).pretty}, {(repr noConfig).pretty}, {(repr beside).pretty}" },
    { name := "a search's job reads back as itself through its arguments, and nothing more is read"
      run := do
        let job : Job :=
          { sender := "repl-send-line", view := 3, buffer := "Main.lean", text := "#eval 1"
            ticket := 7
            rows :=
              #[{ name := "project-like", context := .directory "/w", paths := #["/w/a", "/a"] },
                { name := "editor-marked", context := .editor, paths := #[] }] }
        let back := Job.ofArguments? job.toArguments
        let longer := Job.ofArguments? (job.toArguments ++ [.nat 0])
        saw (back == some job && longer.isNone) (repr back).pretty },
    { name :=
        "sends are released in the order their tickets were taken: settling a later ticket first releases nothing, and settling the earlier then releases both, oldest first"
      run := do
        let (first, order) := ({} : Order String).take
        let (second, order) := order.take
        let (third, order) := order.take
        let (early, order) := order.settle second "second"
        let (both, order) := order.settle first "first"
        let (last, order) := order.settle third "third"
        saw
            ((first, second, third) == (0, 1, 2) && early.isEmpty && both == #["first", "second"] &&
              last == #["third"] &&
              order.waiting.isEmpty &&
              order.next == 3)
            s!"{early}, {both}, {last}, {repr order}" },
    { name := "a ticket settled twice, or never taken, releases nothing and changes nothing"
      run := do
        let (first, order) := ({} : Order String).take
        let (second, order) := order.take
        let (_, settled) := order.settle second "second"
        let (again, twice) := settled.settle second "other"
        let (unknown, untaken) := settled.settle 9 "nine"
        saw
            (again.isEmpty && twice == settled && unknown.isEmpty && untaken == settled &&
              settled.waiting == #[(first, none), (second, some "second")])
            s!"{again}, {unknown}, {repr settled}" },
    { name :=
        "an order and where each settled send came to read back as themselves through their arguments"
      run := do
        let job : Job :=
          { sender := "repl-send-line", view := 3, buffer := "Main.lean", text := "#eval 1"
            ticket := 1, rows := #[] }
        let order : Order (Job × Delivery) :=
          { next := 4
            waiting :=
              #[(1, none), (2, some (job, .to "project-like" (.directory "/w"))),
                (3, some ({ job with ticket := 3 }, .unserved))] }
        let refused : Order (Job × Delivery) :=
          { next := 1, waiting := #[(0, some (job, .refused "no job"))] }
        let write := fun (settled : Job × Delivery) =>
          settled.1.toArguments ++ settled.2.toArguments
        let read? := fun (arguments : List Argument) => do
          let (job, rest) ← Job.take? arguments
          let (delivery, rest) ← Delivery.take? rest
          return ((job, delivery), rest)
        let back := ReplApi.Arguments.whole (Order.take? read?) (order.toArguments write)
        let backRefused := ReplApi.Arguments.whole (Order.take? read?) (refused.toArguments write)
        saw (back == some order && backRefused == some refused) (repr back).pretty }]

end ReplTest
