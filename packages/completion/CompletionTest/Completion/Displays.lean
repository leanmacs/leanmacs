import Completion.Displays
import CompletionTest.Check
import Editor.Completion.Candidate
import Editor.Completion.Display
import Editor.Completion.DisplayContract
import Editor.Completion.Keys
import Editor.Face.Vocabulary
import Editor.Scene

/-!
# Model tests: `Completion/Displays.lean`

The model tests of the displays that ship, which the `completion` package
registers (`Completion/Displays.lean`): `minibufferDisplayChecks` and
`corfuDisplayChecks`. The
model and the choice are the core's `ModelTest.completionDisplayChecks`
(`lean/ModelTest/Editor/Completion/Display.lean`). The test driver's root,
`CompletionTest/Model.lean`, runs them; its module doc says what each
shows. They were the core's (`ModelTest.minibufferDisplayChecks`) while
the display was a module of the core, and moved here with their sentences
as they were. The three helpers that write listings and read rows are this
module's own copies of the core test's (`listedOf`, `listingOf`,
`rowTexts`): a package's test imports no test module of the core.
-/

namespace CompletionTest

open Editor

/-- A listed candidate of `text` for the display checks, with `ranges`, and
a label, an annotation, a group and a kind when given. -/
def listedOf (text : String) (ranges : Array Completion.Span := #[])
    (label annotation group kind : Option String := none) : Completion.Listed :=
  { candidate := { text, label, annotation, group, kind }, ranges }

/-- The listing of a candidate of each of `texts`, with no ranges. -/
def listingOf (texts : Array String) : Array Completion.Listed :=
  texts.map (listedOf ·)

/-- The texts of `sheet`'s rows. -/
def rowTexts (sheet : Completion.Sheet) : Array String :=
  sheet.rows.map (·.text)

/-- The sheet the minibuffer display at `rows` rows answers for `showing`. -/
def minibufferSheet (showing : Completion.Showing) (rows : Nat := Completion.Displays.rows) :
    Completion.Sheet :=
  (Completion.Displays.minibuffer rows).sheet showing

/-- The checks of the shipped minibuffer display
(`Completion/Displays.lean`): its rule, pure, over listings written
here, the display contract on it, and its faces in the vocabulary. -/
def minibufferDisplayChecks : List Check :=
  let texts := (Array.range 15).map (s!"c{·}")
  [{  name :=
        "the minibuffer display shows at most its rows, one candidate a row from the top in the listing's order, and fewer when fewer are listed"
      run :=
        pure <|
          let sheet := minibufferSheet { listed := listingOf texts }
          let short := minibufferSheet { listed := listingOf (texts.extract 0 4) }
          Completion.Displays.rows == 10 && rowTexts sheet == texts.extract 0 10 &&
            sheet.first == 0 &&
            rowTexts short == texts.extract 0 4 &&
            rowTexts (minibufferSheet { listed := listingOf texts } 3) == texts.extract 0 3 },
    { name :=
        "the minibuffer display draws each row whole in the candidate face, and the chosen one's in the chosen face"
      run :=
        pure <|
          let sheet := minibufferSheet { listed := listingOf #["ab", "cde", "f"], chosen := some 1 }
          sheet.rows.map (·.decorations) ==
            #[#[{ start := 0, stop := 2, face := Completion.Displays.candidateFace }],
              #[{ start := 0, stop := 3, face := Completion.Displays.chosenFace }],
              #[{ start := 0, stop := 1, face := Completion.Displays.candidateFace }]] },
    { name :=
        "the minibuffer display draws each candidate's matched ranges in the match face over its row, and the sheet's decorations are each row's offset by the bytes of the rows and line feeds before it"
      run :=
        pure <|
          let sheet :=
            minibufferSheet
              {
                listed :=
                  #[listedOf "wq" #[⟨0, 1⟩], listedOf "éw" #[⟨2, 3⟩],
                    listedOf "xwyw" #[⟨1, 2⟩, ⟨3, 4⟩]] }
          let candidate (start stop : Nat) : Decoration :=
            { start, stop, face := Completion.Displays.candidateFace }
          let matched (start stop : Nat) : Decoration :=
            { start, stop, face := Completion.Displays.matchFace }
          sheet.rows.map (·.decorations) ==
              #[#[candidate 0 2, matched 0 1], #[candidate 0 3, matched 2 3],
                #[candidate 0 4, matched 1 2, matched 3 4]] &&
            sheet.text == "wq\néw\nxwyw" &&
            sheet.decorations ==
              #[candidate 0 2, matched 0 1, candidate 3 6, matched 5 6, candidate 7 11, matched 8 9,
                matched 10 11] },
    { name :=
        "a candidate whose label ends its text has the text's ranges within that end drawn on the label, shifted, a range that crosses into it cut at its start; a label that does not end the text draws none"
      run :=
        pure <|
          let sheet :=
            minibufferSheet
              {
                listed :=
                  #[listedOf "/w/notes/" #[⟨1, 2⟩, ⟨3, 5⟩] (label := some "notes/"),
                    listedOf "/w/alps.md" #[⟨1, 5⟩] (label := some "alps.md"),
                    listedOf "/w/x" #[⟨3, 4⟩] (label := some "y")] }
          let candidate (stop : Nat) : Decoration :=
            { start := 0, stop, face := Completion.Displays.candidateFace }
          let matched (start stop : Nat) : Decoration :=
            { start, stop, face := Completion.Displays.matchFace }
          sheet.rows.map (·.decorations) ==
            #[#[candidate 6, matched 0 2], #[candidate 7, matched 0 2], #[candidate 1]] },
    { name := "a candidate with a label is shown by its label, with no matched range drawn"
      run :=
        pure <|
          let sheet :=
            minibufferSheet { listed := #[listedOf "w" #[⟨0, 1⟩] (label := some "write")] }
          rowTexts sheet == #["write"] &&
            sheet.rows.map (·.decorations) ==
              #[#[{ start := 0, stop := 5, face := Completion.Displays.candidateFace }]] },
    { name :=
        "an annotation is drawn in the annotation face at a column the longest shown text and the gap past the row's start, counted in characters, and a row without one has no trailing spaces"
      run :=
        pure <|
          let sheet :=
            minibufferSheet
              {
                listed :=
                  #[listedOf "é" (annotation := some "one"), listedOf "abc",
                    listedOf "w" (label := some "wide") (annotation := some "two")] }
          let column := 4 + Completion.Displays.gap
          Completion.Displays.gap == 2 &&
            rowTexts sheet ==
              #["é" ++ "".pushn ' ' (column - 1) ++ "one", "abc",
                "wide" ++ "".pushn ' ' (column - 4) ++ "two"] &&
            sheet.rows[0]?.map (·.decorations) ==
              some
                #[{ start := 0, stop := column + 4, face := Completion.Displays.candidateFace },
                  { start := column + 1, stop := column + 4
                    face := Completion.Displays.annotationFace }] },
    { name :=
        "with a listing of two groups and two rows or more, a header in the group face comes before the first candidate shown and before each whose group differs from the one above it, counted in the rows and never the last; with one row, or one group, there is none"
      run :=
        pure <|
          let listed :=
            #[listedOf "a1" (group := some "A"), listedOf "a2" (group := some "A"),
              listedOf "b1" (group := some "B"), listedOf "a3" (group := some "A")]
          let showing : Completion.Showing := { listed, grouped := Completion.grouped listed }
          let header (name : String) : Completion.Row :=
            { text := name
              decorations :=
                #[{ start := 0, stop := name.utf8ByteSize,
                    face := Completion.Displays.groupFace }] }
          (minibufferSheet showing).rows.map (·.text) == #["A", "a1", "a2", "B", "b1", "A", "a3"] &&
            (minibufferSheet showing).rows[0]? == some (header "A") &&
            rowTexts (minibufferSheet showing 4) == #["A", "a1", "a2"] &&
            rowTexts (minibufferSheet showing 5) == #["A", "a1", "a2", "B", "b1"] &&
            rowTexts (minibufferSheet showing 1) == #["a1"] &&
            rowTexts (minibufferSheet { showing with grouped := false } 3) == #["a1", "a2", "b1"] },
    { name :=
        "the window starts where it last did, earlier at the chosen candidate when it is above, and later, headers counted, until the chosen candidate is shown; with nothing chosen it is kept, and past the listing's end it is the last"
      run :=
        pure <|
          let listed := listingOf texts
          let windowAt := fun (chosen : Option Nat) (first rows : Nat) =>
            minibufferSheet { listed, chosen, first } rows
          let groupedListed :=
            (Array.range 6).map fun index =>
              listedOf s!"g{index}" (group := some (if index < 3 then "A" else "B"))
          let headed := fun (chosen first rows : Nat) =>
            minibufferSheet
              { listed := groupedListed, chosen := some chosen, first, grouped := true } rows
          (windowAt (some 9) 0 10).first == 0 && (windowAt (some 10) 0 10).first == 1 &&
            rowTexts (windowAt (some 10) 0 10) == texts.extract 1 11 &&
            (windowAt (some 3) 5 10).first == 3 &&
            (windowAt none 4 10).first == 4 &&
            (windowAt none 40 10).first == 14 &&
            (windowAt (some 14) 0 10).first == 5 &&
            (headed 3 0 4).first == 2 &&
            rowTexts (headed 3 0 4) == #["A", "g2", "B", "g3"] &&
            (headed 5 0 4).first == 3 &&
            rowTexts (headed 5 0 4) == #["B", "g3", "g4", "g5"] &&
            Completion.Displays.window
                { listed := groupedListed, chosen := some 5, grouped := true } 4 ==
              3 },
    { name := "zero rows show nothing, and an empty listing shows no rows with its window at 0"
      run :=
        pure <|
          (minibufferSheet { listed := listingOf texts, chosen := some 3 } 0).rows.isEmpty &&
            minibufferSheet { first := 4 } == {} &&
            (Completion.Display.plain "p").sheet {} == {} },
    { name :=
        "the minibuffer display starts its window at 0 for a listing of the key category with nothing chosen and no typed text, and shows the annotations in their column; the shipped displays are the minibuffer's, then corfu's"
      run :=
        pure <|
          let hints : Array KeyHint :=
            #[{ key := "f", leads := .prefix (some "file") 1 },
              { key := "s", leads := .binding (some "Save") }]
          let showing : Completion.Showing :=
            { listed := (Completion.Keys.candidates hints).map (Completion.Listed.of ·)
              category := some Completion.Keys.category }
          let shipped := Completion.Displays.minibuffer.sheet showing
          shipped.first == 0 && rowTexts shipped == #["f  +file (1)", "s  Save"] &&
            Completion.Displays.shipped.map (·.name) == #["minibuffer", "corfu"] },
    { name :=
        "every property of the display contract holds of the minibuffer display at 0, 1, 3 and 10 rows, over every showing of its table"
      run :=
        pure <|
          [0, 1, 3, 10].all fun rows =>
            (Completion.DisplayContract.failures (Completion.Displays.minibuffer rows)).isEmpty },
    { name :=
        "the five faces the minibuffer display draws, of a candidate's row, the chosen one's, a matched range, an annotation and a group's header, are in the face vocabulary, and each is drawn on a grouped listing with an annotation, ranges and a choice"
      run :=
        let listed : Array Completion.Listed :=
          #[{ candidate := { text := "ab", annotation := some "note", group := some "A" }
              ranges := #[⟨0, 1⟩] },
            { candidate := { text := "b", group := some "B" }, ranges := #[⟨0, 1⟩] }]
        let drawn :=
          (Completion.Displays.minibuffer.sheet
                { listed, chosen := some 1, grouped := Completion.grouped listed }).rows.flatMap
            fun row => row.decorations.map (·.face)
        let faces :=
          [Completion.Displays.candidateFace, Completion.Displays.chosenFace,
            Completion.Displays.matchFace, Completion.Displays.annotationFace,
            Completion.Displays.groupFace]
        pure
          (drawn.all Face.vocabularyNames.contains &&
            faces.all fun face => drawn.contains face && Face.vocabularyNames.contains face) }]

/-- The sheet the corfu display at `rows` rows answers for `showing`. -/
def corfuSheet (showing : Completion.Showing) (rows : Nat := Completion.Displays.rows) :
    Completion.Sheet :=
  (Completion.Displays.corfu rows).sheet showing

/-- The listing the corfu checks show: candidates with a kind and an
annotation, one with a kind alone, and one with a label and an annotation
and no kind. -/
def kindedListing : Array Completion.Listed :=
  #[listedOf "foldl" #[⟨0, 2⟩] (kind := some "function") (annotation := some "(f : β → α → β)"),
    listedOf "forM" (kind := some "method") (annotation := some "m Unit"),
    listedOf "fold" (kind := some "variable"),
    listedOf "toList" (label := some "list") (annotation := some "α")]

/-- The checks of the shipped corfu display (`Completion/Displays.lean`):
its rows, faces and aligned annotations, pure, over listings written here,
the display contract on it, and its faces in the vocabulary. -/
def corfuDisplayChecks : List Check :=
  [{  name :=
        "every property of the display contract holds of the corfu display at 0, 1, 3 and 10 rows, over every showing of its table, kinds among them"
      run :=
        pure <|
          [0, 1, 3, 10].all fun rows =>
            (Completion.DisplayContract.failures (Completion.Displays.corfu rows)).isEmpty },
    { name :=
        "the corfu display shows each row's kind, its text and its annotation: the kind in its family's face, the matched ranges past the kind, the annotation in the annotation face from its aligned offset, every annotation at one align-to stop; a row with a kind and no annotation has no trailing spaces and no aligned offset"
      run :=
        pure <|
          let sheet := corfuSheet { listed := kindedListing, chosen := some 1 }
          let at' (start stop : Nat) (face : FaceName) : Decoration := { start, stop, face }
          let stops := sheet.alignStops #[100, 120, 50, 40]
          rowTexts sheet ==
              #["function foldl  (f : β → α → β)", "method forM  m Unit", "variable fold",
                "list  α"] &&
            sheet.rows.map (·.alignAt) == #[some 16, some 13, none, some 6] &&
            sheet.rows.map (·.decorations) ==
              #[#[at' 0 38 Completion.Displays.corfuCandidateFace,
                  at' 0 8 (Completion.Displays.kindFace "function"),
                  at' 9 11 Completion.Displays.corfuMatchFace,
                  at' 16 38 Completion.Displays.corfuAnnotationFace],
                #[at' 0 19 Completion.Displays.corfuChosenFace,
                  at' 0 6 (Completion.Displays.kindFace "method"),
                  at' 13 19 Completion.Displays.corfuAnnotationFace],
                #[at' 0 13 Completion.Displays.corfuCandidateFace,
                  at' 0 8 (Completion.Displays.kindFace "variable")],
                #[at' 0 8 Completion.Displays.corfuCandidateFace,
                  at' 6 8 Completion.Displays.corfuAnnotationFace]] &&
            Completion.Displays.kindFace "function" == ⟨"corfu.kind.function"⟩ &&
            Completion.Displays.kindFace "method" == ⟨"corfu.kind.function"⟩ &&
            Completion.Displays.kindFace "variable" == ⟨"corfu.kind.variable"⟩ &&
            Completion.Displays.kindFace "class" == ⟨"corfu.kind.type"⟩ &&
            Completion.Displays.kindFace "module" == ⟨"corfu.kind.module"⟩ &&
            Completion.Displays.kindFace "keyword" == ⟨"corfu.kind.keyword"⟩ &&
            Completion.Displays.kindFace "word" == ⟨"corfu.kind.text"⟩ &&
            Completion.Displays.kindFace "unheard-of" == ⟨"corfu.kind"⟩ &&
            stops.map (·.offset) == #[16, 39 + 13, 73 + 6] &&
            stops.all (·.x == (stops[0]?.map (·.x)).getD 0) },
    { name :=
        "a corfu row whose kind and annotation hold line feeds shows a space for each, its decorations and aligned offset over the one-line row, its align-to stops at the flattened offsets, and the sheet's text one line per row"
      run :=
        pure <|
          let sheet :=
            corfuSheet
              {
                listed :=
                  #[listedOf "foo" (kind := some "fun\nction") (annotation := some "(x : α)\n→ β"),
                    listedOf "bar" (annotation := some "b\nc")] }
          let at' (start stop : Nat) (face : FaceName) : Decoration := { start, stop, face }
          rowTexts sheet == #["fun ction foo  (x : α) → β", "bar  b c"] &&
            sheet.rows.map (·.alignAt) == #[some 15, some 5] &&
            sheet.rows.map (·.decorations) ==
              #[#[at' 0 30 Completion.Displays.corfuCandidateFace,
                  at' 0 9 Completion.Displays.corfuKindFace,
                  at' 15 30 Completion.Displays.corfuAnnotationFace],
                #[at' 0 8 Completion.Displays.corfuCandidateFace,
                  at' 5 8 Completion.Displays.corfuAnnotationFace]] &&
            (sheet.alignStops #[100, 40]).map (·.offset) == #[15, 31 + 5] &&
            (sheet.text.splitOn "\n").length == sheet.rows.size },
    { name :=
        "a corfu row whose candidate has no kind and no annotation shows its text alone, with no aligned offset, in the row face with its matched range"
      run :=
        pure <|
          let sheet :=
            corfuSheet
              {
                listed :=
                  #[listedOf "alpha" #[⟨0, 1⟩] (kind := some "function") (annotation := some "a"),
                    listedOf "beta" #[⟨0, 1⟩]] }
          (sheet.rows[1]?.map (·.text)) == some "beta" &&
            (sheet.rows[1]?.map (·.alignAt)) == some none &&
            (sheet.rows[1]?.map (·.decorations)) ==
              some
                #[{ start := 0, stop := 4, face := Completion.Displays.corfuCandidateFace },
                  { start := 0, stop := 1, face := Completion.Displays.corfuMatchFace }] },
    { name :=
        "the corfu display shows at most its rows, its window following the choice as the minibuffer display's does, and no group headers"
      run :=
        pure <|
          let texts := (Array.range 15).map (s!"c{·}")
          let grouped : Array Completion.Listed :=
            #[listedOf "a" (group := some "A"), listedOf "b" (group := some "B")]
          let scrolled := corfuSheet { listed := listingOf texts, chosen := some 12 }
          rowTexts (corfuSheet { listed := listingOf texts }) == texts.extract 0 10 &&
            scrolled.first == 3 &&
            rowTexts scrolled == texts.extract 3 13 &&
            rowTexts (corfuSheet { listed := grouped, grouped := true }) == #["a", "b"] &&
            corfuSheet {} == {} },
    { name :=
        "the faces the corfu display draws are in the face vocabulary, and each is drawn on a listing with kinds of every family, an annotation, ranges and a choice"
      run :=
        let kinds := #["function", "variable", "class", "module", "keyword", "text", "unheard-of"]
        let listed : Array Completion.Listed :=
          kinds.map fun kind =>
            listedOf s!"{kind}x" #[⟨0, 1⟩] (kind := some kind) (annotation := some "n")
        let drawn :=
          ((Completion.Displays.corfu 10).sheet { listed, chosen := some 0 }).rows.flatMap
            fun row => row.decorations.map (·.face)
        let faces :=
          #[Completion.Displays.corfuCandidateFace, Completion.Displays.corfuChosenFace,
              Completion.Displays.corfuMatchFace, Completion.Displays.corfuAnnotationFace,
              Completion.Displays.corfuKindFace] ++
            Completion.Displays.kindFaces.map (·.2)
        pure
          (faces.size == 11 && drawn.all Face.vocabularyNames.contains &&
            faces.all fun face => drawn.contains face && Face.vocabularyNames.contains face) }]

end CompletionTest
