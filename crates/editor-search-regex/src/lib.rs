//! The search engine port's real adapter: [`RegexEngine`], an [`Engine`]
//! over regex-cursor.
//!
//! The port, its fake, its contract, the pattern syntax and the rule of
//! which match a search answers are `editor-search`'s. This crate is thin:
//! it turns a [`Sequence`] of the pattern tree into the library's own tree
//! (`regex_syntax::hir::Hir`), never into a pattern string, builds the
//! library's meta regex from it, and searches the pieces of a text through
//! a cursor of its own, so a rope's chunks are searched where they lie. No
//! regex-cursor, regex-automata or regex-syntax type is public, and no
//! other crate depends on the libraries (`deny.toml`).
//!
//! What it decides, each so that what matches is the syntax of
//! `editor-search`'s module docs:
//!
//! - **`\n`, `\_x` and `[\n]` match a line feed, and nothing else does.**
//!   `.`, a negated collection and the negated classes `\S`, `\D` and `\W`
//!   are classes of every character but theirs and a line feed; `\_.`,
//!   `\_s` and the other `\_` forms, and a positive collection that holds
//!   `\n`, are the inner class with U+000A added. A collection's ranges hold no line feed
//!   (the parser cuts a range that spans one, such as `[\t-~]`), so a
//!   positive collection is the class of its ranges. `\s` is a space or a
//!   tab, `\d` is `[0-9]` and `\w` is `[0-9A-Za-z_]`, ASCII only.
//! - **`^` and `$` are a row's**: `Look::StartLF` and `Look::EndLF`, at
//!   the text's ends or beside a line feed; so are `\_^` and `\_$`, and
//!   `^` after `\n` and `$` before it. A carriage return is a
//!   character of its row, as the core has it, so in a text with CRLF
//!   rows `$` holds after the `\r`, before the `\n`: `a$` does not match
//!   `a\r\n`, and `.$` matches its `\r`.
//! - **Alternation is leftmost-first**, the library's default, and a
//!   repetition is greedy unless the tree says lazy (`\{-…}`).
//! - **Case is folded only when the port asks** (`fold`): each character
//!   is then the class of its simple case folding
//!   (`ClassUnicode::case_fold_simple`, Vim's `utf_fold`: `k` finds `K`
//!   and the Kelvin sign, `ß` finds `ẞ`, `s` finds `ſ`), and a collection
//!   is folded before it is negated, so `[^a-c]` matches no `B`. `.`, `\n`
//!   and the classes `\s \S \d \D \w \W` are as they are. Kept, a
//!   character is its UTF-8 bytes. The walked NFA is built from the same
//!   tree, so a pattern with `\<` or `\>` folds too.
//! - **`\<` and `\>` are decided with the class the port hands in**,
//!   anywhere in a sequence. The library's own word looks use a class it
//!   fixes (ASCII, or Unicode `\w`), which is not the text's, so a sequence
//!   that holds a boundary is searched another way: the library compiles
//!   its Thompson NFA, with the boundaries as looks it never evaluates, and
//!   the adapter walks it with a Pike VM of its own (`src/vm.rs`) that
//!   decides them, keeping leftmost-first priority, so a branch's end
//!   backtracks to a word's end as Vim's does. The walk is linear in the
//!   bytes walked times the NFA's states. While no thread of it is live,
//!   it jumps to the next match of the library's meta regex for the
//!   sequence with its boundaries made empty, which starts wherever a
//!   match of the sequence may: so `\<word\>` stays fast on a long row.
//!   Each jump shows the library a window of the row a bounded number of
//!   bytes long, so the jumps too are linear in the row's length
//!   (`candidate`); a sequence whose matches are unbounded (`\<a.*`)
//!   makes no jump. A sequence that may match a line feed
//!   ([`Sequence::crosses_rows`]) is walked by that VM too, boundary or
//!   none (below, "A search"). Any other sequence is searched by the meta
//!   regex alone.
//! - **A pattern too large for the library's limits** (its compiled size)
//!   is refused with Vim's sentence for one too large,
//!   `E363: pattern uses more memory than 'maxmempattern'`.
//!
//! # A search, and the library's bug
//!
//! [`Compiled::find`] asks the library for the leftmost-first match that
//! starts at or after `from`, in a span that ends at the end of the row
//! that holds `to`, and answers it when it starts by `to`. A sequence that
//! does not cross rows matches no line feed, so no match that starts by
//! `to` ends past that row, and `$` holds at the span's end whatever
//! follows. The look-behind of `^` sees the text before `from`, across a
//! piece's boundary.
//!
//! A sequence that crosses rows (`foo\nbar`) may match on past that row,
//! so its walk's end is the text's: the Pike VM starts threads only at
//! places by `to`, and stops as soon as no thread is live past `to`, so a
//! question reads `from..=to` and then only as far as a match that started
//! there may still go. A pattern with no bound on a match's length
//! (`\n.*`) may read to the end of a row past `to`; one that may also
//! match a line feed with no bound may read to the text's end, as Vim's
//! search does. The jump between candidates is shown a window that may run
//! past the row, too.
//!
//! The cursor shows the library the text only up to that end: the pieces
//! after it are not handed over, and the last one is cut there. The
//! library (0.1.5) can panic otherwise, on an overflow in
//! `Input::get_chunk_end`, when its literal prefilter moves to a chunk that
//! starts after the span's end (seen on 2026-11-16, with
//! `\(ab\|a\)\+` in the pieces `"\raaé"`, `"a\na"`, `"a\r"` from 3
//! to 3; pinned by a test here). What is not shown changes no answer, by
//! the reasoning above.
//!
//! The regex and its scratch memory (the library's `Cache`) are made once
//! for a compiled sequence and reused for each search with it; so are a
//! walked sequence's NFA and its walk's thread lists. The walk reads from
//! `from` on, at most to the end of the row that holds `to` for a sequence
//! that does not cross rows, and its looks see the text outside it.
//!
//! # Tests
//!
//! What only a regex shows, by name: `.`, the collections, a range that
//! spans a line feed among them, and the negated classes never match a
//! line feed, and `search` and `matches` agree on such a range; `\s` is a
//! space or a tab; `^` and `$` hold per row, see the text outside the
//! span, and treat a carriage return as a character; alternation is
//! leftmost-first; `*` is greedy and `\{-}` lazy; a regex is matched
//! across pieces, and how a text is cut changes no answer (a sweep from a
//! fixed seed, for patterns with word boundaries too); a pattern too large
//! is refused; the core's rule over this engine; case folded as in Vim
//! 9.1, beyond ASCII and in a negated collection (`CASE_AS_IN_VIM`); and
//! `\<` and `\>`
//! anywhere in a pattern match as in Vim 9.1, on patterns probed in Vim,
//! including a branch whose end backtracks to a word's end, and the jump
//! between candidates loses no match, answers on rows longer than its
//! window what trying each place does, and shows the library each byte a
//! bounded number of times; `\n` matching across rows as in Vim 9.1, on
//! patterns probed in Vim, through the core's search and its matches and
//! with the text cut one piece a character, and a crossing question that
//! reads past `to` only while a match may go on. The walk's own rules
//! (priority, greedy and lazy, the span, the end it is given, the text
//! outside it, pieces) are pinned in `src/vm.rs`. The port's contract runs
//! in `tests/contract.rs`.

mod vm;

use std::ops::Range;

use editor_search::pattern::{Atom, Class, Item, Repeat};
use editor_search::{Compiled, Engine, Pieces, Refusal, Sequence};
use regex_cursor::engines::meta::{Cache, Regex};
use regex_cursor::{Cursor, Input};
use regex_syntax::hir::{self, ClassUnicode, ClassUnicodeRange, Hir, HirKind, Look};

/// Why a sequence the library cannot compile within its limits is
/// refused: Vim's sentence for a pattern too large to compile.
const TOO_LARGE: &str = "E363: pattern uses more memory than 'maxmempattern'";

/// The engine over regex-cursor. It keeps nothing between compiles.
#[derive(Debug, Default, Clone, Copy)]
pub struct RegexEngine;

impl RegexEngine {
    /// An engine.
    pub fn new() -> Self {
        Self
    }
}

/// The most bytes the library may spend on a compiled sequence's NFA: its
/// meta regex's default, and the limit of the NFA a sequence with a word
/// boundary is walked over too.
const NFA_LIMIT: usize = 10 << 20;

/// A sequence compiled by [`RegexEngine`]: the library's regex and the
/// scratch memory its searches reuse, and, for a sequence that holds a
/// word boundary or crosses rows, the NFA walked to search it.
pub struct RegexMatcher {
    /// The regex: the sequence's, or, with a word boundary in it, the
    /// sequence's with each boundary made empty, which finds where a match
    /// may start.
    regex: Regex,
    /// Its searches' scratch memory, made once and reused.
    cache: Cache,
    /// The walk of the sequence with its word boundaries, when it holds
    /// one or crosses rows.
    walked: Option<vm::PikeVm>,
    /// Whether a match of the sequence may hold a line feed.
    crosses: bool,
    /// The most bytes a match of the regex spans, when that is bounded.
    longest: Option<usize>,
    /// The bytes the skip to a candidate has shown the library, over every
    /// search with this sequence: the work the skip has done.
    shown: usize,
}

impl std::fmt::Debug for RegexMatcher {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("RegexMatcher").finish_non_exhaustive()
    }
}

impl Engine for RegexEngine {
    type Compiled = RegexMatcher;

    fn compile(&mut self, sequence: &Sequence, fold: bool) -> Result<RegexMatcher, Refusal> {
        let too_large = |_| Refusal::new(TOO_LARGE);
        let relaxed = of_sequence(sequence, Boundaries::Empty, fold);
        let regex = Regex::builder()
            .configure(Regex::config().nfa_size_limit(Some(NFA_LIMIT)))
            .build_from_hir::<PiecesCursor<'_>>(&relaxed)
            .map_err(too_large)?;
        let crosses = sequence.crosses_rows();
        let walked = if crosses || holds_a_boundary(sequence) {
            let hir = of_sequence(sequence, Boundaries::Looks, fold);
            Some(vm::PikeVm::new(&hir, NFA_LIMIT)?)
        } else {
            None
        };
        let cache = regex.create_cache();
        Ok(RegexMatcher {
            regex,
            cache,
            walked,
            crosses,
            longest: relaxed.properties().maximum_len(),
            shown: 0,
        })
    }
}

impl Compiled for RegexMatcher {
    fn find(
        &mut self,
        haystack: &Pieces<'_>,
        word: &dyn Fn(char) -> bool,
        from: usize,
        to: usize,
    ) -> Option<Range<usize>> {
        if from > to || to > haystack.len() {
            return None;
        }
        let RegexMatcher {
            regex,
            cache,
            walked,
            crosses,
            longest,
            shown,
        } = self;
        // Where a match that starts by `to` may end at the furthest.
        let end = if *crosses {
            haystack.len()
        } else {
            haystack.row_end(to)
        };
        match walked {
            None => search(regex, cache, haystack, from, to),
            Some(walked) => walked.find(haystack, word, from, to, end, &mut |at| {
                candidate(regex, cache, *longest, shown, haystack, at, to, end)
            }),
        }
    }
}

/// How many places past the one it is asked from the skip to a candidate
/// may look for one, at the least, in one search of the regex.
const WINDOW: usize = 64;

/// The first place at or after `at`, and by `to`, where a match of the
/// walked sequence may start, by its `regex` with each boundary made
/// empty, whose matches span at most `longest` bytes and end by `end`
/// (the end of `to`'s row, or the text's end for a sequence that crosses
/// rows); none when no match may start by `to`. `shown` counts the bytes
/// the search shows the library.
///
/// The library answers the leftmost-first match, whose start is the
/// leftmost of any match: but to find its end it may read the rest of the
/// row, so asking from each candidate in turn would read a long row once
/// a candidate, a quadratic cost. So the library is shown a window of the
/// row from `at`, `WINDOW + longest` bytes (to the next place, at most
/// `end`), and no more. A match that starts in the first `WINDOW`
/// places of it ends inside it, and is seen as in the whole text, so the
/// leftmost start found there, if there, is the first place where a match
/// may start; when there is none there, no match starts there, and the
/// skip answers the place after them. The window's end may show the
/// library a `$` that is not there, and a match ending there: a place
/// answered where no match starts, which the walk tries and leaves. Each
/// search shows at most `WINDOW + longest + 3` bytes, and answers either a
/// place the walk then starts a thread at and steps past before it asks
/// again, or one more than `WINDOW` places on; so the bytes shown are
/// linear in the row's length times the pattern's. When the regex's
/// matches are unbounded (`a.*`), no window holds a match that starts in
/// it, so there is no skip: each place is tried, and the walk alone is
/// linear.
#[expect(
    clippy::too_many_arguments,
    reason = "the skip's state is the compiled sequence's fields, borrowed apart from its walk"
)]
fn candidate(
    regex: &Regex,
    cache: &mut Cache,
    longest: Option<usize>,
    shown: &mut usize,
    haystack: &Pieces<'_>,
    at: usize,
    to: usize,
    stop: usize,
) -> Option<usize> {
    let Some(longest) = longest else {
        return Some(at);
    };
    let mut end = stop.min(at.saturating_add(WINDOW + longest));
    while !haystack.is_position(end) {
        end += 1;
    }
    *shown += end - at;
    // The last place a match that starts at it surely ends by `end`.
    let sure = if end == stop { stop } else { end - longest };
    // As in `search`, the cursor shows the library the text up to `end`
    // and no further (the crate docs, "The library's bug").
    let mut input = Input::new(PiecesCursor::new(haystack, at, end));
    input.set_span(at..end);
    let next = match regex.search_with(cache, &mut input) {
        Some(found) if found.start() <= sure => found.start(),
        _ if end == stop => return None,
        _ => {
            let mut next = sure + 1;
            while !haystack.is_position(next) {
                next += 1;
            }
            next
        }
    };
    (next <= to).then_some(next)
}

/// The leftmost-first match of `regex` in `haystack` that starts in
/// `from..=to`, with `cache` its scratch memory.
fn search(
    regex: &Regex,
    cache: &mut Cache,
    haystack: &Pieces<'_>,
    from: usize,
    to: usize,
) -> Option<Range<usize>> {
    // The search ends at the end of the row that holds `to`: no match
    // holds a line feed, so none that starts by `to` goes further, and
    // `$` holds there whatever follows. The cursor shows the library
    // the text up to there and no further (the crate docs, "The
    // library's bug").
    let end = haystack.row_end(to);
    let mut input = Input::new(PiecesCursor::new(haystack, from, end));
    input.set_span(from..end);
    let found = regex.search_with(cache, &mut input)?;
    (found.start() <= to).then(|| found.range())
}

/// What `\<` and `\>` become in the library's tree.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Boundaries {
    /// The looks `WordStartAscii` and `WordEndAscii`, which the library
    /// never evaluates: [`vm::PikeVm`] decides them.
    Looks,
    /// The empty string, for the regex that finds where a match may start.
    Empty,
}

/// Whether `sequence` holds a word boundary, in a group too.
fn holds_a_boundary(sequence: &Sequence) -> bool {
    sequence.items().iter().any(|item| match item.atom() {
        Atom::WordStart | Atom::WordEnd => true,
        Atom::Group(alternatives) => alternatives.iter().any(holds_a_boundary),
        _ => false,
    })
}

/// The library's tree for `sequence`: its items in order, between the
/// row's anchors it holds, with its word boundaries as `boundaries` says,
/// folding case when `fold`.
fn of_sequence(sequence: &Sequence, boundaries: Boundaries, fold: bool) -> Hir {
    let mut parts = Vec::with_capacity(sequence.items().len() + 2);
    if sequence.row_start() {
        parts.push(Hir::look(Look::StartLF));
    }
    parts.extend(
        sequence
            .items()
            .iter()
            .map(|item| of_item(item, boundaries, fold)),
    );
    if sequence.row_end() {
        parts.push(Hir::look(Look::EndLF));
    }
    Hir::concat(parts)
}

/// The library's tree for `item`: its atom, repeated as it says.
fn of_item(item: &Item, boundaries: Boundaries, fold: bool) -> Hir {
    let atom = of_atom(item.atom(), boundaries, fold);
    let repeat = item.repeat();
    if repeat == Repeat::ONCE {
        return atom;
    }
    Hir::repetition(hir::Repetition {
        min: repeat.min(),
        max: repeat.max(),
        greedy: repeat.greedy(),
        sub: Box::new(atom),
    })
}

/// The library's tree for `atom`, folding case when `fold`.
///
/// The match is exhaustive: every kind of atom is something this engine
/// must compile, and a new kind is a new thing to compile here.
fn of_atom(atom: &Atom, boundaries: Boundaries, fold: bool) -> Hir {
    match atom {
        Atom::Char(c) if fold => one_of(&[(*c, *c)], true),
        Atom::Char(c) => Hir::literal(c.encode_utf8(&mut [0; 4]).as_bytes()),
        Atom::Any => all_but(&[], false),
        Atom::Class(class) => match class {
            Class::Space => one_of(SPACE, false),
            Class::NotSpace => all_but(SPACE, false),
            Class::Digit => one_of(DIGIT, false),
            Class::NotDigit => all_but(DIGIT, false),
            Class::Word => one_of(WORD, false),
            Class::NotWord => all_but(WORD, false),
        },
        Atom::Collection(collection) if collection.negated() => all_but(collection.ranges(), fold),
        Atom::Collection(collection) => one_of(collection.ranges(), fold),
        Atom::Group(alternatives) => Hir::alternation(
            alternatives
                .iter()
                .map(|alternative| of_sequence(alternative, boundaries, fold))
                .collect(),
        ),
        Atom::OrLineFeed(inner) => or_line_feed(of_atom(inner, boundaries, fold)),
        Atom::RowStart => Hir::look(Look::StartLF),
        Atom::RowEnd => Hir::look(Look::EndLF),
        Atom::WordStart | Atom::WordEnd if boundaries == Boundaries::Empty => Hir::empty(),
        Atom::WordStart => Hir::look(Look::WordStartAscii),
        Atom::WordEnd => Hir::look(Look::WordEndAscii),
    }
}

/// `one`, a tree that matches one character, or a line feed: its class
/// with U+000A added, or, where the library has made a lone character a
/// literal, the alternation of the two.
fn or_line_feed(one: Hir) -> Hir {
    match one.kind() {
        HirKind::Class(hir::Class::Unicode(class)) => {
            let mut class = class.clone();
            class.push(ClassUnicodeRange::new('\n', '\n'));
            Hir::class(hir::Class::Unicode(class))
        }
        _ => Hir::alternation(vec![one, Hir::literal(*b"\n")]),
    }
}

/// `\s`: a space or a tab.
const SPACE: &[(char, char)] = &[(' ', ' '), ('\t', '\t')];
/// `\d`: `[0-9]`.
const DIGIT: &[(char, char)] = &[('0', '9')];
/// `\w`: `[0-9A-Za-z_]`.
const WORD: &[(char, char)] = &[('0', '9'), ('A', 'Z'), ('_', '_'), ('a', 'z')];

/// The class of the characters of `ranges`, case folded when `fold`.
fn one_of(ranges: &[(char, char)], fold: bool) -> Hir {
    Hir::class(hir::Class::Unicode(class(ranges, fold)))
}

/// The class of every character but those of `ranges`, case folded when
/// `fold` before it is negated, and a line feed.
fn all_but(ranges: &[(char, char)], fold: bool) -> Hir {
    let mut class = class(ranges, fold);
    class.push(ClassUnicodeRange::new('\n', '\n'));
    class.negate();
    Hir::class(hir::Class::Unicode(class))
}

/// The library's class of `ranges`, with every character of the same
/// simple case folding as one of them added when `fold`.
fn class(ranges: &[(char, char)], fold: bool) -> ClassUnicode {
    let mut class = ClassUnicode::new(
        ranges
            .iter()
            .map(|&(low, high)| ClassUnicodeRange::new(low, high)),
    );
    if fold {
        class.case_fold_simple();
    }
    class
}

/// The library's cursor over the pieces of a haystack, up to an end: one
/// piece is the chunk it hands the engine, the last one cut at the end,
/// and it moves a piece forward or back.
#[derive(Clone)]
struct PiecesCursor<'p> {
    /// The pieces, none empty.
    pieces: &'p [&'p str],
    /// The index of the current piece.
    index: usize,
    /// The offset the current piece starts at.
    offset: usize,
    /// Where the text the cursor shows ends: no byte from here on is
    /// handed to the engine.
    end: usize,
}

impl<'p> PiecesCursor<'p> {
    /// A cursor that shows `haystack` up to `end`, at the piece that holds
    /// `from`, which is at most `end`.
    fn new(haystack: &'p Pieces<'_>, from: usize, end: usize) -> Self {
        let pieces = haystack.pieces();
        // The piece that holds `from`; at `end`, the one that holds the
        // byte before it, so the chunk shown is not empty while the text
        // shown is not.
        let index = if from < end {
            haystack.piece_holding(from)
        } else {
            haystack.piece_holding(end.saturating_sub(1))
        };
        let offset = if pieces.is_empty() {
            0
        } else {
            haystack.start_of(index)
        };
        Self {
            pieces,
            index,
            offset,
            end,
        }
    }
}

impl Cursor for PiecesCursor<'_> {
    fn chunk(&self) -> &[u8] {
        // Empty only when the text shown is: the haystack holds no empty
        // piece, and no piece that starts at the end or after it is shown.
        let piece = self
            .pieces
            .get(self.index)
            .map_or(&[][..], |piece| piece.as_bytes());
        &piece[..piece.len().min(self.end.saturating_sub(self.offset))]
    }

    fn utf8_aware(&self) -> bool {
        // Each piece is a `&str`, so no character is split between two,
        // and the end is a character boundary.
        true
    }

    fn advance(&mut self) -> bool {
        let next = self.offset + self.pieces.get(self.index).map_or(0, |piece| piece.len());
        if self.index + 1 >= self.pieces.len() || next >= self.end {
            return false;
        }
        self.offset = next;
        self.index += 1;
        true
    }

    fn backtrack(&mut self) -> bool {
        if self.index == 0 {
            return false;
        }
        self.index -= 1;
        self.offset -= self.pieces[self.index].len();
        true
    }

    fn total_bytes(&self) -> Option<usize> {
        Some(self.end)
    }

    fn offset(&self) -> usize {
        self.offset
    }
}

#[cfg(test)]
mod tests {
    use std::ops::Range;

    use editor_search::{Case, Compiled, Engine, Pattern, Pieces, Searched, matches, search};

    use super::RegexEngine;

    /// Where `pattern`, one branch, first matches in `pieces` from `from`
    /// to `to`.
    fn find(pattern: &str, pieces: &[&str], from: usize, to: usize) -> Option<Range<usize>> {
        let parsed = Pattern::parse(pattern).unwrap();
        let [branch] = parsed.branches() else {
            panic!("{pattern:?} is not one branch");
        };
        let mut compiled = RegexEngine
            .compile(branch.sequence(), false)
            .unwrap_or_else(|refusal| panic!("{pattern:?}: {}", refusal.reason()));
        compiled.find(&Pieces::new(pieces), &word, from, to)
    }

    /// Where `pattern` first matches in `text`, from its start.
    fn first(pattern: &str, text: &str) -> Option<Range<usize>> {
        find(pattern, &[text], 0, text.len())
    }

    /// The text's word class, as `editor-text` states it.
    fn word(c: char) -> bool {
        c.is_ascii_alphanumeric() || c == '_' || u32::from(c) >= 0x80
    }

    /// Every match of `pattern` in `text`, by the core's rule.
    fn all(pattern: &str, text: &str) -> Vec<(usize, usize)> {
        matches(
            &mut RegexEngine,
            pattern,
            Case::default(),
            &[text],
            &word,
            0,
            text.len(),
        )
        .unwrap()
        .into_iter()
        .map(|found| (found.start, found.end))
        .collect()
    }

    #[test]
    fn a_dot_never_matches_a_line_feed() {
        assert_eq!(first(".", "\na"), Some(1..2));
        assert_eq!(first("a.b", "a\nb"), None);
        assert_eq!(first(".*", "ab\ncd"), Some(0..2));
        assert_eq!(first("a.b", "a\rb"), Some(0..3));
        assert_eq!(first("..", "é漢"), Some(0..5));
    }

    #[test]
    fn a_negated_collection_or_class_never_matches_a_line_feed() {
        assert_eq!(first("[^a]", "a\nb"), Some(2..3));
        assert_eq!(first("a[^x]b", "a\nb"), None);
        assert_eq!(first(r"a\Sb", "a\nb"), None);
        assert_eq!(first(r"a\Db", "a\nb"), None);
        assert_eq!(first(r"a\Wb", "a\nb"), None);
        assert_eq!(first(r"a\Wb", "a-b"), Some(0..3));
    }

    #[test]
    fn a_space_is_a_space_or_a_tab() {
        assert_eq!(first(r"\s", "a\n\tb"), Some(2..3));
        assert_eq!(first(r"\s", "a b"), Some(1..2));
        assert_eq!(first(r"\s", "a\u{a0}\u{2003}\rb"), None);
        assert_eq!(first(r"\S", "\n \ta"), Some(3..4));
    }

    #[test]
    fn digits_and_word_characters_are_ascii() {
        assert_eq!(first(r"\d\+", "x٣12"), Some(3..5));
        assert_eq!(first(r"\D", "12a"), Some(2..3));
        assert_eq!(first(r"\w\+", "é_ab9-"), Some(2..6));
        assert_eq!(first(r"\W", "ab\nc-"), Some(4..5));
    }

    #[test]
    fn a_collection_with_ranges() {
        assert_eq!(first(r"[a-c]\+", "xabcd"), Some(1..4));
        assert_eq!(first("[]a]", "x]"), Some(1..2));
        assert_eq!(first("[é-ü]", "aö"), Some(1..3));
        assert_eq!(first(r"[\t-]", "a-"), Some(1..2));
        assert_eq!(first("[^a-z]", "abC"), Some(2..3));
    }

    #[test]
    fn a_collection_whose_range_spans_a_line_feed_never_matches_one() {
        // `[\t-~]` is U+0009 to U+007E, which holds U+000A. As in Vim
        // without `\_[`, a collection never matches the end of a row.
        assert_eq!(first(r"x[\t-~]", "zz\nx\ny"), None);
        assert_eq!(first(r"a[\t-~]b", "a\nb"), None);
        assert_eq!(first(r"[\t-~]", "\na"), Some(1..2));
        assert_eq!(first(r"[\t-~]\+", "ab\ncd"), Some(0..2));
        assert_eq!(first("[\u{1}-\u{10ffff}]*", "é\nx"), Some(0..2));
        assert_eq!(first(r"[^\t-~]", "\né"), Some(1..3));
        // A carriage return is a character of its row, as it is to `.`: a
        // collection that holds it matches it, before `$`.
        assert_eq!(first(r"[\t-~]$", "a\r\nb"), Some(1..2));
        assert_eq!(first(r"a[\t-~]*", "a\r\nb"), Some(0..2));
    }

    #[test]
    fn search_and_matches_agree_on_a_collection_whose_range_spans_a_line_feed() {
        for (pattern, text) in [(r"a[\t-~]b", "a\nb"), (r"x[\t-~]", "zz\nx\ny")] {
            assert_eq!(all(pattern, text), [], "{pattern:?} in {text:?}");
            for (forward, at) in [(true, 0), (false, text.len())] {
                assert_eq!(
                    search(
                        &mut RegexEngine,
                        pattern,
                        Case::default(),
                        &[text],
                        &word,
                        forward,
                        at
                    ),
                    Ok(Searched::NotFound),
                    "{pattern:?} in {text:?}, forward {forward}"
                );
            }
        }
        // On one row, both answer the match.
        let text = "a\nb a-b";
        assert_eq!(all(r"a[\t-~]b", text), [(4, 7)]);
        for (forward, at) in [(true, 0), (false, text.len())] {
            assert_eq!(
                search(
                    &mut RegexEngine,
                    r"a[\t-~]b",
                    Case::default(),
                    &[text],
                    &word,
                    forward,
                    at
                ),
                Ok(Searched::Found {
                    start: 4,
                    stop: 7,
                    wrapped: false
                }),
                "forward {forward}"
            );
        }
    }

    #[test]
    fn a_caret_and_a_dollar_hold_at_each_rows_ends() {
        assert_eq!(first("^b", "ab\nb"), Some(3..4));
        assert_eq!(first("a$", "ab\na"), Some(3..4));
        assert_eq!(first("a$", "a\nb"), Some(0..1));
        assert_eq!(first("^$", "a\n\nb"), Some(2..2));
        assert_eq!(all("^", "a\nb\n"), [(0, 0), (2, 2)]);
        assert_eq!(all("$", "a\nb"), [(1, 1)]);
        // In the empty text.
        assert_eq!(find("^", &[], 0, 0), Some(0..0));
        assert_eq!(find("$", &[], 0, 0), Some(0..0));
    }

    #[test]
    fn a_dollar_holds_before_the_line_feed_so_a_carriage_return_is_before_it() {
        // `$` is the end of the row, which ends at its line feed; a
        // carriage return is a character of the row, as the core has it.
        assert_eq!(first("a$", "a\r\nb"), None);
        assert_eq!(first("a\r$", "a\r\nb"), Some(0..2));
        assert_eq!(first(".$", "a\r\nb"), Some(1..2));
        assert_eq!(first("^b", "a\rb"), None);
    }

    #[test]
    fn the_anchors_see_the_text_outside_the_span() {
        // From 1, `^` does not hold: the character before is no line feed.
        assert_eq!(find("^a", &["aa"], 1, 2), None);
        assert_eq!(find("^a", &["a\n", "a"], 1, 3), Some(2..3));
        // Across a piece's boundary, both ways.
        assert_eq!(find("^b", &["a", "b"], 1, 2), None);
        assert_eq!(find("^b", &["a\n", "b"], 2, 3), Some(2..3));
        assert_eq!(find("a$", &["a", "b"], 0, 1), None);
        assert_eq!(find("a$", &["a", "\nb"], 0, 1), Some(0..1));
        // A match may end after `to`, and none starts after it.
        assert_eq!(find("ab", &["xab"], 0, 1), Some(1..3));
        assert_eq!(find("b", &["xab"], 0, 1), None);
    }

    #[test]
    fn alternation_is_leftmost_first() {
        assert_eq!(first(r"\(a\|ab\)", "ab"), Some(0..1));
        assert_eq!(first(r"\(ab\|a\)", "ab"), Some(0..2));
        assert_eq!(first(r"x\(a\|ab\)c", "xabc"), Some(0..4));
        // The leftmost start wins whatever the alternative.
        assert_eq!(first(r"\(b\|a\)", "ab"), Some(0..1));
    }

    #[test]
    fn a_star_is_greedy_and_a_brace_with_a_dash_lazy() {
        assert_eq!(first("a*", "aaa"), Some(0..3));
        assert_eq!(first(r"a\{-}", "aaa"), Some(0..0));
        assert_eq!(first(r"a\{-1,}", "aaa"), Some(0..1));
        assert_eq!(first(r"a\{2,3}", "aaaa"), Some(0..3));
        assert_eq!(first(r"a\{-2,3}", "aaaa"), Some(0..2));
        assert_eq!(first(r"a\{2}", "aaaa"), Some(0..2));
        assert_eq!(first(r"a\{,2}", "aaa"), Some(0..2));
        assert_eq!(first(r"a\+", "baa"), Some(1..3));
        assert_eq!(first(r"ba\=b", "bb"), Some(0..2));
        assert_eq!(first(r"ba\?b", "bab"), Some(0..3));
        assert_eq!(first(r"\(ab\)\+", "ababx"), Some(0..4));
        assert_eq!(first(r".\{-}b", "aab"), Some(0..3));
    }

    #[test]
    fn a_regex_is_matched_across_the_pieces() {
        assert_eq!(find("fo*", &["f", "oo", "o x"], 0, 6), Some(0..4));
        assert_eq!(find("o.x", &["f", "oo", "o x"], 0, 6), Some(3..6));
        assert_eq!(find("[é]", &["x", "é"], 0, 3), Some(1..3));
        assert_eq!(find(r"\(ab\)*$", &["a", "ba", "b\n"], 0, 4), Some(0..4));
    }

    #[test]
    fn how_a_text_is_cut_into_pieces_changes_no_answer() {
        // Generated texts, each cut into generated pieces, from a fixed
        // seed: every pattern answers in the pieces what it answers in
        // the text as one piece, from every `from` to every `to`.
        let mut patterns: Vec<_> = [
            ".",
            "a*",
            "^a",
            "a$",
            "^$",
            "[^a]b",
            r"\s\S",
            "é.",
            r"\(ab\|a\)\+",
            r"b\{-1,}a",
            r".\{2}$",
            r"a\nb",
            r"\n\n",
            r"b\n\+a",
            r"\<a\n",
            r"\_[^b]\+",
            r"a\_[a-z ]*",
            r"\_s\+b",
            r"a$\n^b",
        ]
        .into_iter()
        .map(|pattern| {
            let parsed = Pattern::parse(pattern).unwrap();
            let compiled = RegexEngine
                .compile(parsed.branches()[0].sequence(), false)
                .unwrap();
            (pattern, compiled)
        })
        .collect();
        let alphabet = ['a', 'b', ' ', '\n', 'é', '\r'];
        let mut seed: u64 = 7;
        let mut below = |bound: usize| {
            seed = seed
                .wrapping_mul(6_364_136_223_846_793_005)
                .wrapping_add(1_442_695_040_888_963_407);
            usize::try_from(seed >> 33).unwrap_or(0) % bound
        };
        for _ in 0..200 {
            let len = below(10);
            let text: String = (0..len).map(|_| alphabet[below(alphabet.len())]).collect();
            let positions: Vec<usize> = text
                .char_indices()
                .map(|(at, _)| at)
                .chain([text.len()])
                .collect();
            let mut cuts: Vec<usize> = (0..below(4))
                .map(|_| positions[below(positions.len())])
                .collect();
            cuts.sort_unstable();
            let mut pieces = Vec::new();
            let mut start = 0;
            for cut in cuts {
                pieces.push(&text[start..cut]);
                start = cut;
            }
            pieces.push(&text[start..]);
            let cut = Pieces::new(&pieces);
            let whole = Pieces::new(&[&text]);
            for (pattern, compiled) in &mut patterns {
                for &from in &positions {
                    for &to in positions.iter().filter(|&&to| to >= from) {
                        assert_eq!(
                            compiled.find(&cut, &word, from, to),
                            compiled.find(&whole, &word, from, to),
                            "{pattern:?} in {pieces:?} from {from} to {to}"
                        );
                    }
                }
            }
        }
    }

    #[test]
    fn a_search_that_ends_inside_a_piece_before_the_last_is_answered() {
        // The library's bug (the crate docs): with the whole text shown,
        // this search panicked in regex-cursor 0.1.5.
        let pieces = ["\raaé", "a\na", "a\r"];
        assert_eq!(find(r"\(ab\|a\)\+", &pieces, 3, 3), None);
        assert_eq!(find(r"\(ab\|a\)\+", &pieces, 3, 5), Some(5..6));
    }

    #[test]
    fn an_empty_sequence_matches_the_empty_string() {
        assert_eq!(all(r"x\|", "ab"), [(0, 0), (1, 1)]);
    }

    #[test]
    fn a_pattern_too_large_to_compile_is_refused_with_vims_sentence() {
        let parsed = Pattern::parse(r"\(\(.\{1000}\)\{1000}\)\{1000}").unwrap();
        let refusal = RegexEngine
            .compile(parsed.branches()[0].sequence(), false)
            .err()
            .map(|refusal| refusal.reason().to_owned());
        assert_eq!(
            refusal.as_deref(),
            Some("E363: pattern uses more memory than 'maxmempattern'")
        );
    }

    #[test]
    fn a_search_with_the_regex_engine_keeps_the_cores_rule() {
        let pieces = ["foo bar\n", "baz foo"];
        let forward = search(
            &mut RegexEngine,
            r"ba.",
            Case::default(),
            &pieces,
            &word,
            true,
            4,
        );
        assert_eq!(
            forward,
            Ok(Searched::Found {
                start: 8,
                stop: 11,
                wrapped: false
            })
        );
        let backward = search(
            &mut RegexEngine,
            r"^\w\+",
            Case::default(),
            &pieces,
            &word,
            false,
            8,
        );
        assert_eq!(
            backward,
            Ok(Searched::Found {
                start: 0,
                stop: 3,
                wrapped: false
            })
        );
        assert_eq!(
            all(r"\<ba.\>\|foo$", "foo bar\nbaz foo"),
            [(4, 7), (8, 11), (12, 15)]
        );
    }

    /// A search of `pattern` in `text` from `offset`, forward or backward.
    fn searched(pattern: &str, text: &str, forward: bool, offset: usize) -> Searched {
        search(
            &mut RegexEngine,
            pattern,
            Case::default(),
            &[text],
            &word,
            forward,
            offset,
        )
        .unwrap()
    }

    /// A match the search found without wrapping.
    fn found(start: usize, stop: usize) -> Searched {
        Searched::Found {
            start,
            stop,
            wrapped: false,
        }
    }

    /// A match the search wrapped round the text to find.
    fn wrapped(start: usize, stop: usize) -> Searched {
        Searched::Found {
            start,
            stop,
            wrapped: true,
        }
    }

    #[test]
    fn a_match_at_a_lines_end_counts_as_on_its_last_character() {
        // Vim 9.1: forward, a match that starts at the end of a row that
        // is not empty counts as starting on its last character, so `n`
        // on `$` moves on from it rather than sticking there.
        assert_eq!(searched("$", "ab\ncd", true, 0), found(2, 2));
        assert_eq!(searched("$", "ab\ncd", true, 1), found(5, 5));
        assert_eq!(searched(r"a\|$", "xa\nb", true, 1), found(4, 4));
        // On the last row, the search wraps and finds that match: it
        // counts as starting at the offset, not after it.
        assert_eq!(searched("$", "ab", true, 1), wrapped(2, 2));
        // Backward has no such rule.
        assert_eq!(searched("$", "ab\ncd", false, 3), found(2, 2));
        assert_eq!(searched("$", "ab\ncd", false, 1), wrapped(5, 5));
    }

    /// A pattern, a text, and the first match in it, as a start and an end.
    type VimCase = (&'static str, &'static str, Option<(usize, usize)>);

    /// Each pattern with a word boundary, a text, and Vim 9.1's first match
    /// in it (`matchstrpos`, probed with `vim -Nu NONE`, default
    /// `iskeyword`). Every text is ASCII or Latin-1, where Vim's word
    /// classes and the text's agree.
    const AS_IN_VIM: &[VimCase] = &[
        (r"\<x.*\>", "xy z!", Some((0, 4))),
        (r"\<x.\{-}\>", "xy z!", Some((0, 2))),
        (r"foo\>.bar", "foobar foo.bar", Some((7, 14))),
        (r"a\<b", "ab a b", None),
        (r"\(\<x\)y", "axy xy", Some((4, 6))),
        (r"\(a\|\<b\)c", "abc bc", Some((4, 6))),
        (r"ab\(\>\|c\)", "abc ab", Some((0, 3))),
        (r"ab\(c\|\>\)", "abd ab", Some((4, 6))),
        (r"a\> \<b", "ab a b", Some((3, 6))),
        (r"\<é", "aé é", Some((4, 6))),
        (r"x\>\|y", "xa y x", Some((3, 4))),
        (r"\<\<a", "ba a", Some((3, 4))),
        (r"a\>\>", "ab a", Some((3, 4))),
        (r"\(foo\|foobar\)\>", "foobar", Some((0, 6))),
        (r"\w\+\>-", "ab-cd", Some((0, 3))),
        (r".\<.", "a b", Some((1, 3))),
        (r"[a-z ]*\>", "ab cd!", Some((0, 5))),
        (r"\<x\(y\|.*\)\>", "xyz w", Some((0, 5))),
        (r"\(\<\)a", "ba a", Some((3, 4))),
        (r"a\(\>\)", "ab a", Some((3, 4))),
        (r"\<", "ab cd", Some((0, 0))),
        (r"\>", "ab cd", Some((2, 2))),
        (r"\(\<a\|b\)\>", "ab b", Some((1, 2))),
        (r"\(a\|ab\)\>", "ab", Some((0, 2))),
        (r"\<x\S*\>", "xy z!", Some((0, 2))),
    ];

    #[test]
    fn word_boundaries_match_as_in_vim() {
        for &(pattern, text, expected) in AS_IN_VIM {
            // One piece a character, so every boundary is a piece's.
            let pieces: Vec<&str> = text
                .char_indices()
                .map(|(at, c)| &text[at..at + c.len_utf8()])
                .collect();
            let first_match = all(pattern, text).first().copied();
            assert_eq!(first_match, expected, "{pattern:?} in {text:?}, matches");
            if Pattern::parse(pattern).unwrap().branches().len() == 1 {
                let found =
                    find(pattern, &pieces, 0, text.len()).map(|found| (found.start, found.end));
                assert_eq!(found, expected, "{pattern:?} in {text:?}, find");
            }
            // Forward from the text's end, nothing starts after it: the
            // search wraps to the text's first match.
            let wrapped = search(
                &mut RegexEngine,
                pattern,
                Case::default(),
                &pieces,
                &word,
                true,
                text.len(),
            );
            let answer = match expected {
                Some((start, stop)) => Searched::Found {
                    start,
                    stop,
                    wrapped: true,
                },
                None => Searched::NotFound,
            };
            assert_eq!(wrapped, Ok(answer), "{pattern:?} in {text:?}, search");
            // Forward from 0, a first match after 0 is found unwrapped.
            if let Some((start, stop)) = expected.filter(|&(start, _)| start > 0) {
                assert_eq!(
                    search(
                        &mut RegexEngine,
                        pattern,
                        Case::default(),
                        &pieces,
                        &word,
                        true,
                        0
                    ),
                    Ok(Searched::Found {
                        start,
                        stop,
                        wrapped: false
                    }),
                    "{pattern:?} in {text:?}, search from 0"
                );
            }
        }
    }

    #[test]
    fn word_boundaries_see_the_text_outside_the_span_and_across_pieces() {
        // From 1, the `a` before decides that no word starts at 1.
        assert_eq!(find(r"\<b", &["ab b"], 1, 4), Some(3..4));
        assert_eq!(find(r"\<b", &["a", "b b"], 1, 4), Some(3..4));
        // A word end past `to` sees what follows it.
        assert_eq!(find(r"a\>", &["a", "b a"], 0, 0), None);
        assert_eq!(find(r"a.*\>", &["ab", " c\nd"], 0, 0), Some(0..4));
    }

    #[test]
    fn how_a_text_is_cut_into_pieces_changes_no_word_boundarys_answer() {
        let mut patterns: Vec<_> = [r"\<a.*\>", r"\<a.\{-}\>", r"a\>.\<b", r"\(\<a\|b\)\>"]
            .into_iter()
            .map(|pattern| {
                let parsed = Pattern::parse(pattern).unwrap();
                let compiled = RegexEngine
                    .compile(parsed.branches()[0].sequence(), false)
                    .unwrap();
                (pattern, compiled)
            })
            .collect();
        let alphabet = ['a', 'b', ' ', '\n', 'é', '-'];
        let mut seed: u64 = 11;
        let mut below = |bound: usize| {
            seed = seed
                .wrapping_mul(6_364_136_223_846_793_005)
                .wrapping_add(1_442_695_040_888_963_407);
            usize::try_from(seed >> 33).unwrap_or(0) % bound
        };
        for _ in 0..200 {
            let len = below(10);
            let text: String = (0..len).map(|_| alphabet[below(alphabet.len())]).collect();
            let positions: Vec<usize> = text
                .char_indices()
                .map(|(at, _)| at)
                .chain([text.len()])
                .collect();
            let mut cuts: Vec<usize> = (0..below(4))
                .map(|_| positions[below(positions.len())])
                .collect();
            cuts.sort_unstable();
            let mut pieces = Vec::new();
            let mut start = 0;
            for cut in cuts {
                pieces.push(&text[start..cut]);
                start = cut;
            }
            pieces.push(&text[start..]);
            let cut = Pieces::new(&pieces);
            let whole = Pieces::new(&[&text]);
            for (pattern, compiled) in &mut patterns {
                for &from in &positions {
                    for &to in positions.iter().filter(|&&to| to >= from) {
                        assert_eq!(
                            compiled.find(&cut, &word, from, to),
                            compiled.find(&whole, &word, from, to),
                            "{pattern:?} in {pieces:?} from {from} to {to}"
                        );
                    }
                }
            }
        }
    }

    #[test]
    fn the_skip_to_a_candidate_never_loses_a_match() {
        // Every `foo` but the last ends inside a word: the walk skips from
        // candidate to candidate and finds the last.
        let text = format!("{}foo", "foob ".repeat(10_000));
        let start = text.len() - 3;
        assert_eq!(
            find(r"\<foo\>", &[&text], 0, text.len()),
            Some(start..text.len())
        );
        assert_eq!(all(r"\<foo\>", &text), [(start, text.len())]);
    }

    #[test]
    fn the_skip_to_a_candidate_shows_the_library_each_byte_a_bounded_number_of_times() {
        // Each `a` but the last ends a word and does not start one; each
        // is a candidate, as `a` and `a.*` match there, the second to the
        // row's end.
        let text = format!("{}a b", "ba ".repeat(10_000));
        for (pattern, end) in [(r"\<a.*", 30_003), (r"\<a\>", 30_001)] {
            let parsed = Pattern::parse(pattern).unwrap();
            let mut compiled = RegexEngine
                .compile(parsed.branches()[0].sequence(), false)
                .unwrap();
            let found = compiled.find(&Pieces::new(&[&text]), &word, 0, text.len());
            assert_eq!(found, Some(30_000..end), "{pattern}");
            assert!(
                compiled.shown <= 100 * text.len(),
                "{pattern}: the skip showed {} bytes of a row of {}",
                compiled.shown,
                text.len()
            );
        }
    }

    #[test]
    fn the_skip_through_windows_of_a_long_row_answers_what_trying_each_place_does() {
        // Rows longer than the skip's window, with candidates, true and
        // false, a `$` and multi-byte characters at and across its edges;
        // and texts longer than the window whose early rows are short, so
        // that a question whose `to` sits on an early row has a crossing
        // pattern's window run on past `to`'s row.
        let texts = [
            format!("{}foo", " ".repeat(200)),
            format!("{}foo bar\n{}a", "é".repeat(70), "x ".repeat(40)),
            format!("{}a\n{}a", "a ".repeat(50), "ba".repeat(40)),
            format!("{}ab x", "-".repeat(63)),
            "foob ".repeat(40),
            format!("x\nfoo{}x\nfoo", "é ".repeat(40)),
            format!("ax\nfo\n{}x\nfoo\na\n", "b".repeat(61)),
            format!("{}a\n{} a\n", "é".repeat(31), "a".repeat(70)),
            format!("{}x\n{}x\nfoo", "ab ".repeat(25), "é".repeat(40)),
        ];
        let patterns = [
            r"\<foo\>",
            r"\<a$",
            r"\<é\>",
            r"^\<x",
            r"\(ab\|a\)\>",
            r"\<..\>",
            r"a\n",
            r"x\nfoo",
            r"\n\<a\>",
        ];
        for text in &texts {
            let places: Vec<usize> = (0..=text.len())
                .filter(|&at| text.is_char_boundary(at))
                .collect();
            // The `to`s: each row's start and end, the text's end, and
            // every sixteenth place between, which keeps the test fast.
            let tos: Vec<usize> = places
                .iter()
                .copied()
                .enumerate()
                .filter(|&(i, at)| {
                    i % 16 == 0
                        || at == text.len()
                        || text[at..].starts_with('\n')
                        || text[..at].ends_with('\n')
                })
                .map(|(_, at)| at)
                .collect();
            for pieces in [vec![text.as_str()], text.split_inclusive(' ').collect()] {
                let haystack = Pieces::new(&pieces);
                for pattern in patterns {
                    let parsed = Pattern::parse(pattern).unwrap();
                    let sequence = parsed.branches()[0].sequence();
                    let mut compiled = RegexEngine.compile(sequence, false).unwrap();
                    let hir = super::of_sequence(sequence, super::Boundaries::Looks, false);
                    let mut each = super::vm::PikeVm::new(&hir, 1 << 20).unwrap();
                    for &to in &tos {
                        let end = if sequence.crosses_rows() {
                            haystack.len()
                        } else {
                            haystack.row_end(to)
                        };
                        for &from in places.iter().take_while(|&&from| from <= to) {
                            assert_eq!(
                                compiled.find(&haystack, &word, from, to),
                                each.find(&haystack, &word, from, to, end, &mut Some),
                                "{pattern:?} in {text:?} from {from} to {to}"
                            );
                        }
                    }
                }
            }
        }
    }

    /// Each pattern with `\n`, a text, and Vim 9.1's first match in it
    /// (`matchstrpos`, probed with `vim -Nu NONE`; Tables A to C of the
    /// phase's plan). Where it matters the text ends in a line feed, as
    /// each of Vim's lines does.
    const ACROSS_LINES_AS_IN_VIM: &[VimCase] = &[
        (r"foo\nbar", "x\nfoo\nbar", Some((2, 9))),
        (r"a\na", "a\na\na", Some((0, 3))),
        (r"\n\n", "a\n\n\nb\n\nc", Some((1, 3))),
        (r"\n", "a\nb\nc\n", Some((1, 2))),
        (r"b\na", "ab\nab\nab", Some((1, 4))),
        (r"b\n\+c", "ab\n\n\ncd\n", Some((1, 6))),
        (r"b\n\{2}c", "ab\n\ncd\n", Some((1, 5))),
        (r"b\(\n\|x\)c", "ab\ncd\n", Some((1, 4))),
        ("a\r\\nb", "a\r\nb\n", Some((0, 4))),
        (r"x*\n", "ab\ncd\n", Some((2, 3))),
        (r"x^\nbar", "x^\nbar\n", Some((0, 6))),
        (r"foo\n\<bar\>", "foo\nbar", Some((0, 7))),
        (r"foo\n\<bar\>", "foo\nbarx", None),
        (r"o\>\n", "foo\nbar", Some((2, 4))),
        (r"a\nb", "a\nc", None),
        // Table C: anchors beside `\n`, `\_^`, `\_$`, the `\_` classes and
        // collections that hold `\n`.
        (r"foo$\nbar", "foo\nbar\n", Some((0, 7))),
        (r"foo\n^bar", "foo\nbar\n", Some((0, 7))),
        (r"o\_$\_.b", "foo\nbar\n", Some((2, 5))),
        (r"o\n\_^b", "foo\nbar\n", Some((2, 5))),
        (r"o\_^b", "foo\nbar\n", None),
        (r"o\_$b", "foo\nbar\n", None),
        (r"\_d\+", "a1\n2b\n", Some((1, 4))),
        (r"\_D\+", "a1\n2b\n", Some((0, 1))),
        (r"\_w\+", "ab\ncd\n", Some((0, 6))),
        (r"\_S\+", "ab\ncd\n", Some((0, 6))),
        (r"\_W\+", "a!\n?b\n", Some((1, 4))),
        (r"\_s\+", "a b\nc\n", Some((1, 2))),
        (r"[^x\n]\+", "ab\ncd\n", Some((0, 2))),
        (r"[b\n]\+", "ab\ncd\n", Some((1, 3))),
        (r"\_[^x\n]\+", "ab\ncd\n", Some((0, 6))),
        (r"\_[\t-~]\+", "ab\ncd\n", Some((0, 6))),
        (r"[\t-~]\+", "ab\ncd\n", Some((0, 2))),
        (r"b\_.\{-}d", "ab\ncd\n", Some((1, 5))),
        // Tables A and B's `\_` forms, first matches.
        (r"\_s\+", "x  \n  y\n\nz\n", Some((1, 6))),
        (r"\_[^b]\+", "ab\ncd\n", Some((0, 1))),
        (r"\_.*", "ab\ncd\nef", Some((0, 8))),
        (r"x\_[a-z]*", "xa\nb\nx1", Some((0, 6))),
        (r"\_^bar", "foo\nbar", Some((4, 7))),
        (r"foo\_$", "foo\nbar", Some((0, 3))),
        (r"foo\_$\_s", "foo\nbar", Some((0, 4))),
        (r"[b\n]", "[b\n]", Some((1, 2))),
    ];

    /// One piece a character of `text`, so every place is a piece's
    /// boundary.
    fn one_a_character(text: &str) -> Vec<&str> {
        text.char_indices()
            .map(|(at, c)| &text[at..at + c.len_utf8()])
            .collect()
    }

    #[test]
    fn a_line_feed_in_a_pattern_matches_across_rows_as_in_vim() {
        for &(pattern, text, expected) in ACROSS_LINES_AS_IN_VIM {
            let pieces = one_a_character(text);
            let first_match = all(pattern, text).first().copied();
            assert_eq!(first_match, expected, "{pattern:?} in {text:?}, matches");
            let found = find(pattern, &pieces, 0, text.len()).map(|found| (found.start, found.end));
            assert_eq!(found, expected, "{pattern:?} in {text:?}, find");
        }
    }

    /// A pattern, a text, a direction, an offset, and Vim 9.1's answer
    /// (`/` and `?`, probed with `vim -Nu NONE`; Table A of the phase's
    /// plan): the match's start and end, and whether the search wrapped.
    type VimSearch = (
        &'static str,
        &'static str,
        bool,
        usize,
        (usize, usize, bool),
    );

    /// Searches across rows, as Vim 9.1 answers them.
    const SEARCHES_ACROSS_LINES_AS_IN_VIM: &[VimSearch] = &[
        (r"foo\nbar", "foo\nbar\nfoo\nbar", true, 0, (8, 15, false)),
        (r"foo\nbar", "foo\nbar\nfoo\nbar", true, 8, (0, 7, true)),
        (r"foo\nbar", "foo\nbar\nfoo\nbar", false, 0, (8, 15, true)),
        (r"foo\nbar", "foo\nbar\nfoo\nbar", false, 9, (8, 15, false)),
        (r"foo\nbar", "foo\nbar\nfoo\nbar", false, 8, (0, 7, false)),
        (r"a\na", "a\na\na", true, 0, (2, 5, false)),
        (r"a\na", "a\na\na", true, 2, (0, 3, true)),
        (r"a\na", "a\na\na", false, 4, (2, 5, false)),
        (r"a\na", "a\na\na", false, 2, (0, 3, false)),
        (r"\n\n", "a\n\n\nb\n\nc", true, 0, (2, 4, false)),
        (r"\n\n", "a\n\n\nb\n\nc", true, 2, (5, 7, false)),
        (r"\n\n", "a\n\n\nb\n\nc", true, 4, (1, 3, true)),
        (r"\n\n", "a\n\n\nb\n\nc", false, 3, (2, 4, false)),
        (r"\n\n", "a\n\n\nb\n\nc", false, 2, (1, 3, false)),
        (r"\n\n", "a\n\n\nb\n\nc", false, 0, (5, 7, true)),
        (r"\n", "a\nb\nc\n", true, 0, (3, 4, false)),
        (r"\n", "a\nb\nc\n", true, 2, (5, 6, false)),
        (r"\n", "a\nb\nc\n", true, 4, (1, 2, true)),
        (r"\n", "a\nb\nc\n", false, 2, (1, 2, false)),
        (r"\n", "a\nb\nc\n", false, 0, (5, 6, true)),
        (r"\n", "ab\n", true, 1, (2, 3, true)),
        // A row's last character may take several bytes.
        (r"\n", "é\nb\nc\n", true, 0, (4, 5, false)),
        (r"\n", "ab漢\n", true, 0, (5, 6, false)),
        (r"\n", "ab漢\n", true, 2, (5, 6, true)),
        (r"$", "aé", true, 0, (3, 3, false)),
        (r"$", "aé", true, 1, (3, 3, true)),
        (r"$", "é\ncd", true, 0, (5, 5, false)),
        (r"b\na", "ab\nab\nab", true, 0, (1, 4, false)),
        (r"b\na", "ab\nab\nab", true, 1, (4, 7, false)),
        (r"b\na", "ab\nab\nab", true, 4, (1, 4, true)),
        (r"b\na", "ab\nab\nab", false, 3, (1, 4, false)),
        (r"b\na", "ab\nab\nab", false, 1, (4, 7, true)),
        (r"b\|\n", "ab\ncd\n", true, 0, (1, 2, false)),
        (r"b\|\n", "ab\ncd\n", true, 1, (5, 6, false)),
        (r"b\|\n", "ab\ncd\n", false, 3, (1, 2, false)),
        (r"x\|", "ab\nc", true, 1, (3, 3, false)),
        (r"x\|", "ab\nc", false, 3, (1, 1, false)),
        (r"foo\n\<bar\>", "foo\nbar", true, 0, (0, 7, true)),
        (r"\_s\+", "x  \n  y\n\nz\n", true, 0, (1, 6, false)),
        (r"\_s\+", "x  \n  y\n\nz\n", true, 1, (4, 6, false)),
        (r"\_s\+", "x  \n  y\n\nz\n", true, 4, (7, 9, false)),
        (r"\_s\+", "x  \n  y\n\nz\n", true, 6, (8, 9, false)),
        (r"\_s\+", "x  \n  y\n\nz\n", true, 8, (10, 11, false)),
        (r"\_s\+", "x  \n  y\n\nz\n", true, 9, (1, 6, true)),
        (r"\_s\+", "x  \n  y\n\nz\n", false, 2, (1, 6, false)),
        (r"\_s\+", "x  \n  y\n\nz\n", false, 6, (4, 6, false)),
        (r"\_s\+", "x  \n  y\n\nz\n", false, 9, (8, 9, false)),
        (r"\_[^b]\+", "ab\ncd\n", true, 0, (2, 6, false)),
        (r"\_[^b]\+", "ab\ncd\n", true, 1, (3, 6, false)),
        (r"\_[^b]\+", "ab\ncd\n", true, 3, (0, 1, true)),
        (r"\_[^b]\+", "ab\ncd\n", false, 1, (0, 1, false)),
        (r"\_.*", "ab\ncd\nef", true, 0, (3, 8, false)),
        (r"\_.*", "ab\ncd\nef", true, 3, (6, 8, false)),
        (r"\_.*", "ab\ncd\nef", true, 6, (0, 8, true)),
        (r"\_.*", "ab\ncd\nef", false, 4, (3, 8, false)),
        (r"\_.*", "ab\ncd\nef", false, 1, (0, 8, false)),
        (r"x\_[a-z]*", "xa\nb\nx1", true, 0, (5, 6, false)),
        (r"x\_[a-z]*", "xa\nb\nx1", true, 5, (0, 6, true)),
        (r"o\>\n", "foo\nbar", true, 0, (2, 4, false)),
        (r"\_^bar", "foo\nbar", true, 0, (4, 7, false)),
        (r"foo\_$", "foo\nbar", true, 4, (0, 3, true)),
        (r"foo\_$\_s", "foo\nbar", true, 4, (0, 4, true)),
    ];

    #[test]
    fn a_search_across_rows_answers_as_in_vim() {
        for &(pattern, text, forward, offset, (start, stop, wrapped)) in
            SEARCHES_ACROSS_LINES_AS_IN_VIM
        {
            let expected = Searched::Found {
                start,
                stop,
                wrapped,
            };
            for pieces in [vec![text], one_a_character(text)] {
                assert_eq!(
                    search(
                        &mut RegexEngine,
                        pattern,
                        Case::default(),
                        &pieces,
                        &word,
                        forward,
                        offset
                    ),
                    Ok(expected),
                    "{pattern:?} in {text:?}, forward {forward} from {offset}"
                );
            }
        }
        assert_eq!(
            searched(r"foo\n\<bar\>", "foo\nbarx", true, 0),
            Searched::NotFound
        );
    }

    /// A pattern, a text, a range, and the matches Vim 9.1's `hlsearch`
    /// draws there (Table B of the phase's plan).
    type VimMatches = (
        &'static str,
        &'static str,
        usize,
        usize,
        &'static [(usize, usize)],
    );

    /// The matches in a range across rows, as Vim 9.1 draws them.
    const MATCHES_ACROSS_LINES_AS_IN_VIM: &[VimMatches] = &[
        (r"\n\n", "a\n\n\nb\n\nc", 0, 8, &[(1, 3), (5, 7)]),
        (r"a\na", "a\na\na", 0, 5, &[(0, 3)]),
        (r"a\na", "a\na\na", 2, 5, &[(2, 5)]),
        (r"b\na", "ab\nab\nab", 0, 8, &[(1, 4), (4, 7)]),
        (r"b\|\n", "ab\ncd\n", 0, 6, &[(1, 2), (2, 3), (5, 6)]),
        (r"bar\nbaz\nqux", "foo\nbar\nbaz\nqux", 8, 15, &[]),
        (r"bar\nbaz\nqux", "foo\nbar\nbaz\nqux", 4, 15, &[(4, 15)]),
        (r"\_[^b]\+", "ab\ncd\n", 0, 6, &[(0, 1), (2, 6)]),
        (
            r"\_s\+",
            "x  \n  y\n\nz\n",
            0,
            11,
            &[(1, 6), (7, 9), (10, 11)],
        ),
    ];

    #[test]
    fn the_matches_in_a_range_across_rows_are_those_vim_draws() {
        for &(pattern, text, start, stop, expected) in MATCHES_ACROSS_LINES_AS_IN_VIM {
            for pieces in [vec![text], one_a_character(text)] {
                let found: Vec<(usize, usize)> = matches(
                    &mut RegexEngine,
                    pattern,
                    Case::default(),
                    &pieces,
                    &word,
                    start,
                    stop,
                )
                .unwrap()
                .into_iter()
                .map(|found| (found.start, found.end))
                .collect();
                assert_eq!(found, expected, "{pattern:?} in {text:?} from {start}");
            }
        }
    }

    #[test]
    fn a_crossing_question_reads_past_to_only_while_a_match_may_go_on() {
        // A long text with no match: the threads that start by `to` die
        // where the text stops being `fo*\nbar`, so the walk steps over a
        // few bytes, not the text's length. `o*` leaves the matches'
        // length unbounded, so there is no jump: the walk tries each place.
        let text = format!("foo\nbaz{}", "x\n".repeat(50_000));
        let parsed = Pattern::parse(r"fo*\nbar").unwrap();
        let mut compiled = RegexEngine
            .compile(parsed.branches()[0].sequence(), false)
            .unwrap();
        assert_eq!(compiled.find(&Pieces::new(&[&text]), &word, 0, 3), None);
        let stepped = compiled.walked.as_ref().map(|walked| walked.stepped);
        assert!(
            stepped.is_some_and(|stepped| stepped <= 16),
            "the walk stepped over {stepped:?} bytes of {}",
            text.len()
        );
        // A match that starts by `to` is read to its end, rows later.
        let text = "foo\nbar\n";
        assert_eq!(find(r"fo*\nbar", &[text], 0, 0), Some(0..7));
    }

    #[test]
    fn a_pattern_with_a_word_boundary_too_large_to_compile_is_refused() {
        let parsed = Pattern::parse(r"\<\(\(.\{1000}\)\{1000}\)\{1000}\>").unwrap();
        let refusal = RegexEngine
            .compile(parsed.branches()[0].sequence(), false)
            .err()
            .map(|refusal| refusal.reason().to_owned());
        assert_eq!(
            refusal.as_deref(),
            Some("E363: pattern uses more memory than 'maxmempattern'")
        );
    }

    /// A row of [`CASE_AS_IN_VIM`]: the pattern, the text, `ignorecase`,
    /// `smartcase`, and the match's start and stop.
    type CaseRow = (&'static str, &'static str, bool, bool, (usize, usize));

    /// Vim 9.1's answers to searches that fold or keep case (Table C of the
    /// phase's plan): the pattern, the text, whether `ignorecase` and
    /// `smartcase` are on, and the match a forward search from 0 answers.
    const CASE_AS_IN_VIM: &[CaseRow] = &[
        // An upper-case letter counts for `smartcase` in a collection, and
        // after `\_` a `[` does: the `F` after it is the pattern's.
        ("[A-Z]oo", ". xoo Foo", true, true, (6, 9)),
        (r"\_[F]oo", ". foo Foo", true, true, (6, 9)),
        // The letter of `\S`, `\W` and `\<` is no upper case, but `A` is.
        (r"\Soo", ". xOO Foo", true, true, (2, 5)),
        (r"\Woo", ". -OO -oo", true, true, (2, 5)),
        (r"\Woo", ". -OO -oo", false, false, (6, 9)),
        (r"\<A", ". a A", true, true, (4, 5)),
        // Beyond ASCII: a capital counts, and folding finds every case.
        ("É", "é É", true, true, (3, 5)),
        ("é", "xÉ é", true, true, (1, 3)),
        // Unicode simple case folding: the Kelvin sign, the capital sharp
        // s, the long s.
        ("k", "x \u{212a} k", true, false, (2, 5)),
        ("ß", "x \u{1e9e} ß", true, false, (2, 5)),
        ("s", "x \u{17f} s", true, false, (2, 4)),
        // A collection is folded, and before it is negated.
        ("[a-c]", "x B", true, false, (2, 3)),
        ("[^a-c]", "B x", true, false, (1, 2)),
        // `\c` folds a pattern the walk searches, with its word boundaries.
        (r"\<foo\>\c", "food FOO", false, false, (5, 8)),
        (r"\<FOO\>", "food foo", true, false, (5, 8)),
        (r"x\nY\c", "a x\ny", false, false, (2, 5)),
    ];

    #[test]
    fn case_folds_as_in_vim() {
        for &(pattern, text, ignore, smart, (start, stop)) in CASE_AS_IN_VIM {
            let case = Case { ignore, smart };
            let expected = Searched::Found {
                start,
                stop,
                wrapped: false,
            };
            for pieces in [vec![text], one_a_character(text)] {
                let answer = search(&mut RegexEngine, pattern, case, &pieces, &word, true, 0);
                assert_eq!(answer, Ok(expected), "{pattern:?} in {text:?}");
            }
        }
    }
}
