//! A published scene as it crosses: words, one string, and a list of
//! snapshot handles; and the scene they spell before anything in it is
//! resolved ([`WireScene`]).
//!
//! The words, in order (a presence is 0 or 1, and an absent value is
//! written as 0):
//!
//! | Part | Words |
//! |---|---|
//! | The scene | its width and height; the focus's presence and view id; the echo's length; the echo's padding in whole points; the pending prefix's length; the preedit's presence and length; the title's length; the menu bar's presence (0 or 1), and when present its layout (`crate::menu`: the count of menus, each menu's title's length, role and items); the count of views; each view |
//! | A view | its id; its rectangle's x, y, width and height; its snapshot's presence and index in the list of handles; its scroll marker's presence and number; the count of its selection markers and each one's number; its cursor's shape (0 block, 1 bar, 2 underline, 3 hollow) and its face's length; the count of its decorations and each one's start, stop and face's length; the count of its status fields and each one's text's length, face's length, side (0 left, 1 right) and padding in whole points; its status face's presence and length; its padding across, down and top and its gutter's width, in whole points; its tab width, in columns, never 0; the count of its blocks and each block; the count of its gutter marks and each mark; the count of its align-to stops and each one's offset of the view's snapshot and x in whole points; the count of its folds and each fold; the count of its wrap indents and each indent |
//! | A block | the offset of the view's snapshot it is drawn before; its text's length; the count of its decorations and each one's start, stop and face's length, the offsets bytes of its text |
//! | A fold | the start and the stop of its range, offsets of the view's snapshot; its placeholder's text's length; the count of its decorations and each one's start, stop and face's length, the offsets bytes of its text, as a block's |
//! | A gutter mark | the start and the stop of its range, offsets of the view's snapshot; its text's length; its face's length |
//! | A wrap indent | the start and the stop of its range, offsets of the view's snapshot; its first-line indent in whole points; its continuation's kind (0 points, 1 a lead) and its value, whole points or a count of bytes |
//! | The dividers, after the last view | their count; each one's rectangle's x, y, width and height and its face's length |
//! | The faces, after the last view | their presence (0: as last published); when present, the count of definitions and each definition |
//! | A definition | its name's length; then, for each attribute in this order, a presence and its value, an absent value written as 0: the family's length; the size in 64ths of a point; the weight (1 to 1000); the slant (0 upright, 1 italic, 2 oblique); the foreground as `0xRRGGBBAA`; the background; the underline's style (0 none, 1 single, 2 double, 3 curly, 4 dotted, 5 dashed) followed by its colour's presence and colour; strike-through (0 or 1); the line height's kind (0 a multiple of the font's own in 64ths, 1 a length in 64ths of a point) followed by its value; the vertical padding in 64ths of a point |
//!
//! A view is at least 26 words, a block 3, a gutter mark 4, a stop 2, a
//! fold 4, a wrap indent 5, a divider 5, and a definition 24.
//!
//! A point is a logical one: a physical pixel at scale 1. A face's three
//! lengths, a status field's padding, a view's padding, an align-to
//! stop's x, a wrap indent's points and the echo's padding cross as Lean
//! states them, in points, and no scale crosses with them:
//! layout multiplies them by the scale it has (`editor_layout::face`,
//! "Units"; `editor_layout::frame`, "The padding"). Every other length of
//! a scene, its size and each view's rectangle, is in physical pixels.
//!
//! The string is every text of the scene one after another, in the order
//! the words give their lengths: the echo, the pending prefix, the preedit
//! if present, the title, the menu bar's texts if present (each menu's
//! title, then its items' titles and command names, in order), then for
//! each view its cursor's face, its decorations' faces, its status
//! fields' texts and faces and its status face if present, then each of
//! its blocks' text followed by that block's decorations' faces, then each
//! of its marks' text followed by its face, then each of its folds' text
//! followed by that fold's decorations' faces, then each divider's face, then for each definition its
//! name and its family when present. A length that does not end on a
//! character boundary, and text left over, are refusals.
//!
//! **The faces cross with the scene, and only when they changed.** Lean's
//! scene names faces and never says what one looks like, so the binding
//! sends the definitions in the same words and string: a scene and its
//! faces reach layout in one call, under one lock, and no frame is built
//! between the two. Absent faces are "as last published" (layout keeps
//! the ones it has, `editor_layout::scene::Scene::faces`), so a publish
//! costs the definitions only when the binding has new ones; present with
//! a count of 0 is "no definitions", which undefines every face.
//!
//! **A view's blocks also cross by themselves** ([`decode_blocks`],
//! [`encode_blocks`]): the words and the string that follow a view's
//! padding in a scene, the count of its blocks and each block, with
//! nothing before or after. The rows and the spot queries are asked with
//! them, so a question counts the blocks the frame will draw
//! (`super::editor_ffi_display_rows`).
//!
//! **A view's folds also cross by themselves** ([`decode_folds`],
//! [`encode_folds`]): the words and the string that follow a view's
//! stops in a scene, the count of its folds and each fold, with nothing
//! before or after. Every query is asked with them, since a fold changes
//! which rows there are (`super::editor_ffi_display_rows`,
//! `super::editor_ffi_display_move`, `super::editor_ffi_display_spot`).
//!
//! **The definitions also cross by themselves**, ahead of the scene that
//! will carry them ([`decode_definitions`], [`encode_definitions`]): the
//! words and the string that follow the faces' presence in a scene, the
//! count of definitions and each definition, with nothing before or
//! after. The binding sends them so when it asks the heights its next
//! scene is sized by, so that they are the heights of that scene's frame
//! (`super::editor_ffi_display_define`).
//!
//! Refused, with what was published before kept: a presence that is
//! neither 0 nor 1; a slant, an underline style, a line height's kind or a
//! status field's side that is none of those listed; a weight outside 1 to
//! 1000; a strike-through that is neither 0 nor 1; and a colour, a size, a
//! line height, a vertical padding, a status field's padding, a view's
//! padding or gutter, an align-to stop's x, a wrap indent's first-line or
//! points continuation indent, or the echo's padding no `u32` holds, which
//! is refused, not cut down; and a wrap indent's continuation kind that is
//! neither 0 nor 1. The words of an
//! absent attribute are not looked at. What the attributes mean and how
//! definitions merge are layout's rules (`editor_layout::face`); this
//! module only carries them.
//!
//! A size or a line height of 0 is a length like any other and crosses as
//! it is. Lines of no height are layout's to bound, whatever made them so
//! (`editor_layout::query`, "The rows that fit"); refusing 0 here would
//! bound nothing, since a size of a 64th of a point is as flat.
//!
//! A marker's number is its document's number for it: the display resolves
//! it against the document of the view's snapshot
//! ([`crate::snapshot::Snapshot::marker`]). [`WireScene`] keeps the scene
//! as it crossed, so it is written back as the same words and string
//! ([`WireScene::encode`]), which is the round trip Lean checks.

use editor_layout::face::{Color, Face, FaceDef, Underline, UnderlineStyle};
use editor_layout::scene::{
    AlignStop, Block, Continuation, Cursor, CursorShape, Decoration, Divider, Fold, GutterMark,
    Padding, Rect, Scene, Side, Size, StatusField, View, ViewId, WrapIndent,
};
use editor_layout::shaper::{Length, LineHeight, Slant, Weight};
use editor_layout::tabs::TabWidth;
use editor_platform::Menu;
use editor_text::Marker;

use super::text_ref;
use crate::snapshot::Snapshot;
use crate::words::{Reader, Writer};

/// A view as it crossed: the numbers and texts Lean sent.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct WireView {
    /// Its id.
    pub id: u64,
    /// Its rectangle: x, y, width and height.
    pub rect: [u64; 4],
    /// The index of its snapshot in the list of handles, if it has one.
    pub snapshot: Option<u64>,
    /// Its scroll marker's number, if it has one.
    pub scroll: Option<u64>,
    /// Its selection markers' numbers.
    pub selections: Vec<u64>,
    /// Its cursor's shape, as its tag.
    pub cursor_shape: u64,
    /// Its cursor's face.
    pub cursor_face: String,
    /// Its decorations: start, stop and face.
    pub decorations: Vec<(u64, u64, String)>,
    /// Its status fields.
    pub status: Vec<WireField>,
    /// The face of its status row, if it has one.
    pub status_face: Option<String>,
    /// Its padding across, down and top and its gutter's width, in whole
    /// points.
    pub padding: Padding,
    /// The columns a tab of its text reaches to.
    pub tab_width: TabWidth,
    /// Its blocks.
    pub blocks: Vec<WireBlock>,
    /// Its gutter marks.
    pub marks: Vec<WireMark>,
    /// Its align-to stops: each an offset of its snapshot and an x in
    /// whole points.
    pub stops: Vec<(u64, u32)>,
    /// Its folds.
    pub folds: Vec<WireFold>,
    /// Its wrap indents.
    pub indents: Vec<WireIndent>,
}

/// A wrap indent of a view as it crossed: its range's start and stop, its
/// first-line indent in whole points, and its continuation.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct WireIndent {
    /// Where its range starts in the view's snapshot.
    pub start: u64,
    /// Where it stops.
    pub stop: u64,
    /// Its first-line indent, in whole points.
    pub first: u32,
    /// Its continuation.
    pub rest: WireContinuation,
}

/// A wrap indent's continuation as it crossed.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum WireContinuation {
    /// Whole points from the start of the text row: kind 0.
    Points(u32),
    /// Where the row's first this many bytes end: kind 1.
    Lead(u64),
}

impl Default for WireContinuation {
    /// At the row's start.
    fn default() -> Self {
        Self::Points(0)
    }
}

/// A fold of a view as it crossed: its range's start and stop, its
/// placeholder's text, and that text's decorations, each a start, a stop
/// and a face.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct WireFold {
    /// Where its range starts in the view's snapshot.
    pub start: u64,
    /// Where it stops.
    pub stop: u64,
    /// What its placeholder says.
    pub text: String,
    /// Its placeholder's decorations: start, stop and face, the offsets
    /// bytes of `text`.
    pub decorations: Vec<(u64, u64, String)>,
}

/// A gutter mark of a view as it crossed: its range's start and stop, its
/// text and its face.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct WireMark {
    /// Where its range starts in the view's snapshot.
    pub start: u64,
    /// Where it stops.
    pub stop: u64,
    /// What it says.
    pub text: String,
    /// Its face.
    pub face: String,
}

/// A block of a view as it crossed: the offset it is drawn before, its
/// text, and its decorations, each a start, a stop and a face.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct WireBlock {
    /// The offset of the view's snapshot it is drawn before.
    pub before: u64,
    /// What it says.
    pub text: String,
    /// Its decorations: start, stop and face, the offsets bytes of `text`.
    pub decorations: Vec<(u64, u64, String)>,
}

/// A divider as it crossed: its rectangle and its face.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct WireDivider {
    /// Its rectangle: x, y, width and height.
    pub rect: [u64; 4],
    /// The name of its face.
    pub face: String,
}

/// A status field as it crossed: its text and its face, its side, and its
/// padding in points.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct WireField {
    /// What it says.
    pub text: String,
    /// The name of its face.
    pub face: String,
    /// Its side of the row.
    pub side: Side,
    /// Its padding, in whole points.
    pub padding: u32,
}

/// A definition of a face as it crossed: the name, and what it sets, in
/// layout's terms. Every value was checked as it was read, so it is one
/// layout takes as it is.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct WireFace {
    /// The face's name.
    pub name: String,
    /// What it sets.
    pub face: Face,
}

/// A scene as it crossed, before its handles and markers are resolved.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct WireScene {
    /// The frame's width and height.
    pub size: [u64; 2],
    /// The focused view's id, if one has the focus.
    pub focused: Option<u64>,
    /// The echo area's text.
    pub echo: String,
    /// The echo's padding from the frame's left and right edges, in whole
    /// points.
    pub echo_padding: u32,
    /// The pending key prefix.
    pub pending: String,
    /// The preedit text, if any.
    pub preedit: Option<String>,
    /// The window's title. Layout draws no title: [`WireScene::resolve`]
    /// leaves it out, and the display hands it to its presenter.
    pub title: String,
    /// The menu bar, if the scene names one; `None` for a scene no command
    /// loop made. Layout draws none: the display hands it to its presenter,
    /// as the title.
    pub menu: Option<Menu>,
    /// The views, in drawing order.
    pub views: Vec<WireView>,
    /// The dividers between the tiled views.
    pub dividers: Vec<WireDivider>,
    /// The definitions of the faces, in the order they were made; `None`
    /// when the scene carried none, which is "as last published".
    pub faces: Option<Vec<WireFace>>,
}

/// The cursor shape `tag` stands for.
fn shape(tag: u64) -> Option<CursorShape> {
    match tag {
        0 => Some(CursorShape::Block),
        1 => Some(CursorShape::Bar),
        2 => Some(CursorShape::Underline),
        3 => Some(CursorShape::Hollow),
        _ => None,
    }
}

/// Texts being read, by length, from the string a scene crossed with.
struct Texts<'a> {
    /// The string not yet read.
    rest: &'a str,
}

impl Texts<'_> {
    /// The next `len` bytes, as text. `None` when there are fewer, or they
    /// do not end on a character boundary.
    fn take(&mut self, len: usize) -> Option<String> {
        if !self.rest.is_char_boundary(len) {
            return None;
        }
        let (text, rest) = self.rest.split_at(len);
        self.rest = rest;
        Some(text.to_owned())
    }
}

/// An optional value: its presence word, then its value word. `None` when
/// the words run out or the presence is neither 0 nor 1.
fn optional(words: &mut Reader<'_>) -> Option<Option<u64>> {
    match (words.word()?, words.word()?) {
        (0, _) => Some(None),
        (1, value) => Some(Some(value)),
        _ => None,
    }
}

/// Writes `value` as its presence word and its value word.
fn write_optional(words: &mut Writer, value: Option<u64>) {
    words.word(u64::from(value.is_some()));
    words.word(value.unwrap_or(0));
}

/// How many words a definition of a face is.
const FACE_WORDS: usize = 24;

/// The tag of each side of a status row; as [`SLANTS`].
const SIDES: [(u64, Side); 2] = [(0, Side::Left), (1, Side::Right)];

/// A presence word: whether what follows is there. `None` when the words
/// run out or it is neither 0 nor 1.
fn presence(words: &mut Reader<'_>) -> Option<bool> {
    match words.word()? {
        0 => Some(false),
        1 => Some(true),
        _ => None,
    }
}

/// A scene's words and string as the menu's layout is read from them
/// ([`crate::menu`]): a text is its length, read from the string.
struct Reading<'r, 'a> {
    /// The words.
    words: &'r mut Reader<'a>,
    /// The string.
    texts: &'r mut Texts<'a>,
}

impl crate::menu::Source for Reading<'_, '_> {
    fn word(&mut self) -> Option<u64> {
        self.words.word()
    }

    fn text(&mut self) -> Option<String> {
        self.texts.take(self.words.size()?)
    }

    fn count(&mut self, each: usize) -> Option<usize> {
        self.words.count(each)
    }
}

/// A scene's words and string as the menu's layout is written to them: a
/// text is its length, with the text added to the string.
struct Writing<'w> {
    /// The words.
    words: &'w mut Writer,
    /// The string.
    strings: &'w mut String,
}

impl crate::menu::Sink for Writing<'_> {
    fn word(&mut self, word: u64) {
        self.words.word(word);
    }

    fn text(&mut self, text: &str) {
        self.words.size(text.len());
        self.strings.push_str(text);
    }
}

/// The `u32` of a colour, a size or a line height. `None` when no `u32`
/// holds `word`: it is refused, never cut down to another value.
fn narrow(word: u64) -> Option<u32> {
    u32::try_from(word).ok()
}

/// An optional colour, a size or a line height's value: `optional`, with
/// a present value narrowed.
fn optional_u32(words: &mut Reader<'_>) -> Option<Option<u32>> {
    match optional(words)? {
        Some(word) => Some(Some(narrow(word)?)),
        None => Some(None),
    }
}

/// The tag of each slant. The wire must give every slant a tag, so this
/// names each one: a slant layout adds needs a tag here, a row in the
/// module's table and a constructor in Lean.
const SLANTS: [(u64, Slant); 3] = [(0, Slant::Upright), (1, Slant::Italic), (2, Slant::Oblique)];

/// The tag of each underline style; as [`SLANTS`].
const UNDERLINES: [(u64, UnderlineStyle); 6] = [
    (0, UnderlineStyle::None),
    (1, UnderlineStyle::Single),
    (2, UnderlineStyle::Double),
    (3, UnderlineStyle::Curly),
    (4, UnderlineStyle::Dotted),
    (5, UnderlineStyle::Dashed),
];

/// The value `tag` stands for in `tags`, if it stands for one.
fn tagged<T: Copy>(tags: &[(u64, T)], tag: u64) -> Option<T> {
    tags.iter()
        .find(|(known, _)| *known == tag)
        .map(|(_, value)| *value)
}

/// The tag of `value` in `tags`: 0 for a value the table does not hold,
/// which no value of today is.
fn tag_of<T: Copy + PartialEq>(tags: &[(u64, T)], value: T) -> u64 {
    tags.iter()
        .find(|(_, known)| *known == value)
        .map_or(0, |(tag, _)| *tag)
}

/// Reads one definition of a face: its 24 words, and its name and its
/// family from `texts`. The words of an attribute that is absent are read
/// and not looked at.
fn face(words: &mut Reader<'_>, texts: &mut Texts<'_>) -> Option<WireFace> {
    let name = texts.take(words.size()?)?;
    let family = match optional(words)? {
        Some(len) => Some(texts.take(crate::words::size(len))?),
        None => None,
    };
    let size = optional_u32(words)?.map(Length);
    let weight = match optional(words)? {
        Some(weight @ 1..=1000) => Some(Weight(u16::try_from(weight).ok()?)),
        Some(_) => return None,
        None => None,
    };
    let slant = match optional(words)? {
        Some(tag) => Some(tagged(&SLANTS, tag)?),
        None => None,
    };
    let foreground = optional_u32(words)?.map(Color);
    let background = optional_u32(words)?.map(Color);
    let underline = if presence(words)? {
        Some(Underline {
            style: tagged(&UNDERLINES, words.word()?)?,
            color: optional_u32(words)?.map(Color),
        })
    } else {
        let _unread = (words.word()?, words.word()?, words.word()?);
        None
    };
    let strike_through = match optional(words)? {
        Some(0) => Some(false),
        Some(1) => Some(true),
        Some(_) => return None,
        None => None,
    };
    let line_height = if presence(words)? {
        let (kind, value) = (words.word()?, narrow(words.word()?)?);
        Some(match kind {
            0 => LineHeight::Multiple(value),
            1 => LineHeight::Pixels(Length(value)),
            _ => return None,
        })
    } else {
        let _unread = (words.word()?, words.word()?);
        None
    };
    let vertical_padding = optional_u32(words)?.map(Length);
    Some(WireFace {
        name,
        face: Face {
            family,
            size,
            weight,
            slant,
            foreground,
            background,
            underline,
            strike_through,
            line_height,
            vertical_padding,
        },
    })
}

/// Writes one definition of a face: its 24 words, and its name and its
/// family to `strings`.
fn write_face(words: &mut Writer, strings: &mut String, definition: &WireFace) {
    let face = &definition.face;
    words.size(definition.name.len());
    strings.push_str(&definition.name);
    let family = face.family.as_deref();
    words.word(u64::from(family.is_some()));
    words.size(family.map_or(0, str::len));
    strings.push_str(family.unwrap_or(""));
    write_optional(words, face.size.map(|size| u64::from(size.0)));
    write_optional(words, face.weight.map(|weight| u64::from(weight.0)));
    write_optional(words, face.slant.map(|slant| tag_of(&SLANTS, slant)));
    write_optional(words, face.foreground.map(|color| u64::from(color.0)));
    write_optional(words, face.background.map(|color| u64::from(color.0)));
    words.word(u64::from(face.underline.is_some()));
    let underline = face.underline.unwrap_or_default();
    words.word(tag_of(&UNDERLINES, underline.style));
    write_optional(words, underline.color.map(|color| u64::from(color.0)));
    write_optional(words, face.strike_through.map(u64::from));
    // A line height's kind is its tag: the wire must tell every kind
    // apart, so a kind layout adds needs a tag here and in `face`.
    let (kind, value) = match face.line_height {
        Some(LineHeight::Multiple(multiple)) => (0, multiple),
        Some(LineHeight::Pixels(pixels)) => (1, pixels.0),
        None => (0, 0),
    };
    words.word(u64::from(face.line_height.is_some()));
    words.word(kind);
    words.word(u64::from(value));
    write_optional(
        words,
        face.vertical_padding.map(|padding| u64::from(padding.0)),
    );
}

/// Reads the count of definitions and each definition.
fn definitions(words: &mut Reader<'_>, texts: &mut Texts<'_>) -> Option<Vec<WireFace>> {
    let count = words.count(FACE_WORDS)?;
    (0..count).map(|_| face(words, texts)).collect()
}

/// Writes the count of `definitions` and each definition.
fn write_definitions(words: &mut Writer, strings: &mut String, definitions: &[WireFace]) {
    words.size(definitions.len());
    for definition in definitions {
        write_face(words, strings, definition);
    }
}

/// The definitions `words` and `strings` spell when they cross by
/// themselves, to be defined with no scene
/// ([`editor_ffi_display_define`](super::editor_ffi_display_define)): the
/// count of definitions and each definition, the words and the string
/// that follow the faces' presence in a scene, and nothing left over.
/// `None` when they spell none.
pub fn decode_definitions(words: &[u8], strings: &str) -> Option<Vec<WireFace>> {
    let mut words = Reader::new(words)?;
    let mut texts = Texts { rest: strings };
    let faces = definitions(&mut words, &mut texts)?;
    words.finish()?;
    texts.rest.is_empty().then_some(faces)
}

/// The words and the string that spell `definitions` by themselves
/// ([`decode_definitions`]).
pub fn encode_definitions(definitions: &[WireFace]) -> (Vec<u8>, String) {
    let mut words = Writer::with_capacity(1 + FACE_WORDS * definitions.len());
    let mut strings = String::new();
    write_definitions(&mut words, &mut strings, definitions);
    (words.finish(), strings)
}

/// The definitions as layout takes them.
pub fn face_defs(definitions: &[WireFace]) -> Vec<FaceDef> {
    definitions
        .iter()
        .map(|definition| FaceDef {
            name: definition.name.clone(),
            face: definition.face.clone(),
        })
        .collect()
}

/// Reads one view.
fn view(words: &mut Reader<'_>, texts: &mut Texts<'_>) -> Option<WireView> {
    let id = words.word()?;
    let rect = [words.word()?, words.word()?, words.word()?, words.word()?];
    let snapshot = optional(words)?;
    let scroll = optional(words)?;
    let count = words.count(1)?;
    let selections = (0..count).map(|_| words.word()).collect::<Option<_>>()?;
    let cursor_shape = words.word()?;
    shape(cursor_shape)?;
    let cursor_face = texts.take(words.size()?)?;
    let count = words.count(3)?;
    let mut decorations = Vec::with_capacity(count);
    for _ in 0..count {
        let (start, stop) = (words.word()?, words.word()?);
        decorations.push((start, stop, texts.take(words.size()?)?));
    }
    let count = words.count(4)?;
    let mut status = Vec::with_capacity(count);
    for _ in 0..count {
        let (text, face) = (words.size()?, words.size()?);
        let side = tagged(&SIDES, words.word()?)?;
        let padding = narrow(words.word()?)?;
        status.push(WireField {
            text: texts.take(text)?,
            face: texts.take(face)?,
            side,
            padding,
        });
    }
    let status_face = match optional(words)? {
        Some(len) => Some(texts.take(crate::words::size(len))?),
        None => None,
    };
    let (across, down, top) = (
        narrow(words.word()?)?,
        narrow(words.word()?)?,
        narrow(words.word()?)?,
    );
    let padding = Padding {
        gutter: narrow(words.word()?)?,
        ..Padding::new(across, down, top)
    };
    // A tab width of 0 spells no view.
    let tab_width = TabWidth::new(crate::words::size(words.word()?))?;
    let blocks = read_blocks(words, texts)?;
    // A mark is four words.
    let count = words.count(4)?;
    let mut marks = Vec::with_capacity(count);
    for _ in 0..count {
        let (start, stop) = (words.word()?, words.word()?);
        let (text, face) = (words.size()?, words.size()?);
        marks.push(WireMark {
            start,
            stop,
            text: texts.take(text)?,
            face: texts.take(face)?,
        });
    }
    // A stop is two words.
    let count = words.count(2)?;
    let mut stops = Vec::with_capacity(count);
    for _ in 0..count {
        let offset = words.word()?;
        stops.push((offset, narrow(words.word()?)?));
    }
    let folds = read_folds(words, texts)?;
    // An indent is five words.
    let count = words.count(5)?;
    let mut indents = Vec::with_capacity(count);
    for _ in 0..count {
        let (start, stop) = (words.word()?, words.word()?);
        let first = narrow(words.word()?)?;
        let rest = match words.word()? {
            0 => WireContinuation::Points(narrow(words.word()?)?),
            1 => WireContinuation::Lead(words.word()?),
            _ => return None,
        };
        indents.push(WireIndent {
            start,
            stop,
            first,
            rest,
        });
    }
    Some(WireView {
        id,
        rect,
        snapshot,
        scroll,
        selections,
        cursor_shape,
        cursor_face,
        decorations,
        status,
        status_face,
        padding,
        tab_width,
        blocks,
        marks,
        stops,
        folds,
        indents,
    })
}

/// Reads a text's decorations: their count, then each one's start, stop
/// and face's length, the faces taken from `texts`.
fn read_decorations(
    words: &mut Reader<'_>,
    texts: &mut Texts<'_>,
) -> Option<Vec<(u64, u64, String)>> {
    let count = words.count(3)?;
    let mut decorations = Vec::with_capacity(count);
    for _ in 0..count {
        let (start, stop) = (words.word()?, words.word()?);
        decorations.push((start, stop, texts.take(words.size()?)?));
    }
    Some(decorations)
}

/// Writes a text's decorations: their count, then each one's start, stop
/// and face's length, the faces added to `strings`.
fn write_decorations(words: &mut Writer, strings: &mut String, decorations: &[(u64, u64, String)]) {
    words.size(decorations.len());
    for (start, stop, face) in decorations {
        words.word(*start);
        words.word(*stop);
        words.size(face.len());
        strings.push_str(face);
    }
}

/// Reads a view's folds: their count, then each fold.
fn read_folds(words: &mut Reader<'_>, texts: &mut Texts<'_>) -> Option<Vec<WireFold>> {
    // A fold is at least four words.
    let count = words.count(4)?;
    let mut folds = Vec::with_capacity(count);
    for _ in 0..count {
        let (start, stop) = (words.word()?, words.word()?);
        let text = texts.take(words.size()?)?;
        let decorations = read_decorations(words, texts)?;
        folds.push(WireFold {
            start,
            stop,
            text,
            decorations,
        });
    }
    Some(folds)
}

/// Writes a view's folds: their count, then each fold.
fn write_folds(words: &mut Writer, strings: &mut String, folds: &[WireFold]) {
    words.size(folds.len());
    for fold in folds {
        words.word(fold.start);
        words.word(fold.stop);
        words.size(fold.text.len());
        strings.push_str(&fold.text);
        write_decorations(words, strings, &fold.decorations);
    }
}

/// Decorations as they crossed, as layout takes them.
fn layout_decorations(decorations: &[(u64, u64, String)]) -> Vec<Decoration> {
    decorations
        .iter()
        .map(|(start, stop, face)| Decoration {
            start: crate::words::size(*start),
            stop: crate::words::size(*stop),
            face: face.clone(),
        })
        .collect()
}

/// `folds` as layout takes them.
fn layout_folds(folds: &[WireFold]) -> Vec<Fold> {
    folds
        .iter()
        .map(|fold| Fold {
            start: crate::words::size(fold.start),
            stop: crate::words::size(fold.stop),
            text: fold.text.clone(),
            decorations: layout_decorations(&fold.decorations),
        })
        .collect()
}

/// The folds `words` and `strings` spell, as layout takes them: the words
/// and the string of a view's folds in a scene, which follow its stops,
/// with nothing before or after. `None` when they do not spell any. Every
/// query takes a view's folds spelled this way
/// ([`super::editor_ffi_display_rows`], [`super::editor_ffi_display_move`],
/// [`super::editor_ffi_display_spot`]).
pub fn decode_folds(words: &[u8], strings: &str) -> Option<Vec<Fold>> {
    let mut words = Reader::new(words)?;
    let mut texts = Texts { rest: strings };
    let folds = read_folds(&mut words, &mut texts)?;
    words.finish()?;
    texts.rest.is_empty().then(|| layout_folds(&folds))
}

/// The words and the string that spell `folds` by themselves
/// ([`decode_folds`]).
pub fn encode_folds(folds: &[WireFold]) -> (Vec<u8>, String) {
    let mut words = Writer::with_capacity(1 + 7 * folds.len());
    let mut strings = String::new();
    write_folds(&mut words, &mut strings, folds);
    (words.finish(), strings)
}

/// Reads a view's blocks: their count, then each block.
fn read_blocks(words: &mut Reader<'_>, texts: &mut Texts<'_>) -> Option<Vec<WireBlock>> {
    // A block is at least three words.
    let count = words.count(3)?;
    let mut blocks = Vec::with_capacity(count);
    for _ in 0..count {
        let before = words.word()?;
        let text = texts.take(words.size()?)?;
        let decorations = read_decorations(words, texts)?;
        blocks.push(WireBlock {
            before,
            text,
            decorations,
        });
    }
    Some(blocks)
}

/// Writes a view's blocks: their count, then each block.
fn write_blocks(words: &mut Writer, strings: &mut String, blocks: &[WireBlock]) {
    words.size(blocks.len());
    for block in blocks {
        words.word(block.before);
        words.size(block.text.len());
        strings.push_str(&block.text);
        write_decorations(words, strings, &block.decorations);
    }
}

/// `blocks` as layout takes them.
fn layout_blocks(blocks: &[WireBlock]) -> Vec<Block> {
    blocks
        .iter()
        .map(|block| Block {
            before: crate::words::size(block.before),
            text: block.text.clone(),
            decorations: layout_decorations(&block.decorations),
        })
        .collect()
}

/// The blocks `words` and `strings` spell, as layout takes them: the words
/// and the string of a view's blocks in a scene, which follow its
/// padding, with nothing before or after. `None` when they do not spell
/// any. The rows and the spot queries take a view's blocks spelled this
/// way ([`super::editor_ffi_display_rows`],
/// [`super::editor_ffi_display_spot`]).
pub fn decode_blocks(words: &[u8], strings: &str) -> Option<Vec<Block>> {
    let mut words = Reader::new(words)?;
    let mut texts = Texts { rest: strings };
    let blocks = read_blocks(&mut words, &mut texts)?;
    words.finish()?;
    texts.rest.is_empty().then(|| layout_blocks(&blocks))
}

/// The words and the string that spell `blocks` by themselves
/// ([`decode_blocks`]).
pub fn encode_blocks(blocks: &[WireBlock]) -> (Vec<u8>, String) {
    let mut words = Writer::with_capacity(1 + 6 * blocks.len());
    let mut strings = String::new();
    write_blocks(&mut words, &mut strings, blocks);
    (words.finish(), strings)
}

impl WireScene {
    /// The scene `words` and `strings` spell, in the layout of the module
    /// docs. `None` when they do not spell one.
    pub fn decode(words: &[u8], strings: &str) -> Option<Self> {
        let mut words = Reader::new(words)?;
        let mut texts = Texts { rest: strings };
        let size = [words.word()?, words.word()?];
        let focused = optional(&mut words)?;
        let echo = texts.take(words.size()?)?;
        let echo_padding = narrow(words.word()?)?;
        let pending = texts.take(words.size()?)?;
        let preedit = match optional(&mut words)? {
            Some(len) => Some(texts.take(crate::words::size(len))?),
            None => None,
        };
        let title = texts.take(words.size()?)?;
        let menu = if presence(&mut words)? {
            Some(crate::menu::read(&mut Reading {
                words: &mut words,
                texts: &mut texts,
            })?)
        } else {
            None
        };
        // A view is at least twenty-six words.
        let count = words.count(26)?;
        let views = (0..count)
            .map(|_| view(&mut words, &mut texts))
            .collect::<Option<_>>()?;
        // A divider is five words.
        let count = words.count(5)?;
        let mut dividers = Vec::with_capacity(count);
        for _ in 0..count {
            let rect = [words.word()?, words.word()?, words.word()?, words.word()?];
            let face = texts.take(words.size()?)?;
            dividers.push(WireDivider { rect, face });
        }
        let faces = if presence(&mut words)? {
            Some(definitions(&mut words, &mut texts)?)
        } else {
            None
        };
        words.finish()?;
        texts.rest.is_empty().then_some(Self {
            size,
            focused,
            echo,
            echo_padding,
            pending,
            preedit,
            title,
            menu,
            views,
            dividers,
            faces,
        })
    }

    /// The words and the string that spell this scene.
    pub fn encode(&self) -> (Vec<u8>, String) {
        let mut words = Writer::with_capacity(12 + 26 * self.views.len());
        let mut strings = String::new();
        /// Writes `text`'s length and adds it to the string.
        fn text(words: &mut Writer, strings: &mut String, text: &str) {
            words.size(text.len());
            strings.push_str(text);
        }
        words.word(self.size[0]);
        words.word(self.size[1]);
        write_optional(&mut words, self.focused);
        text(&mut words, &mut strings, &self.echo);
        words.word(u64::from(self.echo_padding));
        text(&mut words, &mut strings, &self.pending);
        words.word(u64::from(self.preedit.is_some()));
        text(
            &mut words,
            &mut strings,
            self.preedit.as_deref().unwrap_or(""),
        );
        text(&mut words, &mut strings, &self.title);
        words.word(u64::from(self.menu.is_some()));
        if let Some(menu) = &self.menu {
            crate::menu::write(
                &mut Writing {
                    words: &mut words,
                    strings: &mut strings,
                },
                menu,
            );
        }
        words.size(self.views.len());
        for view in &self.views {
            words.word(view.id);
            for value in view.rect {
                words.word(value);
            }
            write_optional(&mut words, view.snapshot);
            write_optional(&mut words, view.scroll);
            words.size(view.selections.len());
            for &number in &view.selections {
                words.word(number);
            }
            words.word(view.cursor_shape);
            text(&mut words, &mut strings, &view.cursor_face);
            words.size(view.decorations.len());
            for (start, stop, face) in &view.decorations {
                words.word(*start);
                words.word(*stop);
                text(&mut words, &mut strings, face);
            }
            words.size(view.status.len());
            for field in &view.status {
                words.size(field.text.len());
                words.size(field.face.len());
                words.word(tag_of(&SIDES, field.side));
                words.word(u64::from(field.padding));
                strings.push_str(&field.text);
                strings.push_str(&field.face);
            }
            words.word(u64::from(view.status_face.is_some()));
            text(
                &mut words,
                &mut strings,
                view.status_face.as_deref().unwrap_or(""),
            );
            words.word(u64::from(view.padding.across));
            words.word(u64::from(view.padding.down));
            words.word(u64::from(view.padding.top));
            words.word(u64::from(view.padding.gutter));
            words.size(view.tab_width.get());
            write_blocks(&mut words, &mut strings, &view.blocks);
            words.size(view.marks.len());
            for mark in &view.marks {
                words.word(mark.start);
                words.word(mark.stop);
                words.size(mark.text.len());
                words.size(mark.face.len());
                strings.push_str(&mark.text);
                strings.push_str(&mark.face);
            }
            words.size(view.stops.len());
            for (offset, x) in &view.stops {
                words.word(*offset);
                words.word(u64::from(*x));
            }
            write_folds(&mut words, &mut strings, &view.folds);
            words.size(view.indents.len());
            for indent in &view.indents {
                words.word(indent.start);
                words.word(indent.stop);
                words.word(u64::from(indent.first));
                match indent.rest {
                    WireContinuation::Points(x) => {
                        words.word(0);
                        words.word(u64::from(x));
                    }
                    WireContinuation::Lead(bytes) => {
                        words.word(1);
                        words.word(bytes);
                    }
                }
            }
        }
        words.size(self.dividers.len());
        for divider in &self.dividers {
            for value in divider.rect {
                words.word(value);
            }
            text(&mut words, &mut strings, &divider.face);
        }
        words.word(u64::from(self.faces.is_some()));
        if let Some(faces) = &self.faces {
            write_definitions(&mut words, &mut strings, faces);
        }
        (words.finish(), strings)
    }

    /// The scene layout takes: each view's snapshot the handle at its
    /// index in `snapshots` (none when there is no such handle), its scroll
    /// anchor the offset of the anchor marker its number names in the
    /// snapshot's document as it is now (0 when it names none), and its
    /// selections those of the selection markers its numbers name (each
    /// on its own: one that names none is left out).
    pub fn resolve(&self, snapshots: &[&Snapshot]) -> Scene {
        let views = self
            .views
            .iter()
            .map(|view| {
                let snapshot = view
                    .snapshot
                    .and_then(|index| snapshots.get(usize::try_from(index).ok()?).copied());
                let marker = |number: u64| snapshot.and_then(|snapshot| snapshot.marker(number));
                let scroll = match view.scroll.and_then(marker) {
                    Some(Marker::Anchor(anchor)) => anchor.offset,
                    _ => 0,
                };
                let selections = view
                    .selections
                    .iter()
                    .filter_map(|&number| match marker(number) {
                        Some(Marker::Selection(selection)) => Some(selection),
                        _ => None,
                    })
                    .collect();
                View {
                    id: ViewId(view.id),
                    rect: Rect {
                        x: pixels(view.rect[0]),
                        y: pixels(view.rect[1]),
                        width: pixels(view.rect[2]),
                        height: pixels(view.rect[3]),
                    },
                    text: snapshot.map(text_ref),
                    scroll,
                    selections,
                    cursor: Cursor {
                        shape: shape(view.cursor_shape).unwrap_or_default(),
                        face: view.cursor_face.clone(),
                    },
                    decorations: view
                        .decorations
                        .iter()
                        .map(|(start, stop, face)| Decoration {
                            start: crate::words::size(*start),
                            stop: crate::words::size(*stop),
                            face: face.clone(),
                        })
                        .collect(),
                    status: view
                        .status
                        .iter()
                        .map(|field| StatusField {
                            text: field.text.clone(),
                            face: field.face.clone(),
                            side: field.side,
                            padding: field.padding,
                        })
                        .collect(),
                    status_face: view.status_face.clone(),
                    padding: view.padding,
                    blocks: layout_blocks(&view.blocks),
                    marks: view
                        .marks
                        .iter()
                        .map(|mark| GutterMark {
                            start: crate::words::size(mark.start),
                            stop: crate::words::size(mark.stop),
                            text: mark.text.clone(),
                            face: mark.face.clone(),
                        })
                        .collect(),
                    stops: view
                        .stops
                        .iter()
                        .map(|(offset, x)| AlignStop {
                            offset: crate::words::size(*offset),
                            x: *x,
                        })
                        .collect(),
                    folds: layout_folds(&view.folds),
                    tab_width: view.tab_width,
                    indents: view
                        .indents
                        .iter()
                        .map(|indent| WrapIndent {
                            start: crate::words::size(indent.start),
                            stop: crate::words::size(indent.stop),
                            first: indent.first,
                            rest: match indent.rest {
                                WireContinuation::Points(x) => Continuation::Points(x),
                                WireContinuation::Lead(bytes) => {
                                    Continuation::Lead(crate::words::size(bytes))
                                }
                            },
                        })
                        .collect(),
                }
            })
            .collect();
        Scene {
            size: Size {
                width: pixels(self.size[0]),
                height: pixels(self.size[1]),
            },
            views,
            dividers: self
                .dividers
                .iter()
                .map(|divider| Divider {
                    rect: Rect {
                        x: pixels(divider.rect[0]),
                        y: pixels(divider.rect[1]),
                        width: pixels(divider.rect[2]),
                        height: pixels(divider.rect[3]),
                    },
                    face: divider.face.clone(),
                })
                .collect(),
            focused: self.focused.map(ViewId),
            echo: self.echo.clone(),
            echo_padding: self.echo_padding,
            pending: self.pending.clone(),
            preedit: self.preedit.clone(),
            faces: self.faces.as_deref().map(face_defs),
        }
    }
}

/// The `u32` of a pixel count, the largest for one no `u32` holds.
fn pixels(count: u64) -> u32 {
    u32::try_from(count).unwrap_or(u32::MAX)
}

#[cfg(test)]
mod tests {
    use editor_layout::face::{Color, Face, Underline, UnderlineStyle};
    use editor_layout::scene::{CursorShape, Divider, Padding, Rect, Side, StatusField};
    use editor_layout::shaper::{Length, LineHeight, Slant, Weight};
    use editor_layout::tabs::TabWidth;
    use editor_text::{Anchor, Bias, Marker, Selection, SelectionRange};

    use editor_platform::menu::{Action, Item, KeyEquivalent, Role, Submenu, System};
    use editor_platform::{Menu, Modifiers};

    use super::{
        WireBlock, WireContinuation, WireDivider, WireFace, WireField, WireFold, WireIndent,
        WireMark, WireScene, WireView, decode_blocks, decode_definitions, decode_folds,
        encode_blocks, encode_definitions, encode_folds, pixels,
    };
    use crate::document::Document;
    use crate::snapshot::Snapshot;
    use crate::words::tests::buffer;
    use editor_layout::scene::{
        AlignStop, Block, Continuation, Decoration, Fold, GutterMark, WrapIndent,
    };

    /// A scene with every part present.
    fn full() -> WireScene {
        WireScene {
            size: [96, 112],
            focused: Some(1),
            echo: "fixture".to_owned(),
            echo_padding: 14,
            pending: "g".to_owned(),
            preedit: Some("é".to_owned()),
            title: "notes.txt".to_owned(),
            // The menu's own test is `a_scenes_menu_crosses_…`.
            menu: None,
            views: vec![WireView {
                id: 1,
                rect: [0, 0, 96, 80],
                snapshot: Some(0),
                scroll: Some(0),
                selections: vec![1, 2],
                cursor_shape: 2,
                cursor_face: "cursor.normal".to_owned(),
                decorations: vec![(0, 2, "keyword".to_owned())],
                status: vec![WireField {
                    text: "NORMAL".to_owned(),
                    face: "mode".to_owned(),
                    side: Side::Right,
                    padding: 8,
                }],
                status_face: Some("dim".to_owned()),
                padding: Padding {
                    gutter: 12,
                    ..Padding::new(8, 4, 28)
                },
                tab_width: TabWidth::new(4).unwrap(),
                blocks: vec![],
                marks: vec![WireMark {
                    start: 2,
                    stop: 5,
                    text: "+".to_owned(),
                    face: "diff.added".to_owned(),
                }],
                stops: vec![(3, 60)],
                folds: vec![WireFold {
                    start: 1,
                    stop: 4,
                    text: "▸".to_owned(),
                    decorations: vec![(0, 3, "fold".to_owned())],
                }],
                indents: vec![WireIndent {
                    start: 0,
                    stop: 3,
                    first: 16,
                    rest: WireContinuation::Lead(2),
                }],
            }],
            dividers: vec![WireDivider {
                rect: [94, 0, 2, 80],
                face: "rule".to_owned(),
            }],
            faces: None,
        }
    }

    #[test]
    fn a_scene_crosses_as_the_words_and_the_string_of_the_module_docs() {
        let (words, strings) = full().encode();
        assert_eq!(
            words,
            buffer(&[
                96, 112, 1, 1, 7, 14, 1, 1, 2, 9, 0, 1, // the scene: echo padded 14, no menu
                1, 0, 0, 96, 80, 1, 0, 1, 0, 2, 1, 2, 2, 13, // the view
                1, 0, 2, 7, // its decorations
                1, 6, 4, 1, 8, // its status field: right, padded 8
                1, 3, // its status face
                8, 4, 28, 12, // its padding across, down and top, and its gutter
                4,  // its tab width
                0,  // no blocks
                1, 2, 5, 1, 10, // one mark: its start, stop, text's and face's lengths
                1, 3, 60, // one stop: its offset and its x in points
                1, 1, 4, 3, 1, 0, 3, 4, // one fold: its range, text's length and decoration
                1, 0, 3, 16, 1, 2, // one indent: its range, 16 points, and a lead of 2 bytes
                1, 94, 0, 2, 80, 4, // one divider: its rectangle and its face's length
                0, // no faces
            ])
        );
        assert_eq!(
            strings,
            "fixturegénotes.txtcursor.normalkeywordNORMALmodedim+diff.added▸foldrule"
        );
        assert_eq!(WireScene::decode(&words, &strings), Some(full()));
    }

    #[test]
    fn a_views_tab_width_crosses_after_its_padding_and_a_width_of_0_spells_no_scene() {
        let (mut words, strings) = full().encode();
        // The scene's twelve words, the view's fourteen before its
        // decorations, its decoration's four, its status field's five, its
        // status face's two and its padding's four: then its tab width.
        let at = (12 + 14 + 4 + 5 + 2 + 4) * 8;
        assert_eq!(words[at..at + 8], 4u64.to_le_bytes());
        let scene = WireScene::decode(&words, &strings).unwrap();
        assert_eq!(scene.views[0].tab_width.get(), 4);
        words[at..at + 8].copy_from_slice(&0u64.to_le_bytes());
        assert_eq!(WireScene::decode(&words, &strings), None);
    }

    #[test]
    fn a_scenes_title_crosses_after_the_preedit_and_comes_back_as_sent() {
        let titled = WireScene {
            preedit: Some("é".to_owned()),
            title: "todo.txt".to_owned(),
            ..WireScene::default()
        };
        let (words, strings) = titled.encode();
        // The preedit's presence and length, then the title's length, then
        // no menu, no view, no divider and no faces.
        assert_eq!(words, buffer(&[0, 0, 0, 0, 0, 0, 0, 1, 2, 8, 0, 0, 0, 0]));
        assert_eq!(strings, "étodo.txt");
        assert_eq!(WireScene::decode(&words, &strings), Some(titled));
    }

    /// A menu bar with every kind of item, role, key and modifier.
    fn every_menu() -> Menu {
        let held = |shift, control, alt, super_key| Modifiers {
            shift,
            control,
            alt,
            super_key,
        };
        Menu {
            menus: vec![
                Submenu {
                    title: "Ap".to_owned(),
                    role: Some(Role::App),
                    items: vec![
                        Item::Entry {
                            title: "Q".to_owned(),
                            key: Some(KeyEquivalent {
                                character: 'q',
                                modifiers: held(false, false, false, true),
                            }),
                            action: Action::System(System::Quit),
                        },
                        Item::Entry {
                            title: "S".to_owned(),
                            key: None,
                            action: Action::System(System::Services),
                        },
                        Item::Separator,
                    ],
                },
                Submenu {
                    title: "é".to_owned(),
                    role: Some(Role::Window),
                    items: vec![Item::Entry {
                        title: "U".to_owned(),
                        key: Some(KeyEquivalent {
                            character: 'Z',
                            modifiers: held(true, true, true, true),
                        }),
                        action: Action::Command("undo".to_owned()),
                    }],
                },
                Submenu {
                    title: String::new(),
                    role: None,
                    items: vec![],
                },
            ],
        }
    }

    #[test]
    fn a_scenes_menu_crosses_after_the_title_and_comes_back_as_sent() {
        let menued = WireScene {
            title: "t".to_owned(),
            menu: Some(every_menu()),
            ..WireScene::default()
        };
        let (words, strings) = menued.encode();
        assert_eq!(
            words,
            buffer(&[
                0, 0, 0, 0, 0, 0, 0, 0, 0, 1, // to the title's length
                1, 3, // the menu's presence, and three menus
                2, 1, 3, // "Ap", the app's, three items
                2, 1, 1, 0x71, 8, 5, // Quit, "Q", s-q
                2, 1, 0, 0, 0, 1, // Services, "S", no key
                0, // a separator
                2, 2, 1, // "é", the windows menu, one item
                1, 1, 1, 0x5a, 15, 4, // command "undo", "U", every modifier and Z
                0, 0, 0, // untitled, plain, no items
                0, 0, 0, // no view, no divider, no faces
            ])
        );
        assert_eq!(strings, "tApQSéUundo");
        assert_eq!(WireScene::decode(&words, &strings), Some(menued));
    }

    #[test]
    fn a_scene_with_no_menu_names_none() {
        let plain = WireScene {
            title: "t".to_owned(),
            ..WireScene::default()
        };
        assert_eq!(plain.menu, None);
        let (words, strings) = plain.encode();
        assert_eq!(words, buffer(&[0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0]));
        assert_eq!(WireScene::decode(&words, &strings), Some(plain));
        let empty = WireScene {
            menu: Some(Menu::default()),
            ..WireScene::default()
        };
        let (words, strings) = empty.encode();
        assert_eq!(WireScene::decode(&words, &strings), Some(empty));
    }

    #[test]
    fn a_menu_whose_key_is_no_char_or_whose_tag_is_unknown_is_refused() {
        let menued = WireScene {
            menu: Some(every_menu()),
            ..WireScene::default()
        };
        let (words, strings) = menued.encode();
        let word = |index: usize| index * 8;
        let changed = |index: usize, value: u64| {
            let mut words = words.clone();
            words[word(index)..word(index) + 8].copy_from_slice(&value.to_le_bytes());
            WireScene::decode(&words, &strings)
        };
        // The title's length is word 9; the menu's presence 10, its count
        // 11, the first menu's title, role and count 12 to 14, and its
        // first item's kind, title, key and tag 15 to 20.
        assert_eq!(changed(10, 2), None, "a menu's presence of 2");
        assert_eq!(changed(13, 3), None, "a role of 3");
        assert_eq!(changed(15, 3), None, "an item's kind of 3");
        assert_eq!(changed(17, 2), None, "a key's presence of 2");
        assert_eq!(changed(18, 0xD800), None, "a key that is no char");
        assert_eq!(changed(19, 16), None, "a modifier past the system key's");
        assert_eq!(changed(20, 6), None, "a system tag of 6");
        assert!(changed(20, 0).is_some(), "the tag of About is one");
    }

    #[test]
    fn a_title_that_ends_inside_a_character_is_refused() {
        let titled = WireScene {
            title: "é".to_owned(),
            ..WireScene::default()
        };
        let (mut words, strings) = titled.encode();
        assert_eq!(WireScene::decode(&words, &strings), Some(titled));
        // The title's length, 2, made 1: it ends inside "é", and the byte
        // left over is no text.
        words[9 * 8] = 1;
        assert_eq!(WireScene::decode(&words, &strings), None);
    }

    #[test]
    fn absent_parts_are_written_as_zero_and_read_back_absent() {
        let empty = WireScene::default();
        let (words, strings) = empty.encode();
        assert_eq!(words, buffer(&[0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]));
        assert_eq!(WireScene::decode(&words, &strings), Some(empty));
        // A view with nothing in it is its twenty-six words, its counts
        // of blocks, of marks, of stops, of folds and of indents the last,
        // between the scene's twelve and the dividers' count and the
        // faces' presence.
        let bare = WireScene {
            views: vec![WireView::default()],
            ..WireScene::default()
        };
        let (words, strings) = bare.encode();
        assert_eq!(words.len(), (12 + 26 + 2) * 8);
        assert_eq!(WireScene::decode(&words, &strings), Some(bare));
    }

    /// A definition that sets every attribute, and its 24 words.
    fn every() -> (WireFace, [u64; 24]) {
        let face = WireFace {
            name: "kw".to_owned(),
            face: Face {
                family: Some("mono".to_owned()),
                size: Some(Length(1312)),
                weight: Some(Weight(700)),
                slant: Some(Slant::Italic),
                foreground: Some(Color(0x1122_3344)),
                background: Some(Color(0xaabb_ccdd)),
                underline: Some(Underline {
                    style: UnderlineStyle::Curly,
                    color: Some(Color(0xff00_00ff)),
                }),
                strike_through: Some(true),
                line_height: Some(LineHeight::Pixels(Length(1536))),
                vertical_padding: Some(Length(192)),
            },
        };
        let words = [
            2, // the name's length
            1,
            4, // the family's length
            1,
            1312, // the size
            1,
            700, // the weight
            1,
            1, // the slant: italic
            1,
            0x1122_3344, // the foreground
            1,
            0xaabb_ccdd, // the background
            1,
            3,
            1,
            0xff00_00ff, // the underline: curly, with a colour
            1,
            1, // struck through
            1,
            1,
            1536, // the line height: pixels
            1,
            192, // the vertical padding
        ];
        (face, words)
    }

    /// A scene of no view with the definitions `faces`.
    fn with_faces(faces: Vec<WireFace>) -> WireScene {
        WireScene {
            faces: Some(faces),
            ..WireScene::default()
        }
    }

    #[test]
    fn a_scene_with_faces_crosses_as_the_words_and_the_string_of_the_module_docs() {
        let (every, every_words) = every();
        let unset = WireFace {
            name: "x".to_owned(),
            face: Face::default(),
        };
        let scene = with_faces(vec![every, unset]);
        let (words, strings) = scene.encode();
        let mut expected = vec![0; 13];
        // Present, and two definitions.
        expected.extend([1, 2]);
        expected.extend(every_words);
        // A definition that sets nothing: its name's length and 23 zeros.
        expected.push(1);
        expected.extend([0; 23]);
        assert_eq!(words, buffer(&expected));
        // Each definition's name, then its family when it has one.
        assert_eq!(strings, "kwmonox");
        assert_eq!(WireScene::decode(&words, &strings), Some(scene));
        // After the views' texts.
        let mut full = full();
        full.faces = Some(vec![self::every().0]);
        let (words, strings) = full.encode();
        assert_eq!(
            strings,
            "fixturegénotes.txtcursor.normalkeywordNORMALmodedim+diff.added▸foldrulekwmono"
        );
        assert_eq!(WireScene::decode(&words, &strings), Some(full));
    }

    #[test]
    fn faces_that_are_absent_are_one_word_and_no_definitions_are_two() {
        let absent = WireScene::default();
        let none = with_faces(vec![]);
        assert_eq!(absent.encode().0, buffer(&[0; 14]));
        let (words, strings) = none.encode();
        let mut expected = vec![0; 13];
        expected.extend([1, 0]);
        assert_eq!(words, buffer(&expected));
        // They read back apart: absent is "as last published", and no
        // definitions is every face undefined.
        assert_eq!(WireScene::decode(&words, &strings), Some(none));
        assert_ne!(
            WireScene::decode(&words, &strings),
            WireScene::decode(&buffer(&[0; 14]), "")
        );
    }

    #[test]
    fn every_tag_of_a_face_crosses() {
        let face = |face: Face| WireFace {
            name: String::new(),
            face,
        };
        // The words of a definition from its slant's presence on.
        let tail = |definition: WireFace| -> Vec<u64> {
            let (words, strings) = with_faces(vec![definition.clone()]).encode();
            assert_eq!(
                WireScene::decode(&words, &strings),
                Some(with_faces(vec![definition]))
            );
            crate::words::tests::words_of(&words)[22..].to_vec()
        };
        let slants = [Slant::Upright, Slant::Italic, Slant::Oblique];
        for (tag, slant) in (0..).zip(slants) {
            let words = tail(face(Face {
                slant: Some(slant),
                ..Face::default()
            }));
            assert_eq!(words[..2], [1, tag], "{slant:?}");
        }
        let styles = [
            UnderlineStyle::None,
            UnderlineStyle::Single,
            UnderlineStyle::Double,
            UnderlineStyle::Curly,
            UnderlineStyle::Dotted,
            UnderlineStyle::Dashed,
        ];
        for (tag, style) in (0..).zip(styles) {
            // With no colour of its own.
            let words = tail(face(Face {
                underline: Some(Underline { style, color: None }),
                ..Face::default()
            }));
            assert_eq!(words[6..10], [1, tag, 0, 0], "{style:?}");
        }
        let heights = [
            (LineHeight::Multiple(96), [1, 0, 96]),
            (LineHeight::Pixels(Length(1280)), [1, 1, 1280]),
        ];
        for (height, expected) in heights {
            let words = tail(face(Face {
                line_height: Some(height),
                ..Face::default()
            }));
            assert_eq!(words[12..15], expected, "{height:?}");
        }
        // The vertical padding, last, and a padding of 0 set.
        for (padding, expected) in [(Some(Length(192)), [1, 192]), (Some(Length(0)), [1, 0])] {
            let words = tail(face(Face {
                vertical_padding: padding,
                ..Face::default()
            }));
            assert_eq!(words[15..], expected, "{padding:?}");
        }
        // Not struck through is set, and is not unset.
        let words = tail(face(Face {
            strike_through: Some(false),
            ..Face::default()
        }));
        assert_eq!(words[10..12], [1, 0]);
    }

    #[test]
    fn words_that_spell_no_face_are_refused() {
        let (every, _) = every();
        let (bytes, strings) = with_faces(vec![every]).encode();
        let words = crate::words::tests::words_of(&bytes);
        assert_eq!(words.len(), 13 + 2 + 24);
        // The scene's words with the word at `index` made `value`, the
        // index counted from the faces' presence, after the scene's twelve
        // and the dividers' count.
        let with = |index: usize, value: u64| {
            let mut words = words.clone();
            words[13 + index] = value;
            WireScene::decode(&buffer(&words), &strings)
        };
        // As they are, they spell it.
        assert!(with(0, 1).is_some());
        let too_big = u64::from(u32::MAX) + 1;
        let refused = [
            (0, 2, "a presence of the faces that is neither 0 nor 1"),
            (1, 2, "more definitions than there are words for"),
            (3, 2, "a presence of an attribute that is neither 0 nor 1"),
            (5, 2, "the size's presence"),
            (6, too_big, "a size no u32 holds"),
            (7, 2, "the weight's presence"),
            (8, 0, "a weight under 1"),
            (8, 1001, "a weight over 1000"),
            (9, 2, "the slant's presence"),
            (10, 3, "a slant that is none"),
            (11, 2, "the foreground's presence"),
            (12, too_big, "a foreground no u32 holds"),
            (13, 2, "the background's presence"),
            (14, too_big, "a background no u32 holds"),
            (15, 2, "the underline's presence"),
            (16, 6, "an underline style that is none"),
            (17, 2, "the underline's colour's presence"),
            (18, too_big, "an underline colour no u32 holds"),
            (19, 2, "strike-through's presence"),
            (20, 2, "a strike-through that is neither 0 nor 1"),
            (21, 2, "the line height's presence"),
            (22, 2, "a line height's kind that is none"),
            (23, too_big, "a line height no u32 holds"),
            (24, 2, "the vertical padding's presence"),
            (25, too_big, "a vertical padding no u32 holds"),
            (2, 3, "a name that takes the family's text"),
            (4, 5, "a family longer than the text left"),
        ];
        for (index, value, what) in refused {
            assert_eq!(with(index, value), None, "{what}");
        }
        // The largest values are taken.
        let largest = u64::from(u32::MAX);
        for (index, value) in [
            (6, largest),
            (8, 1),
            (8, 1000),
            (12, largest),
            (23, largest),
            (25, largest),
        ] {
            assert!(with(index, value).is_some(), "word {index} as {value}");
        }
        // And the smallest: a size and a line height of 0 are lengths
        // like any other and cross as they are, neither refused nor made
        // another length.
        let face_with = |index: usize| with(index, 0)?.faces?.pop().map(|flat| flat.face);
        assert_eq!(
            face_with(6).map(|face| face.size),
            Some(Some(Length(0))),
            "a size of 0"
        );
        assert_eq!(
            face_with(23).map(|face| face.line_height),
            Some(Some(LineHeight::Pixels(Length(0)))),
            "a line height of 0"
        );
        // A name's length ending inside a character, the string as long
        // as ever: `k`, then `é` across where the name ends.
        let inside = strings.replacen("wm", "é", 1);
        assert_eq!(inside.len(), strings.len());
        assert_eq!(WireScene::decode(&bytes, &inside), None);
        // A word short, a word over, and text over.
        assert_eq!(WireScene::decode(&bytes[..bytes.len() - 8], &strings), None);
        let mut longer = bytes.clone();
        longer.extend_from_slice(&[0; 8]);
        assert_eq!(WireScene::decode(&longer, &strings), None);
        assert_eq!(WireScene::decode(&bytes, &format!("{strings}x")), None);
        // Words that stop where the dividers' count or the faces' presence
        // would be.
        assert_eq!(WireScene::decode(&buffer(&[0; 11]), ""), None);
        assert_eq!(WireScene::decode(&buffer(&[0; 13]), ""), None);
    }

    #[test]
    fn definitions_cross_by_themselves_as_they_follow_the_faces_presence_in_a_scene() {
        let (every, every_words) = every();
        let unset = WireFace {
            name: "x".to_owned(),
            face: Face::default(),
        };
        let definitions = vec![every, unset];
        let (words, strings) = encode_definitions(&definitions);
        let mut expected = vec![2];
        expected.extend(every_words);
        expected.push(1);
        expected.extend([0; 23]);
        assert_eq!(words, buffer(&expected));
        assert_eq!(strings, "kwmonox");
        assert_eq!(
            decode_definitions(&words, &strings),
            Some(definitions.clone())
        );
        // The words and the string a scene of no view carries them in,
        // after its twelve words, the dividers' count and the faces'
        // presence.
        let (scene_words, scene_strings) = with_faces(definitions).encode();
        assert_eq!(scene_words[14 * 8..], words[..]);
        assert_eq!(scene_strings, strings);
        // No definitions is a count of 0, and undefines every face.
        let (none, none_strings) = encode_definitions(&[]);
        assert_eq!((none.clone(), none_strings.as_str()), (buffer(&[0]), ""));
        assert_eq!(decode_definitions(&none, ""), Some(vec![]));
        // A word short, a word over, text over and no words at all are
        // refused.
        assert_eq!(
            decode_definitions(&words[..words.len() - 8], &strings),
            None
        );
        let mut longer = words.clone();
        longer.extend_from_slice(&[0; 8]);
        assert_eq!(decode_definitions(&longer, &strings), None);
        assert_eq!(decode_definitions(&words, &format!("{strings}y")), None);
        assert_eq!(decode_definitions(&[], ""), None);
    }

    #[test]
    fn the_definitions_reach_layout_in_the_order_they_crossed() {
        let named = |name: &str, weight: u16| WireFace {
            name: name.to_owned(),
            face: Face {
                weight: Some(Weight(weight)),
                ..Face::default()
            },
        };
        let wire = with_faces(vec![
            named("default", 300),
            named("keyword", 700),
            named("default", 500),
        ]);
        let definitions = wire.resolve(&[]).faces.expect("the definitions");
        let crossed: Vec<(&str, Option<Weight>)> = definitions
            .iter()
            .map(|definition| (definition.name.as_str(), definition.face.weight))
            .collect();
        assert_eq!(
            crossed,
            vec![
                ("default", Some(Weight(300))),
                ("keyword", Some(Weight(700))),
                ("default", Some(Weight(500)))
            ]
        );
        // A scene that carried none gives layout none, which keeps what
        // it has; one that carried an empty list gives it that.
        assert!(WireScene::default().resolve(&[]).faces.is_none());
        assert_eq!(with_faces(vec![]).resolve(&[]).faces, Some(vec![]));
    }

    #[test]
    fn words_that_spell_no_scene_are_refused() {
        let (words, strings) = full().encode();
        // Short a word, a word over, text short, text over.
        assert_eq!(WireScene::decode(&words[..words.len() - 8], &strings), None);
        let mut longer = words.clone();
        longer.extend_from_slice(&[0; 8]);
        assert_eq!(WireScene::decode(&longer, &strings), None);
        assert_eq!(
            WireScene::decode(&words, &strings[..strings.len() - 1]),
            None
        );
        assert_eq!(WireScene::decode(&words, &format!("{strings}x")), None);
        // The echo's length ending inside "é", the string as long as ever.
        let inside = strings.replacen("eg", "é", 1);
        assert_eq!(inside.len(), strings.len());
        assert_eq!(WireScene::decode(&words, &inside), None);
        // A shape that is none.
        let mut shapeless = full();
        shapeless.views[0].cursor_shape = 4;
        let (words, strings) = shapeless.encode();
        assert_eq!(WireScene::decode(&words, &strings), None);
        // A status field's side that is none, a padding no u32 holds, and
        // a status face's presence that is neither 0 nor 1: the words of
        // the full scene's view from its status field's side on.
        let (bytes, strings) = full().encode();
        let words = crate::words::tests::words_of(&bytes);
        assert_eq!(words[33..40], [1, 8, 1, 3, 8, 4, 28]);
        let with = |index: usize, value: u64| {
            let mut words = words.clone();
            words[index] = value;
            WireScene::decode(&buffer(&words), &strings)
        };
        assert!(with(33, 0).is_some());
        assert!(with(34, u64::from(u32::MAX)).is_some());
        assert_eq!(with(33, 2), None, "a side that is none");
        assert_eq!(
            with(34, u64::from(u32::MAX) + 1),
            None,
            "a padding no u32 holds"
        );
        assert_eq!(with(35, 2), None, "a status face's presence of 2");
        // A view's padding across, down or top, its gutter, and the echo's
        // padding, no u32 holds.
        for index in [37, 38, 39, 40, 5] {
            assert!(with(index, u64::from(u32::MAX)).is_some());
            assert_eq!(
                with(index, u64::from(u32::MAX) + 1),
                None,
                "a padding no u32 holds, word {index}"
            );
        }
    }

    #[test]
    fn a_scene_comes_back_as_it_crossed() {
        let mut every_part = full();
        every_part.faces = Some(vec![every().0]);
        every_part.views.push(WireView {
            status: vec![
                WireField {
                    text: "a".to_owned(),
                    ..WireField::default()
                },
                WireField {
                    face: "b".to_owned(),
                    side: Side::Right,
                    ..WireField::default()
                },
            ],
            ..WireView::default()
        });
        for scene in [every_part, full(), WireScene::default()] {
            let (words, strings) = scene.encode();
            let decoded = WireScene::decode(&words, &strings).expect("a scene");
            assert_eq!(decoded.encode(), (words, strings));
            assert_eq!(decoded, scene);
        }
    }

    #[test]
    fn a_scenes_dividers_cross_after_the_views_come_back_as_sent_and_reach_layout() {
        let divided = WireScene {
            dividers: vec![
                WireDivider {
                    rect: [318, 0, 2, 464],
                    face: "rule".to_owned(),
                },
                WireDivider {
                    rect: [0, 230, 318, 2],
                    face: "é".to_owned(),
                },
            ],
            ..WireScene::default()
        };
        let (words, strings) = divided.encode();
        assert_eq!(
            words,
            buffer(&[
                0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, // the scene, with no view
                2, // two dividers
                318, 0, 2, 464, 4, // the first: its rectangle and its face's length
                0, 230, 318, 2, 2, // the second
                0, // no faces
            ])
        );
        assert_eq!(strings, "ruleé");
        let decoded = WireScene::decode(&words, &strings).expect("a scene");
        assert_eq!(decoded, divided);
        assert_eq!(decoded.encode(), (words.clone(), strings.clone()));
        // A face's length that ends inside a character is refused.
        let mut inside = words;
        inside[22 * 8] = 1;
        assert_eq!(WireScene::decode(&inside, &strings), None);
        let scene = divided.resolve(&[]);
        assert_eq!(
            scene.dividers,
            vec![
                Divider {
                    rect: Rect {
                        x: 318,
                        y: 0,
                        width: 2,
                        height: 464,
                    },
                    face: "rule".to_owned(),
                },
                Divider {
                    rect: Rect {
                        x: 0,
                        y: 230,
                        width: 318,
                        height: 2,
                    },
                    face: "é".to_owned(),
                },
            ]
        );
        assert!(WireScene::default().resolve(&[]).dividers.is_empty());
    }

    /// Two blocks: a header in its face, and a plain one of a character
    /// of two bytes.
    fn blocks() -> Vec<WireBlock> {
        vec![
            WireBlock {
                before: 0,
                text: "one.txt".to_owned(),
                decorations: vec![(0, 7, "block-header".to_owned())],
            },
            WireBlock {
                before: 5,
                text: "é".to_owned(),
                decorations: vec![],
            },
        ]
    }

    #[test]
    fn a_views_blocks_cross_after_its_padding_and_come_back_as_sent() {
        let scene = WireScene {
            views: vec![WireView {
                status_face: Some("dim".to_owned()),
                blocks: blocks(),
                ..WireView::default()
            }],
            ..WireScene::default()
        };
        let (words, strings) = scene.encode();
        let words = crate::words::tests::words_of(&words);
        // The view's padding and its tab width, the default 8, then its
        // blocks: the count, then each one's
        // offset, text's length and count of decorations, then each
        // decoration's start, stop and face's length.
        let view = &words[11..];
        assert_eq!(
            &view[17..],
            [
                0, 0, 0, 0, 8, 2, 0, 7, 1, 0, 7, 12, 5, 2, 0, 0, 0, 0, 0, 0, 0
            ]
        );
        // In the string, after the status face: each block's text, then
        // its decorations' faces.
        assert_eq!(strings, "dimone.txtblock-headeré");
        let (bytes, strings) = scene.encode();
        assert_eq!(WireScene::decode(&bytes, &strings), Some(scene));
    }

    #[test]
    fn a_views_marks_cross_after_its_blocks_and_reach_layout() {
        let scene = WireScene {
            views: vec![WireView {
                padding: Padding {
                    gutter: 12,
                    ..Padding::default()
                },
                blocks: blocks(),
                marks: vec![
                    WireMark {
                        start: 0,
                        stop: 2,
                        text: "+".to_owned(),
                        face: "diff.added".to_owned(),
                    },
                    WireMark {
                        start: 4,
                        stop: 4,
                        text: "-".to_owned(),
                        face: "diff.removed".to_owned(),
                    },
                ],
                ..WireView::default()
            }],
            ..WireScene::default()
        };
        let (bytes, strings) = scene.encode();
        let words = crate::words::tests::words_of(&bytes);
        // After the blocks, the marks: the count, then each one's start,
        // stop, text's length and face's length.
        let view = &words[11..];
        assert_eq!(&view[17..21], [0, 0, 0, 12]);
        assert_eq!(&view[32..], [2, 0, 2, 1, 10, 4, 4, 1, 12, 0, 0, 0, 0, 0]);
        // In the string, after the blocks' texts: each mark's text, then
        // its face.
        assert!(strings.ends_with("é+diff.added-diff.removed"));
        assert_eq!(WireScene::decode(&bytes, &strings), Some(scene.clone()));
        let resolved = scene.resolve(&[]);
        assert_eq!(resolved.views[0].padding.gutter, 12);
        assert_eq!(
            resolved.views[0].marks,
            vec![
                GutterMark {
                    start: 0,
                    stop: 2,
                    text: "+".to_owned(),
                    face: "diff.added".to_owned(),
                },
                GutterMark {
                    start: 4,
                    stop: 4,
                    text: "-".to_owned(),
                    face: "diff.removed".to_owned(),
                },
            ]
        );
        // A mark's text or face past the string spells no scene.
        assert_eq!(
            WireScene::decode(&bytes, &strings[..strings.len() - 3]),
            None
        );
    }

    #[test]
    fn a_views_stops_cross_after_its_marks_and_reach_layout() {
        let scene = WireScene {
            views: vec![WireView {
                stops: vec![(4, 60), (9, u32::MAX)],
                ..WireView::default()
            }],
            ..WireScene::default()
        };
        let (bytes, strings) = scene.encode();
        let words = crate::words::tests::words_of(&bytes);
        // After the marks' count, the stops: their count, then each one's
        // offset and x; then the folds' count, the indents' count, the
        // dividers' count and the faces' presence.
        let view = &words[11..];
        assert_eq!(&view[24..], [2, 4, 60, 9, u64::from(u32::MAX), 0, 0, 0, 0]);
        assert_eq!(WireScene::decode(&bytes, &strings), Some(scene.clone()));
        assert_eq!(
            scene.resolve(&[]).views[0].stops,
            vec![
                AlignStop { offset: 4, x: 60 },
                AlignStop {
                    offset: 9,
                    x: u32::MAX
                },
            ]
        );
        // An x no u32 holds is refused, not cut down.
        let mut past = words.clone();
        past[11 + 28] = u64::from(u32::MAX) + 1;
        assert_eq!(WireScene::decode(&buffer(&past), &strings), None);
        // A stop short of its x spells no scene.
        let short = &words[..11 + 28];
        assert_eq!(WireScene::decode(&buffer(short), &strings), None);
    }

    /// Two folds: one over 0 to 7 whose placeholder is `one.txt` with a
    /// decoration over it, and one over 9 to 9 whose placeholder is `é`.
    fn folds() -> Vec<WireFold> {
        vec![
            WireFold {
                start: 0,
                stop: 7,
                text: "one.txt".to_owned(),
                decorations: vec![(0, 7, "fold-summary".to_owned())],
            },
            WireFold {
                start: 9,
                stop: 9,
                text: "é".to_owned(),
                decorations: vec![],
            },
        ]
    }

    #[test]
    fn a_views_folds_cross_after_its_stops_and_reach_layout() {
        let scene = WireScene {
            views: vec![WireView {
                stops: vec![(4, 60)],
                marks: vec![WireMark {
                    start: 0,
                    stop: 1,
                    text: "+".to_owned(),
                    face: "diff.added".to_owned(),
                }],
                folds: folds(),
                ..WireView::default()
            }],
            ..WireScene::default()
        };
        let (bytes, strings) = scene.encode();
        let words = crate::words::tests::words_of(&bytes);
        // After the stops, the folds: the count, then each one's start,
        // stop, text's length and count of decorations, then each
        // decoration's start, stop and face's length; then the indents'
        // count, the dividers' count and the faces' presence.
        let view = &words[11..];
        assert_eq!(&view[31..], [2, 0, 7, 7, 1, 0, 7, 12, 9, 9, 2, 0, 0, 0, 0]);
        // In the string, after the marks': each fold's text, then its
        // decorations' faces.
        assert!(strings.ends_with("+diff.addedone.txtfold-summaryé"));
        assert_eq!(WireScene::decode(&bytes, &strings), Some(scene.clone()));
        assert_eq!(
            scene.resolve(&[]).views[0].folds,
            vec![
                Fold {
                    start: 0,
                    stop: 7,
                    text: "one.txt".to_owned(),
                    decorations: vec![Decoration {
                        start: 0,
                        stop: 7,
                        face: "fold-summary".to_owned(),
                    }],
                },
                Fold {
                    start: 9,
                    stop: 9,
                    text: "é".to_owned(),
                    decorations: vec![],
                },
            ]
        );
        // A fold's text past the string spells no scene.
        assert_eq!(
            WireScene::decode(&bytes, &strings[..strings.len() - 2]),
            None
        );
    }

    #[test]
    fn a_views_indents_cross_after_its_folds_and_reach_layout() {
        let indents = vec![
            WireIndent {
                start: 0,
                stop: 9,
                first: 16,
                rest: WireContinuation::Points(u32::MAX),
            },
            WireIndent {
                start: 4,
                stop: 4,
                first: u32::MAX,
                rest: WireContinuation::Lead(3),
            },
        ];
        let scene = WireScene {
            views: vec![WireView {
                folds: folds()[1..].to_vec(),
                indents,
                ..WireView::default()
            }],
            ..WireScene::default()
        };
        let (bytes, strings) = scene.encode();
        let words = crate::words::tests::words_of(&bytes);
        // After the folds, the indents: their count, then each one's start,
        // stop, first-line indent, continuation kind and value; then the
        // dividers' count and the faces' presence.
        let view = &words[11..];
        let largest = u64::from(u32::MAX);
        assert_eq!(
            &view[30..],
            [2, 0, 9, 16, 0, largest, 4, 4, largest, 1, 3, 0, 0]
        );
        assert_eq!(WireScene::decode(&bytes, &strings), Some(scene.clone()));
        assert_eq!(
            scene.resolve(&[]).views[0].indents,
            vec![
                WrapIndent {
                    start: 0,
                    stop: 9,
                    first: 16,
                    rest: Continuation::Points(u32::MAX),
                },
                WrapIndent {
                    start: 4,
                    stop: 4,
                    first: u32::MAX,
                    rest: Continuation::Lead(3),
                },
            ]
        );
        // A first-line indent or a points continuation no u32 holds is
        // refused, not cut down; so is a kind that is neither 0 nor 1.
        for (at, word) in [(33, largest + 1), (35, largest + 1), (34, 2)] {
            let mut wrong = words.clone();
            wrong[11 + at] = word;
            assert_eq!(
                WireScene::decode(&buffer(&wrong), &strings),
                None,
                "at {at}"
            );
        }
        // An indent short of its value spells no scene.
        let short = &words[..11 + 40];
        assert_eq!(WireScene::decode(&buffer(short), &strings), None);
    }

    #[test]
    fn folds_cross_by_themselves_and_come_back_as_sent() {
        let (words, strings) = encode_folds(&folds());
        assert_eq!(
            crate::words::tests::words_of(&words),
            [2, 0, 7, 7, 1, 0, 7, 12, 9, 9, 2, 0]
        );
        assert_eq!(strings, "one.txtfold-summaryé");
        let decoded = decode_folds(&words, &strings).expect("folds");
        assert_eq!(decoded.len(), 2);
        assert_eq!((decoded[0].start, decoded[0].stop), (0, 7));
        assert_eq!(decoded[0].decorations[0].face, "fold-summary");
        assert_eq!(decoded[1].text, "é");
        // No folds is one word, and words or text left over spell none.
        assert_eq!(decode_folds(&buffer(&[0]), ""), Some(vec![]));
        assert_eq!(decode_folds(&buffer(&[0, 9]), ""), None);
        assert_eq!(decode_folds(&buffer(&[0]), "x"), None);
        assert_eq!(decode_folds(&buffer(&[1, 0, 1, 4, 0]), "abc"), None);
    }

    #[test]
    fn a_views_blocks_reach_layout() {
        let scene = WireScene {
            views: vec![WireView {
                blocks: blocks(),
                ..WireView::default()
            }],
            ..WireScene::default()
        }
        .resolve(&[]);
        assert_eq!(
            scene.views[0].blocks,
            vec![
                Block {
                    before: 0,
                    text: "one.txt".to_owned(),
                    decorations: vec![Decoration {
                        start: 0,
                        stop: 7,
                        face: "block-header".to_owned(),
                    }],
                },
                Block {
                    before: 5,
                    text: "é".to_owned(),
                    decorations: vec![],
                },
            ]
        );
    }

    #[test]
    fn blocks_cross_by_themselves_as_they_follow_a_views_padding() {
        let (words, strings) = encode_blocks(&blocks());
        assert_eq!(
            crate::words::tests::words_of(&words),
            [2, 0, 7, 1, 0, 7, 12, 5, 2, 0]
        );
        assert_eq!(strings, "one.txtblock-headeré");
        let decoded = decode_blocks(&words, &strings).expect("blocks");
        assert_eq!(decoded.len(), 2);
        assert_eq!(decoded[1].text, "é");
        // No blocks is one word.
        assert_eq!(decode_blocks(&buffer(&[0]), ""), Some(vec![]));
    }

    #[test]
    fn words_that_spell_no_blocks_are_refused() {
        let refused = [
            // A count past the words.
            (buffer(&[3, 0, 1, 0]), "a"),
            // A text past the string.
            (buffer(&[1, 0, 4, 0]), "abc"),
            // A text that ends inside a character.
            (buffer(&[1, 0, 1, 0]), "é"),
            // Text left over.
            (buffer(&[1, 0, 1, 0]), "ab"),
            // Words left over.
            (buffer(&[1, 0, 1, 0, 9]), "a"),
            // A decoration whose face runs past the string.
            (buffer(&[1, 0, 1, 1, 0, 1, 5]), "ab"),
        ];
        for (words, strings) in refused {
            assert_eq!(decode_blocks(&words, strings), None, "{strings}");
        }
        // In a scene too: blocks past the string spell no scene.
        let scene = WireScene {
            views: vec![WireView {
                blocks: blocks(),
                ..WireView::default()
            }],
            ..WireScene::default()
        };
        let (words, strings) = scene.encode();
        assert_eq!(
            WireScene::decode(&words, &strings[..strings.len() - 2]),
            None
        );
    }

    #[test]
    fn a_status_fields_side_and_padding_and_a_views_status_face_reach_layout() {
        let scene = full().resolve(&[]);
        let view = &scene.views[0];
        assert_eq!(
            view.status,
            vec![StatusField {
                text: "NORMAL".to_owned(),
                face: "mode".to_owned(),
                side: Side::Right,
                padding: 8,
            }]
        );
        assert_eq!(view.status_face.as_deref(), Some("dim"));
    }

    #[test]
    fn a_views_padding_and_the_echos_reach_layout_in_points() {
        let scene = full().resolve(&[]);
        assert_eq!(
            scene.views[0].padding,
            Padding {
                gutter: 12,
                ..Padding::new(8, 4, 28)
            }
        );
        assert_eq!(scene.echo_padding, 14);
        // None by default.
        let bare = WireScene {
            views: vec![WireView::default()],
            ..WireScene::default()
        }
        .resolve(&[]);
        assert_eq!(bare.views[0].padding, Padding::default());
        assert_eq!(bare.echo_padding, 0);
    }

    #[test]
    fn markers_are_resolved_each_on_its_own_against_the_snapshots_document() {
        let document = Document::new("abcdef");
        let (anchor, first, second) = {
            let mut text = document.lock();
            let anchor = text
                .mark(Marker::Anchor(Anchor {
                    offset: 2,
                    bias: Bias::Before,
                }))
                .unwrap();
            let first = Selection::new(vec![SelectionRange::new(1, 3)], 0).unwrap();
            let second = Selection::new(vec![SelectionRange::new(5, 5)], 0).unwrap();
            let one = text.mark(Marker::Selection(first)).unwrap();
            let two = text.mark(Marker::Selection(second)).unwrap();
            (anchor.get(), one.get(), two.get())
        };
        let snapshot = Snapshot::of(&document);
        let mut wire = full();
        wire.views[0].scroll = Some(anchor);
        // One that names nothing, and the anchor, which is not a selection.
        wire.views[0].selections = vec![first, 99, anchor, second];
        let scene = wire.resolve(&[&snapshot]);
        let view = &scene.views[0];
        assert_eq!(view.scroll, 2);
        let heads: Vec<usize> = view
            .selections
            .iter()
            .map(|selection| selection.ranges()[0].head)
            .collect();
        assert_eq!(heads, vec![3, 5]);
        assert_eq!(view.cursor.shape, CursorShape::Underline);
        assert_eq!(view.rect.width, 96);
        assert_eq!(view.decorations[0].face, "keyword");
        assert_eq!(scene.echo, "fixture");
        assert_eq!(scene.focused.map(|id| id.0), Some(1));
        // A handle that is not there: no text, and nothing resolved.
        let unseen = wire.resolve(&[]);
        assert!(unseen.views[0].text.is_none());
        assert_eq!(unseen.views[0].scroll, 0);
        assert!(unseen.views[0].selections.is_empty());
    }

    #[test]
    fn a_pixel_count_no_u32_holds_is_the_largest() {
        assert_eq!(pixels(7), 7);
        assert_eq!(pixels(u64::MAX), u32::MAX);
    }
}
