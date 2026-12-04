//! The display: layout behind a handle, which Lean publishes scenes to and
//! asks the layout queries of.
//!
//! A [`Display`] holds an [`editor_layout::Layout`] behind a private trait,
//! so one handle serves either shaper:
//!
//! - the published fake shaper, [`CellShaper`], whose every glyph has one
//!   size: what the display interface's contract is run at
//!   (`lean/Editor/Display/Contract.lean`), what the headless editor lays
//!   out with, and what the gate draws; made by
//!   [`editor_ffi_display_new_cells`];
//! - the real shaper over the fonts of this machine, for Lean's window
//!   mode; made by [`editor_ffi_display_new_system`], which no test calls;
//! - the real shaper over one font file it is given, the default family of
//!   a set with no font of the machine, for tests ([`Display::font`]; made
//!   by [`editor_ffi_display_new_font`]): what Lean's `ffi-test` lays the
//!   shipped themes' pictures out with, so they are the same on every
//!   machine.
//!
//! Each is counted live and freed by [`editor_ffi_display_free`].
//!
//! **A picture** of the latest frame ([`Display::picture`],
//! [`editor_ffi_display_picture`]) is the frame drawn by the CPU renderer,
//! synchronously, with no render session, no thread and no clock: how a
//! theme written in Lean reaches the renderer in a test. It crosses as a
//! [`RawPicture`], and a picture is read from and written to a PNG file
//! by [`editor_ffi_picture_from_png`] and [`editor_ffi_picture_to_png`],
//! which forward to the renderer's crate ([`Image::from_png`],
//! [`Image::to_png`]). All three are for tests.
//!
//! **The scale.** A display lays out at the scale it was last told
//! ([`Display::set_scale`], which is [`Layout::set_scale`]), and at 1
//! until it is told one. Every frame, every query and every heights answer
//! is at it.
//!
//! **The heights** of a text row, a window's status row and the frame's
//! bottom row ([`editor_ffi_display_heights`]) are layout's
//! ([`Layout::heights`]): Lean sizes its views and the minibuffer's place
//! by them, so that a view's rows asked at its height less its bottom row
//! are the rows the frame shows. They are in the faces layout has, so
//! faces Lean is about to publish are defined first, with no frame laid
//! out ([`editor_ffi_display_define`], which is [`Layout::define`]): the
//! heights and the queries Lean sizes a scene by are then in the faces
//! that scene's frame is laid out in.
//!
//! **A text crosses as a snapshot handle.** Each query names the snapshot it
//! is about by its handle, and layout keeps what it laid out per key of the
//! text ([`crate::snapshot`]): a document's snapshots share their
//! document's key, and layout pulls the document's patches through the
//! snapshot's source, which is its changes port
//! ([`Source`]), to move what it kept. A snapshot
//! with no source is never moved, only laid out again.
//!
//! **The queries** answer in words ([`crate::log::RawWords`]), with a status
//! ([`DisplayStatus`]):
//!
//! - the rows a view shows ([`editor_ffi_display_rows`]): their count, and
//!   a start and a stop for each;
//! - where a move goes ([`editor_ffi_display_move`]): the position, and the
//!   goal to pass to the next move, in whole pixels;
//! - where a position is drawn in a view ([`editor_ffi_display_spot`]):
//!   whether the view shows it, then its x, its y and its row's height,
//!   in whole pixels;
//! - the position at a point of a view ([`editor_ffi_display_hit`]), the
//!   spot's inverse, which a click lands on: one word, the position, the
//!   point in whole pixels from the view's top left, its padding included,
//!   hit at the pixel's centre, with the same view, blocks and folds as a
//!   spot
//!   ([`Layout::position_at`]);
//! - how wide a run is in its faces ([`editor_ffi_display_measure`]): one
//!   word, its width in whole points rounded up ([`Layout::measure`]),
//!   which is what Lean computes a view's align-to stops from. The run
//!   crosses as one block's words and string ([`decode_blocks`]), its
//!   text and its decorations together, drawn before offset 0; it takes no
//!   snapshot, and is in the faces layout has, so faces about to be
//!   published are defined first, as for the heights.
//!
//! Each question carries the view's padding in whole points (across, down
//! and top for the rows and a spot, across for a move), because it is the view's and
//! not the display's: the scale is one for the display and set by the
//! presenter, while a window and the minibuffer's view are padded
//! differently. Layout takes the points off at the scale the display lays
//! out at, by the rule its frames take them off by ([`Layout::rows_shown`],
//! `editor_layout::frame`, "The padding"), so no scale crosses.
//!
//! **A scene is published** as words, one string and the list of snapshot
//! handles its views show ([`editor_ffi_display_publish`]; the layout is
//! [`WireScene`]'s). The definitions of the faces it names are in the same
//! words and string when the binding has new ones, and absent otherwise,
//! which keeps the ones last published. The display resolves it (each
//! view's snapshot by its index; its scroll and selection markers by their
//! numbers, in the document of that snapshot as it is now, each on its
//! own), lays it out in those faces with the same layout the queries use,
//! and keeps its frame as the latest: an `Arc<Frame>` behind a lock of its
//! own, which a reader on any thread clones without waiting for layout
//! ([`Display::latest`]). Words that spell no scene, or no face, change
//! nothing: the frame, the scene and the faces published before stay. The
//! scene is kept as it crossed, and comes back as the same words and string
//! ([`editor_ffi_display_scene`]); the latest frame comes back as text
//! ([`editor_ffi_display_frame_text`]) and as each view's rows
//! ([`editor_ffi_display_frame_rows`]), for tests.
//!
//! Pixels cross as whole numbers, as Lean's are; a goal x is passed back
//! rounded down, and a spot's row's height rounded up, so a float placed
//! below the row never covers any of it. A spot's x and y and a hit's
//! point cross by one rule, so the two agree where layout's edges are
//! fractions of a pixel, as a real font's advances and line heights and a
//! padding at a scale are: **a whole pixel belongs to what holds its
//! centre.** A hit asks at the centre of the pixel it is handed, `x + ½`
//! and `y + ½` (`centre`), and a spot's x and y are the first pixels
//! whose centres are at or past its left edge and its row's top, each edge
//! rounded to the nearest pixel, a half down (`first_pixel`). So the
//! position at a position's spot is that position for every position a
//! view shows, at any scale, as long as a character is a pixel wide and a
//! row a pixel tall; flooring each edge instead would hand the first pixel
//! of a box whose edge is 7.5 to the character before it. With every edge
//! whole, as in cells at scale 1, both are the plain pixel. What the
//! answers are is layout's rule, pinned by `editor-layout`'s tests; this
//! module converts and forwards.
//!
//! One lock is held for a call. Lean calls the display from the editor
//! thread only, so it is never contended there; it is a lock because a
//! handle is `Send + Sync` with `&self` methods (the crate's conventions).

use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex, MutexGuard, PoisonError};

use editor_layout::Layout;
use editor_layout::face::FaceDef;
use editor_layout::frame::{Frame, Heights};
use editor_layout::query::{Around, Moved, Point, QueryError, RowRange, Spot};
use editor_layout::scene::{
    Block, Changes, Decoration, Fold, Padding, Scene, TextKey, TextRef, TextSpans,
};
use editor_layout::shaper::Shaper;
use editor_layout::shaper::fake::CellShaper;
use editor_layout::tabs::TabWidth;
use editor_layout::translated::{Piece, TranslatedSpans};
use editor_render::port::{DrawRequest, Renderer, Target};
use editor_render_wgpu::{Antialiasing, HeadlessRenderer, Image, Settings};
use editor_shape_parley::{FontSet, ParleyShaper};
use editor_text::excerpt::Placed;
use editor_text::{Patch, Revision};

use crate::document::RawText;
use crate::log::RawWords;
use crate::render::{PRESENTER, Presenter};
use crate::snapshot::{Snapshot, Source};
use crate::syntax::syntaxes;
use crate::text;
use crate::words::Writer;

mod wire;

pub use wire::{
    WireBlock, WireContinuation, WireFace, WireField, WireFold, WireIndent, WireMark, WireScene,
    WireView, decode_blocks, decode_definitions, decode_folds, encode_blocks, encode_definitions,
    encode_folds,
};

/// How a display call ended, as it crosses the boundary.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum DisplayStatus {
    /// Answered.
    Done = 0,
    /// Refused: an offset is not a position of the text.
    BadPosition = 1,
}

/// A snapshot's source is the [`Changes`] of its text: what its document's
/// log says changed ([`Source::changes_since`]).
impl Changes for Source {
    fn since(&self, revision: Revision) -> Option<Patch> {
        self.changes_since(revision)
    }
}

/// The text a snapshot handle stands for, as layout takes it: its key, its
/// text, its document's changes, and its own spans. A scene's views and the
/// rows and move queries all make their text here, so a frame and a query
/// of one snapshot see the same spans.
///
/// - A snapshot of a document attached to the syntax service has the
///   document's highlights ([`crate::syntax::Syntaxes::spans`]).
/// - A snapshot of an excerpt document, which is never itself attached,
///   has its sources' highlights translated ([`TranslatedSpans`]): one
///   piece for each excerpt whose source is attached, read at the source
///   snapshot the excerpt was assembled from, so a highlight computed once
///   on a source is drawn in every excerpt of it. It has none when no
///   excerpt's source is attached. A source whose session cannot answer
///   for the snapshot the excerpt read draws nothing there until a later
///   frame, as a document between two deliveries does.
pub fn text_ref(snapshot: &Snapshot) -> TextRef {
    let text = TextRef::fixed(TextKey(snapshot.key()), snapshot.text().clone())
        .with_changes(Arc::new(snapshot.source().clone()));
    let spans = match snapshot.placed() {
        Some(placed) => translated(snapshot, placed),
        None => syntaxes().spans(snapshot.key()),
    };
    match spans {
        Some(spans) => text.with_spans(spans),
        None => text,
    }
}

/// The spans of an excerpt snapshot whose list is `placed`: each excerpt's
/// source's highlights, translated ([`text_ref`]). Each source's spans are
/// asked of the service once, so two excerpts of one source are one
/// source to resolve.
fn translated(snapshot: &Snapshot, placed: &[Placed]) -> Option<Arc<dyn TextSpans>> {
    let mut sources: Vec<(u64, Option<Arc<dyn TextSpans>>)> = Vec::new();
    let mut pieces = Vec::new();
    for excerpt in placed {
        let key = excerpt.source.0;
        let spans = match sources.iter().find(|(known, _)| *known == key) {
            Some((_, spans)) => spans.clone(),
            None => {
                let spans = syntaxes().spans(key);
                sources.push((key, spans.clone()));
                spans
            }
        };
        if let Some(spans) = spans {
            pieces.push(Piece {
                range: excerpt.range.clone(),
                source_start: excerpt.source_range.start,
                source: excerpt.snapshot.clone(),
                spans,
            });
        }
    }
    (!pieces.is_empty()).then(|| {
        Arc::new(TranslatedSpans::new(snapshot.text().revision(), pieces)) as Arc<dyn TextSpans>
    })
}

/// What a display asks of its layout, whatever shaper it measures with:
/// [`Layout`] over any shaper, so that one handle serves the fake shaper
/// and the real one.
trait Lays: Send {
    /// [`Layout::frame`].
    fn frame(&mut self, scene: &Scene) -> Frame;
    /// [`Layout::rows_shown_with_blocks`].
    fn rows_shown(
        &mut self,
        text: &TextRef,
        width: f32,
        height: f32,
        padding: Padding,
        anchor: usize,
        around: Around<'_>,
    ) -> Result<Vec<RowRange>, QueryError>;
    /// [`Layout::lines_from_padded`].
    #[expect(
        clippy::too_many_arguments,
        reason = "it stands for `Layout::lines_from_padded`, whose arguments it takes one for one"
    )]
    fn lines_from(
        &mut self,
        text: &TextRef,
        width: f32,
        padding: Padding,
        position: usize,
        lines: i64,
        goal: Option<f32>,
        around: Around<'_>,
    ) -> Result<Moved, QueryError>;
    /// [`Layout::spot_with_blocks`].
    #[expect(
        clippy::too_many_arguments,
        reason = "it stands for `Layout::spot_with_blocks`, whose arguments it takes one for one"
    )]
    fn spot(
        &mut self,
        text: &TextRef,
        width: f32,
        height: f32,
        padding: Padding,
        anchor: usize,
        position: usize,
        around: Around<'_>,
    ) -> Result<Option<Spot>, QueryError>;
    /// [`Layout::position_at_with_blocks`].
    #[expect(
        clippy::too_many_arguments,
        reason = "it stands for `Layout::position_at_with_blocks`, whose arguments it takes one for one"
    )]
    fn position_at(
        &mut self,
        text: &TextRef,
        width: f32,
        height: f32,
        padding: Padding,
        anchor: usize,
        point: Point,
        around: Around<'_>,
    ) -> Result<usize, QueryError>;
    /// [`Layout::heights`].
    fn heights(&mut self) -> Heights;
    /// [`Layout::define`].
    fn define(&mut self, definitions: &[FaceDef]);
    /// [`Layout::set_scale`].
    fn set_scale(&mut self, scale: f32);
    /// [`Layout::scale`].
    fn scale(&self) -> f32;
    /// [`Layout::measure`].
    fn measure(&mut self, text: &str, decorations: &[Decoration]) -> u32;
}

impl<S: Shaper> Lays for Layout<S>
where
    Layout<S>: Send,
{
    fn frame(&mut self, scene: &Scene) -> Frame {
        Layout::frame(self, scene)
    }

    fn rows_shown(
        &mut self,
        text: &TextRef,
        width: f32,
        height: f32,
        padding: Padding,
        anchor: usize,
        around: Around<'_>,
    ) -> Result<Vec<RowRange>, QueryError> {
        Layout::rows_shown_with_blocks(self, text, width, height, padding, anchor, around)
    }

    fn lines_from(
        &mut self,
        text: &TextRef,
        width: f32,
        padding: Padding,
        position: usize,
        lines: i64,
        goal: Option<f32>,
        around: Around<'_>,
    ) -> Result<Moved, QueryError> {
        Layout::lines_from_padded(self, text, width, padding, position, lines, goal, around)
    }

    fn spot(
        &mut self,
        text: &TextRef,
        width: f32,
        height: f32,
        padding: Padding,
        anchor: usize,
        position: usize,
        around: Around<'_>,
    ) -> Result<Option<Spot>, QueryError> {
        Layout::spot_with_blocks(self, text, width, height, padding, anchor, position, around)
    }

    fn position_at(
        &mut self,
        text: &TextRef,
        width: f32,
        height: f32,
        padding: Padding,
        anchor: usize,
        point: Point,
        around: Around<'_>,
    ) -> Result<usize, QueryError> {
        Layout::position_at_with_blocks(self, text, width, height, padding, anchor, point, around)
    }

    fn heights(&mut self) -> Heights {
        Layout::heights(self)
    }

    fn define(&mut self, definitions: &[FaceDef]) {
        Layout::define(self, definitions);
    }

    fn set_scale(&mut self, scale: f32) {
        Layout::set_scale(self, scale);
    }

    fn scale(&self) -> f32 {
        Layout::scale(self)
    }

    fn measure(&mut self, text: &str, decorations: &[Decoration]) -> u32 {
        Layout::measure(self, text, decorations)
    }
}

/// Layout behind a handle, with the last scene published and its frame.
pub struct Display {
    /// The layout.
    layout: Mutex<Box<dyn Lays>>,
    /// The last scene published, as it crossed.
    scene: Mutex<Option<WireScene>>,
    /// The frame of the last scene published: an empty frame before the
    /// first. It is behind a lock of its own, held only to swap or clone
    /// the `Arc`, so whoever takes it never waits for layout.
    frame: Mutex<Arc<Frame>>,
    /// Where its frames are presented, once it is bound
    /// ([`Display::present_to`]).
    presenter: Mutex<Option<Arc<Presenter>>>,
}

impl Display {
    /// A display whose every glyph is `advance` pixels across and every
    /// line `line_height` down.
    pub fn cells(advance: u64, line_height: u64) -> Self {
        Self::over(Layout::new(CellShaper::new(
            advance as f32,
            line_height as f32,
        )))
    }

    /// A display that lays out with `layout`.
    fn over(layout: impl Lays + 'static) -> Self {
        Self {
            layout: Mutex::new(Box::new(layout)),
            scene: Mutex::new(None),
            frame: Mutex::new(Arc::new(Frame::default())),
            presenter: Mutex::new(None),
        }
    }

    /// A display over the real shaper and one font file, `bytes`, whose
    /// family `family` is the default family of a font set with no font of
    /// the machine ([`FontSet::only`]): a face naming any other family is
    /// drawn in it. Refused, with a sentence, when the bytes are not a font
    /// or hold no such family.
    pub fn font(bytes: Vec<u8>, family: &str) -> Result<Self, String> {
        let fonts = FontSet::only(family, &[], [bytes]).map_err(|error| error.to_string())?;
        Ok(Self::over(Layout::new(ParleyShaper::new(fonts))))
    }

    /// Binds the display to `presenter`: from now on every scene it
    /// publishes is laid out at the presenter's scale and its frame
    /// presented ([`Presenter::present`]), and every query and heights
    /// answer is at that scale too. A display never bound presents
    /// nothing and lays out at the scale it was told.
    pub fn present_to(&self, presenter: Arc<Presenter>) {
        *self
            .presenter
            .lock()
            .unwrap_or_else(PoisonError::into_inner) = Some(presenter);
    }

    /// The presenter the display is bound to, if it is.
    fn presenter(&self) -> Option<Arc<Presenter>> {
        self.presenter
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
            .clone()
    }

    /// Tells the display the scale to lay out at from now on
    /// ([`Layout::set_scale`]): every later frame, query and heights answer
    /// is at it.
    pub fn set_scale(&self, scale: f32) {
        self.layout().set_scale(scale);
    }

    /// The latest frame ([`Display::latest`]) drawn by the CPU renderer
    /// ([`HeadlessRenderer`]), synchronously, at the last published scene's
    /// size and at the display's scale: its presenter's when it is bound,
    /// and otherwise the scale it was told. Glyphs are drawn with one
    /// coverage a pixel (grayscale antialiasing) and hinting, so a glyph's
    /// partial pixels are blends of its ink and the paper in every channel
    /// alike. Before any scene it is 0 by 0. For tests: it draws a
    /// display's frame to a picture with no render session, no thread and
    /// no clock.
    pub fn picture(&self) -> Image {
        let Some(scene) = self.scene() else {
            return Image {
                width: 0,
                height: 0,
                rgba: Vec::new(),
            };
        };
        // The scale the frame was laid out at: the layout's, which
        // `layout` sets to the presenter's when the display is bound.
        let scale = self.layout().scale();
        let size = |pixels: u64| u32::try_from(pixels).unwrap_or(u32::MAX);
        let mut renderer = HeadlessRenderer::new(Settings {
            antialiasing: Antialiasing::Grayscale,
            hinting: true,
            ..Settings::default()
        });
        renderer.draw(&DrawRequest {
            frame: &self.latest(),
            target: Target {
                width: size(scene.size[0]),
                height: size(scene.size[1]),
                scale,
            },
        });
        renderer.image().clone()
    }

    /// The heights of a text row, a status row and the frame's bottom row
    /// ([`Layout::heights`]).
    pub fn heights(&self) -> Heights {
        self.layout().heights()
    }

    /// Defines the faces `words` and `strings` spell by themselves
    /// ([`decode_definitions`]) as what the faces look like from now on,
    /// with no frame laid out ([`Layout::define`]): every later heights
    /// answer, query and frame is in them, until a scene carries others.
    /// False, changing nothing, when they spell none.
    pub fn define(&self, words: &[u8], strings: &str) -> bool {
        let Some(definitions) = decode_definitions(words, strings) else {
            return false;
        };
        self.layout().define(&wire::face_defs(&definitions));
        true
    }

    /// Publishes the scene `words` and `strings` spell ([`WireScene`]),
    /// whose views' snapshots are `snapshots`, by their index: lays it out
    /// and keeps its frame as the latest. A display bound to a presenter
    /// presents the frame and names the scene's title to it
    /// ([`Presenter::name`]), and its menu bar when it names one
    /// ([`Presenter::menu`]). False, keeping what was published before,
    /// when they spell no scene.
    pub fn publish(&self, words: &[u8], strings: &str, snapshots: &[&Snapshot]) -> bool {
        let Some(wire) = WireScene::decode(words, strings) else {
            return false;
        };
        let scene = wire.resolve(snapshots);
        let title = wire.title.clone();
        let menu = wire.menu.clone();
        let frame = Arc::new(self.layout().frame(&scene));
        *self.frame.lock().unwrap_or_else(PoisonError::into_inner) = Arc::clone(&frame);
        *self.scene.lock().unwrap_or_else(PoisonError::into_inner) = Some(wire);
        if let Some(presenter) = self.presenter() {
            presenter.present(frame, (scene.size.width, scene.size.height));
            presenter.name(&title);
            if let Some(menu) = &menu {
                presenter.menu(menu);
            }
        }
        true
    }

    /// The frame of the last scene published.
    pub fn latest(&self) -> Arc<Frame> {
        Arc::clone(&self.frame.lock().unwrap_or_else(PoisonError::into_inner))
    }

    /// The last scene published, as it crossed.
    pub fn scene(&self) -> Option<WireScene> {
        self.scene
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
            .clone()
    }

    /// The layout, locked, at the scale of the presenter the display is
    /// bound to when it is. A poisoned lock is used as it is: what layout
    /// keeps is a cache, which a later call checks or lays out again.
    fn layout(&self) -> MutexGuard<'_, Box<dyn Lays>> {
        let scale = self.presenter().map(|presenter| presenter.scale());
        let mut layout = self.layout.lock().unwrap_or_else(PoisonError::into_inner);
        if let Some(scale) = scale {
            layout.set_scale(scale);
        }
        layout
    }

    /// The rows of `snapshot` a view `width` pixels wide and `height` tall,
    /// padded `padding` points, with `around`'s blocks between its rows and
    /// its folds each one row, shows from `anchor`
    /// ([`Layout::rows_shown_with_blocks`]): the padding is taken off at
    /// the scale the display lays out at, as its frames take it off.
    pub fn rows(
        &self,
        snapshot: &Snapshot,
        width: u64,
        height: u64,
        padding: Padding,
        anchor: usize,
        around: Around<'_>,
    ) -> Result<Vec<RowRange>, QueryError> {
        self.layout().rows_shown(
            &text_ref(snapshot),
            width as f32,
            height as f32,
            padding,
            anchor,
            around,
        )
    }

    /// Where `position` of `snapshot` goes `lines` visual lines away in a
    /// view `width` pixels wide padded `across` points each side and with a
    /// gutter `gutter` points wide, aiming for `goal`, each of `folds` one
    /// line, its tabs `tab_width` columns wide ([`Layout::lines_from_padded`]).
    #[expect(
        clippy::too_many_arguments,
        reason = "the view's geometry, its folds and the move, each as the C function is handed it"
    )]
    pub fn lines_from(
        &self,
        snapshot: &Snapshot,
        width: u64,
        padding: Padding,
        position: usize,
        lines: i64,
        goal: Option<u64>,
        folds: &[Fold],
        tab_width: TabWidth,
    ) -> Result<Moved, QueryError> {
        self.layout().lines_from(
            &text_ref(snapshot),
            width as f32,
            padding,
            position,
            lines,
            goal.map(|goal| goal as f32),
            Around {
                blocks: &[],
                folds,
                tab_width,
            },
        )
    }

    /// Where `position` of `snapshot` is drawn in a view `width` pixels
    /// wide and `height` tall, padded `padding` points, with `around`'s
    /// blocks between its rows and its folds each one row, that shows from
    /// `anchor` ([`Layout::spot_with_blocks`]): none when it does not show
    /// it.
    #[expect(
        clippy::too_many_arguments,
        reason = "the view's geometry and the position, each as the C function is handed it"
    )]
    pub fn spot(
        &self,
        snapshot: &Snapshot,
        width: u64,
        height: u64,
        padding: Padding,
        anchor: usize,
        position: usize,
        around: Around<'_>,
    ) -> Result<Option<Spot>, QueryError> {
        self.layout().spot(
            &text_ref(snapshot),
            width as f32,
            height as f32,
            padding,
            anchor,
            position,
            around,
        )
    }

    /// The position of `snapshot` at the point `x`, `y` (whole pixels from
    /// the view's top left, its padding included, each pixel hit at its
    /// centre) of a view `width` pixels
    /// wide and `height` tall, padded `padding` points, with `around`'s
    /// blocks between its rows and its folds each one row, that shows from
    /// `anchor` ([`Layout::position_at_with_blocks`]).
    #[expect(
        clippy::too_many_arguments,
        reason = "the view's geometry and the point, each as the C function is handed it"
    )]
    pub fn position_at(
        &self,
        snapshot: &Snapshot,
        width: u64,
        height: u64,
        padding: Padding,
        anchor: usize,
        x: u64,
        y: u64,
        around: Around<'_>,
    ) -> Result<usize, QueryError> {
        self.layout().position_at(
            &text_ref(snapshot),
            width as f32,
            height as f32,
            padding,
            anchor,
            Point {
                x: centre(x),
                y: centre(y),
            },
            around,
        )
    }

    /// How wide `block`'s text is in its decorations' faces over the
    /// default face, in whole points ([`Layout::measure`]), at the scale
    /// the display lays out at. Its `before` is not looked at.
    pub fn measure(&self, block: &Block) -> u32 {
        self.layout().measure(&block.text, &block.decorations)
    }
}

/// The first whole pixel from `edge` (in pixels, a fraction or not) whose
/// centre is at or past it: `edge` rounded to the nearest pixel, a half
/// down, and 0 for one before 0. A spot's x and y cross as this, so the
/// pixel they name is the first whose centre the spot's box holds, which
/// is a pixel `centre` hits that box at (the module docs).
fn first_pixel(edge: f32) -> u64 {
    (edge.max(0.0) - 0.5).ceil().max(0.0) as u64
}

/// The centre of the whole pixel `pixel`, which is the point a hit asks
/// at: a pixel is the character's whose drawn box holds its centre, so a
/// box's edge between two pixels gives each of them to the box that
/// covers more of it (the module docs).
fn centre(pixel: u64) -> f32 {
    pixel as f32 + 0.5
}

/// The `u32` of a padding in points, the largest for one no `u32` holds.
fn points(count: u64) -> u32 {
    u32::try_from(count).unwrap_or(u32::MAX)
}

/// The blocks the `words_len` bytes at `words` and the `text_len` bytes
/// at `text` spell ([`decode_blocks`]); words that spell none are refused
/// as [`QueryError::BadPosition`], as a bad anchor is, with nothing laid
/// out.
///
/// # Safety
///
/// `words` points to `words_len` readable bytes and `text` to `text_len`,
/// each alive for the call.
unsafe fn blocks_of(
    words: *const u8,
    words_len: usize,
    text: *const u8,
    text_len: usize,
) -> Result<Vec<Block>, QueryError> {
    // SAFETY: the caller guarantees both buffers.
    let (words, text) = unsafe {
        (
            crate::words::borrow(words, words_len),
            text::borrow(text, text_len),
        )
    };
    decode_blocks(words, &text).ok_or(QueryError::BadPosition)
}

/// The folds the `words_len` bytes at `words` and the `text_len` bytes at
/// `text` spell ([`decode_folds`]); words that spell none are refused as
/// [`QueryError::BadPosition`], as a bad anchor is, with nothing laid out.
///
/// # Safety
///
/// As [`blocks_of`].
unsafe fn folds_of(
    words: *const u8,
    words_len: usize,
    text: *const u8,
    text_len: usize,
) -> Result<Vec<Fold>, QueryError> {
    // SAFETY: the caller guarantees both buffers.
    let (words, text) = unsafe {
        (
            crate::words::borrow(words, words_len),
            text::borrow(text, text_len),
        )
    };
    decode_folds(words, &text).ok_or(QueryError::BadPosition)
}

/// The record for `answer`: its words, or the status of its refusal.
fn answered<T>(answer: Result<T, QueryError>, write: impl FnOnce(T, &mut Writer)) -> RawWords {
    match answer {
        Ok(value) => {
            let mut writer = Writer::with_capacity(4);
            write(value, &mut writer);
            RawWords::with_status(DisplayStatus::Done as u64, writer.finish())
        }
        Err(QueryError::BadPosition) => {
            RawWords::with_status(DisplayStatus::BadPosition as u64, Vec::new())
        }
    }
}

/// How many display handles this library has handed out
/// ([`editor_ffi_display_new_cells`], [`editor_ffi_display_new_system`],
/// [`editor_ffi_display_new_font`]) that [`editor_ffi_display_free`] has
/// not taken back.
static LIVE: AtomicU64 = AtomicU64::new(0);

/// A new display over the fake shaper, its glyphs `advance` pixels across
/// and its lines `line_height` down, owned by the caller, who must hand it
/// to [`editor_ffi_display_free`] exactly once.
#[unsafe(no_mangle)]
pub extern "C" fn editor_ffi_display_new_cells(advance: u64, line_height: u64) -> *mut Display {
    LIVE.fetch_add(1, Ordering::Relaxed);
    Box::into_raw(Box::new(Display::cells(advance, line_height)))
}

/// A new display over the real shaper and the fonts of this machine
/// ([`FontSet::system`]), owned by the caller, who must hand it to
/// [`editor_ffi_display_free`] exactly once. Lean's window mode makes it,
/// to draw in the window; no test calls it, since what it lays out
/// depends on the machine's fonts.
#[unsafe(no_mangle)]
pub extern "C" fn editor_ffi_display_new_system() -> *mut Display {
    #[expect(
        clippy::disallowed_methods,
        reason = "the process's display, made for Lean's window mode, is drawn in the machine's fonts"
    )]
    let fonts = FontSet::system();
    LIVE.fetch_add(1, Ordering::Relaxed);
    Box::into_raw(Box::new(Display::over(Layout::new(ParleyShaper::new(
        fonts,
    )))))
}

/// A new display over the real shaper and the one font file of the `len`
/// bytes at `bytes`, whose family is the `family_len` bytes of text at
/// `family` ([`Display::font`]), owned by the caller, who must hand it to
/// [`editor_ffi_display_free`] exactly once; or null when it is refused.
/// `out_reason` is filled either way: empty, or the refusal's sentence.
/// For tests: it lays out with no font of the machine, so what it draws
/// is the same on every machine (`ffi-test theme-pictures`).
///
/// # Safety
///
/// `bytes` points to `len` readable bytes, `family` to `family_len`, and
/// `out_reason` to a writable [`RawText`].
#[unsafe(no_mangle)]
pub unsafe extern "C" fn editor_ffi_display_new_font(
    bytes: *const u8,
    len: usize,
    family: *const u8,
    family_len: usize,
    out_reason: *mut RawText,
) -> *mut Display {
    // SAFETY: the caller guarantees the pointers and lengths.
    let (bytes, family) = unsafe {
        (
            crate::words::borrow(bytes, len).to_vec(),
            text::borrow(family, family_len),
        )
    };
    let (display, reason) = match Display::font(bytes, &family) {
        Ok(display) => {
            LIVE.fetch_add(1, Ordering::Relaxed);
            (Box::into_raw(Box::new(display)), String::new())
        }
        Err(reason) => (std::ptr::null_mut(), reason),
    };
    let (text, text_len) = text::lend(reason);
    // SAFETY: the caller guarantees `out_reason` is writable.
    unsafe { out_reason.write(RawText { text, text_len }) };
    display
}

/// A picture as it crosses: its width and height in pixels, and its
/// pixels, row by row from the top, red, green, blue and alpha for each,
/// as sRGB values: a buffer of `len` bytes, owned by the caller until it is
/// handed back with [`editor_ffi_text_free`](crate::text::editor_ffi_text_free).
#[repr(C)]
pub struct RawPicture {
    /// How far across it is.
    pub width: u64,
    /// How far down.
    pub height: u64,
    /// Its pixels.
    pub rgba: *mut u8,
    /// The length of `rgba` in bytes.
    pub len: usize,
}

impl RawPicture {
    /// The record of `image`.
    fn of(image: Image) -> Self {
        let (rgba, len) = crate::words::lend(image.rgba);
        Self {
            width: u64::from(image.width),
            height: u64::from(image.height),
            rgba,
            len,
        }
    }
}

/// Fills `out` with the picture of `display`'s latest frame
/// ([`Display::picture`]): 0 by 0 before any scene. For tests.
///
/// # Safety
///
/// `display` is a display handle this library handed out and has not taken
/// back, and `out` points to a writable [`RawPicture`].
#[unsafe(no_mangle)]
pub unsafe extern "C" fn editor_ffi_display_picture(display: *const Display, out: *mut RawPicture) {
    // SAFETY: the caller guarantees the handle.
    let image = unsafe { &*display }.picture();
    // SAFETY: the caller guarantees `out` is writable.
    unsafe { out.write(RawPicture::of(image)) };
}

/// Fills `out` with the picture the PNG file of the `len` bytes at `bytes`
/// holds ([`Image::from_png`]), and `out_reason` with nothing; or, refused,
/// `out` with a picture 0 by 0 and `out_reason` with the refusal's
/// sentence, and answers false. For tests.
///
/// # Safety
///
/// `bytes` points to `len` readable bytes, `out` to a writable
/// [`RawPicture`] and `out_reason` to a writable [`RawText`].
#[unsafe(no_mangle)]
pub unsafe extern "C" fn editor_ffi_picture_from_png(
    bytes: *const u8,
    len: usize,
    out: *mut RawPicture,
    out_reason: *mut RawText,
) -> bool {
    // SAFETY: the caller guarantees the pointer and the length.
    let bytes = unsafe { crate::words::borrow(bytes, len) };
    let (image, reason, read) = match Image::from_png(bytes) {
        Ok(image) => (image, String::new(), true),
        Err(reason) => (
            Image {
                width: 0,
                height: 0,
                rgba: Vec::new(),
            },
            reason,
            false,
        ),
    };
    let (text, text_len) = text::lend(reason);
    // SAFETY: the caller guarantees both are writable.
    unsafe {
        out.write(RawPicture::of(image));
        out_reason.write(RawText { text, text_len });
    }
    read
}

/// Fills `out` with the bytes of a PNG file of the picture `width` pixels
/// across and `height` down whose pixels are the `len` bytes at `rgba`
/// ([`Image::to_png`]), with the status 0, and `out_reason` with nothing.
/// False, with `out` empty and `out_reason` the refusal's sentence, when
/// the pixels are not that size or the picture is one no PNG file can
/// hold, such as one 0 by 0. For tests.
///
/// # Safety
///
/// `rgba` points to `len` readable bytes, `out` to a writable
/// [`RawWords`] and `out_reason` to a writable [`RawText`].
#[unsafe(no_mangle)]
pub unsafe extern "C" fn editor_ffi_picture_to_png(
    width: u64,
    height: u64,
    rgba: *const u8,
    len: usize,
    out: *mut RawWords,
    out_reason: *mut RawText,
) -> bool {
    // SAFETY: the caller guarantees the pointer and the length.
    let rgba = unsafe { crate::words::borrow(rgba, len) };
    let sized = u32::try_from(width).ok().zip(u32::try_from(height).ok());
    let image = sized
        .and_then(|(width, height)| {
            // Checked: two sides of `u32::MAX` are past any `u64` of bytes.
            let bytes = u64::from(width)
                .checked_mul(u64::from(height))?
                .checked_mul(4)?;
            let pixels = usize::try_from(bytes).ok()?;
            (pixels == rgba.len()).then(|| Image {
                width,
                height,
                rgba: rgba.to_vec(),
            })
        })
        .ok_or_else(|| String::from("the picture's pixels are not its width by its height"));
    let (bytes, reason, written) = match image.and_then(|image| image.to_png()) {
        Ok(bytes) => (bytes, String::new(), true),
        Err(reason) => (Vec::new(), reason, false),
    };
    let (text, text_len) = text::lend(reason);
    // SAFETY: the caller guarantees both are writable.
    unsafe {
        out.write(RawWords::with_status(DisplayStatus::Done as u64, bytes));
        out_reason.write(RawText { text, text_len });
    }
    written
}

/// Binds `display` to the process's presenter ([`Display::present_to`]):
/// every scene it publishes from now on is laid out at the scale the
/// process's window said and its frame reaches the process's render
/// session, when one runs.
///
/// # Safety
///
/// `display` is a display handle this library handed out and has not taken
/// back.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn editor_ffi_display_present(display: *const Display) {
    // SAFETY: the caller guarantees the handle.
    unsafe { &*display }.present_to(Arc::clone(&PRESENTER));
}

/// Fills `out` with the heights of a text row, a status row and the
/// frame's bottom row, in whole pixels at the display's scale
/// ([`Layout::heights`]): three words, with the status
/// [`DisplayStatus::Done`].
///
/// # Safety
///
/// `display` is a display handle this library handed out and has not taken
/// back, and `out` points to a writable [`RawWords`].
#[unsafe(no_mangle)]
pub unsafe extern "C" fn editor_ffi_display_heights(display: *const Display, out: *mut RawWords) {
    // SAFETY: the caller guarantees the handle.
    let heights = unsafe { &*display }.heights();
    let mut writer = Writer::with_capacity(3);
    for height in [heights.text, heights.status, heights.message] {
        writer.word(u64::from(height));
    }
    let raw = RawWords::with_status(DisplayStatus::Done as u64, writer.finish());
    // SAFETY: the caller guarantees `out` is writable.
    unsafe { out.write(raw) };
}

/// Defines the faces the `words_len` bytes of words at `words` and the
/// `strings_len` bytes of text at `strings` spell, the count of
/// definitions and each definition in the layout of [`WireScene`]'s faces,
/// as what the faces look like from now on, with no frame laid out
/// ([`Display::define`]). False, changing nothing, when they spell none.
///
/// # Safety
///
/// `display` is a display handle this library handed out and has not taken
/// back, `words` points to `words_len` readable bytes and `strings` to
/// `strings_len`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn editor_ffi_display_define(
    display: *const Display,
    words: *const u8,
    words_len: usize,
    strings: *const u8,
    strings_len: usize,
) -> bool {
    // SAFETY: the caller guarantees every pointer, length and the handle.
    unsafe {
        let words = crate::words::borrow(words, words_len);
        let strings = text::borrow(strings, strings_len);
        (*display).define(words, &strings)
    }
}

/// Fills `out` with the rows of `snapshot` a view `width` pixels wide and
/// `height` tall, its content inset `across` and `down` points, its rows a
/// further `top` points from its top and its text a further `gutter`
/// points from its left (taken off at the display's scale;
/// [`Display::rows`]), its tabs reaching to `tab_width` columns (the
/// view's; [`editor_layout::tabs`]), shows from `anchor`, with the blocks
/// that `block_words` and `block_text` spell ([`decode_blocks`]) drawn
/// between its rows and the folds that `fold_words` and `fold_text` spell
/// ([`decode_folds`]) each one row: their count, then a start and a stop
/// for each; or with [`DisplayStatus::BadPosition`], which also refuses
/// block or fold words that spell none and a `tab_width` of 0. A padding
/// no `u32` holds is the largest.
///
/// # Safety
///
/// `display` is a display handle this library handed out and has not taken
/// back, `snapshot` a snapshot handle likewise ([`crate::snapshot`]),
/// `block_words` points to `block_words_len` readable bytes, `block_text`
/// to `block_text_len`, `fold_words` to `fold_words_len` and `fold_text`
/// to `fold_text_len`, each alive for the call, and `out` points to a
/// writable [`RawWords`].
#[unsafe(no_mangle)]
pub unsafe extern "C" fn editor_ffi_display_rows(
    display: *const Display,
    snapshot: *const Snapshot,
    width: u64,
    height: u64,
    across: u64,
    down: u64,
    top: u64,
    gutter: u64,
    tab_width: u64,
    anchor: usize,
    block_words: *const u8,
    block_words_len: usize,
    block_text: *const u8,
    block_text_len: usize,
    fold_words: *const u8,
    fold_words_len: usize,
    fold_text: *const u8,
    fold_text_len: usize,
    out: *mut RawWords,
) {
    // SAFETY: the caller guarantees both handles are live.
    let (display, snapshot) = unsafe { (&*display, &*snapshot) };
    // A tab width of 0 is a bad query.
    let tab_width = TabWidth::new(crate::words::size(tab_width)).ok_or(QueryError::BadPosition);
    let padding = Padding {
        gutter: points(gutter),
        ..Padding::new(points(across), points(down), points(top))
    };
    // SAFETY: the caller guarantees the blocks' and the folds' buffers.
    let blocks = unsafe { blocks_of(block_words, block_words_len, block_text, block_text_len) };
    let folds = unsafe { folds_of(fold_words, fold_words_len, fold_text, fold_text_len) };
    let raw = answered(
        blocks.and_then(|blocks| {
            let folds = folds?;
            let tab_width = tab_width?;
            let around = Around {
                blocks: &blocks,
                folds: &folds,
                tab_width,
            };
            display.rows(snapshot, width, height, padding, anchor, around)
        }),
        |rows, writer| {
            writer.size(rows.len());
            for row in rows {
                writer.size(row.start);
                writer.size(row.stop);
            }
        },
    );
    // SAFETY: the caller guarantees `out` is writable.
    unsafe { out.write(raw) };
}

/// Fills `out` with where `position` of `snapshot` goes `lines` visual
/// lines down (up when negative) in a view `width` pixels wide whose text
/// is inset `across` points each side and a further `gutter` points from
/// its left, its tabs reaching to `tab_width` columns (the view's;
/// [`editor_layout::tabs`]), aiming for `goal` when `goal_present`, with
/// the folds that `fold_words` and `fold_text` spell ([`decode_folds`])
/// each one line: the position reached and the goal to pass on; or with
/// [`DisplayStatus::BadPosition`], which also refuses fold words that
/// spell none and a `tab_width` of 0. A move only wraps, so it takes no
/// padding down.
///
/// # Safety
///
/// As [`editor_ffi_display_rows`].
#[unsafe(no_mangle)]
pub unsafe extern "C" fn editor_ffi_display_move(
    display: *const Display,
    snapshot: *const Snapshot,
    width: u64,
    across: u64,
    gutter: u64,
    tab_width: u64,
    position: usize,
    lines: i64,
    goal_present: bool,
    goal: u64,
    fold_words: *const u8,
    fold_words_len: usize,
    fold_text: *const u8,
    fold_text_len: usize,
    out: *mut RawWords,
) {
    // SAFETY: the caller guarantees both handles are live.
    let (display, snapshot) = unsafe { (&*display, &*snapshot) };
    // A tab width of 0 is a bad query.
    let tab_width = TabWidth::new(crate::words::size(tab_width)).ok_or(QueryError::BadPosition);
    let goal = goal_present.then_some(goal);
    let padding = Padding {
        gutter: points(gutter),
        ..Padding::new(points(across), 0, 0)
    };
    // SAFETY: the caller guarantees the folds' buffers.
    let folds = unsafe { folds_of(fold_words, fold_words_len, fold_text, fold_text_len) };
    let raw = answered(
        folds.and_then(|folds| {
            display.lines_from(
                snapshot, width, padding, position, lines, goal, &folds, tab_width?,
            )
        }),
        |moved, writer| {
            writer.size(moved.position);
            writer.word(moved.goal.max(0.0) as u64);
        },
    );
    // SAFETY: the caller guarantees `out` is writable.
    unsafe { out.write(raw) };
}

/// Fills `out` with where `position` of `snapshot` is drawn in a view
/// `width` pixels wide and `height` tall, padded as for
/// [`editor_ffi_display_rows`], its tabs reaching to `tab_width` columns
/// (the view's; [`editor_layout::tabs`]), that shows from `anchor`, with
/// the blocks that `block_words` and `block_text` spell
/// ([`decode_blocks`]) drawn between its rows and the folds that
/// `fold_words` and `fold_text` spell ([`decode_folds`]) each one row
/// ([`Display::spot`]): four words, whether the view shows it (1 or 0),
/// then the x and the y of it from the view's top left, each the first
/// pixel whose centre is at or past the edge (`first_pixel`), and its
/// row's height, rounded up (all 0 when it is not shown); or with
/// [`DisplayStatus::BadPosition`], which also refuses block or fold words
/// that spell none and a `tab_width` of 0.
///
/// # Safety
///
/// As [`editor_ffi_display_rows`].
#[unsafe(no_mangle)]
pub unsafe extern "C" fn editor_ffi_display_spot(
    display: *const Display,
    snapshot: *const Snapshot,
    width: u64,
    height: u64,
    across: u64,
    down: u64,
    top: u64,
    gutter: u64,
    tab_width: u64,
    anchor: usize,
    position: usize,
    block_words: *const u8,
    block_words_len: usize,
    block_text: *const u8,
    block_text_len: usize,
    fold_words: *const u8,
    fold_words_len: usize,
    fold_text: *const u8,
    fold_text_len: usize,
    out: *mut RawWords,
) {
    // SAFETY: the caller guarantees both handles are live.
    let (display, snapshot) = unsafe { (&*display, &*snapshot) };
    // A tab width of 0 is a bad query.
    let tab_width = TabWidth::new(crate::words::size(tab_width)).ok_or(QueryError::BadPosition);
    let padding = Padding {
        gutter: points(gutter),
        ..Padding::new(points(across), points(down), points(top))
    };
    // SAFETY: the caller guarantees the blocks' and the folds' buffers.
    let blocks = unsafe { blocks_of(block_words, block_words_len, block_text, block_text_len) };
    let folds = unsafe { folds_of(fold_words, fold_words_len, fold_text, fold_text_len) };
    let raw = answered(
        blocks.and_then(|blocks| {
            let folds = folds?;
            let tab_width = tab_width?;
            let around = Around {
                blocks: &blocks,
                folds: &folds,
                tab_width,
            };
            display.spot(snapshot, width, height, padding, anchor, position, around)
        }),
        |spot, writer| match spot {
            Some(spot) => {
                writer.word(1);
                writer.word(first_pixel(spot.x));
                writer.word(first_pixel(spot.y));
                writer.word(spot.height.max(0.0).ceil() as u64);
            }
            None => {
                for _ in 0..4 {
                    writer.word(0);
                }
            }
        },
    );
    // SAFETY: the caller guarantees `out` is writable.
    unsafe { out.write(raw) };
}

/// Fills `out` with the position of `snapshot` at the point `x`, `y`, in
/// whole pixels from the view's top left, its padding included, each
/// pixel hit at its centre (`centre`), of a view
/// `width` pixels wide and `height` tall, padded as for
/// [`editor_ffi_display_rows`], its tabs reaching to `tab_width` columns
/// (the view's; [`editor_layout::tabs`]), that shows from `anchor`, with
/// the blocks and the folds as for [`editor_ffi_display_spot`]
/// ([`Display::position_at`]): one word, the position; or with
/// [`DisplayStatus::BadPosition`], which also refuses block or fold words
/// that spell none and a `tab_width` of 0.
///
/// # Safety
///
/// As [`editor_ffi_display_rows`].
#[unsafe(no_mangle)]
pub unsafe extern "C" fn editor_ffi_display_hit(
    display: *const Display,
    snapshot: *const Snapshot,
    width: u64,
    height: u64,
    across: u64,
    down: u64,
    top: u64,
    gutter: u64,
    tab_width: u64,
    anchor: usize,
    x: u64,
    y: u64,
    block_words: *const u8,
    block_words_len: usize,
    block_text: *const u8,
    block_text_len: usize,
    fold_words: *const u8,
    fold_words_len: usize,
    fold_text: *const u8,
    fold_text_len: usize,
    out: *mut RawWords,
) {
    // SAFETY: the caller guarantees both handles are live.
    let (display, snapshot) = unsafe { (&*display, &*snapshot) };
    // A tab width of 0 is a bad query.
    let tab_width = TabWidth::new(crate::words::size(tab_width)).ok_or(QueryError::BadPosition);
    let padding = Padding {
        gutter: points(gutter),
        ..Padding::new(points(across), points(down), points(top))
    };
    // SAFETY: the caller guarantees the blocks' and the folds' buffers.
    let blocks = unsafe { blocks_of(block_words, block_words_len, block_text, block_text_len) };
    let folds = unsafe { folds_of(fold_words, fold_words_len, fold_text, fold_text_len) };
    let raw = answered(
        blocks.and_then(|blocks| {
            let folds = folds?;
            let tab_width = tab_width?;
            let around = Around {
                blocks: &blocks,
                folds: &folds,
                tab_width,
            };
            display.position_at(snapshot, width, height, padding, anchor, x, y, around)
        }),
        |position, writer| writer.size(position),
    );
    // SAFETY: the caller guarantees `out` is writable.
    unsafe { out.write(raw) };
}

/// Fills `out` with how wide the run that `run_words` and `run_text`
/// spell is, in whole points ([`Display::measure`]): the words and the
/// string of one block drawn before offset 0 ([`decode_blocks`]), its
/// text the run and its decorations the run's faces. One word, with
/// [`DisplayStatus::Done`]; or [`DisplayStatus::BadPosition`] with none,
/// for words that spell no block, more than one, or one drawn before
/// another offset.
///
/// # Safety
///
/// `display` is a display handle this library handed out and has not taken
/// back, `run_words` points to `run_words_len` readable bytes and
/// `run_text` to `run_text_len`, each alive for the call, and `out` points
/// to a writable [`RawWords`].
#[unsafe(no_mangle)]
pub unsafe extern "C" fn editor_ffi_display_measure(
    display: *const Display,
    run_words: *const u8,
    run_words_len: usize,
    run_text: *const u8,
    run_text_len: usize,
    out: *mut RawWords,
) {
    // SAFETY: the caller guarantees the handle.
    let display = unsafe { &*display };
    // SAFETY: the caller guarantees the run's buffers.
    let blocks = unsafe { blocks_of(run_words, run_words_len, run_text, run_text_len) };
    let raw = answered(
        blocks.and_then(|blocks| match blocks.as_slice() {
            [block] if block.before == 0 => Ok(display.measure(block)),
            _ => Err(QueryError::BadPosition),
        }),
        |width, writer| writer.word(u64::from(width)),
    );
    // SAFETY: the caller guarantees `out` is writable.
    unsafe { out.write(raw) };
}

/// Publishes the scene the `words_len` bytes of words at `words` and the
/// `strings_len` bytes of text at `strings` spell, in the layout of
/// [`WireScene`], whose views' snapshots are the `count` handles at
/// `snapshots`, by their index: lays it out and keeps its frame. False,
/// with what was published before kept, when they spell no scene.
///
/// # Safety
///
/// `display` is a display handle this library handed out and has not taken
/// back; `words` points to `words_len` readable bytes and `strings` to
/// `strings_len`; and `snapshots` to `count` snapshot handles this library
/// handed out and has not taken back (any pointer when `count` is 0).
#[unsafe(no_mangle)]
pub unsafe extern "C" fn editor_ffi_display_publish(
    display: *const Display,
    words: *const u8,
    words_len: usize,
    strings: *const u8,
    strings_len: usize,
    snapshots: *const *const Snapshot,
    count: usize,
) -> bool {
    // SAFETY: the caller guarantees every pointer, length and handle.
    unsafe {
        let words = crate::words::borrow(words, words_len);
        let strings = text::borrow(strings, strings_len);
        let handles: Vec<&Snapshot> = if count == 0 {
            Vec::new()
        } else {
            std::slice::from_raw_parts(snapshots, count)
                .iter()
                .map(|&handle| &*handle)
                .collect()
        };
        (*display).publish(words, &strings, &handles)
    }
}

/// Fills `out` with the latest frame as text ([`Frame::describe`]).
///
/// # Safety
///
/// `display` is a display handle this library handed out and has not taken
/// back, and `out` points to a writable [`RawText`].
#[unsafe(no_mangle)]
pub unsafe extern "C" fn editor_ffi_display_frame_text(display: *const Display, out: *mut RawText) {
    // SAFETY: the caller guarantees the handle.
    let described = unsafe { &*display }.latest().describe();
    let (text, text_len) = text::lend(described);
    // SAFETY: the caller guarantees `out` is writable.
    unsafe { out.write(RawText { text, text_len }) };
}

/// Fills `out` with the rows of its text the view with the id `view` shows
/// in the latest frame, its block and gutter mark rows left out
/// ([`FrameRow::is_text`](editor_layout::frame::FrameRow::is_text)): their
/// count, then a start and a stop for each; or with the status 1 when the
/// frame has no such view.
///
/// # Safety
///
/// As [`editor_ffi_display_frame_text`], with `out` a writable
/// [`RawWords`].
#[unsafe(no_mangle)]
pub unsafe extern "C" fn editor_ffi_display_frame_rows(
    display: *const Display,
    view: u64,
    out: *mut RawWords,
) {
    // SAFETY: the caller guarantees the handle.
    let frame = unsafe { &*display }.latest();
    let raw = match frame.views.iter().find(|shown| shown.id.0 == view) {
        Some(shown) => {
            let rows: Vec<_> = shown.rows.iter().filter(|row| row.is_text()).collect();
            let mut writer = Writer::with_capacity(1 + 2 * rows.len());
            writer.size(rows.len());
            for row in rows {
                writer.size(row.bytes.start);
                writer.size(row.bytes.end);
            }
            RawWords::with_status(DisplayStatus::Done as u64, writer.finish())
        }
        None => RawWords::with_status(1, Vec::new()),
    };
    // SAFETY: the caller guarantees `out` is writable.
    unsafe { out.write(raw) };
}

/// Fills `words` and `strings` with the last scene published as it crossed
/// ([`WireScene::encode`]), with the status 0; or, before any, `words`
/// with the status 1 and both empty.
///
/// # Safety
///
/// As [`editor_ffi_display_frame_text`], with `words` a writable
/// [`RawWords`] and `strings` a writable [`RawText`].
#[unsafe(no_mangle)]
pub unsafe extern "C" fn editor_ffi_display_scene(
    display: *const Display,
    words: *mut RawWords,
    strings: *mut RawText,
) {
    // SAFETY: the caller guarantees the handle.
    let scene = unsafe { &*display }.scene();
    let (status, encoded, text) = match scene {
        Some(scene) => {
            let (encoded, text) = scene.encode();
            (0, encoded, text)
        }
        None => (1, Vec::new(), String::new()),
    };
    let (text, text_len) = text::lend(text);
    // SAFETY: the caller guarantees both are writable.
    unsafe {
        words.write(RawWords::with_status(status, encoded));
        strings.write(RawText { text, text_len });
    }
}

/// Frees `display`.
///
/// # Safety
///
/// `display` is a display handle this library handed out and has not taken
/// back, and it is not used again.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn editor_ffi_display_free(display: *mut Display) {
    // SAFETY: the caller guarantees `display` is a box
    // `editor_ffi_display_new_cells` gave up, taken back this once.
    drop(unsafe { Box::from_raw(display) });
    LIVE.fetch_sub(1, Ordering::Relaxed);
}

/// How many display handles this library has handed out that have not been
/// freed.
#[unsafe(no_mangle)]
pub extern "C" fn editor_ffi_display_live() -> u64 {
    LIVE.load(Ordering::Relaxed)
}

#[cfg(test)]
mod tests {
    use std::sync::Arc;

    use editor_platform::{Canvas, Resize};
    use editor_render::clock::FakeClock;
    use editor_render::fake::{RecordingRenderer, Request};
    use editor_render::port::Target;
    use editor_render::render_loop::{RecordingPark, RenderHandle, RenderLoop, Step};

    use editor_layout::face::{Color, Face, Underline, UnderlineStyle};
    use editor_layout::frame::Frame;

    use super::{Display, WireFace, WireScene, WireView, text_ref};
    use crate::document::Document;
    use crate::render::{Follows, Presenter, leave_word};
    use crate::snapshot::Snapshot;

    /// A loop stepped by hand over the recording renderer, and its handle.
    fn stepped() -> (RenderLoop<RecordingRenderer>, RenderHandle) {
        RenderLoop::new(
            RecordingRenderer::new(),
            Arc::new(FakeClock::new()),
            Arc::new(RecordingPark::new()),
            Target {
                width: 80,
                height: 32,
                scale: 1.0,
            },
        )
    }

    /// Publishes to `display` a scene of one view, 80 by 32, of `snapshot`.
    fn publish_one(display: &Display, snapshot: &Snapshot) {
        let wire = WireScene {
            size: [80, 32],
            views: vec![WireView {
                id: 1,
                rect: [0, 0, 80, 32],
                snapshot: Some(0),
                ..WireView::default()
            }],
            ..WireScene::default()
        };
        let (words, strings) = wire.encode();
        assert!(display.publish(&words, &strings, &[snapshot]));
    }

    #[test]
    fn a_bound_display_presents_each_frame_it_publishes_with_the_stamp_it_answers() {
        let (mut render, handle) = stepped();
        let presenter = Presenter::new();
        presenter.start(handle.clone(), Follows::Window);
        let display = Display::cells(8, 16);
        display.present_to(Arc::clone(&presenter));
        let snapshot = Snapshot::of(&Document::new("ab\ncd"));
        presenter.answering().note(42);
        publish_one(&display, &snapshot);
        assert_eq!(handle.counters().frames_submitted, 1);
        assert_eq!(presenter.answering().take(), None);
        let Step::Drew(entry) = render.step() else {
            panic!("the frame is drawn");
        };
        assert_eq!(entry.input_ns, 42);
        // The frame drawn is the display's latest.
        let requests = render.renderer().requests();
        assert!(Arc::ptr_eq(&requests[0].frame, &display.latest()));
    }

    /// A scene of one view of `snapshot`, `width` by `height`, as Lean
    /// publishes after the window says its size.
    fn publish_sized(display: &Display, snapshot: &Snapshot, width: u64, height: u64) {
        let wire = WireScene {
            size: [width, height],
            views: vec![WireView {
                id: 1,
                rect: [0, 0, width, height],
                snapshot: Some(0),
                ..WireView::default()
            }],
            ..WireScene::default()
        };
        let (words, strings) = wire.encode();
        assert!(display.publish(&words, &strings, &[snapshot]));
    }

    /// Tells a display bound to a presenter, over a loop stepped by hand,
    /// each of `sizes` as the window session does (the presenter's scale,
    /// then the loop's word), publishing a scene of each size after it as
    /// Lean does after every event; then steps the loop, a refresh apart,
    /// until it is at rest. The requests the renderer was given, and the
    /// frame a second display, not bound, lays the last scene out to at
    /// the last scale.
    fn resized_through(sizes: &[(u64, u64, f64)]) -> (Vec<Request>, Arc<Frame>) {
        let clock = FakeClock::new();
        let (mut render, handle) = RenderLoop::new(
            RecordingRenderer::new(),
            Arc::new(clock.clone()),
            Arc::new(RecordingPark::new()),
            Target {
                width: 80,
                height: 32,
                scale: 1.0,
            },
        );
        let presenter = Presenter::new();
        presenter.start(handle.clone(), Follows::Window);
        let display = Display::cells(8, 16);
        display.present_to(Arc::clone(&presenter));
        let snapshot = Snapshot::of(&Document::new("ab\ncd"));
        for &(width, height, scale) in sizes {
            let size = Resize {
                width,
                height,
                scale,
                fullscreen: false,
                corner_clearance: 0,
                top_inset: 0,
            };
            presenter.set_scale(scale as f32);
            leave_word(&handle, &Canvas::Resized(size));
            publish_sized(&display, &snapshot, width, height);
            render.step();
            clock.advance(1_000_000);
        }
        let mut rested = false;
        for _ in 0..1000 {
            render.step();
            if handle.resting() {
                rested = true;
                break;
            }
            clock.advance(100_000_000);
        }
        assert!(rested, "the loop never came to rest: a hang");
        let &(width, height, scale) = sizes.last().expect("a size");
        let apart = Display::cells(8, 16);
        apart.set_scale(scale as f32);
        publish_sized(&apart, &snapshot, width, height);
        (render.renderer().requests().to_vec(), apart.latest())
    }

    /// Hypothesis 1 of text-rendering's phase 3, at the presenter: that a
    /// burst of resizes ends with a frame laid out at another size or
    /// scale drawn last.
    #[test]
    fn a_bound_display_draws_its_last_frame_at_the_size_and_scale_the_window_last_said() {
        let (requests, apart) =
            resized_through(&[(400, 300, 1.0), (800, 600, 2.0), (802, 600, 2.0)]);
        let last = requests.last().expect("a draw");
        assert_eq!(
            last.target,
            Target {
                width: 802,
                height: 600,
                scale: 2.0
            }
        );
        assert_eq!(*last.frame, *apart);
    }

    /// The window's own sequence for a change of scale: the size last
    /// known at the new scale, then the new size the platform reports
    /// (`editor-platform-winit`'s `translate`).
    #[test]
    fn a_change_of_scale_ends_with_the_frame_laid_out_at_the_new_scale_on_the_new_size() {
        let (requests, apart) =
            resized_through(&[(400, 300, 1.0), (400, 300, 2.0), (800, 600, 2.0)]);
        let last = requests.last().expect("a draw");
        assert_eq!(
            last.target,
            Target {
                width: 800,
                height: 600,
                scale: 2.0
            }
        );
        assert_eq!(*last.frame, *apart);
        // A frame laid out at scale 1 would not be it.
        let at_one = Display::cells(8, 16);
        publish_sized(&at_one, &Snapshot::of(&Document::new("ab\ncd")), 800, 600);
        assert_ne!(*last.frame, *at_one.latest());
    }

    #[test]
    fn a_display_that_was_never_bound_presents_nothing() {
        let (_render, handle) = stepped();
        let presenter = Presenter::new();
        presenter.start(handle.clone(), Follows::Window);
        let display = Display::cells(8, 16);
        presenter.answering().note(42);
        publish_one(&display, &Snapshot::of(&Document::new("ab")));
        assert_eq!(handle.counters().frames_submitted, 0);
        // The stamp is still the next bound frame's to answer.
        assert_eq!(presenter.answering().take(), Some(42));
    }

    #[test]
    fn a_bound_display_with_no_target_lays_its_frame_out_and_spends_the_stamp() {
        let presenter = Presenter::new();
        let display = Display::cells(8, 16);
        display.present_to(Arc::clone(&presenter));
        presenter.answering().note(42);
        publish_one(&display, &Snapshot::of(&Document::new("ab\ncd")));
        assert_eq!(display.latest().views[0].rows.len(), 2);
        assert_eq!(presenter.answering().take(), None);
    }

    #[test]
    fn a_bound_display_lays_out_at_the_presenters_scale() {
        let presenter = Presenter::new();
        let display = Display::cells(8, 16);
        display.present_to(Arc::clone(&presenter));
        assert_eq!(display.heights().text, 16);
        presenter.set_scale(2.0);
        let heights = display.heights();
        assert_eq!(
            (heights.text, heights.status, heights.message),
            (32, 32, 32)
        );
        // A display that is not bound is at its own scale.
        assert_eq!(Display::cells(8, 16).heights().text, 16);
    }

    #[test]
    fn a_display_over_bytes_that_are_not_a_font_is_refused() {
        let refused = Display::font(b"not a font".to_vec(), "Noto Sans Mono");
        assert!(refused.is_err_and(|reason| !reason.is_empty()));
    }

    #[test]
    fn a_picture_before_any_scene_is_empty() {
        let picture = Display::cells(8, 16).picture();
        assert_eq!((picture.width, picture.height), (0, 0));
        assert!(picture.rgba.is_empty());
    }

    #[test]
    fn a_picture_is_the_scenes_size_in_its_faces() {
        // Cells draw no glyphs, so a view of text is its default face's
        // background everywhere: this pins the wiring, the size and that
        // the faces published are the ones drawn.
        let display = Display::cells(8, 16);
        let snapshot = Snapshot::of(&Document::new("ab\ncd"));
        let paper = Color::rgb(0x12, 0x34, 0x56);
        let wire = WireScene {
            size: [80, 32],
            views: vec![WireView {
                id: 1,
                rect: [0, 0, 80, 32],
                snapshot: Some(0),
                ..WireView::default()
            }],
            faces: Some(vec![WireFace {
                name: "default".to_owned(),
                face: Face {
                    background: Some(paper),
                    ..Face::default()
                },
            }]),
            ..WireScene::default()
        };
        let (words, strings) = wire.encode();
        assert!(display.publish(&words, &strings, &[&snapshot]));
        let picture = display.picture();
        assert_eq!((picture.width, picture.height), (80, 32));
        assert_eq!(picture.rgba.len(), 80 * 32 * 4);
        assert!(
            picture
                .rgba
                .as_chunks::<4>()
                .0
                .iter()
                .all(|pixel| *pixel == [0x12, 0x34, 0x56, 0xff])
        );
    }

    /// How many pixels of the column 4 pixels in of `display`'s picture
    /// are ink, once it has published a scene, 80 by 64, of one view of
    /// "ab" in a face of paper and ink, underlined: the underline's
    /// thickness, which the renderer draws at the scale it is given.
    fn underline_thickness(display: &Display) -> usize {
        let (paper, ink) = (Color::rgb(0xff, 0xff, 0xff), Color::rgb(0, 0, 0));
        let snapshot = Snapshot::of(&Document::new("ab"));
        let wire = WireScene {
            size: [80, 64],
            views: vec![WireView {
                id: 1,
                rect: [0, 0, 80, 64],
                snapshot: Some(0),
                ..WireView::default()
            }],
            faces: Some(vec![WireFace {
                name: "default".to_owned(),
                face: Face {
                    foreground: Some(ink),
                    background: Some(paper),
                    underline: Some(Underline {
                        style: UnderlineStyle::Single,
                        color: None,
                    }),
                    ..Face::default()
                },
            }]),
            ..WireScene::default()
        };
        let (words, strings) = wire.encode();
        assert!(display.publish(&words, &strings, &[&snapshot]));
        let picture = display.picture();
        assert_eq!((picture.width, picture.height), (80, 64));
        (0..picture.height)
            .filter(|&y| picture.pixel(4, y) == Some([0, 0, 0, 0xff]))
            .count()
    }

    #[test]
    fn a_picture_of_a_display_not_bound_is_drawn_at_the_scale_it_was_told() {
        assert_eq!(underline_thickness(&Display::cells(8, 16)), 1);
        let display = Display::cells(8, 16);
        display.set_scale(2.0);
        assert_eq!(underline_thickness(&display), 2);
    }

    #[test]
    fn a_picture_of_a_bound_display_is_drawn_at_its_presenters_scale() {
        // The presenter's scale wins over the one the display was told.
        let presenter = Presenter::new();
        presenter.set_scale(2.0);
        let display = Display::cells(8, 16);
        display.set_scale(3.0);
        display.present_to(Arc::clone(&presenter));
        assert_eq!(underline_thickness(&display), 2);
    }

    #[test]
    fn a_documents_snapshot_is_a_text_whose_changes_are_its_documents() {
        let document = Document::new("ab");
        let snapshot = Snapshot::of(&document);
        let text = text_ref(&snapshot);
        assert_eq!(text.key.0, document.key());
        assert!(document.replace(1, 1, "x"));
        let patch = text.changes.since(snapshot.text().revision()).unwrap();
        assert_eq!((patch.edits[0].new.start, patch.edits[0].new.end), (1, 2));
        drop(document);
        assert!(text.changes.since(snapshot.text().revision()).is_none());
    }

    #[test]
    fn a_snapshot_no_document_holds_has_no_changes() {
        let snapshot = Snapshot::loaded(Document::new("ab").snapshot());
        let text = text_ref(&snapshot);
        assert_eq!(text.key.0, snapshot.key());
        assert!(text.changes.since(snapshot.text().revision()).is_none());
    }
}
