//! The display handle and its C functions, called the way the C glue calls
//! them: with raw pointers and out-records of words.
//!
//! What layout answers is `editor-layout`'s rule. So every answer here is
//! compared with what an `editor_layout::Layout` over the same fake shaper
//! answers for the same text, called directly in the same test: what is
//! pinned is that the values cross, and that the handle reaches the
//! document's log.
//!
//! This is an integration test of its own, so a process of its own: it
//! counts the live displays of its process, and makes documents, which
//! `tests/c_api.rs` counts in its.

use std::mem::MaybeUninit;
use std::slice;
use std::sync::{Mutex, MutexGuard, PoisonError};

use editor_ffi::display::{
    DisplayStatus, RawPicture, WireBlock, WireContinuation, WireFace, WireField, WireFold,
    WireIndent, WireMark, WireScene, WireView, editor_ffi_display_define,
    editor_ffi_display_frame_rows, editor_ffi_display_frame_text, editor_ffi_display_free,
    editor_ffi_display_heights, editor_ffi_display_hit, editor_ffi_display_live,
    editor_ffi_display_measure, editor_ffi_display_move, editor_ffi_display_new_cells,
    editor_ffi_display_new_font, editor_ffi_display_picture, editor_ffi_display_publish,
    editor_ffi_display_rows, editor_ffi_display_scene, editor_ffi_display_spot,
    editor_ffi_picture_from_png, editor_ffi_picture_to_png, encode_blocks, encode_definitions,
    encode_folds,
};
use editor_ffi::document::{
    Document, RawText, ReplaceStatus, editor_ffi_document_free, editor_ffi_document_new,
    editor_ffi_document_replace,
};
use editor_ffi::log::{RawWords, editor_ffi_document_forget};
use editor_ffi::marker::{self, RawMarked, editor_ffi_document_mark};
use editor_ffi::snapshot::{
    Snapshot, editor_ffi_document_snapshot, editor_ffi_snapshot_free, editor_ffi_snapshot_info,
};
use editor_ffi::text::editor_ffi_text_free;
use editor_layout::Layout;
use editor_layout::face::{Color, Face, FaceDef, Underline, UnderlineStyle};
use editor_layout::query::{Around, Point};
use editor_layout::scene::{
    AlignStop, Block, Continuation, Cursor, CursorShape, Decoration, Fold, Padding, Rect, Scene,
    Size, StatusField, TextKey, TextRef, View, ViewId, WrapIndent,
};
use editor_layout::shaper::fake::CellShaper;
use editor_layout::shaper::{Length, LineHeight, Slant, Weight};
use editor_text::{Anchor, Bias, Marker, Selection, SelectionRange, Text};

/// Held by each test for its whole run: the tests count the live displays
/// of the process, so no two of them run at once.
static ONE_AT_A_TIME: Mutex<()> = Mutex::new(());

/// The lock that keeps this test the only one running.
fn alone() -> MutexGuard<'static, ()> {
    ONE_AT_A_TIME.lock().unwrap_or_else(PoisonError::into_inner)
}

/// A new document holding `text`.
fn document_new(text: &str) -> *mut Document {
    // SAFETY: the pointer and length are those of `text`, alive for the call.
    unsafe { editor_ffi_document_new(text.as_ptr(), text.len()) }
}

/// The words of a filled record, as numbers, with its status; the buffer is
/// handed back.
///
/// # Safety
///
/// `raw` was filled by the library, and its buffer has not been handed
/// back.
unsafe fn take(raw: RawWords) -> (u64, Vec<u64>) {
    // SAFETY: the record's buffer is `len` bytes, owned until handed back.
    let bytes = unsafe { slice::from_raw_parts(raw.words, raw.len) }.to_vec();
    // SAFETY: the buffer came from the library in this record, handed back
    // once.
    unsafe { editor_ffi_text_free(raw.words, raw.len) };
    let words = bytes
        .as_chunks::<8>()
        .0
        .iter()
        .map(|word| u64::from_le_bytes(*word))
        .collect();
    (raw.status, words)
}

/// A view's blocks or folds as they cross: words and a string.
type Crossed = (Vec<u8>, String);

/// The rows a display shows of a snapshot, through C, as pairs; or the
/// status of its refusal.
fn rows(
    display: *const editor_ffi::display::Display,
    snapshot: *const Snapshot,
    width: u64,
    height: u64,
    anchor: usize,
) -> Result<Vec<(usize, usize)>, u64> {
    rows_padded(display, snapshot, width, height, (0, 0, 0), anchor)
}

/// [`rows`] of a view padded `padding` points across, down and top.
fn rows_padded(
    display: *const editor_ffi::display::Display,
    snapshot: *const Snapshot,
    width: u64,
    height: u64,
    padding: (u64, u64, u64),
    anchor: usize,
) -> Result<Vec<(usize, usize)>, u64> {
    rows_blocked(
        display,
        snapshot,
        width,
        height,
        padding,
        anchor,
        &encode_blocks(&[]),
    )
}

/// [`rows_padded`] of a view with the blocks `blocks` spell, as words and
/// a string.
fn rows_blocked(
    display: *const editor_ffi::display::Display,
    snapshot: *const Snapshot,
    width: u64,
    height: u64,
    padding: (u64, u64, u64),
    anchor: usize,
    blocks: &(Vec<u8>, String),
) -> Result<Vec<(usize, usize)>, u64> {
    rows_guttered(display, snapshot, width, height, padding, 0, anchor, blocks)
}

/// [`rows_blocked`] of a view with a gutter `gutter` points wide.
#[expect(
    clippy::too_many_arguments,
    reason = "one argument per argument of the C function it calls, as Lean passes them"
)]
fn rows_guttered(
    display: *const editor_ffi::display::Display,
    snapshot: *const Snapshot,
    width: u64,
    height: u64,
    padding: (u64, u64, u64),
    gutter: u64,
    anchor: usize,
    blocks: &(Vec<u8>, String),
) -> Result<Vec<(usize, usize)>, u64> {
    let around = (blocks, &encode_folds(&[]));
    rows_around(
        display, snapshot, width, height, padding, gutter, anchor, around,
    )
}

/// [`rows_guttered`] of a view with the blocks and the folds `around`
/// spells, each as words and a string.
#[expect(
    clippy::too_many_arguments,
    reason = "one argument per argument of the C function it calls, as Lean passes them"
)]
fn rows_around(
    display: *const editor_ffi::display::Display,
    snapshot: *const Snapshot,
    width: u64,
    height: u64,
    padding: (u64, u64, u64),
    gutter: u64,
    anchor: usize,
    (blocks, folds): (&Crossed, &Crossed),
) -> Result<Vec<(usize, usize)>, u64> {
    let mut raw = MaybeUninit::<RawWords>::uninit();
    // SAFETY: both handles are live, the blocks' and the folds' buffers
    // are alive for the call, and `raw` is writable.
    let (status, words) = unsafe {
        editor_ffi_display_rows(
            display,
            snapshot,
            width,
            height,
            padding.0,
            padding.1,
            padding.2,
            gutter,
            // The default tab width.
            8,
            anchor,
            blocks.0.as_ptr(),
            blocks.0.len(),
            blocks.1.as_ptr(),
            blocks.1.len(),
            folds.0.as_ptr(),
            folds.0.len(),
            folds.1.as_ptr(),
            folds.1.len(),
            raw.as_mut_ptr(),
        );
        take(raw.assume_init())
    };
    if status != DisplayStatus::Done as u64 {
        return Err(status);
    }
    assert_eq!(words.len(), 1 + 2 * words[0] as usize);
    Ok(words[1..]
        .as_chunks::<2>()
        .0
        .iter()
        .map(|[start, stop]| (*start as usize, *stop as usize))
        .collect())
}

/// Where a move goes through C: the position and the goal.
fn moved(
    display: *const editor_ffi::display::Display,
    snapshot: *const Snapshot,
    width: u64,
    position: usize,
    lines: i64,
    goal: Option<u64>,
) -> Result<(usize, u64), u64> {
    moved_padded(display, snapshot, width, 0, position, lines, goal)
}

/// [`moved`] in a view padded `across` points across.
fn moved_padded(
    display: *const editor_ffi::display::Display,
    snapshot: *const Snapshot,
    width: u64,
    across: u64,
    position: usize,
    lines: i64,
    goal: Option<u64>,
) -> Result<(usize, u64), u64> {
    moved_guttered(display, snapshot, width, (across, 0), position, lines, goal)
}

/// [`moved`] in a view padded `across` points across, with a gutter
/// `gutter` points wide: `padding` is the two.
fn moved_guttered(
    display: *const editor_ffi::display::Display,
    snapshot: *const Snapshot,
    width: u64,
    (across, gutter): (u64, u64),
    position: usize,
    lines: i64,
    goal: Option<u64>,
) -> Result<(usize, u64), u64> {
    let folds = encode_folds(&[]);
    moved_folded(
        display,
        snapshot,
        width,
        (across, gutter, 8),
        position,
        lines,
        goal,
        &folds,
    )
}

/// [`moved_guttered`] in a view with the folds `folds` spells, its tabs
/// `tab_width` columns wide.
#[expect(
    clippy::too_many_arguments,
    reason = "one argument per argument of the C function it calls, as Lean passes them"
)]
fn moved_folded(
    display: *const editor_ffi::display::Display,
    snapshot: *const Snapshot,
    width: u64,
    (across, gutter, tab_width): (u64, u64, u64),
    position: usize,
    lines: i64,
    goal: Option<u64>,
    folds: &(Vec<u8>, String),
) -> Result<(usize, u64), u64> {
    let mut raw = MaybeUninit::<RawWords>::uninit();
    // SAFETY: both handles are live, the folds' buffers are alive for the
    // call, and `raw` is writable.
    let (status, words) = unsafe {
        editor_ffi_display_move(
            display,
            snapshot,
            width,
            across,
            gutter,
            tab_width,
            position,
            lines,
            goal.is_some(),
            goal.unwrap_or(0),
            folds.0.as_ptr(),
            folds.0.len(),
            folds.1.as_ptr(),
            folds.1.len(),
            raw.as_mut_ptr(),
        );
        take(raw.assume_init())
    };
    if status != DisplayStatus::Done as u64 {
        return Err(status);
    }
    Ok((words[0] as usize, words[1]))
}

/// Where a position is drawn through C: whether it is shown, and its x,
/// its y and its row's height; or the status of its refusal.
fn spot(
    display: *const editor_ffi::display::Display,
    snapshot: *const Snapshot,
    width: u64,
    height: u64,
    padding: (u64, u64, u64),
    anchor: usize,
    position: usize,
) -> Result<Option<(u64, u64, u64)>, u64> {
    spot_blocked(
        display,
        snapshot,
        width,
        height,
        padding,
        anchor,
        position,
        &encode_blocks(&[]),
    )
}

/// [`spot`] in a view with the blocks `blocks` spell.
#[expect(
    clippy::too_many_arguments,
    reason = "one argument per argument of the C function it calls, as Lean passes them"
)]
fn spot_blocked(
    display: *const editor_ffi::display::Display,
    snapshot: *const Snapshot,
    width: u64,
    height: u64,
    padding: (u64, u64, u64),
    anchor: usize,
    position: usize,
    blocks: &(Vec<u8>, String),
) -> Result<Option<(u64, u64, u64)>, u64> {
    let padding = (padding.0, padding.1, padding.2, 0);
    spot_guttered(
        display, snapshot, width, height, padding, anchor, position, blocks,
    )
}

/// [`spot_blocked`] of a view whose padding is across, down, top and a
/// gutter's width.
#[expect(
    clippy::too_many_arguments,
    reason = "one argument per argument of the C function it calls, as Lean passes them"
)]
fn spot_guttered(
    display: *const editor_ffi::display::Display,
    snapshot: *const Snapshot,
    width: u64,
    height: u64,
    padding: (u64, u64, u64, u64),
    anchor: usize,
    position: usize,
    blocks: &(Vec<u8>, String),
) -> Result<Option<(u64, u64, u64)>, u64> {
    let around = (blocks, &encode_folds(&[]));
    spot_around(
        display, snapshot, width, height, padding, anchor, position, around,
    )
}

/// [`spot_guttered`] in a view with the blocks and the folds `around`
/// spells.
#[expect(
    clippy::too_many_arguments,
    reason = "one argument per argument of the C function it calls, as Lean passes them"
)]
fn spot_around(
    display: *const editor_ffi::display::Display,
    snapshot: *const Snapshot,
    width: u64,
    height: u64,
    padding: (u64, u64, u64, u64),
    anchor: usize,
    position: usize,
    (blocks, folds): (&Crossed, &Crossed),
) -> Result<Option<(u64, u64, u64)>, u64> {
    let mut raw = MaybeUninit::<RawWords>::uninit();
    // SAFETY: both handles are live, the blocks' and the folds' buffers
    // are alive for the call, and `raw` is writable.
    let (status, words) = unsafe {
        editor_ffi_display_spot(
            display,
            snapshot,
            width,
            height,
            padding.0,
            padding.1,
            padding.2,
            padding.3,
            // The default tab width.
            8,
            anchor,
            position,
            blocks.0.as_ptr(),
            blocks.0.len(),
            blocks.1.as_ptr(),
            blocks.1.len(),
            folds.0.as_ptr(),
            folds.0.len(),
            folds.1.as_ptr(),
            folds.1.len(),
            raw.as_mut_ptr(),
        );
        take(raw.assume_init())
    };
    if status != DisplayStatus::Done as u64 {
        return Err(status);
    }
    assert_eq!(words.len(), 4);
    Ok((words[0] != 0).then_some((words[1], words[2], words[3])))
}

/// The position at `point` of a view through C, padded across, down, top
/// and a gutter's width, with the blocks and the folds `around` spells; or
/// the status of its refusal.
#[expect(
    clippy::too_many_arguments,
    reason = "one argument per argument of the C function it calls, as Lean passes them"
)]
fn hit(
    display: *const editor_ffi::display::Display,
    snapshot: *const Snapshot,
    width: u64,
    height: u64,
    padding: (u64, u64, u64, u64),
    anchor: usize,
    (x, y): (u64, u64),
    (blocks, folds): (&Crossed, &Crossed),
) -> Result<usize, u64> {
    let mut raw = MaybeUninit::<RawWords>::uninit();
    // SAFETY: both handles are live, the blocks' and the folds' buffers
    // are alive for the call, and `raw` is writable.
    let (status, words) = unsafe {
        editor_ffi_display_hit(
            display,
            snapshot,
            width,
            height,
            padding.0,
            padding.1,
            padding.2,
            padding.3,
            // The default tab width.
            8,
            anchor,
            x,
            y,
            blocks.0.as_ptr(),
            blocks.0.len(),
            blocks.1.as_ptr(),
            blocks.1.len(),
            folds.0.as_ptr(),
            folds.0.len(),
            folds.1.as_ptr(),
            folds.1.len(),
            raw.as_mut_ptr(),
        );
        take(raw.assume_init())
    };
    if status != DisplayStatus::Done as u64 {
        return Err(status);
    }
    assert_eq!(words.len(), 1);
    Ok(words[0] as usize)
}

/// The rows `Layout` itself shows of `text`, as pairs.
fn rows_directly(text: &str, width: f32, height: f32, anchor: usize) -> Vec<(usize, usize)> {
    let mut layout = Layout::new(CellShaper::new(8.0, 16.0));
    let text = TextRef::fixed(TextKey(0), Text::from(text).snapshot());
    layout
        .rows_shown(&text, width, height, Padding::default(), anchor)
        .unwrap()
        .into_iter()
        .map(|row| (row.start, row.stop))
        .collect()
}

#[test]
fn a_display_is_live_from_new_until_free_and_answers_the_queries_as_layout_does() {
    let _alone = alone();
    let before = editor_ffi_display_live();
    let display = editor_ffi_display_new_cells(8, 16);
    assert_eq!(editor_ffi_display_live(), before + 1);
    let text = "abcdefgh\nij\n\tk";
    let document = document_new(text);
    // SAFETY: `document` is live.
    let snapshot = unsafe { editor_ffi_document_snapshot(document) };
    assert_eq!(
        rows(display, snapshot, 32, 64, 2),
        Ok(rows_directly(text, 32.0, 64.0, 2))
    );
    let mut layout = Layout::new(CellShaper::new(8.0, 16.0));
    let direct = TextRef::fixed(TextKey(0), Text::from(text).snapshot());
    for (position, lines, goal) in [(1, 1, None), (6, 2, Some(20)), (13, -3, None)] {
        let expected = layout
            .lines_from(
                &direct,
                32.0,
                0,
                position,
                lines,
                goal.map(|goal| goal as f32),
            )
            .unwrap();
        assert_eq!(
            moved(display, snapshot, 32, position, lines, goal),
            Ok((expected.position, expected.goal as u64))
        );
    }
    assert_eq!(
        rows(display, snapshot, 32, 64, 99),
        Err(DisplayStatus::BadPosition as u64)
    );
    assert_eq!(
        moved(display, snapshot, 32, 99, 1, None),
        Err(DisplayStatus::BadPosition as u64)
    );
    // SAFETY: each handle is live and freed once.
    unsafe {
        editor_ffi_snapshot_free(snapshot);
        editor_ffi_document_free(document);
        editor_ffi_display_free(display);
    }
    assert_eq!(editor_ffi_display_live(), before);
}

/// The headers of the two excerpts of `two\n\nalpha\n`, before 0 and 5,
/// as they cross and as layout takes them.
fn headers() -> (Vec<WireBlock>, Vec<Block>) {
    let wire: Vec<WireBlock> = [(0, "one.txt"), (5, "two.txt")]
        .iter()
        .map(|(before, text)| WireBlock {
            before: *before,
            text: (*text).to_owned(),
            decorations: vec![(0, 7, "block-header".to_owned())],
        })
        .collect();
    let layout = wire
        .iter()
        .map(|block| Block {
            before: block.before as usize,
            text: block.text.clone(),
            decorations: vec![Decoration {
                start: 0,
                stop: 7,
                face: "block-header".to_owned(),
            }],
        })
        .collect();
    (wire, layout)
}

#[test]
fn the_rows_and_a_spot_with_blocks_answer_as_layout_does_through_c() {
    let _alone = alone();
    let display = editor_ffi_display_new_cells(8, 16);
    let text = "two\n\nalpha\n";
    let document = document_new(text);
    // SAFETY: `document` is live.
    let snapshot = unsafe { editor_ffi_document_snapshot(document) };
    let (wire, blocks) = headers();
    let crossed = encode_blocks(&wire);
    let mut layout = Layout::new(CellShaper::new(8.0, 16.0));
    let direct = TextRef::fixed(TextKey(0), Text::from(text).snapshot());
    for (height, anchor) in [(64, 0), (32, 5), (16, 5), (128, 0)] {
        let expected: Vec<(usize, usize)> = layout
            .rows_shown_with_blocks(
                &direct,
                320.0,
                height as f32,
                Padding::default(),
                anchor,
                Around {
                    blocks: &blocks,
                    folds: &[],
                    ..Around::default()
                },
            )
            .unwrap()
            .into_iter()
            .map(|row| (row.start, row.stop))
            .collect();
        assert_eq!(
            rows_blocked(display, snapshot, 320, height, (0, 0, 0), anchor, &crossed),
            Ok(expected),
            "{height} tall from {anchor}"
        );
    }
    // `alpha` is below two block rows and two text rows.
    let expected = layout
        .spot_with_blocks(
            &direct,
            320.0,
            128.0,
            Padding::default(),
            0,
            6,
            Around {
                blocks: &blocks,
                folds: &[],
                ..Around::default()
            },
        )
        .unwrap()
        .unwrap();
    assert_eq!(expected.y, 64.0);
    assert_eq!(
        spot_blocked(display, snapshot, 320, 128, (0, 0, 0), 0, 6, &crossed),
        Ok(Some((expected.x as u64, 64, 16)))
    );
    // Words that spell no blocks are refused as a bad position.
    let broken = (crossed.0.clone(), String::from("one"));
    assert_eq!(
        rows_blocked(display, snapshot, 320, 64, (0, 0, 0), 0, &broken),
        Err(DisplayStatus::BadPosition as u64)
    );
    assert_eq!(
        spot_blocked(display, snapshot, 320, 64, (0, 0, 0), 0, 6, &broken),
        Err(DisplayStatus::BadPosition as u64)
    );
    // SAFETY: each handle is live and freed once.
    unsafe {
        editor_ffi_snapshot_free(snapshot);
        editor_ffi_document_free(document);
        editor_ffi_display_free(display);
    }
}

#[test]
fn the_rows_a_move_and_a_spot_with_a_fold_answer_as_layout_does_through_c() {
    let _alone = alone();
    let display = editor_ffi_display_new_cells(8, 16);
    let text = "ab\ncd\nef\ngh\nij";
    let document = document_new(text);
    // SAFETY: `document` is live.
    let snapshot = unsafe { editor_ffi_document_snapshot(document) };
    // Rows 1 and 2 folded, with a placeholder of its own faces.
    let wire = vec![WireFold {
        start: 3,
        stop: 8,
        text: "▸ two".to_owned(),
        decorations: vec![(0, 3, "fold-summary".to_owned())],
    }];
    let crossed = encode_folds(&wire);
    let folds = vec![Fold {
        start: 3,
        stop: 8,
        text: "▸ two".to_owned(),
        decorations: vec![Decoration {
            start: 0,
            stop: 3,
            face: "fold-summary".to_owned(),
        }],
    }];
    let none = encode_blocks(&[]);
    let mut layout = Layout::new(CellShaper::new(8.0, 16.0));
    let direct = TextRef::fixed(TextKey(0), Text::from(text).snapshot());
    let around = Around {
        blocks: &[],
        folds: &folds,
        ..Around::default()
    };
    for (height, anchor) in [(64, 0), (32, 4), (16, 7), (128, 0)] {
        let expected: Vec<(usize, usize)> = layout
            .rows_shown_with_blocks(
                &direct,
                320.0,
                height as f32,
                Padding::default(),
                anchor,
                around,
            )
            .unwrap()
            .into_iter()
            .map(|row| (row.start, row.stop))
            .collect();
        assert_eq!(
            rows_around(
                display,
                snapshot,
                320,
                height,
                (0, 0, 0),
                0,
                anchor,
                (&none, &crossed)
            ),
            Ok(expected),
            "{height} tall from {anchor}"
        );
    }
    // The fold is one row of the rows shown.
    assert_eq!(
        rows_around(
            display,
            snapshot,
            320,
            64,
            (0, 0, 0),
            0,
            0,
            (&none, &crossed)
        ),
        Ok(vec![(0, 2), (3, 8), (9, 11), (12, 14)])
    );
    // One row down from the row above the fold lands on its start, and one
    // more on the row after it, the goal passed back.
    for (position, lines, goal) in [(1, 1, None), (3, 1, Some(8)), (10, -1, None)] {
        let expected = layout
            .lines_from_padded(
                &direct,
                320.0,
                Padding::default(),
                position,
                lines,
                goal.map(|goal| goal as f32),
                around,
            )
            .unwrap();
        assert_eq!(
            moved_folded(
                display,
                snapshot,
                320,
                (0, 0, 8),
                position,
                lines,
                goal,
                &crossed
            ),
            Ok((expected.position, expected.goal as u64)),
            "{lines} from {position}"
        );
    }
    assert_eq!(
        moved_folded(display, snapshot, 320, (0, 0, 8), 1, 1, None, &crossed),
        Ok((3, 8))
    );
    // A position the fold covers is drawn at the placeholder's start, and
    // one below it a row higher than without it.
    for position in [4, 7, 10] {
        let expected = layout
            .spot_with_blocks(
                &direct,
                320.0,
                128.0,
                Padding::default(),
                0,
                position,
                around,
            )
            .unwrap()
            .map(|spot| (spot.x as u64, spot.y as u64, spot.height.ceil() as u64));
        assert_eq!(
            spot_around(
                display,
                snapshot,
                320,
                128,
                (0, 0, 0, 0),
                0,
                position,
                (&none, &crossed)
            ),
            Ok(expected),
            "at {position}"
        );
    }
    assert_eq!(
        spot_around(
            display,
            snapshot,
            320,
            128,
            (0, 0, 0, 0),
            0,
            7,
            (&none, &crossed)
        ),
        Ok(Some((0, 16, 16)))
    );
    // Words that spell no folds are refused as a bad position.
    let broken = (crossed.0.clone(), String::from("x"));
    assert_eq!(
        rows_around(
            display,
            snapshot,
            320,
            64,
            (0, 0, 0),
            0,
            0,
            (&none, &broken)
        ),
        Err(DisplayStatus::BadPosition as u64)
    );
    assert_eq!(
        moved_folded(display, snapshot, 320, (0, 0, 8), 1, 1, None, &broken),
        Err(DisplayStatus::BadPosition as u64)
    );
    assert_eq!(
        spot_around(
            display,
            snapshot,
            320,
            128,
            (0, 0, 0, 0),
            0,
            7,
            (&none, &broken)
        ),
        Err(DisplayStatus::BadPosition as u64)
    );
    // SAFETY: each handle is live and freed once.
    unsafe {
        editor_ffi_snapshot_free(snapshot);
        editor_ffi_document_free(document);
        editor_ffi_display_free(display);
    }
}

#[test]
fn a_published_views_frame_rows_through_c_are_its_text_rows_only() {
    let _alone = alone();
    let display = editor_ffi_display_new_cells(8, 16);
    let document = document_new("two\n\nalpha\n");
    // SAFETY: `document` is live.
    let snapshot = unsafe { editor_ffi_document_snapshot(document) };
    let wire = WireScene {
        size: [320, 160],
        views: vec![WireView {
            id: 3,
            rect: [0, 0, 320, 160],
            snapshot: Some(0),
            blocks: headers().0,
            ..WireView::default()
        }],
        ..WireScene::default()
    };
    let (words, strings) = wire.encode();
    assert!(publish(display, &words, &strings, &[snapshot]));
    // The frame has the two block rows.
    assert_eq!(frame_text(display).matches("block ").count(), 2);
    let mut raw = MaybeUninit::uninit();
    // SAFETY: `display` is live, and `raw` filled before it is read.
    let (status, rows) = unsafe {
        editor_ffi_display_frame_rows(display, 3, raw.as_mut_ptr());
        take(raw.assume_init())
    };
    assert_eq!((status, rows), (0, vec![4, 0, 3, 4, 4, 5, 10, 11, 11]));
    // SAFETY: each handle is live and freed once.
    unsafe {
        editor_ffi_snapshot_free(snapshot);
        editor_ffi_document_free(document);
        editor_ffi_display_free(display);
    }
}

#[test]
fn a_views_gutter_marks_are_left_out_of_its_frame_rows_through_c() {
    let _alone = alone();
    let display = editor_ffi_display_new_cells(8, 16);
    let document = document_new("a\nb\n");
    // SAFETY: `document` is live.
    let snapshot = unsafe { editor_ffi_document_snapshot(document) };
    let mark = |start, stop, text: &str| WireMark {
        start,
        stop,
        text: text.to_owned(),
        face: "diff.added".to_owned(),
    };
    let wire = WireScene {
        size: [320, 160],
        views: vec![WireView {
            id: 3,
            rect: [0, 0, 320, 160],
            snapshot: Some(0),
            padding: Padding {
                gutter: 8,
                ..Padding::default()
            },
            marks: vec![mark(0, 2, "+"), mark(2, 4, "+")],
            ..WireView::default()
        }],
        ..WireScene::default()
    };
    let (words, strings) = wire.encode();
    assert!(publish(display, &words, &strings, &[snapshot]));
    // The frame has the two mark rows, and the text is past the gutter.
    assert_eq!(frame_text(display).matches("mark ").count(), 2);
    assert!(frame_text(display).contains("row x 8 "));
    let mut raw = MaybeUninit::uninit();
    // SAFETY: `display` is live, and `raw` filled before it is read.
    let (status, rows) = unsafe {
        editor_ffi_display_frame_rows(display, 3, raw.as_mut_ptr());
        take(raw.assume_init())
    };
    // Its three text rows, and no mark row among them.
    assert_eq!((status, rows), (0, vec![3, 0, 1, 2, 3, 4, 4]));
    // SAFETY: each handle is live and freed once.
    unsafe {
        editor_ffi_snapshot_free(snapshot);
        editor_ffi_document_free(document);
        editor_ffi_display_free(display);
    }
}

#[test]
fn the_rows_a_spot_and_a_move_take_a_views_gutter_off_through_c() {
    let _alone = alone();
    let display = editor_ffi_display_new_cells(8, 16);
    let text = "abcdefghij\nk\n";
    let document = document_new(text);
    // SAFETY: `document` is live.
    let snapshot = unsafe { editor_ffi_document_snapshot(document) };
    let direct = TextRef::fixed(TextKey(0), Text::from(text).snapshot());
    let mut layout = Layout::new(CellShaper::new(8.0, 16.0));
    let padding = Padding {
        gutter: 16,
        ..Padding::new(4, 0, 0)
    };
    let expected: Vec<(usize, usize)> = layout
        .rows_shown(&direct, 64.0, 160.0, padding, 0)
        .unwrap()
        .into_iter()
        .map(|row| (row.start, row.stop))
        .collect();
    let none = encode_blocks(&[]);
    assert_eq!(
        rows_guttered(display, snapshot, 64, 160, (4, 0, 0), 16, 0, &none),
        Ok(expected)
    );
    let spot = layout
        .spot(&direct, 64.0, 160.0, padding, 0, 5)
        .unwrap()
        .unwrap();
    assert_eq!(
        spot_guttered(display, snapshot, 64, 160, (4, 0, 0, 16), 0, 5, &none),
        Ok(Some((spot.x as u64, spot.y as u64, 16)))
    );
    let moved = layout
        .lines_from_padded(&direct, 64.0, padding, 1, 1, None, Around::default())
        .unwrap();
    assert_eq!(
        moved_guttered(display, snapshot, 64, (4, 16), 1, 1, None),
        Ok((moved.position, moved.goal as u64))
    );
    // SAFETY: each handle is live and freed once.
    unsafe {
        editor_ffi_snapshot_free(snapshot);
        editor_ffi_document_free(document);
        editor_ffi_display_free(display);
    }
}

#[test]
fn a_hit_answers_as_layout_does_through_c() {
    let _alone = alone();
    let display = editor_ffi_display_new_cells(8, 16);
    let text = "abcdefgh\nij\nkl\nmn\nop";
    let document = document_new(text);
    // SAFETY: `document` is live.
    let snapshot = unsafe { editor_ffi_document_snapshot(document) };
    let direct = TextRef::fixed(TextKey(0), Text::from(text).snapshot());
    // A block above `ij`, and `kl` and `mn` folded.
    let wire_blocks = vec![WireBlock {
        before: 9,
        text: "H".to_owned(),
        decorations: Vec::new(),
    }];
    let blocks = vec![Block {
        before: 9,
        text: "H".to_owned(),
        decorations: Vec::new(),
    }];
    let wire_folds = vec![WireFold {
        start: 12,
        stop: 17,
        text: "…".to_owned(),
        decorations: Vec::new(),
    }];
    let folds = vec![Fold {
        start: 12,
        stop: 17,
        text: "…".to_owned(),
        decorations: Vec::new(),
    }];
    let crossed = (encode_blocks(&wire_blocks), encode_folds(&wire_folds));
    let around = Around {
        blocks: &blocks,
        folds: &folds,
        ..Around::default()
    };
    let padding = Padding {
        gutter: 8,
        ..Padding::new(4, 2, 6)
    };
    let mut layout = Layout::new(CellShaper::new(8.0, 16.0));
    // A view 4 cells wide past its padding and seven rows tall.
    let (width, height) = (52, 122);
    for y in (0..height).step_by(5) {
        for x in (0..width).step_by(3) {
            // A whole pixel is hit at its centre.
            let point = Point {
                x: x as f32 + 0.5,
                y: y as f32 + 0.5,
            };
            let expected = layout
                .position_at_with_blocks(
                    &direct,
                    width as f32,
                    height as f32,
                    padding,
                    0,
                    point,
                    around,
                )
                .unwrap();
            assert_eq!(
                hit(
                    display,
                    snapshot,
                    width,
                    height,
                    (4, 2, 6, 8),
                    0,
                    (x, y),
                    (&crossed.0, &crossed.1)
                ),
                Ok(expected),
                "at ({x}, {y})"
            );
        }
    }
    // A bad anchor, and block or fold words that spell none, are refused.
    let refused = |anchor, around: (&Crossed, &Crossed)| {
        hit(
            display,
            snapshot,
            width,
            height,
            (4, 2, 6, 8),
            anchor,
            (0, 0),
            around,
        )
    };
    let bad = Err(DisplayStatus::BadPosition as u64);
    assert_eq!(refused(99, (&crossed.0, &crossed.1)), bad);
    // Strings shorter than the texts the words count.
    let broken_blocks = (crossed.0.0.clone(), String::new());
    let broken_folds = (crossed.1.0.clone(), String::from("x"));
    assert_eq!(refused(0, (&broken_blocks, &crossed.1)), bad);
    assert_eq!(refused(0, (&crossed.0, &broken_folds)), bad);
    // SAFETY: each handle is live and freed once.
    unsafe {
        editor_ffi_snapshot_free(snapshot);
        editor_ffi_document_free(document);
        editor_ffi_display_free(display);
    }
}

#[test]
fn the_hit_at_a_spot_crossed_as_whole_pixels_is_its_position_where_edges_are_fractions() {
    let _alone = alone();
    let display = editor_ffi_display_new_cells(8, 16);
    let text = "abcdefghij\nk\n\nlmnopq\nrs";
    let document = document_new(text);
    // SAFETY: `document` is live.
    let snapshot = unsafe { editor_ffi_document_snapshot(document) };
    // A block above `lmnopq`, so a row's top below it is a fraction too.
    let blocks = encode_blocks(&[WireBlock {
        before: 14,
        text: "H".to_owned(),
        decorations: Vec::new(),
    }]);
    let folds = encode_folds(&[]);
    // At these scales a cell is 8.8, 12 or 10.4 pixels across and 17.6,
    // 24 or 20.8 down, and the padding a fraction too: most edges fall
    // between two pixels.
    let mut checked = 0;
    for scale in [1.1, 1.5, 1.3] {
        // SAFETY: `display` is live.
        unsafe { &*display }.set_scale(scale);
        for padding in [(0, 0, 0, 0), (3, 1, 2, 5)] {
            for anchor in [0, 4, 11, 14] {
                for position in 0..=text.len() {
                    let Ok(Some((x, y, _))) = spot_around(
                        display,
                        snapshot,
                        90,
                        200,
                        padding,
                        anchor,
                        position,
                        (&blocks, &folds),
                    ) else {
                        continue;
                    };
                    checked += 1;
                    assert_eq!(
                        hit(
                            display,
                            snapshot,
                            90,
                            200,
                            padding,
                            anchor,
                            (x, y),
                            (&blocks, &folds)
                        ),
                        Ok(position),
                        "at scale {scale}, padding {padding:?}, from {anchor}: \
                         {position}'s spot ({x}, {y})"
                    );
                }
            }
        }
    }
    assert!(checked > 100, "only {checked} positions were shown");
    // SAFETY: each handle is live and freed once.
    unsafe {
        editor_ffi_snapshot_free(snapshot);
        editor_ffi_document_free(document);
        editor_ffi_display_free(display);
    }
}

#[test]
fn a_spot_crosses_as_whole_pixels_x_and_y_to_the_nearest_a_half_down_and_its_height_up() {
    let _alone = alone();
    let display = editor_ffi_display_new_cells(8, 16);
    let text = "ab\ncd\nefgh\nij";
    let document = document_new(text);
    // SAFETY: `document` is live.
    let snapshot = unsafe { editor_ffi_document_snapshot(document) };
    let direct = TextRef::fixed(TextKey(0), Text::from(text).snapshot());
    let padding = Padding::new(3, 1, 2);
    // At scale 1.1 every length is a fraction of a pixel.
    let mut layout = Layout::new(CellShaper::new(8.0, 16.0));
    layout.set_scale(1.1);
    // SAFETY: `display` is live.
    unsafe { &*display }.set_scale(1.1);
    let expected = layout
        .spot(&direct, 200.0, 160.0, padding, 0, 9)
        .unwrap()
        .unwrap();
    assert!(expected.x.fract() != 0.0 && expected.y.fract() != 0.0);
    assert!(expected.height.fract() != 0.0);
    // Each the first pixel whose centre is at or past the edge.
    assert_eq!(
        spot(display, snapshot, 200, 160, (3, 1, 2), 0, 9),
        Ok(Some((
            (expected.x - 0.5).ceil() as u64,
            (expected.y - 0.5).ceil() as u64,
            expected.height.ceil() as u64
        )))
    );
    // A position the view does not show, and one that is no position.
    assert_eq!(spot(display, snapshot, 200, 160, (3, 1, 2), 3, 0), Ok(None));
    assert_eq!(
        spot(display, snapshot, 200, 160, (0, 0, 0), 0, 99),
        Err(DisplayStatus::BadPosition as u64)
    );
    // SAFETY: each handle is live and freed once.
    unsafe {
        editor_ffi_snapshot_free(snapshot);
        editor_ffi_document_free(document);
        editor_ffi_display_free(display);
    }
}

#[test]
fn a_document_whose_log_was_forgotten_is_laid_out_again_from_its_snapshot() {
    let _alone = alone();
    let display = editor_ffi_display_new_cells(8, 16);
    let document = document_new("abcdefgh\nij");
    // SAFETY: `document` is live.
    let first = unsafe { editor_ffi_document_snapshot(document) };
    assert!(rows(display, first, 32, 64, 0).is_ok());
    let inserted = "0123\n";
    // SAFETY: `document` is live, and `inserted` alive for the call.
    let second = unsafe {
        assert_eq!(
            editor_ffi_document_replace(document, 0, 0, inserted.as_ptr(), inserted.len()),
            ReplaceStatus::Done as u64
        );
        let mut info = MaybeUninit::uninit();
        let latest = editor_ffi_document_snapshot(document);
        editor_ffi_snapshot_info(latest, info.as_mut_ptr());
        assert!(editor_ffi_document_forget(
            document,
            info.assume_init().revision
        ));
        latest
    };
    assert_eq!(
        rows(display, second, 32, 64, 0),
        Ok(rows_directly("0123\nabcdefgh\nij", 32.0, 64.0, 0))
    );
    // SAFETY: each handle is live and freed once.
    unsafe {
        editor_ffi_snapshot_free(first);
        editor_ffi_snapshot_free(second);
        editor_ffi_document_free(document);
        editor_ffi_display_free(display);
    }
}

/// A copy of a filled text record; its buffer is handed back.
///
/// # Safety
///
/// `raw` was filled by the library, and its buffer has not been handed
/// back.
unsafe fn take_text(raw: RawText) -> String {
    // SAFETY: the record's buffer is `text_len` bytes, owned until handed
    // back, and handed back once.
    unsafe {
        let text =
            String::from_utf8(slice::from_raw_parts(raw.text, raw.text_len).to_vec()).unwrap();
        editor_ffi_text_free(raw.text, raw.text_len);
        text
    }
}

/// Marks `document` with `marker` through C, and returns its number.
fn mark(document: *const Document, marker: &Marker) -> u64 {
    let words = marker::marker_words(marker);
    let mut raw = MaybeUninit::<RawMarked>::uninit();
    // SAFETY: `document` is live, the words alive for the call, and `raw`
    // filled before it is read.
    let marked = unsafe {
        editor_ffi_document_mark(document, words.as_ptr(), words.len(), raw.as_mut_ptr());
        raw.assume_init()
    };
    assert_eq!(marked.status, 0);
    marked.id
}

/// Publishes `scene` to `display` through C, with `handles` as its views'
/// snapshots, and returns whether it was taken.
fn publish(
    display: *const editor_ffi::display::Display,
    words: &[u8],
    strings: &str,
    handles: &[*const Snapshot],
) -> bool {
    // SAFETY: the buffers are alive for the call, and the handles live.
    unsafe {
        editor_ffi_display_publish(
            display,
            words.as_ptr(),
            words.len(),
            strings.as_ptr(),
            strings.len(),
            handles.as_ptr(),
            handles.len(),
        )
    }
}

/// The latest frame of `display` as text, through C.
fn frame_text(display: *const editor_ffi::display::Display) -> String {
    let mut raw = MaybeUninit::uninit();
    // SAFETY: `display` is live, `raw` writable, and filled before it is
    // read.
    unsafe {
        editor_ffi_display_frame_text(display, raw.as_mut_ptr());
        take_text(raw.assume_init())
    }
}

/// The text of the scene published below.
const TEXT: &str = "fn main() {\n\tlet x = 1;\n}";

/// The scene published below, as layout takes it, laid out by `Layout`
/// itself: its markers are the values the document holds.
fn scene_directly() -> Scene {
    Scene {
        size: Size {
            width: 96,
            height: 64,
        },
        views: vec![View {
            id: ViewId(3),
            rect: Rect {
                x: 0,
                y: 0,
                width: 96,
                height: 64,
            },
            text: Some(TextRef::fixed(TextKey(0), Text::from(TEXT).snapshot())),
            scroll: 0,
            selections: vec![Selection::new(vec![SelectionRange::new(3, 7)], 0).unwrap()],
            cursor: Cursor {
                shape: CursorShape::Bar,
                face: "cursor".to_owned(),
            },
            decorations: vec![Decoration {
                start: 0,
                stop: 2,
                face: "keyword".to_owned(),
            }],
            status: vec![StatusField {
                text: "NORMAL".to_owned(),
                face: "mode".to_owned(),
                ..StatusField::default()
            }],
            ..View::default()
        }],
        focused: Some(ViewId(3)),
        echo: "hello".to_owned(),
        echo_padding: 0,
        pending: String::new(),
        preedit: None,
        faces: None,
        dividers: Vec::new(),
    }
}

#[test]
fn a_scene_published_through_c_is_laid_out_as_layout_lays_it_out() {
    let _alone = alone();
    let display = editor_ffi_display_new_cells(8, 16);
    let document = document_new(TEXT);
    let scroll = mark(
        document,
        &Marker::Anchor(Anchor {
            offset: 0,
            bias: Bias::Before,
        }),
    );
    let selection = mark(
        document,
        &Marker::Selection(Selection::new(vec![SelectionRange::new(3, 7)], 0).unwrap()),
    );
    // SAFETY: `document` is live.
    let snapshot = unsafe { editor_ffi_document_snapshot(document) };
    let wire = WireScene {
        size: [96, 64],
        focused: Some(3),
        echo: "hello".to_owned(),
        pending: String::new(),
        preedit: None,
        title: String::new(),
        menu: None,
        views: vec![WireView {
            id: 3,
            rect: [0, 0, 96, 64],
            snapshot: Some(0),
            scroll: Some(scroll),
            selections: vec![selection],
            cursor_shape: 1,
            cursor_face: "cursor".to_owned(),
            decorations: vec![(0, 2, "keyword".to_owned())],
            status: vec![WireField {
                text: "NORMAL".to_owned(),
                face: "mode".to_owned(),
                ..WireField::default()
            }],
            status_face: None,
            padding: Padding::default(),
            blocks: vec![],
            marks: vec![],
            stops: vec![],
            folds: vec![],
            indents: vec![],
            ..WireView::default()
        }],
        echo_padding: 0,
        faces: None,
        dividers: Vec::new(),
    };
    let (words, strings) = wire.encode();
    assert!(publish(display, &words, &strings, &[snapshot]));
    let mut layout = Layout::new(CellShaper::new(8.0, 16.0));
    let direct = layout.frame(&scene_directly());
    assert_eq!(frame_text(display), direct.describe());
    // The rows of the view, through C.
    let mut raw = MaybeUninit::uninit();
    // SAFETY: `display` is live, and `raw` filled before it is read.
    let (status, rows) = unsafe {
        editor_ffi_display_frame_rows(display, 3, raw.as_mut_ptr());
        take(raw.assume_init())
    };
    let expected: Vec<u64> = std::iter::once(direct.views[0].rows.len() as u64)
        .chain(
            direct.views[0]
                .rows
                .iter()
                .flat_map(|row| [row.bytes.start as u64, row.bytes.end as u64]),
        )
        .collect();
    assert_eq!((status, rows), (0, expected));
    let mut raw = MaybeUninit::uninit();
    // SAFETY: as above.
    let (status, _) = unsafe {
        editor_ffi_display_frame_rows(display, 4, raw.as_mut_ptr());
        take(raw.assume_init())
    };
    assert_eq!(status, 1);
    // The scene comes back as it was sent.
    let (mut back, mut text) = (MaybeUninit::uninit(), MaybeUninit::uninit());
    // SAFETY: as above.
    let (status, back, text) = unsafe {
        editor_ffi_display_scene(display, back.as_mut_ptr(), text.as_mut_ptr());
        let (status, back) = take(back.assume_init());
        (status, back, take_text(text.assume_init()))
    };
    let sent: Vec<u64> = words
        .as_chunks::<8>()
        .0
        .iter()
        .map(|word| u64::from_le_bytes(*word))
        .collect();
    assert_eq!((status, back, text), (0, sent, strings));
    // SAFETY: each handle is live and freed once.
    unsafe {
        editor_ffi_snapshot_free(snapshot);
        editor_ffi_document_free(document);
        editor_ffi_display_free(display);
    }
}

#[test]
fn a_scene_with_a_preedit_published_through_c_is_laid_out_as_layout_lays_it_out() {
    let _alone = alone();
    let display = editor_ffi_display_new_cells(8, 16);
    let document = document_new(TEXT);
    let scroll = mark(
        document,
        &Marker::Anchor(Anchor {
            offset: 0,
            bias: Bias::Before,
        }),
    );
    let selection = mark(
        document,
        &Marker::Selection(Selection::new(vec![SelectionRange::new(3, 7)], 0).unwrap()),
    );
    // SAFETY: `document` is live.
    let snapshot = unsafe { editor_ffi_document_snapshot(document) };
    let wire = WireScene {
        size: [96, 64],
        focused: Some(3),
        echo: "hello".to_owned(),
        pending: String::new(),
        preedit: Some("é".to_owned()),
        title: String::new(),
        menu: None,
        views: vec![WireView {
            id: 3,
            rect: [0, 0, 96, 64],
            snapshot: Some(0),
            scroll: Some(scroll),
            selections: vec![selection],
            cursor_shape: 1,
            cursor_face: "cursor".to_owned(),
            decorations: vec![(0, 2, "keyword".to_owned())],
            status: vec![WireField {
                text: "NORMAL".to_owned(),
                face: "mode".to_owned(),
                ..WireField::default()
            }],
            status_face: None,
            padding: Padding::default(),
            blocks: vec![],
            marks: vec![],
            stops: vec![],
            folds: vec![],
            indents: vec![],
            ..WireView::default()
        }],
        echo_padding: 0,
        faces: None,
        dividers: Vec::new(),
    };
    let (words, strings) = wire.encode();
    assert!(publish(display, &words, &strings, &[snapshot]));
    let mut layout = Layout::new(CellShaper::new(8.0, 16.0));
    let direct = layout.frame(&Scene {
        preedit: Some("é".to_owned()),
        ..scene_directly()
    });
    let without = Layout::new(CellShaper::new(8.0, 16.0)).frame(&scene_directly());
    // The preedit reached layout: the frame is not the one with none.
    assert_ne!(direct.describe(), without.describe());
    assert_eq!(frame_text(display), direct.describe());
    // SAFETY: each handle is live and freed once.
    unsafe {
        editor_ffi_snapshot_free(snapshot);
        editor_ffi_document_free(document);
        editor_ffi_display_free(display);
    }
}

#[test]
fn a_display_nothing_was_published_to_has_no_scene() {
    let _alone = alone();
    let display = editor_ffi_display_new_cells(8, 16);
    let (mut words, mut text) = (MaybeUninit::uninit(), MaybeUninit::uninit());
    // SAFETY: `display` is live, and both records are writable and filled
    // before they are read.
    let (status, words, text) = unsafe {
        editor_ffi_display_scene(display, words.as_mut_ptr(), text.as_mut_ptr());
        let (status, words) = take(words.assume_init());
        (status, words, take_text(text.assume_init()))
    };
    assert_eq!((status, words, text), (1, vec![], String::new()));
    // SAFETY: `display` is live and freed once.
    unsafe { editor_ffi_display_free(display) };
}

/// The scene of one view, numbered 1, of `text` from its start, `width`
/// pixels across and `height` down, and nothing else: what a `WireScene` of
/// one `WireView` with only its id, its rectangle and its snapshot set
/// resolves to. As layout takes it, to lay out with `Layout` itself.
fn plain_scene_directly(text: &str, width: u32, height: u32) -> Scene {
    Scene {
        views: vec![View {
            id: ViewId(1),
            rect: Rect {
                x: 0,
                y: 0,
                width,
                height,
            },
            text: Some(TextRef::fixed(TextKey(0), Text::from(text).snapshot())),
            ..View::default()
        }],
        ..Scene::default()
    }
}

/// The heights a display answers through C: text, status and message.
fn heights(display: *const editor_ffi::display::Display) -> (u64, Vec<u64>) {
    let mut raw = MaybeUninit::<RawWords>::uninit();
    // SAFETY: the handle is live, and `raw` is writable.
    unsafe {
        editor_ffi_display_heights(display, raw.as_mut_ptr());
        take(raw.assume_init())
    }
}

#[test]
fn a_display_answers_the_heights_of_its_rows_at_the_scale_it_was_told() {
    let _alone = alone();
    let display = editor_ffi_display_new_cells(8, 16);
    let mut layout = Layout::new(CellShaper::new(8.0, 16.0));
    let direct = layout.heights();
    assert_eq!(
        heights(display),
        (
            DisplayStatus::Done as u64,
            vec![
                u64::from(direct.text),
                u64::from(direct.status),
                u64::from(direct.message)
            ]
        )
    );
    // Told a scale of 2: the heights, a published scene's rows and a rows
    // query are each at it, as layout's at that scale are.
    // SAFETY: `display` is live.
    unsafe { &*display }.set_scale(2.0);
    layout.set_scale(2.0);
    let direct = layout.heights();
    assert_eq!(heights(display).1, vec![32, 32, 32]);
    assert_eq!(
        heights(display).1,
        vec![
            u64::from(direct.text),
            u64::from(direct.status),
            u64::from(direct.message)
        ]
    );
    let text = "abc\ndef\nghi";
    let document = document_new(text);
    // SAFETY: `document` is live.
    let snapshot = unsafe { editor_ffi_document_snapshot(document) };
    let wire = WireScene {
        views: vec![WireView {
            id: 1,
            rect: [0, 0, 160, 64],
            snapshot: Some(0),
            ..WireView::default()
        }],
        ..WireScene::default()
    };
    let (words, strings) = wire.encode();
    assert!(publish(display, &words, &strings, &[snapshot]));
    // SAFETY: `display` is live.
    let frame = unsafe { &*display }.latest();
    let tall: Vec<f32> = frame.views[0].rows.iter().map(|row| row.height).collect();
    assert_eq!(tall, vec![32.0, 32.0]);
    assert_eq!(
        frame_text(display),
        layout
            .frame(&plain_scene_directly(text, 160, 64))
            .describe()
    );
    let direct = TextRef::fixed(TextKey(0), Text::from(text).snapshot());
    let expected: Vec<(usize, usize)> = layout
        .rows_shown(&direct, 160.0, 64.0, Padding::default(), 0)
        .unwrap()
        .into_iter()
        .map(|row| (row.start, row.stop))
        .collect();
    assert_eq!(expected.len(), 2);
    assert_eq!(rows(display, snapshot, 160, 64, 0), Ok(expected));
    // A padded question is answered at the scale too: 8 points are 16
    // pixels, so a view 160 by 96 padded 8 each way lays out in 128 by
    // 64, as layout's own padded query does.
    let long = "abcdefghijkl\nmnop\nqrst\nuvwx";
    let padded_document = document_new(long);
    // SAFETY: `padded_document` is live.
    let padded = unsafe { editor_ffi_document_snapshot(padded_document) };
    // A key of its own: layout keeps what it laid out per key.
    let direct = TextRef::fixed(TextKey(1), Text::from(long).snapshot());
    let expected: Vec<(usize, usize)> = layout
        .rows_shown(&direct, 160.0, 96.0, Padding::new(8, 8, 0), 0)
        .unwrap()
        .into_iter()
        .map(|row| (row.start, row.stop))
        .collect();
    assert_eq!(
        expected,
        layout
            .rows_shown(&direct, 128.0, 64.0, Padding::default(), 0)
            .unwrap()
            .into_iter()
            .map(|row| (row.start, row.stop))
            .collect::<Vec<_>>()
    );
    assert_eq!(
        expected.len(),
        2,
        "the long line wraps at 128: {expected:?}"
    );
    assert_eq!(
        rows_padded(display, padded, 160, 96, (8, 8, 0), 0),
        Ok(expected)
    );
    // A top inset of 8 points takes 16 pixels more off the height, once:
    // 48 holds one row of 32.
    let under = layout
        .rows_shown(&direct, 160.0, 96.0, Padding::new(8, 8, 8), 0)
        .unwrap()
        .into_iter()
        .map(|row| (row.start, row.stop))
        .collect::<Vec<_>>();
    assert_eq!(under.len(), 1, "{under:?}");
    assert_eq!(
        rows_padded(display, padded, 160, 96, (8, 8, 8), 0),
        Ok(under)
    );
    let along = layout.lines_from(&direct, 160.0, 8, 2, 1, None).unwrap();
    assert_eq!(
        moved_padded(display, padded, 160, 8, 2, 1, None),
        Ok((along.position, along.goal as u64))
    );
    assert_ne!(
        moved(display, padded, 160, 2, 1, None),
        moved_padded(display, padded, 160, 8, 2, 1, None),
        "unpadded, the first line wraps after 10 cells, not 8"
    );
    // SAFETY: each handle is live and freed once.
    unsafe {
        editor_ffi_snapshot_free(padded);
        editor_ffi_document_free(padded_document);
        editor_ffi_snapshot_free(snapshot);
        editor_ffi_document_free(document);
        editor_ffi_display_free(display);
    }
}

/// Defines the faces `words` and `strings` spell on `display` through C,
/// and returns whether they were taken.
fn define(display: *const editor_ffi::display::Display, words: &[u8], strings: &str) -> bool {
    // SAFETY: the buffers are alive for the call, and the handle live.
    unsafe {
        editor_ffi_display_define(
            display,
            words.as_ptr(),
            words.len(),
            strings.as_ptr(),
            strings.len(),
        )
    }
}

#[test]
fn faces_defined_through_c_are_the_faces_of_the_heights_and_of_a_frame_published_after_them() {
    let _alone = alone();
    let display = editor_ffi_display_new_cells(8, 16);
    let taller = WireFace {
        name: "mode-line".to_owned(),
        face: Face {
            line_height: Some(LineHeight::Multiple(128)),
            ..Face::default()
        },
    };
    let (words, strings) = encode_definitions(std::slice::from_ref(&taller));
    assert!(define(display, &words, &strings));
    let mut layout = Layout::new(CellShaper::new(8.0, 16.0));
    layout.define(&[FaceDef {
        name: taller.name.clone(),
        face: taller.face.clone(),
    }]);
    let direct = layout.heights();
    assert_eq!(direct.status, 32);
    assert_eq!(
        heights(display).1,
        vec![
            u64::from(direct.text),
            u64::from(direct.status),
            u64::from(direct.message)
        ]
    );
    // A scene that carries no faces is laid out in them: as layout lays
    // it out once they are defined.
    let text = "abc\ndef\nghi\njkl";
    let document = document_new(text);
    // SAFETY: `document` is live.
    let snapshot = unsafe { editor_ffi_document_snapshot(document) };
    let wire = WireScene {
        views: vec![WireView {
            id: 1,
            rect: [0, 0, 160, 64],
            snapshot: Some(0),
            status: vec![WireField {
                text: "NORMAL".to_owned(),
                face: "mode-line".to_owned(),
                ..WireField::default()
            }],
            ..WireView::default()
        }],
        ..WireScene::default()
    };
    let (scene_words, scene_strings) = wire.encode();
    assert!(publish(display, &scene_words, &scene_strings, &[snapshot]));
    let mut directly = plain_scene_directly(text, 160, 64);
    directly.views[0].status = vec![StatusField {
        text: "NORMAL".to_owned(),
        face: "mode-line".to_owned(),
        ..StatusField::default()
    }];
    assert_eq!(frame_text(display), layout.frame(&directly).describe());
    // Words that spell no definitions are refused, and change nothing.
    assert!(!define(display, &words[..words.len() - 8], &strings));
    assert!(!define(display, &words, &format!("{strings}x")));
    assert_eq!(heights(display).1, vec![16, 32, 32]);
    // No definitions undefines every face.
    let (none, none_strings) = encode_definitions(&[]);
    assert!(define(display, &none, &none_strings));
    assert_eq!(heights(display).1, vec![16, 16, 16]);
    // SAFETY: each handle is live and freed once.
    unsafe {
        editor_ffi_snapshot_free(snapshot);
        editor_ffi_document_free(document);
        editor_ffi_display_free(display);
    }
}

#[test]
fn words_that_spell_no_scene_are_refused_and_the_last_frame_is_kept() {
    let _alone = alone();
    let display = editor_ffi_display_new_cells(8, 16);
    let document = document_new("abc");
    // SAFETY: `document` is live.
    let snapshot = unsafe { editor_ffi_document_snapshot(document) };
    let wire = WireScene {
        views: vec![WireView {
            id: 1,
            rect: [0, 0, 80, 16],
            snapshot: Some(0),
            ..WireView::default()
        }],
        ..WireScene::default()
    };
    let (words, strings) = wire.encode();
    assert!(publish(display, &words, &strings, &[snapshot]));
    // The frame kept is the scene's, as layout lays it out, and not the
    // frame of a display nothing was published to.
    let published = frame_text(display);
    let mut layout = Layout::new(CellShaper::new(8.0, 16.0));
    let direct = layout.frame(&plain_scene_directly("abc", 80, 16));
    assert_eq!(published, direct.describe());
    let unpublished = editor_ffi_display_new_cells(8, 16);
    assert_ne!(published, frame_text(unpublished));
    // SAFETY: `unpublished` is live and freed once.
    unsafe { editor_ffi_display_free(unpublished) };
    assert!(!publish(
        display,
        &words[..words.len() - 8],
        &strings,
        &[snapshot]
    ));
    assert!(!publish(display, &words, "x", &[snapshot]));
    assert_eq!(frame_text(display), published);
    // SAFETY: each handle is live and freed once.
    unsafe {
        editor_ffi_snapshot_free(snapshot);
        editor_ffi_document_free(document);
        editor_ffi_display_free(display);
    }
}

#[test]
fn the_latest_frame_is_taken_on_another_thread_as_it_was_published() {
    let _alone = alone();
    let display = editor_ffi::display::Display::cells(8, 16);
    let document = Document::new("one\ntwo");
    let snapshot = Snapshot::of(&document);
    let wire = WireScene {
        views: vec![WireView {
            id: 1,
            rect: [0, 0, 80, 32],
            snapshot: Some(0),
            ..WireView::default()
        }],
        ..WireScene::default()
    };
    let (words, strings) = wire.encode();
    assert!(display.publish(&words, &strings, &[&snapshot]));
    let here = display.latest();
    let there = std::thread::scope(|scope| scope.spawn(|| display.latest()).join().unwrap());
    assert_eq!(*there, *here);
    // And it is the scene's frame, as layout lays it out.
    let mut layout = Layout::new(CellShaper::new(8.0, 16.0));
    assert_eq!(
        *there,
        layout.frame(&plain_scene_directly("one\ntwo", 80, 32))
    );
}

/// Definitions that change what the scene published below looks like: a
/// default face, a keyword in another font, a selection, a mode line and
/// a cursor. What each comes to is layout's rule; here they only cross.
fn some_faces() -> Vec<WireFace> {
    let named = |name: &str, face: Face| WireFace {
        name: name.to_owned(),
        face,
    };
    vec![
        named(
            "default",
            Face {
                foreground: Some(Color(0x1020_30ff)),
                background: Some(Color(0xf0f0_f0ff)),
                line_height: Some(LineHeight::Multiple(80)),
                ..Face::default()
            },
        ),
        named(
            "keyword",
            Face {
                family: Some("serif".to_owned()),
                size: Some(Length(1152)),
                weight: Some(Weight(700)),
                slant: Some(Slant::Italic),
                underline: Some(Underline {
                    style: UnderlineStyle::Dotted,
                    color: None,
                }),
                strike_through: Some(true),
                ..Face::default()
            },
        ),
        named(
            "selection",
            Face {
                background: Some(Color(0x0000_80ff)),
                ..Face::default()
            },
        ),
        named(
            "mode-line",
            Face {
                background: Some(Color(0x4040_40ff)),
                ..Face::default()
            },
        ),
        named(
            "cursor",
            Face {
                background: Some(Color(0xff00_00ff)),
                ..Face::default()
            },
        ),
    ]
}

/// The frame `layout` lays out of `scene_directly` with the definitions
/// `faces`, as text.
///
/// A frame's text names fonts by the ids its shaper gave them, in the
/// order it was first asked for each. So a display that has been
/// published to is compared with one `Layout` handed the same scenes in
/// the same order, not with a fresh one.
fn described_by(layout: &mut Layout<CellShaper>, faces: Option<&[WireFace]>) -> String {
    let mut scene = scene_directly();
    scene.faces = faces.map(|faces| {
        faces
            .iter()
            .map(|face| FaceDef {
                name: face.name.clone(),
                face: face.face.clone(),
            })
            .collect()
    });
    layout.frame(&scene).describe()
}

/// A display, a document holding [`TEXT`] with its markers, a snapshot of
/// it, and the scene `scene_directly` lays out, as it crosses, with no
/// faces.
fn published_scene() -> (
    *mut editor_ffi::display::Display,
    *mut Document,
    *mut Snapshot,
    WireScene,
) {
    let display = editor_ffi_display_new_cells(8, 16);
    let document = document_new(TEXT);
    let scroll = mark(
        document,
        &Marker::Anchor(Anchor {
            offset: 0,
            bias: Bias::Before,
        }),
    );
    let selection = mark(
        document,
        &Marker::Selection(Selection::new(vec![SelectionRange::new(3, 7)], 0).unwrap()),
    );
    // SAFETY: `document` is live.
    let snapshot = unsafe { editor_ffi_document_snapshot(document) };
    let wire = WireScene {
        size: [96, 64],
        focused: Some(3),
        echo: "hello".to_owned(),
        views: vec![WireView {
            id: 3,
            rect: [0, 0, 96, 64],
            snapshot: Some(0),
            scroll: Some(scroll),
            selections: vec![selection],
            cursor_shape: 1,
            cursor_face: "cursor".to_owned(),
            decorations: vec![(0, 2, "keyword".to_owned())],
            status: vec![WireField {
                text: "NORMAL".to_owned(),
                face: "mode".to_owned(),
                ..WireField::default()
            }],
            status_face: None,
            padding: Padding::default(),
            blocks: vec![],
            marks: vec![],
            stops: vec![],
            folds: vec![],
            indents: vec![],
            ..WireView::default()
        }],
        ..WireScene::default()
    };
    (display, document, snapshot, wire)
}

/// Publishes `wire` to `display` through C with `snapshot` as its view's,
/// and returns whether it was taken.
fn publish_wire(
    display: *const editor_ffi::display::Display,
    snapshot: *const Snapshot,
    wire: &WireScene,
) -> bool {
    let (words, strings) = wire.encode();
    publish(display, &words, &strings, &[snapshot])
}

#[test]
fn faces_published_through_c_reach_layout_and_absent_faces_keep_the_last() {
    let _alone = alone();
    let (display, document, snapshot, mut wire) = published_scene();
    let faces = some_faces();
    // The layout the display is compared with, handed the same scenes.
    let mut direct = Layout::new(CellShaper::new(8.0, 16.0));
    // With no face yet, the frame of the scene with none.
    assert!(publish_wire(display, snapshot, &wire));
    let bare = frame_text(display);
    assert_eq!(bare, described_by(&mut direct, None));
    // With the definitions, the frame layout makes of the same ones.
    wire.faces = Some(faces.clone());
    assert!(publish_wire(display, snapshot, &wire));
    let styled = frame_text(display);
    assert_eq!(styled, described_by(&mut direct, Some(&faces)));
    assert_ne!(styled, bare);
    // A publish with absent faces keeps them.
    wire.faces = None;
    assert!(publish_wire(display, snapshot, &wire));
    assert_eq!(frame_text(display), styled);
    assert_eq!(styled, described_by(&mut direct, None));
    // The definitions cross in the order sent. With `keyword` defined a
    // second time, the two orders are two frames to layout, and each
    // published order is layout's frame of that order.
    let mut twice = faces.clone();
    twice.push(WireFace {
        name: "keyword".to_owned(),
        face: Face {
            size: Some(Length(1600)),
            foreground: Some(Color(0x0080_00ff)),
            ..Face::default()
        },
    });
    let reversed: Vec<WireFace> = twice.iter().rev().cloned().collect();
    let mut frames = Vec::new();
    for order in [twice, reversed] {
        wire.faces = Some(order.clone());
        assert!(publish_wire(display, snapshot, &wire));
        let published = frame_text(display);
        assert_eq!(published, described_by(&mut direct, Some(&order)));
        frames.push(published);
    }
    assert_ne!(frames[0], frames[1]);
    // A publish with no definitions takes them away.
    wire.faces = Some(vec![]);
    assert!(publish_wire(display, snapshot, &wire));
    assert_eq!(frame_text(display), bare);
    assert_eq!(bare, described_by(&mut direct, Some(&[])));
    // SAFETY: each handle is live and freed once.
    unsafe {
        editor_ffi_snapshot_free(snapshot);
        editor_ffi_document_free(document);
        editor_ffi_display_free(display);
    }
}

#[test]
fn words_that_spell_no_face_are_refused_and_the_last_frame_and_faces_are_kept() {
    let _alone = alone();
    let (display, document, snapshot, mut wire) = published_scene();
    wire.faces = Some(some_faces());
    assert!(publish_wire(display, snapshot, &wire));
    let styled = frame_text(display);
    // The same scene with other faces, and its line height's value, the
    // third word from the end before the vertical padding's two, made one
    // no `u32` holds.
    wire.faces = Some(vec![WireFace {
        name: "default".to_owned(),
        face: Face {
            line_height: Some(LineHeight::Pixels(Length(1280))),
            ..Face::default()
        },
    }]);
    let (mut words, strings) = wire.encode();
    let value = words.len() - 3 * 8;
    words[value..value + 8].copy_from_slice(&(u64::from(u32::MAX) + 1).to_le_bytes());
    assert!(!publish(display, &words, &strings, &[snapshot]));
    assert_eq!(frame_text(display), styled);
    // Neither the frame nor the faces changed: a publish with absent
    // faces is still in the ones before the refusal.
    wire.faces = None;
    assert!(publish_wire(display, snapshot, &wire));
    assert_eq!(frame_text(display), styled);
    // SAFETY: each handle is live and freed once.
    unsafe {
        editor_ffi_snapshot_free(snapshot);
        editor_ffi_document_free(document);
        editor_ffi_display_free(display);
    }
}

#[test]
fn a_scene_published_with_faces_comes_back_with_them() {
    let _alone = alone();
    let (display, document, snapshot, mut wire) = published_scene();
    wire.faces = Some(some_faces());
    let (words, strings) = wire.encode();
    assert!(publish(display, &words, &strings, &[snapshot]));
    let (mut back, mut text) = (MaybeUninit::uninit(), MaybeUninit::uninit());
    // SAFETY: `display` is live, and both records are writable and filled
    // before they are read.
    let (status, back, text) = unsafe {
        editor_ffi_display_scene(display, back.as_mut_ptr(), text.as_mut_ptr());
        let (status, back) = take(back.assume_init());
        (status, back, take_text(text.assume_init()))
    };
    let sent: Vec<u64> = words
        .as_chunks::<8>()
        .0
        .iter()
        .map(|word| u64::from_le_bytes(*word))
        .collect();
    assert_eq!((status, back, text), (0, sent, strings));
    // SAFETY: each handle is live and freed once.
    unsafe {
        editor_ffi_snapshot_free(snapshot);
        editor_ffi_document_free(document);
        editor_ffi_display_free(display);
    }
}

#[test]
fn a_views_padding_and_the_echos_cross_reach_layout_and_come_back() {
    let _alone = alone();
    let (display, document, snapshot, mut wire) = published_scene();
    wire.views[0].padding = Padding::new(8, 4, 0);
    wire.echo_padding = 14;
    let (words, strings) = wire.encode();
    assert!(publish(display, &words, &strings, &[snapshot]));
    // Layout's frame of the same scene padded the same way.
    let mut direct_scene = scene_directly();
    direct_scene.views[0].padding = Padding::new(8, 4, 0);
    direct_scene.echo_padding = 14;
    let mut layout = Layout::new(CellShaper::new(8.0, 16.0));
    let direct = layout.frame(&direct_scene).describe();
    assert_eq!(frame_text(display), direct);
    assert!(direct.contains("row x 8 y 4"), "{direct}");
    // And the scene comes back as it was sent.
    let (mut back, mut text) = (MaybeUninit::uninit(), MaybeUninit::uninit());
    // SAFETY: `display` is live, and both records are writable and filled
    // before they are read.
    let (status, back, text) = unsafe {
        editor_ffi_display_scene(display, back.as_mut_ptr(), text.as_mut_ptr());
        let (status, back) = take(back.assume_init());
        (status, back, take_text(text.assume_init()))
    };
    let sent: Vec<u64> = words
        .as_chunks::<8>()
        .0
        .iter()
        .map(|word| u64::from_le_bytes(*word))
        .collect();
    assert_eq!((status, back, text), (0, sent, strings));
    // SAFETY: each handle is live and freed once.
    unsafe {
        editor_ffi_snapshot_free(snapshot);
        editor_ffi_document_free(document);
        editor_ffi_display_free(display);
    }
}

/// The fixture mono font, compiled in for this test alone: no file is read
/// when it runs, and no font of the machine is used.
const MONO: &[u8] = include_bytes!("../../../tests/fonts/NotoSansMono-Regular.subset.ttf");

/// The family the fixture mono font holds.
const MONO_FAMILY: &str = "Noto Sans Mono";

/// A display over the one font `bytes` holds, as family `family`, through
/// C: the handle, or the reason it was refused.
fn font_display(bytes: &[u8], family: &str) -> Result<*mut editor_ffi::display::Display, String> {
    let mut reason = MaybeUninit::uninit();
    // SAFETY: the buffers are alive for the call, `reason` is writable and
    // filled before it is read.
    let (display, reason) = unsafe {
        let display = editor_ffi_display_new_font(
            bytes.as_ptr(),
            bytes.len(),
            family.as_ptr(),
            family.len(),
            reason.as_mut_ptr(),
        );
        (display, take_text(reason.assume_init()))
    };
    if display.is_null() {
        Err(reason)
    } else {
        assert_eq!(reason, "");
        Ok(display)
    }
}

/// A picture through C: its width, its height and its pixels.
///
/// # Safety
///
/// `raw` was filled by the library, and its buffer has not been handed
/// back.
unsafe fn take_picture(raw: RawPicture) -> (u64, u64, Vec<u8>) {
    // SAFETY: the record's buffer is `len` bytes, owned until handed back.
    let rgba = unsafe { slice::from_raw_parts(raw.rgba, raw.len) }.to_vec();
    // SAFETY: the buffer came from the library in this record, handed back
    // once.
    unsafe { editor_ffi_text_free(raw.rgba, raw.len) };
    (raw.width, raw.height, rgba)
}

/// The picture of `display`'s latest frame, through C.
fn picture(display: *const editor_ffi::display::Display) -> (u64, u64, Vec<u8>) {
    let mut raw = MaybeUninit::uninit();
    // SAFETY: `display` is live, `raw` writable and filled before it is
    // read.
    unsafe {
        editor_ffi_display_picture(display, raw.as_mut_ptr());
        take_picture(raw.assume_init())
    }
}

#[test]
fn a_display_over_one_font_is_refused_for_bytes_that_are_no_font_and_a_family_it_does_not_hold() {
    let _alone = alone();
    let before = editor_ffi_display_live();
    assert!(font_display(b"not a font", MONO_FAMILY).is_err_and(|reason| !reason.is_empty()));
    assert!(font_display(MONO, "No Such Family").is_err_and(|reason| !reason.is_empty()));
    assert_eq!(editor_ffi_display_live(), before);
}

#[test]
fn a_display_over_the_fixture_font_draws_its_text_in_a_picture() {
    // Wiring: the real shaper over the font given, layout and the CPU
    // renderer, through C. What the glyphs look like is the renderer's,
    // pinned by its reference image; what is pinned here is that a font
    // display's picture has text on it, and that it is the scene's size.
    let _alone = alone();
    let before = editor_ffi_display_live();
    let display = font_display(MONO, MONO_FAMILY).expect("the fixture font");
    assert_eq!(editor_ffi_display_live(), before + 1);
    assert_eq!(picture(display), (0, 0, Vec::new()));
    let document = document_new("wh=");
    // SAFETY: `document` is live.
    let snapshot = unsafe { editor_ffi_document_snapshot(document) };
    let paper = [0xf8, 0xf8, 0xf8, 0xff];
    let wire = WireScene {
        size: [64, 32],
        views: vec![WireView {
            id: 1,
            rect: [0, 0, 64, 32],
            snapshot: Some(0),
            ..WireView::default()
        }],
        faces: Some(vec![WireFace {
            name: "default".to_owned(),
            face: Face {
                family: Some("monospace".to_owned()),
                size: Some(Length::pixels(16)),
                foreground: Some(Color::rgb(0x20, 0x20, 0x20)),
                background: Some(Color::rgb(paper[0], paper[1], paper[2])),
                ..Face::default()
            },
        }]),
        ..WireScene::default()
    };
    assert!(publish_wire(display, snapshot, &wire));
    let (width, height, rgba) = picture(display);
    assert_eq!((width, height, rgba.len()), (64, 32, 64 * 32 * 4));
    let pixels = rgba.as_chunks::<4>().0;
    assert!(pixels.contains(&paper));
    assert!(pixels.iter().any(|pixel| *pixel != paper));
    // SAFETY: each handle is live and freed once.
    unsafe {
        editor_ffi_snapshot_free(snapshot);
        editor_ffi_document_free(document);
        editor_ffi_display_free(display);
    }
    assert_eq!(editor_ffi_display_live(), before);
}

#[test]
fn a_picture_crosses_to_a_png_file_and_back() {
    let rgba: Vec<u8> = (0..4u8)
        .flat_map(|index| [index * 60, 7, 255 - index * 60, 0xff])
        .collect();
    let (written, status, bytes, reason) = to_png(2, 2, &rgba);
    assert!(written);
    assert_eq!((status, reason), (0, String::new()));
    let (mut back, mut reason) = (MaybeUninit::uninit(), MaybeUninit::uninit());
    // SAFETY: as above.
    let (read, back, reason) = unsafe {
        let read = editor_ffi_picture_from_png(
            bytes.as_ptr(),
            bytes.len(),
            back.as_mut_ptr(),
            reason.as_mut_ptr(),
        );
        (
            read,
            take_picture(back.assume_init()),
            take_text(reason.assume_init()),
        )
    };
    assert!(read);
    assert_eq!((back, reason), ((2, 2, rgba.clone()), String::new()));
    // A picture whose pixels are not its size is not written, and bytes
    // that are no PNG file are not read.
    let (written, _, bytes, reason) = to_png(3, 2, &rgba);
    assert!(!written && bytes.is_empty() && !reason.is_empty());
    // Nor is a picture of no pixels, what a display draws before any
    // scene: a PNG file has at least one pixel each way.
    let (written, _, bytes, reason) = to_png(0, 0, &[]);
    assert!(!written && bytes.is_empty() && !reason.is_empty());
    // Nor one whose size in bytes is past any number: refused, not a
    // panic across the boundary.
    let side = u64::from(u32::MAX);
    let (written, _, bytes, reason) = to_png(side, side, &rgba);
    assert!(!written && bytes.is_empty() && !reason.is_empty());
    let (mut back, mut reason) = (MaybeUninit::uninit(), MaybeUninit::uninit());
    // SAFETY: as above.
    let (read, back, reason) = unsafe {
        let read =
            editor_ffi_picture_from_png(b"no".as_ptr(), 2, back.as_mut_ptr(), reason.as_mut_ptr());
        (
            read,
            take_picture(back.assume_init()),
            take_text(reason.assume_init()),
        )
    };
    assert!(!read);
    assert_eq!(back, (0, 0, Vec::new()));
    assert!(!reason.is_empty());
}

/// What `editor_ffi_picture_to_png` answers for the picture `width` by
/// `height` of the pixels `rgba`: whether it wrote, the status and bytes
/// it filled, and its reason.
fn to_png(width: u64, height: u64, rgba: &[u8]) -> (bool, u64, Vec<u8>, String) {
    let (mut png, mut reason) = (MaybeUninit::uninit(), MaybeUninit::uninit());
    // SAFETY: the buffer is alive for the call, both records writable and
    // filled before they are read.
    unsafe {
        let written = editor_ffi_picture_to_png(
            width,
            height,
            rgba.as_ptr(),
            rgba.len(),
            png.as_mut_ptr(),
            reason.as_mut_ptr(),
        );
        let (status, bytes) = take_bytes(png.assume_init());
        (written, status, bytes, take_text(reason.assume_init()))
    }
}

/// The bytes of a filled record, with its status; the buffer is handed
/// back.
///
/// # Safety
///
/// As [`take`].
unsafe fn take_bytes(raw: RawWords) -> (u64, Vec<u8>) {
    // SAFETY: the record's buffer is `len` bytes, owned until handed back.
    let bytes = unsafe { slice::from_raw_parts(raw.words, raw.len) }.to_vec();
    // SAFETY: handed back once.
    unsafe { editor_ffi_text_free(raw.words, raw.len) };
    (raw.status, bytes)
}

/// How wide the run `run` spells is, through C; or the status of its
/// refusal.
fn measured(
    display: *const editor_ffi::display::Display,
    run: &(Vec<u8>, String),
) -> Result<u64, u64> {
    let mut raw = MaybeUninit::<RawWords>::uninit();
    // SAFETY: the handle is live, the run's buffers are alive for the
    // call, and `raw` is writable.
    let (status, words) = unsafe {
        editor_ffi_display_measure(
            display,
            run.0.as_ptr(),
            run.0.len(),
            run.1.as_ptr(),
            run.1.len(),
            raw.as_mut_ptr(),
        );
        take(raw.assume_init())
    };
    if status != DisplayStatus::Done as u64 {
        return Err(status);
    }
    assert_eq!(words.len(), 1);
    Ok(words[0])
}

/// The run `text`, its bytes `wide` in the face `wide`, as one block
/// before offset 0.
fn run(text: &str, wide: std::ops::Range<u64>) -> WireBlock {
    WireBlock {
        before: 0,
        text: text.to_owned(),
        decorations: vec![(wide.start, wide.end, "wide".to_owned())],
    }
}

#[test]
fn a_run_measured_through_c_is_what_layout_measures() {
    let _alone = alone();
    let display = editor_ffi_display_new_cells(8, 16);
    // `wide` twice the base size, defined ahead of any scene, as for the
    // heights.
    let wide = WireFace {
        name: "wide".to_owned(),
        face: Face {
            size: Some(Length::pixels(32)),
            ..Face::default()
        },
    };
    let (words, strings) = encode_definitions(std::slice::from_ref(&wide));
    // SAFETY: the handle is live and the buffers alive for the call.
    assert!(unsafe {
        editor_ffi_display_define(
            display,
            words.as_ptr(),
            words.len(),
            strings.as_ptr(),
            strings.len(),
        )
    });
    let mut layout = Layout::new(CellShaper::new(8.0, 16.0));
    layout.define(&[FaceDef {
        name: wide.name.clone(),
        face: wide.face.clone(),
    }]);
    let decoration = |start, stop| Decoration {
        start,
        stop,
        face: "wide".to_owned(),
    };
    for (text, bytes) in [("", 0..0), ("abc", 0..0), ("abc", 1..3), ("a\tb\ncd", 0..1)] {
        let direct = layout.measure(text, &[decoration(bytes.start, bytes.end)]);
        let block = run(text, bytes.start as u64..bytes.end as u64);
        assert_eq!(
            measured(display, &encode_blocks(&[block])),
            Ok(u64::from(direct)),
            "{text:?}"
        );
    }
    // Words that spell no block, two blocks, or one before another
    // offset, are refused.
    let refused = Err(DisplayStatus::BadPosition as u64);
    assert_eq!(measured(display, &(vec![9; 3], String::new())), refused);
    assert_eq!(measured(display, &encode_blocks(&[])), refused);
    let two = [run("ab", 0..0), run("cd", 0..0)];
    assert_eq!(measured(display, &encode_blocks(&two)), refused);
    let later = WireBlock {
        before: 3,
        ..run("ab", 0..0)
    };
    assert_eq!(measured(display, &encode_blocks(&[later])), refused);
    // SAFETY: the handle is live and freed once.
    unsafe { editor_ffi_display_free(display) };
}

#[test]
fn a_published_views_stops_place_its_cells_as_layout_places_them() {
    let _alone = alone();
    let display = editor_ffi_display_new_cells(8, 16);
    let text = "ab cd\nabcdef gh";
    let document = document_new(text);
    // SAFETY: `document` is live.
    let snapshot = unsafe { editor_ffi_document_snapshot(document) };
    let stops = [(3, 60), (13, 60)];
    let wire = WireScene {
        size: [96, 64],
        views: vec![WireView {
            id: 3,
            rect: [0, 0, 96, 64],
            snapshot: Some(0),
            stops: stops.to_vec(),
            ..WireView::default()
        }],
        ..WireScene::default()
    };
    let (words, strings) = wire.encode();
    assert!(publish(display, &words, &strings, &[snapshot]));
    let direct = Layout::new(CellShaper::new(8.0, 16.0)).frame(&Scene {
        size: Size {
            width: 96,
            height: 64,
        },
        views: vec![View {
            id: ViewId(3),
            rect: Rect {
                x: 0,
                y: 0,
                width: 96,
                height: 64,
            },
            text: Some(TextRef::fixed(TextKey(0), Text::from(text).snapshot())),
            stops: stops
                .iter()
                .map(|&(offset, x)| AlignStop {
                    offset: offset as usize,
                    x,
                })
                .collect(),
            ..View::default()
        }],
        ..Scene::default()
    });
    assert_eq!(frame_text(display), direct.describe());
    // SAFETY: each handle is live and freed once.
    unsafe {
        editor_ffi_snapshot_free(snapshot);
        editor_ffi_document_free(document);
        editor_ffi_display_free(display);
    }
}

#[test]
fn a_published_views_indents_start_its_lines_as_layout_starts_them() {
    let _alone = alone();
    let display = editor_ffi_display_new_cells(8, 16);
    let text = "abcdefghijklmnop\n- qrstuvwxyzabc";
    let document = document_new(text);
    // SAFETY: `document` is live.
    let snapshot = unsafe { editor_ffi_document_snapshot(document) };
    let wire = WireScene {
        size: [96, 64],
        views: vec![WireView {
            id: 3,
            rect: [0, 0, 96, 64],
            snapshot: Some(0),
            indents: vec![
                WireIndent {
                    start: 0,
                    stop: 1,
                    first: 16,
                    rest: WireContinuation::Points(24),
                },
                WireIndent {
                    start: 17,
                    stop: 17,
                    first: 0,
                    rest: WireContinuation::Lead(2),
                },
            ],
            ..WireView::default()
        }],
        ..WireScene::default()
    };
    let (words, strings) = wire.encode();
    assert!(publish(display, &words, &strings, &[snapshot]));
    let direct = Layout::new(CellShaper::new(8.0, 16.0)).frame(&Scene {
        size: Size {
            width: 96,
            height: 64,
        },
        views: vec![View {
            id: ViewId(3),
            rect: Rect {
                x: 0,
                y: 0,
                width: 96,
                height: 64,
            },
            text: Some(TextRef::fixed(TextKey(0), Text::from(text).snapshot())),
            indents: vec![
                WrapIndent {
                    start: 0,
                    stop: 1,
                    first: 16,
                    rest: Continuation::Points(24),
                },
                WrapIndent {
                    start: 17,
                    stop: 17,
                    first: 0,
                    rest: Continuation::Lead(2),
                },
            ],
            ..View::default()
        }],
        ..Scene::default()
    });
    // Each row wraps, so its continuation lines are where the indents
    // put them.
    assert!(direct.views[0].rows.len() > 2);
    assert_eq!(frame_text(display), direct.describe());
    // SAFETY: each handle is live and freed once.
    unsafe {
        editor_ffi_snapshot_free(snapshot);
        editor_ffi_document_free(document);
        editor_ffi_display_free(display);
    }
}

#[test]
fn a_move_lays_tabs_at_the_tab_width_it_is_asked_with_and_a_width_of_0_is_refused() {
    let _alone = alone();
    let display = editor_ffi_display_new_cells(8, 16);
    let document = document_new("\tb\n0123456789");
    // SAFETY: `document` is live.
    let snapshot = unsafe { editor_ffi_document_snapshot(document) };
    let folds = encode_folds(&[]);
    let down = |tab_width| {
        moved_folded(
            display,
            snapshot,
            320,
            (0, 0, tab_width),
            1,
            1,
            None,
            &folds,
        )
    };
    // The `b` after the tab is two cells in at 2, four at 4 and eight at 8,
    // and the move keeps its x.
    assert_eq!(down(2), Ok((5, 16)));
    assert_eq!(down(4), Ok((7, 32)));
    assert_eq!(down(8), Ok((11, 64)));
    assert_eq!(down(0), Err(DisplayStatus::BadPosition as u64));
    // SAFETY: each handle is live and freed once.
    unsafe {
        editor_ffi_snapshot_free(snapshot);
        editor_ffi_document_free(document);
        editor_ffi_display_free(display);
    }
}
