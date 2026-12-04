//! The position at a point of a view ([`Layout::position_at`]; `query`'s
//! module docs, "The position at a point"): the inverse of the spot. A
//! point is in pixels from the view's own top left, its padding included,
//! as a spot is, so the two compose: at every position a view shows, the
//! position at its spot is the position.
//!
//! The shaper is the fake, at 10 pixels across and 16 down at the base
//! size, so every number here is worked by hand.

use std::sync::Arc;

use editor_layout::Layout;
use editor_layout::face::{Face, FaceDef};
use editor_layout::query::{Around, Point, QueryError};
use editor_layout::scene::{Block, FixedSpans, Fold, Padding, TextKey, TextRef};
use editor_layout::shaper::Length;
use editor_layout::shaper::fake::CellShaper;
use editor_text::Text;

/// A layout on the fake at `scale`.
fn layout_at(scale: f32) -> Layout<CellShaper> {
    let mut layout = Layout::new(CellShaper::new(10.0, 16.0));
    layout.set_scale(scale);
    layout
}

/// `text`, as text 1.
fn text_of(text: &str) -> TextRef {
    TextRef::fixed(TextKey(1), Text::from(text).snapshot())
}

/// The position at `(x, y)` of a view of `text` `columns` cells wide and
/// `rows` rows tall, unpadded, from `anchor`, at scale 1.
fn hit(text: &str, columns: u32, rows: u32, anchor: usize, x: f32, y: f32) -> usize {
    layout_at(1.0)
        .position_at(
            &text_of(text),
            columns as f32 * 10.0,
            rows as f32 * 16.0,
            Padding::default(),
            anchor,
            Point { x, y },
        )
        .unwrap()
}

#[test]
fn a_point_on_a_wrapped_row_answers_the_character_drawn_there() {
    // Rows `abcd | efgh | ij`: column 1 of the second row is `f`.
    assert_eq!(hit("abcdefgh\nij", 4, 3, 0, 15.0, 24.0), 5);
}

#[test]
fn a_point_in_the_right_half_of_a_character_answers_that_character() {
    // The last pixel of `c`'s box is still `c`, and the next is `d`.
    assert_eq!(hit("abcdefgh\nij", 4, 3, 0, 29.0, 8.0), 2);
    assert_eq!(hit("abcdefgh\nij", 4, 3, 0, 30.0, 8.0), 3);
}

#[test]
fn a_point_past_a_rows_end_answers_the_end_of_its_line() {
    // Past `ij`, and below the last row, which snaps to it.
    assert_eq!(hit("abcdefgh\nij", 4, 3, 0, 35.0, 40.0), 11);
    assert_eq!(hit("abcdefgh\nij", 4, 3, 0, 35.0, 400.0), 11);
    // A point in the top padding answers on the first row.
    let padded = layout_at(1.0).position_at(
        &text_of("abcdefgh\nij"),
        40.0,
        64.0,
        Padding::new(0, 8, 0),
        0,
        Point { x: 15.0, y: 0.0 },
    );
    assert_eq!(padded, Ok(1));
    // On a wrapped row that is not its line's last, past the row's end (in
    // the right padding) is the row's last character: the boundary at the
    // wrap is the next row's. The fake breaks at characters, so the rows
    // are read from the rows query rather than assumed.
    let text = text_of("ab cdefg");
    let mut layout = layout_at(1.0);
    let padding = Padding::new(10, 0, 0);
    let rows = layout.rows_shown(&text, 60.0, 48.0, padding, 0).unwrap();
    assert!(rows.len() > 1, "{rows:?}");
    let past = layout.position_at(&text, 60.0, 48.0, padding, 0, Point { x: 55.0, y: 8.0 });
    assert_eq!(past, Ok(rows[0].stop - 1));
}

#[test]
fn a_point_on_the_first_row_after_a_fold_answers_the_character_drawn_there() {
    // Rows `ab | placeholder of 3..8 | gh`.
    let text = text_of("ab\ncd\nef\ngh");
    let folds = [Fold {
        start: 3,
        stop: 8,
        text: "…".to_owned(),
        ..Fold::default()
    }];
    let around = Around {
        blocks: &[],
        folds: &folds,
        ..Around::default()
    };
    let mut layout = layout_at(1.0);
    let mut at = |x, y| {
        layout
            .position_at_with_blocks(
                &text,
                40.0,
                64.0,
                Padding::default(),
                0,
                Point { x, y },
                around,
            )
            .unwrap()
    };
    assert_eq!(at(15.0, 40.0), 10);
    // Anywhere on the placeholder is the fold's start.
    for (x, y) in [(0.0, 16.0), (15.0, 20.0), (35.0, 31.0)] {
        assert_eq!(at(x, y), 3, "at ({x}, {y})");
    }
}

#[test]
fn a_point_on_a_block_left_of_a_row_or_in_a_view_shorter_than_a_row() {
    let text = text_of("ab\ncd\nef");
    let blocks = [Block {
        before: 3,
        text: "H".to_owned(),
        decorations: Vec::new(),
    }];
    let around = Around {
        blocks: &blocks,
        folds: &[],
        ..Around::default()
    };
    let mut layout = layout_at(1.0);
    let padding = Padding {
        gutter: 20,
        ..Padding::new(10, 0, 0)
    };
    let mut at = |x, y| {
        layout
            .position_at_with_blocks(&text, 100.0, 64.0, padding, 0, Point { x, y }, around)
            .unwrap()
    };
    // The block is drawn on the second line, above `cd`: a point on it
    // answers on `cd`.
    assert_eq!(at(45.0, 20.0), 4);
    // Left of the text, in the padding or the gutter, is its row's start.
    assert_eq!(at(0.0, 40.0), 3);
    assert_eq!(at(25.0, 40.0), 3);
    // A view shorter than a row shows none: the anchor.
    assert_eq!(
        layout_at(1.0).position_at(
            &text,
            40.0,
            15.0,
            Padding::default(),
            6,
            Point { x: 15.0, y: 8.0 }
        ),
        Ok(6)
    );
}

#[test]
fn an_anchor_that_is_not_a_position_is_refused() {
    let text = text_of("é\nab");
    let mut layout = layout_at(1.0);
    assert_eq!(
        layout.position_at(
            &text,
            40.0,
            48.0,
            Padding::default(),
            1,
            Point { x: 0.0, y: 0.0 }
        ),
        Err(QueryError::BadPosition)
    );
}

/// Every position of `text` that a view 4 cells by `rows` rows shows has a
/// spot at which the position is answered, at the layout's scale, from
/// each anchor and padding, with and without a block before the line that
/// holds offset 13.
fn round_trip(layout: &mut Layout<CellShaper>, text: &TextRef, rows: u32) {
    let paddings = [
        Padding::default(),
        Padding::new(10, 16, 16),
        Padding {
            gutter: 20,
            ..Padding::new(10, 0, 0)
        },
    ];
    let blocks = [Block {
        before: 13,
        text: "H".to_owned(),
        decorations: Vec::new(),
    }];
    let size = text.snapshot.len();
    let scale = layout.scale();
    for padding in paddings {
        let width = 40.0 * scale
            + 2.0 * layout.padding_pixels(padding.across)
            + layout.padding_pixels(padding.gutter);
        let height = rows as f32 * 16.0 * scale
            + 2.0 * layout.padding_pixels(padding.down)
            + layout.padding_pixels(padding.top);
        for blocks in [&blocks[..0], &blocks[..]] {
            let around = Around {
                blocks,
                folds: &[],
                ..Around::default()
            };
            for anchor in [0, 4, 13] {
                let mut shown = 0;
                for position in (0..=size).filter(|&p| text.snapshot.is_char_boundary(p)) {
                    let Some(spot) = layout
                        .spot_with_blocks(text, width, height, padding, anchor, position, around)
                        .unwrap()
                    else {
                        continue;
                    };
                    shown += 1;
                    let at = layout.position_at_with_blocks(
                        text,
                        width,
                        height,
                        padding,
                        anchor,
                        Point {
                            x: spot.x,
                            y: spot.y,
                        },
                        around,
                    );
                    assert_eq!(
                        at,
                        Ok(position),
                        "at {position}'s spot {spot:?}, from {anchor}, {padding:?}, at {scale}, {} blocks",
                        blocks.len()
                    );
                }
                assert!(shown > 0, "from {anchor}, {padding:?}");
            }
        }
    }
}

#[test]
fn every_position_shown_is_answered_at_its_spot() {
    for scale in [1.0, 2.0] {
        for fixture in [
            "abcdefgh\nij\n\nklmnopqrst\nu",
            "abcdefgh\nij\n\nklmnopqrst\nu\na\tb",
        ] {
            round_trip(&mut layout_at(scale), &text_of(fixture), 3);
        }
    }
    // A row in a taller face pushes the rows after it down by its own
    // height, and is as tall to the point as it is drawn.
    let spans = FixedSpans::new(&["big"], vec![(9..11, 0)]);
    let text = text_of("abcdefgh\nij\n\nklmnopqrst\nu").with_spans(Arc::new(spans));
    let mut layout = layout_at(1.0);
    layout.define(&[FaceDef {
        name: "big".to_owned(),
        face: Face {
            size: Some(Length::pixels(32)),
            ..Face::default()
        },
    }]);
    // Five rows, so that rows below the taller one are shown.
    round_trip(&mut layout, &text, 5);
}
