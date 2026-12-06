import Editor.Fold
import Editor.Link
import Editor.RichText
import Editor.Scene
import ModelTest.Check

/-!
# Model tests: `Editor/RichText.lean`

The model tests of `Editor/RichText.lean`: `richTextChecks`, pure. The root
module `ModelTest` runs them; its module doc says what each shows.
-/

namespace ModelTest

open Editor

/-- A span of `face` over the bytes `start` to `stop`. -/
def richSpan (start stop : Nat) (face : String) : Decoration :=
  { start, stop, face := ⟨face⟩ }

/-- A link over the bytes `start` to `stop` to the URL `url`. -/
def richLink (start stop : Nat) (url : String) : Link :=
  { start, stop, target := .url url }

/-- A foldable range keyed `key` over the bytes `start` to `stop`, its
placeholder `text` with a span of its own. -/
def richFold (key : String) (start stop : Nat) (text : String) (folded : Bool := false) :
    Foldable :=
  { start, stop, key, text, decorations := #[richSpan 0 1 "placeholder"], folded }

/-- A wrap indent over the bytes `start` to `stop`, `first` points in. -/
def richIndent (start stop first : Nat) : WrapIndent :=
  { start, stop, first }

/-- A description of 12 bytes, `abc\ndef\nghi\n`, with a part of each kind
on its first row and its second. -/
def richHeld : RichText :=
  { text := "abc\ndef\nghi\n"
    spans := #[richSpan 0 3 "a", richSpan 4 7 "b"]
    stops := #[{ offset := 1, x := 10 }, { offset := 5, x := 20 }]
    links := #[richLink 0 3 "held:a", richLink 4 7 "held:b"]
    folds := #[richFold "first" 0 4 "[held first]" true, richFold "whole" 0 12 "[held whole]"]
    indents := #[richIndent 0 4 2, richIndent 4 8 4] }

/-- A description of the same length that disagrees with `richHeld` on every
part and every byte. -/
def richOther : RichText :=
  { text := "ABC\nDEF\nGHI\n"
    spans := #[richSpan 0 3 "A", richSpan 4 7 "B", richSpan 8 11 "C"]
    stops := #[{ offset := 1, x := 11 }, { offset := 9, x := 21 }]
    links := #[richLink 0 3 "other:a", richLink 8 11 "other:c"]
    folds :=
      #[richFold "whole" 0 12 "[other whole]", richFold "first" 0 4 "[other first]",
        richFold "third" 8 12 "[other third]"]
    indents := #[richIndent 0 4 3, richIndent 8 12 5] }

/-- A description with every part: a face span, an align-to stop, a link of
each target, a command's arguments of every kind among them, a fold with a
faced placeholder and one with none, and a wrap indent of each
continuation. -/
def richEveryPart : RichText :=
  { text := "héllo wörld\nsecond row\nthird\n"
    spans := #[richSpan 0 6 "output"]
    stops := #[{ offset := 7, x := 120 }]
    links :=
      #[{ start := 0, stop := 5, target := .location "/work/a.lean" 3 4 },
        { start := 6, stop := 12, target := .url "https://example.com/x?y=1" },
        { start := 13, stop := 19, target := .reference "rdm" "task/x" },
        { start := 20, stop := 25
          target :=
            .command
              { command := "run"
                arguments := [.int (-3), .bool true, .bool false, .str "ü", .nat 0] } }]
    folds :=
      #[{ start := 13, stop := 24, key := "k", text := "folded row"
          decorations := #[richSpan 0 6 "note"], folded := true },
        { start := 24, stop := 30, key := "j", text := "", folded := false }]
    indents :=
      #[{ start := 0, stop := 12, first := 2, rest := .points 4 },
        { start := 13, stop := 24, rest := .lead 3 }] }

/-- The checks of the rich-text description (`Editor/RichText.lean`). -/
def richTextChecks : List Check :=
  [{  name :=
        "shift moves every offset of every part, a fold's start and stop and a stop's offset among them, and leaves the text and a placeholder's own spans alone"
      run :=
        pure <|
          let moved := richHeld.shift 5
          moved.text == richHeld.text && moved.spans == #[richSpan 5 8 "a", richSpan 9 12 "b"] &&
            moved.stops == #[{ offset := 6, x := 10 }, { offset := 10, x := 20 }] &&
            moved.links == #[richLink 5 8 "held:a", richLink 9 12 "held:b"] &&
            moved.folds ==
              #[richFold "first" 5 9 "[held first]" true, richFold "whole" 5 17 "[held whole]"] &&
            moved.folds.all (·.decorations == #[richSpan 0 1 "placeholder"]) &&
            moved.indents == #[richIndent 5 9 2, richIndent 9 13 4] },
    { name :=
        "append is the two texts one after the other, with the second's parts moved past the first's text and placed after the first's"
      run :=
        pure <|
          let tail : RichText :=
            { text := "é\n", spans := #[richSpan 0 2 "t"], stops := #[{ offset := 0, x := 1 }]
              links := #[richLink 0 2 "tail"], folds := #[richFold "tail" 0 3 "[tail]"]
              indents := #[richIndent 0 3 6] }
          let joined := richHeld.append tail
          joined.text == "abc\ndef\nghi\né\n" &&
            joined.spans == richHeld.spans.push (richSpan 12 14 "t") &&
            joined.stops == richHeld.stops.push { offset := 12, x := 1 } &&
            joined.links == richHeld.links.push (richLink 12 14 "tail") &&
            joined.folds == richHeld.folds.push (richFold "tail" 12 15 "[tail]") &&
            joined.indents == richHeld.indents.push (richIndent 12 15 6) },
    { name :=
        "textCut cuts a held text at start and replaces the rest with the description's bytes from start"
      run :=
        pure <|
          richOther.textCut 12 4 == { offset := 4, fresh := "DEF\nGHI\n" } &&
            richOther.textCut 12 0 == { offset := 0, fresh := richOther.text } },
    { name :=
        "textCut cuts a held text shorter than start at its end, and replaces nothing past it but with the description's bytes from there"
      run := pure <| richOther.textCut 2 4 == { offset := 2, fresh := "C\nDEF\nGHI\n" } },
    { name :=
        "textCut cuts a held text at the end of a shorter description, so the held bytes past it are replaced with none"
      run :=
        pure <|
          ({ text := "ab\n" } : RichText).textCut 12 8 == { offset := 3, fresh := "" } &&
            ({ text := "" } : RichText).textCut 12 4 == { offset := 0, fresh := "" } },
    { name := "textCut at the end of both texts replaces nothing with nothing"
      run := pure <| richOther.textCut 12 12 == { offset := 12, fresh := "" } },
    { name :=
        "replaceFrom keeps the held text before start, whatever the description's bytes there, and takes the description's from start on"
      run := pure <| (RichText.replaceFrom richHeld 4 richOther).text == "abc\nDEF\nGHI\n" },
    { name :=
        "replaceFrom keeps each held part that lies before start and takes the description's parts that reach it: a part crossing start and an empty part at start are the description's"
      run :=
        pure <|
          let rich : RichText :=
            { richOther with
              spans := richOther.spans.push (richSpan 4 4 "empty") |>.push (richSpan 2 6 "cross") }
          let held : RichText :=
            { richHeld with
              spans :=
                richHeld.spans.push (richSpan 4 4 "held empty") |>.push
                  (richSpan 2 6 "held cross") }
          let replaced := RichText.replaceFrom held 4 rich
          replaced.spans ==
              #[richSpan 0 3 "a", richSpan 4 7 "B", richSpan 8 11 "C", richSpan 4 4 "empty",
                richSpan 2 6 "cross"] &&
            replaced.stops == #[{ offset := 1, x := 10 }, { offset := 9, x := 21 }] &&
            replaced.links == #[richLink 0 3 "held:a", richLink 8 11 "other:c"] &&
            replaced.indents == #[richIndent 0 4 2, richIndent 8 12 5] },
    { name :=
        "replaceFrom keeps a held fold before start, drops a held fold whose key a taken fold has, and orders the folds by start"
      run :=
        pure <|
          -- `first` lies before 4 and is kept, folded, with its placeholder;
          -- `whole` crosses 4, so the description's is taken and the held
          -- one dropped; the description's `first` lies before 4 and is not
          -- taken.
          (RichText.replaceFrom richHeld 4 richOther).folds ==
            #[richFold "first" 0 4 "[held first]" true, richFold "whole" 0 12 "[other whole]",
              richFold "third" 8 12 "[other third]"] },
    { name := "replaceFrom from 0 is the description"
      run := pure <| RichText.replaceFrom richHeld 0 richOther == richOther },
    { name :=
        "replaceFrom at the end of both texts keeps every held part that ends there and takes the description's empty parts at the end"
      run :=
        pure <|
          let rich : RichText :=
            { text := richOther.text, spans := #[richSpan 12 12 "end"]
              stops := #[{ offset := 12, x := 1 }], links := #[richLink 12 12 "end"]
              folds := #[richFold "end" 12 12 "[end]"], indents := #[richIndent 12 12 9] }
          let replaced := RichText.replaceFrom richHeld 12 rich
          replaced.text == richHeld.text &&
            replaced.spans == richHeld.spans.push (richSpan 12 12 "end") &&
            replaced.stops == richHeld.stops.push { offset := 12, x := 1 } &&
            replaced.links == richHeld.links.push (richLink 12 12 "end") &&
            replaced.folds == richHeld.folds.push (richFold "end" 12 12 "[end]") &&
            replaced.indents == richHeld.indents.push (richIndent 12 12 9) },
    { name :=
        "splice's text is the held bytes before start, then the piece's, then the held bytes from stop"
      run :=
        pure <|
          (RichText.splice richHeld 4 8 { text := "XY\nZ\n" }).text == "abc\nXY\nZ\nghi\n" &&
            (RichText.splice richHeld 0 12 { text := "" }).text == "" &&
            (RichText.splice richHeld 4 4 { text := "new\n" }).text == "abc\nnew\ndef\nghi\n" },
    { name := "splice keeps a span, stop, link, fold and indent wholly before start as it was"
      run :=
        pure <|
          let spliced := RichText.splice richHeld 4 8 { text := "XY\nZ\n" }
          spliced.spans == #[richSpan 0 3 "a"] && spliced.stops == #[{ offset := 1, x := 10 }] &&
            spliced.links == #[richLink 0 3 "held:a"] &&
            spliced.folds == #[richFold "first" 0 4 "[held first]" true] &&
            spliced.indents == #[richIndent 0 4 2] },
    { name :=
        "splice moves each part that starts at or after stop by the length change, for a piece longer than the range and for one shorter"
      run :=
        pure <|
          let longer := RichText.splice richHeld 0 4 { text := "ABCDE\n" }
          let shorter := RichText.splice richHeld 0 4 { text := "A\n" }
          let folded : RichText :=
            { text := "ab\ncd\n", folds := #[richFold "later" 3 6 "[later]" true] }
          longer.spans == #[richSpan 6 9 "b"] && longer.stops == #[{ offset := 7, x := 20 }] &&
            longer.links == #[richLink 6 9 "held:b"] &&
            longer.indents == #[richIndent 6 10 4] &&
            shorter.spans == #[richSpan 2 5 "b"] &&
            shorter.stops == #[{ offset := 3, x := 20 }] &&
            shorter.links == #[richLink 2 5 "held:b"] &&
            shorter.indents == #[richIndent 2 6 4] &&
            (RichText.splice folded 0 3 { text := "" }).folds ==
              #[richFold "later" 0 3 "[later]" true] &&
            (RichText.splice folded 0 3 { text := "wxyz\n" }).folds ==
              #[richFold "later" 5 8 "[later]" true] },
    { name :=
        "splice drops each part that overlaps the range: one crossing either end and one over it whole"
      run :=
        pure <|
          let spliced := RichText.splice richHeld 2 6 { text := "--" }
          spliced.text == "ab--f\nghi\n" && spliced.spans.isEmpty &&
            spliced.stops == #[{ offset := 1, x := 10 }] &&
            spliced.links.isEmpty &&
            spliced.folds.isEmpty &&
            spliced.indents.isEmpty },
    { name := "splice takes the piece's parts, moved start bytes on"
      run :=
        pure <|
          let piece : RichText :=
            { text := "é\n", spans := #[richSpan 0 2 "p"], stops := #[{ offset := 0, x := 1 }]
              links := #[richLink 0 2 "piece"], folds := #[richFold "piece" 0 3 "[piece]"]
              indents := #[richIndent 0 3 6] }
          let spliced := RichText.splice richHeld 4 8 piece
          spliced.text == "abc\né\nghi\n" &&
            spliced.spans == #[richSpan 0 3 "a", richSpan 4 6 "p"] &&
            spliced.stops == #[{ offset := 1, x := 10 }, { offset := 4, x := 1 }] &&
            spliced.links == #[richLink 0 3 "held:a", richLink 4 6 "piece"] &&
            spliced.folds ==
              #[richFold "first" 0 4 "[held first]" true, richFold "piece" 4 7 "[piece]"] &&
            spliced.folds.all (·.decorations == #[richSpan 0 1 "placeholder"]) &&
            spliced.indents == #[richIndent 0 4 2, richIndent 4 7 6] },
    { name :=
        "splice keeps the spans' draw order: the kept ones, then the piece's, then the moved ones"
      run :=
        pure <|
          (RichText.splice richHeld 4 4 { text := "new\n", spans := #[richSpan 0 3 "p"] }).spans ==
            #[richSpan 0 3 "a", richSpan 4 7 "p", richSpan 8 11 "b"] },
    { name :=
        "splice drops a held fold whose key the piece declares, wherever it lies, and orders the folds by start"
      run :=
        pure <|
          let piece : RichText :=
            { text := "x\n", folds := #[richFold "first" 1 2 "[piece first]"] }
          let unordered : RichText :=
            { text := "ab\ncd\n"
              folds := #[richFold "two" 1 2 "[two]", richFold "one" 0 1 "[one]"] }
          (RichText.splice richHeld 12 12 piece).folds ==
              #[richFold "whole" 0 12 "[held whole]", richFold "first" 13 14 "[piece first]"] &&
            (RichText.splice unordered 3 6 { text := "" }).folds ==
              #[richFold "one" 0 1 "[one]", richFold "two" 1 2 "[two]"] },
    { name := "a splice at the held text's end over no bytes is an append"
      run :=
        pure <|
          let tail : RichText :=
            { text := "é\n", spans := #[richSpan 0 2 "t"], stops := #[{ offset := 0, x := 1 }]
              links := #[richLink 0 2 "tail"], folds := #[richFold "tail" 0 3 "[tail]"]
              indents := #[richIndent 0 3 6] }
          RichText.splice richHeld 12 12 tail == richHeld.append tail },
    { name :=
        "a splice from start to the held text's end, of a description's tail from start, is replaceFrom of that description"
      run :=
        pure <|
          -- `richOther` with no fold crossing 4, so its tail from 4 holds
          -- every part `replaceFrom` takes.
          let rich : RichText :=
            { richOther with folds := richOther.folds.filter (·.key != "whole") }
          let tail : RichText :=
            { text := "DEF\nGHI\n", spans := #[richSpan 0 3 "B", richSpan 4 7 "C"]
              stops := #[{ offset := 5, x := 21 }], links := #[richLink 4 7 "other:c"]
              folds := #[richFold "third" 4 8 "[other third]"], indents := #[richIndent 4 8 5] }
          RichText.splice richHeld 4 12 tail == RichText.replaceFrom richHeld 4 rich },
    { name :=
        "a description reads back as itself through its arguments: every part, a link of each target, a command's arguments of every kind, a fold with and without a faced placeholder and a wrap indent of each continuation, and the empty description"
      run :=
        pure <|
          RichText.ofArguments? richEveryPart.toArguments == some richEveryPart &&
            RichText.ofArguments? richHeld.toArguments == some richHeld &&
            RichText.ofArguments? ({} : RichText).toArguments == some {} },
    { name :=
        "a description's arguments are read off the front of a longer list, the rest left; a truncated list, an unknown target or continuation and an argument left over read as none"
      run :=
        pure <|
          let arguments := richEveryPart.toArguments
          let truncated :=
            (List.range arguments.length).all fun keep =>
              RichText.ofArguments? (arguments.take keep) == none
          let unknownTarget :=
            RichText.ofArguments?
              [.str "x", .nat 0, .nat 0, .nat 1, .nat 0, .nat 1, .str "moon", .nat 0, .nat 0,
                .nat 0]
          let unknownIndent :=
            RichText.ofArguments?
              [.str "x", .nat 0, .nat 0, .nat 0, .nat 0, .nat 1, .nat 0, .nat 1, .nat 0, .str "em",
                .nat 2]
          RichText.take? (arguments ++ [.str "after"]) == some (richEveryPart, [.str "after"]) &&
            truncated &&
            unknownTarget == none &&
            unknownIndent == none &&
            RichText.ofArguments? (arguments ++ [.nat 0]) == none }]

end ModelTest
