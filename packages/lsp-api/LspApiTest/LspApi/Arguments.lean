import LspApi.Arguments
import LspApiTest.Check

/-!
# Model tests: `LspApi/Arguments.lean`

`argumentsChecks`: a session's values as command arguments, each read back
as it was written: every event, with every severity and the optional fields
given and not, a hover with and without a range, a completion and a
resolve, both progresses and every stop; a batch of a thousand events; a started session; and a list of
notices holding each notice and both kinds of change. A list that is
truncated, holds something after the value, or names an unknown kind is
read as none, and so is a completion's item of no known kind and a
resolve's documentation of no known format. The test driver's root,
`LspApiTest/Model.lean`, runs them.
-/

namespace LspApiTest

open Editor
open LspApi

/-- A range from `line`:`start` to `line`:`stop`. -/
def spanOn (line start stop : Nat) : LspApi.Range :=
  { start := { line, character := start }, stop := { line, character := stop } }

/-- Every stop. -/
def stops : List Stop :=
  [.shutDown, .exited 1, .exited (-2), .signalled 9, .messageTooLong, .failed "broken pipe",
    .protocolError "bad JSON"]

/-- Events of every kind: diagnostics with every severity and the optional
fields given and not, at a version and at none, a hover with and without a
range, a completion with items of every optional field given and not and
an empty incomplete one, a resolve with each format of documentation and
with none, both progresses, and every stop. -/
def everyEvent : List LspApi.Event :=
  [.completion 7 .utf16
        {
          items :=
            #[{ label := "foldl", text := "foldl" },
              { label := "Array.foldl", kind := LspApi.Completion.Kind.ofNumber? 3
                detail := some "(f : β → α → β)", documentation := some (.markdown "Folds.")
                text := "Array.foldl", edit := some (spanOn 0 9 17) },
              { label := "forM", kind := LspApi.Completion.Kind.ofNumber? 25
                documentation := some (.plain ""), text := "" }] },
      .completion 8 .utf8 { incomplete := true }, .resolved 9 (some (.markdown "*f*")),
      .resolved 10 (some (.plain "f")), .resolved 11 none] ++
    [.diagnostics "/work/a.lean" (some 3) .utf16
        #[{ range := spanOn 0 4 5, message := "type mismatch", source := some "Lean 4"
            code := some "E1" },
          { range := spanOn 2 0 9, severity := .warning, message := "unused" },
          { range := spanOn 3 1 1, severity := .information, message := "info",
            source := some "s" },
          { range := spanOn 4 0 0, severity := .hint, message := "", code := some "7" }],
      .diagnostics "/work/b.lean" none .utf8 #[], .hover 4 .utf16 "`x : Nat`" (some (spanOn 0 4 5)),
      .hover 5 .utf8 "" none, .state .checking, .state .checked] ++
    stops.map Event.ended

/-- Every notice, with both kinds of change. -/
def everyNotice : Array Notice :=
  #[.open "/work/a.lean" 1 "def x := 1\n",
    .change "/work/a.lean" 2 #[.whole "def x := 2\n", .edit (spanOn 0 4 5) "y"],
    .change "/work/a.lean" 3 #[], .save "/work/a.lean", .close "/work/a.lean"]

/-- The checks of a session's values as command arguments. -/
def argumentsChecks : List Check :=
  [{  name :=
        "every event is read back as it was written: diagnostics with each severity and the optional fields, a hover with and without a range, both progresses and every stop"
      run :=
        pure <| everyEvent.all fun event => Event.ofArguments? event.toArguments == some event },
    { name := "every stop is read back as it was written"
      run := pure <| stops.all fun stop => Stop.ofArguments? stop.toArguments == some stop },
    { name := "a batch of a thousand events is read back as it was written"
      run :=
        pure <|
          let batch : Batch :=
            {
              events :=
                (List.range 1000).toArray.map fun index =>
                  if index % 2 == 0 then .state .checking
                  else .diagnostics s!"/work/{index}.lean" (some index) .utf16 #[] }
          Batch.ofArguments? batch.toArguments == some batch },
    { name := "a started session is read back as it was written, each encoding and each sync"
      run :=
        pure <|
          ([({ session := 1, encoding := .utf16, sync := .incremental } : Started),
                { session := 9, encoding := .utf8, sync := .full }]).all
            fun started => Started.ofArguments? started.toArguments == some started },
    { name :=
        "a list of notices holding each notice and both kinds of change is read back as it was written, and an empty one too"
      run :=
        pure <|
          Arguments.ofNotices? (Arguments.notices everyNotice) == some everyNotice &&
            Arguments.ofNotices? (Arguments.notices #[]) == some #[] },
    { name :=
        "a truncated list, one with something after the value, and an unknown kind are read as none"
      run :=
        pure <|
          let event : LspApi.Event := everyEvent.head!
          let written := event.toArguments
          let notices := Arguments.notices everyNotice
          Event.ofArguments? written.dropLast == none &&
            Event.ofArguments? (written ++ [.nat 0]) == none &&
            Event.ofArguments? [.str "progress"] == none &&
            Stop.ofArguments? [.str "crashed"] == none &&
            Batch.ofArguments? [.nat 2, .str "checking"] == none &&
            Started.ofArguments? [.nat 1, .str "utf32", .str "full"] == none &&
            Arguments.ofNotices? notices.dropLast == none &&
            Arguments.ofNotices? (notices ++ [.str "close"]) == none &&
            Arguments.ofNotices? [.nat 1, .nat 2, .str "rename", .str "/a"] == none &&
            Event.ofArguments?
                [.str "completion", .nat 1, .str "utf16", .bool false, .nat 1, .str "x", .bool true,
                  .nat 26, .bool false, .bool false, .str "x", .bool false] ==
              none &&
            Event.ofArguments? [.str "resolved", .nat 1, .str "html", .str "x"] == none }]

end LspApiTest
