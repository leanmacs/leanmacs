import ReplApi.Arguments
import ReplApiTest.Check
import ReplApiTest.Fake

/-!
# Model tests: `ReplApi/Arguments.lean`

`argumentsChecks`: a session's values as command arguments read back as
themselves. Every event a batch can hold round-trips through
`Batch.toArguments` and `Batch.ofArguments?`: every kind, a diagnostic's
line and column among them, every content form, every turn ending and every
session ending, a negative exit code among them. The `rich` script's item
round-trips with its span, its folded fold and its placeholder, and its
link that runs a command with a string and a number; a description built
by hand round-trips with an align-to stop, a wrap indent of each
continuation and a link of each target, a command's integer and truth value
arguments among them. A start's answer, each context, each order and a
status's fields round-trip. A truncated list, an unknown kind's word and an
argument left over are each read as none. The test driver's root,
`ReplApiTest/Model.lean`, runs them.
-/

namespace ReplApiTest

open ReplApi

/-- Whether `batch` reads back as itself. -/
private def roundTrips (batch : Batch) : Bool :=
  Batch.ofArguments? batch.toArguments == some batch

/-- An item `id` of `kind` holding `content`. -/
private def item (id : String) (kind : Kind) (content : Content := .plain "x") : Item :=
  { id, kind, content }

/-- A description with every part: a face span, an align-to stop, a link of
each target, a fold with a faced placeholder, and a wrap indent of each
continuation. -/
private def everyPart : Editor.RichText :=
  { text := "héllo wörld\nsecond row\nthird\n"
    spans := #[{ start := 0, stop := 6, face := ⟨"repl.output"⟩ }]
    stops := #[{ offset := 7, x := 120 }]
    links :=
      #[{ start := 0, stop := 5, target := .location "/work/a.lean" 3 4 },
        { start := 6, stop := 12, target := .url "https://example.com/x?y=1" },
        { start := 13, stop := 19, target := .reference "rdm" "task/x" },
        { start := 20, stop := 25
          target :=
            .command
              { command := "fake-run"
                arguments := [.int (-3), .bool true, .bool false, .str "ü", .nat 0] } }]
    folds :=
      #[{ start := 13, stop := 24, key := "k", text := "folded row"
          decorations := #[{ start := 0, stop := 6, face := ⟨"repl.note"⟩ }], folded := true },
        { start := 24, stop := 30, key := "j", text := "", folded := false }]
    indents :=
      #[{ start := 0, stop := 12, first := 2, rest := .points 4 },
        { start := 13, stop := 24, rest := .lead 3 }] }

/-- The checks of the arguments codec. -/
def argumentsChecks : List Check :=
  [{  name :=
        "every kind of item, a diagnostic's line and column among them, round-trips in a batch"
      run := do
        let batch : Batch :=
          {
            events :=
              #[.add (item "a" .input), .add (item "b" .output), .add (item "c" .error),
                .add (item "d" .result), .add (item "e" (.diagnostic 7 12)),
                .add (item "f" .note)] }
        saw (roundTrips batch) (repr batch.toArguments).pretty },
    { name := "every content form, plain, Markdown and rich, round-trips in a batch"
      run := do
        let batch : Batch :=
          {
            events :=
              #[.add (item "p" .output (.plain "line one\nline two ü")),
                .add (item "m" .result (.markdown "# Result\n\n- **one**\n")),
                .replace (item "r" .note (.rich everyPart)), .append "p" " more",
                .add (item "e" .output (.plain ""))] }
        saw (roundTrips batch) (repr batch.toArguments).pretty },
    { name :=
        "every turn ending, every session ending (a negative exit code among them), a turn's start and a status round-trip in a batch"
      run := do
        let batch : Batch :=
          {
            events :=
              #[.turnStarted, .turnEnded .completed, .turnEnded .interrupted,
                .turnEnded (.failed "the evaluation failed"), .ended .stopped, .ended (.exited 0),
                .ended (.exited (-9)), .ended (.failed "the child died"),
                .status
                  #[{ name := "title", value := "Fake session" }, { name := "usage", value := "" }],
                .status #[]] }
        saw (roundTrips batch) (repr batch.toArguments).pretty },
    { name :=
        "the rich script's item round-trips: its face span, its folded fold with its placeholder, and its link that runs fake-run with a string and a number"
      run := do
        let rich := Fake.richCall 1 "pending"
        let batch : Batch :=
          {
            events :=
              #[.add { id := "call-1", kind := .note, content := .rich rich },
                .replace
                  { id := "call-1", kind := .note,
                    content := .rich (Fake.richCall 1 "completed") }] }
        saw (roundTrips batch && !rich.folds.isEmpty && !rich.links.isEmpty && !rich.spans.isEmpty)
            (repr batch.toArguments).pretty },
    { name :=
        "a description built by hand round-trips: an align-to stop, a wrap indent of each continuation, and a link of each target, a command's integer and truth values among its arguments"
      run := do
        let read := RichText.ofArguments? (RichText.toArguments everyPart)
        saw (read == some everyPart) (repr (RichText.toArguments everyPart)).pretty },
    { name := "an empty batch round-trips"
      run := do
        saw (roundTrips { events := #[] }) "empty" },
    { name := "a start's answer, with and without its resume id, round-trips"
      run := do
        let one : Started := { session := 3, resumeId := some "fake-session-1" }
        let two : Started := { session := 0 }
        saw
            (Started.ofArguments? one.toArguments == some one &&
              Started.ofArguments? two.toArguments == some two)
            (repr one.toArguments).pretty },
    { name := "each context round-trips"
      run := do
        let contexts : List Context := [.editor, .directory "/work/a b", .workspace "/work/example"]
        saw (contexts.all fun context => Context.ofArguments? context.toArguments == some context)
            "contexts" },
    { name := "each order round-trips"
      run := do
        let orders : List Order := [.input "1 + 1\n2", .interrupt, .stop]
        saw (orders.all fun order => Order.ofArguments? order.toArguments == some order) "orders" },
    { name := "a status's fields round-trip"
      run := do
        let fields : Array Field :=
          #[{ name := "title", value := "a" }, { name := "mode", value := "b" }]
        saw (Field.arrayOfArguments? (Field.arrayToArguments fields) == some fields) "fields" },
    { name :=
        "a truncated list, an unknown kind's word and an argument left over are each read as none"
      run := do
        let batch : Batch :=
          {
            events :=
              #[.add (item "e" (.diagnostic 1 0) (.rich everyPart)), .turnEnded .completed] }
        let arguments := batch.toArguments
        let truncated :=
          (List.range arguments.length).all fun keep =>
            Batch.ofArguments? (arguments.take keep) == none
        let unknownKind :=
          Batch.ofArguments? [.nat 1, .str "add", .str "x", .str "warning", .str "plain", .str "t"]
        let unknownEvent := Batch.ofArguments? [.nat 1, .str "removed", .str "x"]
        let leftOver := Batch.ofArguments? (arguments ++ [.nat 0])
        saw
            (truncated && unknownKind == none && unknownEvent == none && leftOver == none &&
              Context.ofArguments? [.str "moon"] == none &&
              Order.ofArguments? [.str "stop", .str "now"] == none &&
              Started.ofArguments? [.nat 1] == none)
            s!"{truncated} {repr unknownKind} {repr leftOver}" }]

end ReplApiTest
