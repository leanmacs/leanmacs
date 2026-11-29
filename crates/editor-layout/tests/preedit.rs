//! The preedit and the queries: a frame that draws an input method's
//! uncommitted text at the focused view's cursor leaves the buffer's text
//! as it was, the rows, move and spot queries answer for the buffer as
//! they do with no preedit, and what is kept of the text is kept as with
//! none (the frame's module docs, "The preedit").
//!
//! The shaper is the fake: a glyph of the default family is 10 pixels
//! across and a line 16 down, and a glyph of the family `narrow` 7
//! across. The view carries a decoration in `narrow` and an align-to stop,
//! so a query that lays the text out under anything but the view's own
//! sources answers otherwise.

use editor_layout::Layout;
use editor_layout::face::{Face, FaceDef};
use editor_layout::scene::{
    AlignStop, Decoration, Padding, Rect, Scene, TextKey, TextRef, View, ViewId,
};
use editor_layout::shaper::fake::CellShaper;
use editor_text::{Selection, SelectionRange, Text};

/// The text: two rows, the first with a cell at `d`.
const TEXT: &str = "abc d\nef gh";

/// Where the cursor is: after `a`.
const CURSOR: usize = 1;

/// The fake, with the family `narrow` 7 pixels a glyph.
fn layout() -> Layout<CellShaper> {
    Layout::new(CellShaper::new(10.0, 16.0).with_family("narrow", 7.0, 16.0))
}

/// [`TEXT`] as text 1.
fn text_ref() -> TextRef {
    TextRef::fixed(TextKey(1), Text::from(TEXT).snapshot())
}

/// A scene of one view of `text`, 200 pixels wide and 160 down, focused,
/// with a cursor at [`CURSOR`], `abc` in `narrow`, a stop at `d`, and the
/// preedit `preedit`.
fn scene(text: &TextRef, preedit: Option<&str>) -> Scene {
    Scene {
        views: vec![View {
            id: ViewId(1),
            rect: Rect {
                x: 0,
                y: 0,
                width: 200,
                height: 160,
            },
            text: Some(text.clone()),
            selections: vec![Selection::new(vec![SelectionRange::new(CURSOR, CURSOR)], 0).unwrap()],
            decorations: vec![Decoration {
                start: 0,
                stop: 3,
                face: "narrow".to_owned(),
            }],
            stops: vec![AlignStop { offset: 4, x: 60 }],
            ..View::default()
        }],
        focused: Some(ViewId(1)),
        preedit: preedit.map(str::to_owned),
        faces: Some(vec![FaceDef {
            name: "narrow".to_owned(),
            face: Face {
                family: Some("narrow".to_owned()),
                ..Face::default()
            },
        }]),
        ..Scene::default()
    }
}

/// What the rows, move and spot queries answer for `text` after `layout`
/// framed `scene`: the rows shown, a move down from the cursor and from
/// `d`, and the spots of the cursor and of `d`.
fn answers(layout: &mut Layout<CellShaper>, scene: &Scene, text: &TextRef) -> String {
    layout.frame(scene);
    let rows = layout.rows_shown(text, 200.0, 160.0, Padding::default(), 0);
    let moves = [CURSOR, 4].map(|from| layout.lines_from(text, 200.0, 0, from, 1, None));
    let spots = [CURSOR, 4].map(|at| layout.spot(text, 200.0, 160.0, Padding::default(), 0, at));
    format!("{rows:?}\n{moves:?}\n{spots:?}")
}

#[test]
fn the_rows_query_answers_the_same_with_and_without_a_preedit() {
    let text = text_ref();
    let composing = scene(&text, Some("xy"));
    let with = answers(&mut layout(), &composing, &text);
    let without = answers(&mut layout(), &scene(&text, None), &text);
    assert_eq!(with, without);
    // The scene's snapshot is the buffer's as it was.
    let shown = &composing.views[0].text.as_ref().unwrap().snapshot;
    assert_eq!(shown.slice_to_string(0..shown.len()).as_deref(), Some(TEXT));
    assert_eq!(shown.revision(), text.snapshot.revision());
}

#[test]
fn a_frame_after_the_preedit_ends_shapes_no_row_of_the_text() {
    let text = text_ref();
    let mut layout = layout();
    layout.frame(&scene(&text, None));
    layout.frame(&scene(&text, Some("xy")));
    let shaped = layout.counters().shaped;
    layout.frame(&scene(&text, None));
    assert_eq!(layout.counters().shaped, shaped);
}

#[test]
fn a_second_frame_with_the_same_preedit_shapes_no_row_of_the_text() {
    let text = text_ref();
    let mut layout = layout();
    layout.frame(&scene(&text, Some("xy")));
    let shaped = layout.counters().shaped;
    layout.frame(&scene(&text, Some("xy")));
    assert_eq!(layout.counters().shaped, shaped);
    // Another preedit is another composed text, whose rows are shaped.
    layout.frame(&scene(&text, Some("xyz")));
    assert!(layout.counters().shaped > shaped);
}
