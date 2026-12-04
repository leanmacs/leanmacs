//! The tab width a query and a view are asked with
//! ([`editor_layout::tabs`], "The tab width is the view's"): a tab reaches
//! to the next multiple of it, one layout answers the same text at two
//! widths in turn, and a width of 0 is no tab width.

use editor_layout::Layout;
use editor_layout::query::Around;
use editor_layout::scene::{Padding, TextKey, TextRef};
use editor_layout::shaper::fake::CellShaper;
use editor_layout::tabs::{DEFAULT_TAB_WIDTH, TabWidth};
use editor_text::Text;

/// Where one line down from `position` of `text` goes in a view 40 cells
/// wide, its tabs `tab_width` columns wide, and the x it aimed for, in
/// cells.
fn down(
    layout: &mut Layout<CellShaper>,
    text: &TextRef,
    tab_width: usize,
    position: usize,
) -> (usize, f32) {
    let moved = layout
        .lines_from_padded(
            text,
            400.0,
            Padding::default(),
            position,
            1,
            None,
            Around {
                tab_width: TabWidth::new(tab_width).unwrap(),
                ..Around::default()
            },
        )
        .unwrap();
    (moved.position, moved.goal / 10.0)
}

#[test]
fn a_tab_reaches_to_the_next_multiple_of_the_tab_width_asked_with_and_one_layout_answers_each_width_in_turn()
 {
    let mut layout = Layout::new(CellShaper::new(10.0, 16.0));
    let text = TextRef::fixed(TextKey(1), Text::from("\tb\n0123456789").snapshot());
    // The `b` after the tab is as many cells in as the tab width, and the
    // move down lands on the digit at that column.
    assert_eq!(down(&mut layout, &text, 2, 1), (5, 2.0));
    assert_eq!(down(&mut layout, &text, 4, 1), (7, 4.0));
    assert_eq!(down(&mut layout, &text, 8, 1), (11, 8.0));
    // Back to 2 after 8: what was laid out at 8 is laid out again.
    assert_eq!(down(&mut layout, &text, 2, 1), (5, 2.0));
}

#[test]
fn a_tab_width_is_never_0_and_its_default_is_the_librarys() {
    assert_eq!(TabWidth::new(0), None);
    assert_eq!(TabWidth::new(3).map(TabWidth::get), Some(3));
    assert_eq!(TabWidth::default().get(), DEFAULT_TAB_WIDTH);
    assert_eq!(Around::default().tab_width, TabWidth::default());
}
