//! The preedit: an input method's uncommitted text, laid out at the
//! focused view's cursor as if it were typed there.
//!
//! The scene carries it as [`Scene::preedit`](crate::scene::Scene::preedit)
//! and the view with the keyboard focus as
//! [`Scene::focused`](crate::scene::Scene::focused). Layout draws it by
//! laying out, in place of that view, a **composed view** ([`compose`]):
//! the view's snapshot with the preedit inserted at its primary cursor, as
//! a real insertion would make it, and every offset of the view moved
//! through that insertion. Wrapping, tabs, cells, stops, indents, folds,
//! blocks, marks and the cursor's and selections' geometry then treat it
//! as typed text, and the row's text after the cursor comes after it. The
//! buffer's snapshot is never touched: the composed snapshot is a text of
//! its own, under a key of its own.
//!
//! **Where it goes.** At the head of the primary range of the view's
//! first selection, moved back to a character boundary. A view with no
//! text or no selection, and an empty preedit, compose nothing, and are
//! laid out as they are.
//!
//! **How the view's offsets move.** Through the insertion, as a typed
//! insertion moves them:
//!
//! - an offset before the cursor stays, and one after it moves on by the
//!   preedit's length;
//! - an offset at the cursor moves after the preedit: a block's row, the
//!   start of a decoration, a mark, a fold, a wrap indent, and an align
//!   stop. The exceptions are the scroll anchor, which stays before it, and
//!   the stop of a range (a decoration, a mark, a fold, an indent), which
//!   stays before it, so a decoration that ends at the cursor does not
//!   grow over the preedit;
//! - the first selection is mapped with its primary head after the preedit
//!   ([`Selection::map_primary_head`]), so the cursor is drawn after it,
//!   and a non-empty primary range whose head is at the cursor grows over
//!   it, as text typed at its head would extend it; every other end, and
//!   every other selection, maps as [`Selection::map`] maps it, so a range
//!   that only ends at the cursor does not grow.
//!
//! **What it is drawn in.** The text's own spans are drawn on the text's
//! own bytes on both sides of the preedit ([`TranslatedSpans`]), and the
//! preedit gets none of them. One decoration over the preedit in the face
//! [`PREEDIT_FACE`] is put after the view's own, so it is over every one
//! of them and under only the selection ([`face`](crate::face), "The
//! precedence").
//!
//! **Back to the view's snapshot.** [`Composed::back`] maps an offset of
//! the composed snapshot to the view's: a byte of the preedit is the
//! cursor. The frame maps its rows' bytes back through it, so a frame row's
//! bytes are the view's snapshot's whether or not an input method
//! composes ([`frame`](crate::frame), "The preedit").
//!
//! No cursor offset inside the preedit is drawn: the scene carries none,
//! and the cursor is after the preedit.

use std::hash::{DefaultHasher, Hash, Hasher};
use std::sync::Arc;

#[cfg(doc)]
use editor_text::Selection;
use editor_text::{Bias, ChangeSet, Text};

use crate::face::PREEDIT_FACE;
use crate::frame::moved_back;
use crate::scene::{Decoration, NoChanges, TextKey, TextRef, View};
use crate::translated::{Piece, TranslatedSpans};

/// A view with a preedit inserted at its cursor ([`compose`]).
pub(crate) struct Composed {
    /// The composed view: the view, its text the composed snapshot under a
    /// key of its own, and every offset moved through the insertion.
    pub view: View,
    /// Where the preedit is: an offset of the view's snapshot, and of the
    /// composed one.
    pub at: usize,
    /// The preedit's length in bytes.
    pub len: usize,
}

impl Composed {
    /// The offset of the view's snapshot that `offset` of the composed
    /// snapshot is: the same below the preedit, the cursor inside it, and
    /// the preedit's length less past it.
    pub fn back(&self, offset: usize) -> usize {
        if offset <= self.at {
            offset
        } else if offset < self.at + self.len {
            self.at
        } else {
            offset - self.len
        }
    }
}

/// `view` with `preedit` inserted at its primary cursor (module docs);
/// `None` when the preedit is empty, or the view has no text or no
/// selection.
pub(crate) fn compose(view: &View, preedit: &str) -> Option<Composed> {
    if preedit.is_empty() {
        return None;
    }
    let text = view.text.as_ref()?;
    let snapshot = &text.snapshot;
    let first = moved_back(snapshot, view.selections.first()?)?;
    let at = first.ranges()[first.primary()].head;
    let len = preedit.len();
    let changes = ChangeSet::replacing(snapshot.len(), at..at, preedit)?;
    let mut composing = Text::from_snapshot(snapshot);
    composing.replace(at..at, preedit).ok()?;
    let composed = composing.snapshot();
    // An offset past the snapshot's end is its end, as the frame moves
    // one there.
    let map = |offset: usize, bias: Bias| {
        changes
            .map(offset.min(snapshot.len()), bias)
            .unwrap_or(offset)
    };
    let start = |offset| map(offset, Bias::After);
    let stop = |offset| map(offset, Bias::Before);
    let mut hasher = DefaultHasher::new();
    (text.key, snapshot.revision(), at, preedit).hash(&mut hasher);
    let spans = text.spans.as_ref().map(|spans| {
        let piece = |range: std::ops::Range<usize>, source_start| Piece {
            range,
            source_start,
            source: snapshot.clone(),
            spans: Arc::clone(spans),
        };
        let pieces = vec![piece(0..at, 0), piece(at + len..composed.len(), at)];
        Arc::new(TranslatedSpans::new(composed.revision(), pieces)) as _
    });
    let mut selections = Vec::with_capacity(view.selections.len());
    selections.push(first.map_primary_head(&changes, Bias::After)?);
    for selection in &view.selections[1..] {
        if let Some(selection) = moved_back(snapshot, selection) {
            selections.extend(selection.map(&changes));
        }
    }
    let mut decorations: Vec<Decoration> = view
        .decorations
        .iter()
        .map(|decoration| Decoration {
            start: start(decoration.start),
            stop: stop(decoration.stop),
            face: decoration.face.clone(),
        })
        .collect();
    decorations.push(Decoration {
        start: at,
        stop: at + len,
        face: PREEDIT_FACE.to_owned(),
    });
    let mut composed_view = View {
        text: Some(TextRef {
            key: TextKey(hasher.finish()),
            snapshot: composed,
            changes: Arc::new(NoChanges),
            spans,
        }),
        scroll: stop(view.scroll),
        selections,
        decorations,
        ..view.clone()
    };
    for block in &mut composed_view.blocks {
        block.before = start(block.before);
    }
    for mark in &mut composed_view.marks {
        (mark.start, mark.stop) = (start(mark.start), stop(mark.stop));
    }
    for fold in &mut composed_view.folds {
        (fold.start, fold.stop) = (start(fold.start), stop(fold.stop));
    }
    for align in &mut composed_view.stops {
        align.offset = start(align.offset);
    }
    for indent in &mut composed_view.indents {
        (indent.start, indent.stop) = (start(indent.start), stop(indent.stop));
    }
    Some(Composed {
        view: composed_view,
        at,
        len,
    })
}

#[cfg(test)]
mod tests {
    use editor_text::{Selection, SelectionRange, Shape, Text};

    use super::{Composed, compose};
    use crate::face::PREEDIT_FACE;
    use crate::scene::{
        AlignStop, Block, Decoration, Fold, GutterMark, TextKey, TextRef, View, WrapIndent,
    };

    /// A view of `text` with the exclusive selection of `ranges`, given as
    /// anchor and head, and the decorations `decorations` in the face `d`.
    fn view(text: &str, ranges: &[(usize, usize)], decorations: &[(usize, usize)]) -> View {
        View {
            text: Some(TextRef::fixed(TextKey(1), Text::from(text).snapshot())),
            selections: Selection::new(
                ranges
                    .iter()
                    .map(|&(anchor, head)| SelectionRange::new(anchor, head))
                    .collect(),
                0,
            )
            .into_iter()
            .collect(),
            decorations: decorations
                .iter()
                .map(|&(start, stop)| Decoration {
                    start,
                    stop,
                    face: "d".to_owned(),
                })
                .collect(),
            ..View::default()
        }
    }

    /// The composed text of `composed`.
    fn text_of(composed: &Composed) -> String {
        let snapshot = &composed.view.text.as_ref().unwrap().snapshot;
        snapshot.slice_to_string(0..snapshot.len()).unwrap()
    }

    /// The first selection's ranges of `composed`, as anchor and head.
    fn ranges_of(composed: &Composed) -> Vec<(usize, usize)> {
        composed.view.selections[0]
            .ranges()
            .iter()
            .map(|range| (range.anchor, range.head))
            .collect()
    }

    #[test]
    fn a_preedit_is_inserted_at_the_cursor_and_the_views_offsets_move_through_it() {
        let composed = compose(&view("ab\ncd", &[(1, 1)], &[(1, 2), (0, 1)]), "xy").unwrap();
        assert_eq!(text_of(&composed), "axyb\ncd");
        assert_eq!((composed.at, composed.len), (1, 2));
        // The cursor is after the preedit.
        assert_eq!(ranges_of(&composed), [(3, 3)]);
        assert_eq!(composed.view.selections[0].shape(), Shape::Exclusive);
        // A decoration after the cursor moves on, one that ends at it does
        // not grow, and the preedit's own comes last.
        let decorations: Vec<(usize, usize, &str)> = composed
            .view
            .decorations
            .iter()
            .map(|d| (d.start, d.stop, d.face.as_str()))
            .collect();
        assert_eq!(
            decorations,
            [(3, 4, "d"), (0, 1, "d"), (1, 3, PREEDIT_FACE)]
        );
        // The composed text is a text of its own.
        assert_ne!(composed.view.text.as_ref().unwrap().key, TextKey(1));
    }

    #[test]
    fn an_offset_of_the_composed_text_maps_back_to_the_views() {
        let composed = compose(&view("ab\ncd", &[(1, 1)], &[]), "xy").unwrap();
        let back: Vec<usize> = (0..5).map(|offset| composed.back(offset)).collect();
        assert_eq!(back, [0, 1, 1, 1, 2]);
    }

    #[test]
    fn an_empty_preedit_a_view_with_no_text_and_one_with_no_selection_compose_nothing() {
        assert!(compose(&view("ab", &[(1, 1)], &[]), "").is_none());
        let no_text = View {
            text: None,
            ..view("ab", &[(1, 1)], &[])
        };
        assert!(compose(&no_text, "xy").is_none());
        assert!(compose(&view("ab", &[], &[]), "xy").is_none());
    }

    #[test]
    fn a_range_whose_head_is_at_the_cursor_grows_over_the_preedit() {
        // Forward, its head at the cursor: the head lands after the preedit.
        let forward = compose(&view("abcd", &[(0, 1)], &[]), "xy").unwrap();
        assert_eq!(forward.at, 1);
        assert_eq!(ranges_of(&forward), [(0, 3)]);
        // Backward, its head at 1: the head after the preedit, the anchor
        // moved on.
        let backward = compose(&view("abcd", &[(2, 1)], &[]), "xy").unwrap();
        assert_eq!(backward.at, 1);
        assert_eq!(ranges_of(&backward), [(4, 3)]);
    }

    /// `view`, its cursor at 2, composed with `xy`: an offset before 2
    /// stays, 2 moves to 4 at a start and stays at a stop, and one after 2
    /// moves on by 2.
    fn composed_at_2(view: View) -> Composed {
        let composed = compose(&view, "xy").unwrap();
        assert_eq!((composed.at, composed.len), (2, 2));
        composed
    }

    /// A view of `abcdef` with its cursor at 2.
    fn at_2() -> View {
        view("abcdef", &[(2, 2)], &[])
    }

    #[test]
    fn a_blocks_row_at_the_cursor_moves_after_the_preedit() {
        let block = |before| Block {
            before,
            ..Block::default()
        };
        let composed = composed_at_2(View {
            blocks: vec![block(1), block(2), block(3)],
            ..at_2()
        });
        let befores: Vec<usize> = composed.view.blocks.iter().map(|b| b.before).collect();
        assert_eq!(befores, [1, 4, 5]);
    }

    #[test]
    fn a_marks_start_at_the_cursor_moves_after_the_preedit_and_its_stop_there_stays_before_it() {
        let mark = |start, stop| GutterMark {
            start,
            stop,
            ..GutterMark::default()
        };
        let composed = composed_at_2(View {
            marks: vec![mark(0, 2), mark(2, 4), mark(3, 5)],
            ..at_2()
        });
        let ranges: Vec<(usize, usize)> = composed
            .view
            .marks
            .iter()
            .map(|m| (m.start, m.stop))
            .collect();
        assert_eq!(ranges, [(0, 2), (4, 6), (5, 7)]);
    }

    #[test]
    fn a_folds_start_at_the_cursor_moves_after_the_preedit_and_its_stop_there_stays_before_it() {
        let fold = |start, stop| Fold {
            start,
            stop,
            ..Fold::default()
        };
        let composed = composed_at_2(View {
            folds: vec![fold(0, 2), fold(2, 4), fold(3, 5)],
            ..at_2()
        });
        let ranges: Vec<(usize, usize)> = composed
            .view
            .folds
            .iter()
            .map(|f| (f.start, f.stop))
            .collect();
        assert_eq!(ranges, [(0, 2), (4, 6), (5, 7)]);
    }

    #[test]
    fn an_indents_start_at_the_cursor_moves_after_the_preedit_and_its_stop_there_stays_before_it() {
        let indent = |start, stop| WrapIndent {
            start,
            stop,
            ..WrapIndent::default()
        };
        let composed = composed_at_2(View {
            indents: vec![indent(0, 2), indent(2, 4), indent(3, 5)],
            ..at_2()
        });
        let ranges: Vec<(usize, usize)> = composed
            .view
            .indents
            .iter()
            .map(|i| (i.start, i.stop))
            .collect();
        assert_eq!(ranges, [(0, 2), (4, 6), (5, 7)]);
    }

    #[test]
    fn an_align_stop_at_the_cursor_moves_after_the_preedit() {
        let stop = |offset| AlignStop { offset, x: 0 };
        let composed = composed_at_2(View {
            stops: vec![stop(1), stop(2), stop(3)],
            ..at_2()
        });
        let offsets: Vec<usize> = composed.view.stops.iter().map(|s| s.offset).collect();
        assert_eq!(offsets, [1, 4, 5]);
    }

    #[test]
    fn a_second_selection_maps_as_a_typed_insertion_moves_it_and_one_ending_at_the_cursor_does_not_grow()
     {
        let second =
            |anchor, head| Selection::new(vec![SelectionRange::new(anchor, head)], 0).unwrap();
        let mut shown = at_2();
        shown
            .selections
            .extend([second(0, 2), second(2, 3), second(3, 5)]);
        let composed = composed_at_2(shown);
        let ranges: Vec<Vec<(usize, usize)>> = composed.view.selections[1..]
            .iter()
            .map(|selection| {
                selection
                    .ranges()
                    .iter()
                    .map(|range| (range.anchor, range.head))
                    .collect()
            })
            .collect();
        assert_eq!(ranges, [vec![(0, 2)], vec![(4, 5)], vec![(5, 7)]]);
    }

    #[test]
    fn the_preedit_and_the_offsets_go_to_a_character_boundary() {
        // The cursor inside the two bytes of `é` is at its start.
        let composed = compose(&view("aéb", &[(2, 2)], &[]), "x").unwrap();
        assert_eq!(text_of(&composed), "axéb");
        assert_eq!(ranges_of(&composed), [(2, 2)]);
    }
}
