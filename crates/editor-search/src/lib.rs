//! Search within a text: which match of a pattern a search answers, and
//! the matches in a stretch of it.
//!
//! [`search`] and [`matches()`] are what the editor asks: a pattern as the
//! user typed it, a text as the pieces it is held in, and the text's word
//! class, in; a match, or the matches in a range, out. Each parses and
//! compiles its pattern for the call; [`CompiledPattern`] is a pattern
//! compiled once and asked of many texts, as a search of many files asks
//! it. A pattern is parsed
//! here, by our own parser of a subset of Vim's syntax ([`pattern`]).
//! What a branch of it matches at a place is an [`Engine`]'s to say, the
//! port a regex library fills; which match a search answers is decided
//! here, once. The crate has no dependencies and knows nothing about Lean
//! or about the rope.
//!
//! # The rule of which match
//!
//! It is Vim 9.1's under its default options: `cpoptions` holds `c`,
//! `wrapscan` is on, and `magic` is on. Case is the caller's [`Case`]
//! (Vim's `ignorecase` and `smartcase`), unless the pattern says with `\c`
//! or `\C` ([`Pattern::folds`]): a search that folds case hands its
//! engine `fold` for each branch ([`Engine::compile`]), and the engine
//! matches each letter in every case of its simple case folding.
//!
//! - **A search walks the text row by row.** Each row is walked from its
//!   own start: the first match is the leftmost-first match from the
//!   row's start; each next one is the leftmost-first match from where the
//!   one before it stopped, or one character further when that one was
//!   empty, only while that place is before the row's end. A match that
//!   reaches its row's end ends the row's walk, as Vim's `searchit()`
//!   does, so `x\|` in `ab\nc` has no search match at `2`. A match that
//!   runs past its row's end (it holds a line feed, through `\n`) ends the
//!   row's walk too, and the next row is walked from its own start, so the
//!   search matches of two rows may overlap (`a\na` in `a\na\na` has
//!   `0..3` and `2..5`).
//! - **The matches in a range are one walk.** From the start of the row
//!   that holds the range's start, each next match is the leftmost-first
//!   one from where the one before stopped (one character further after an
//!   empty one), across rows, with no stop at a row's end: what Vim's
//!   `hlsearch` draws. So `\n\n` in `a\n\n\nb` draws `1..3` and not `2..4`,
//!   which a search finds.
//! - **`\<` and `\>` are the engine's to check**, anywhere in a branch or a
//!   group, with the word class the caller hands in, which the walk passes
//!   to every [`Compiled::find`]. The engine decides them inside its own
//!   search, so a branch whose end could match fewer characters backtracks
//!   to a word's end as Vim's does (`\<x.*\>` on `xy z!` is `0..4`). A word
//!   starts at a place when the character there is a word character and
//!   the one before is not, or there is none; a word ends there when the
//!   character before is one and the one there is not, or there is none
//!   ([`Pieces::word_starts_at`], [`Pieces::word_ends_at`]).
//! - **Top-level alternatives are asked one by one**: the leftmost match
//!   wins, and of two that start together the earlier alternative's.
//! - **Forward from `p`**: the first search match that starts after `p`,
//!   walking `p`'s row from its start and then the rows below, so a match
//!   that starts at or before `p` is passed over and the walk goes on from
//!   its end (`cpo-c`: `abab` in `abababab` from 0 answers 4). A match
//!   that starts at the end of a row that is not empty counts as starting
//!   on that row's last character, so `n` on `$` moves on rather than
//!   sticking at the row's end (Vim: "otherwise `/$` will get stuck on end
//!   of line"). When none starts after `p`, the text's first match, marked
//!   wrapped.
//! - **Backward from `p`**: the last search match that starts before `p`,
//!   walking each row from its start, from `p`'s row upward. When there is
//!   none, the text's last match, marked wrapped.
//! - **By a match's end** (a [`Seek`] with `by_end`, Vim's `SEARCH_END`,
//!   which its `e` offset searches with): forward from `p`, the first
//!   search match on `p`'s row whose last character is after `p` (or that
//!   runs past the row), else the first of the rows below, else the text's
//!   first, wrapped; so a match under `p` counts while its end is ahead,
//!   and `aa` in `aaaaaa` from 1 answers `2..4`. Backward from `p`, the
//!   last match whose last character is before `p` (its end at or before
//!   `p`), each row walked from its start while its matches end there,
//!   from `p`'s row upward, else the text's last, wrapped. An empty match's
//!   last character is the one before it.
//! - **From outside the text** (a [`Seek`] from none, where Vim's search
//!   starts once an offset's subtraction runs off the text): forward, the
//!   text's first match; backward, its last; neither marked wrapped.
//! - **Matches in a range**: the matches of the one walk that start at or
//!   after its start and before its stop, in order, walked from its
//!   start's row start (`aa` in `aaaa` from 1 answers only `2..4`).
//!
//! **What each engine call is asked.** Every call names a span `from..=to`
//! that a match must start in. For a sequence that does not cross rows
//! ([`Sequence::crosses_rows`]), an engine may stop looking at the end of
//! the row that holds `to`; for one that does, a match that starts by `to`
//! may end on any later row, and the engine reads on only as far as such a
//! match can still go. A backward search and the walk of a row ask spans
//! within one row, so a backward search over a large text asks each row
//! once and costs no more than a scan of the rows it walks, and the
//! matches that start there; a forward search asks once a match it passes
//! on the offset's row, and once more for the rows below.
//!
//! # Where an addition goes
//!
//! | Addition | Where | Pinned by |
//! |---|---|---|
//! | A piece of syntax | [`pattern`]: the parser and the tree, an [`pattern::Atom`] variant for a new kind of atom | The parser's tests, on the module docs' table; the adapter's own tests for what it matches |
//! | A rule of which match a search answers | [`search`], [`matches()`] | The tests here, on [`Literal`] and on engines written in them |
//! | A question asked of many texts with one pattern | A method of [`CompiledPattern`], which compiles each branch once | The tests here, on an engine that counts what it compiles |
//! | A rule every engine keeps about what a literal matches, or about what a word boundary (`\<`, `\>`) matches | A property of [`contract`] | Its own tests, on the fake and on engines written to break it |
//!
//! # The fake and the contract
//!
//! [`Literal`] is the port's fake, and everything above the port is tested
//! on it: it compiles a branch that is a run of literal characters and
//! word boundaries, deciding each boundary with the class it is handed,
//! and refuses any other. [`contract::check`] is what a real adapter is
//! held to: it passes on the fake in this crate's tests, and each real
//! adapter runs it in its own. Its cases are literal, with word boundaries
//! among the characters in its word properties, since the fake answers no
//! other; what only a regex shows is pinned by the adapter's own tests.

pub mod contract;
pub mod pattern;
mod pieces;
mod rule;

use std::ops::Range;

pub use pattern::{Pattern, Sequence, has_uppercase};
pub use pieces::Pieces;
pub use rule::{CompiledPattern, Searched, Seek, matches, search, search_from};

/// How a search treats case when its pattern says nothing of it (no `\c`
/// or `\C`): Vim's `ignorecase` and `smartcase`. The default keeps case,
/// as Vim's default options do.
#[derive(Debug, Default, Clone, Copy, PartialEq, Eq)]
pub struct Case {
    /// Whether case is folded: Vim's `ignorecase`.
    pub ignore: bool,
    /// Whether, with `ignore`, a pattern that holds an upper-case letter
    /// keeps case ([`has_uppercase`]): Vim's `smartcase`. Alone it does
    /// nothing.
    pub smart: bool,
}

/// The port: what compiles a sequence of a pattern into something that
/// finds it in a text.
pub trait Engine {
    /// A compiled sequence.
    type Compiled: Compiled;

    /// Compiles `sequence`, a whole top-level branch, its `\<` and `\>`
    /// among its items, or refuses it with a sentence for the user. With
    /// `fold`, each character of it matches every character of the same
    /// simple case folding (`a` and `A`, `é` and `É`), a collection is
    /// folded before it is negated, and the classes (`.`, `\s`, `\d`,
    /// `\w` and the rest) are as they are; without it, case is kept.
    fn compile(&mut self, sequence: &Sequence, fold: bool) -> Result<Self::Compiled, Refusal>;
}

/// A compiled sequence: what finds it in a text.
pub trait Compiled {
    /// The leftmost-first match that starts in `from..=to`, or none.
    ///
    /// `from` and `to` are positions of `haystack` (byte offsets at
    /// character boundaries), and `from <= to`. The match may end after
    /// `to`. `^` and `$` see the text outside the span: `^` at `from` holds
    /// only at a row's start. When the compiled sequence does not cross
    /// rows ([`Sequence::crosses_rows`]), no match holds a line feed, so an
    /// engine may stop looking at the end of the row that holds `to`; when
    /// it does, a match that starts by `to` may end on any later row, and
    /// the engine reads on only as far as such a match may still go.
    ///
    /// `word` is the text's word class. The engine decides
    /// [`pattern::Atom::WordStart`] and [`pattern::Atom::WordEnd`] with it,
    /// wherever they sit, inside its own search, as
    /// [`Pieces::word_starts_at`] and [`Pieces::word_ends_at`] state them;
    /// they too see the text outside the span.
    fn find(
        &mut self,
        haystack: &Pieces<'_>,
        word: &dyn Fn(char) -> bool,
        from: usize,
        to: usize,
    ) -> Option<Range<usize>>;
}

/// The fake engine: it compiles a sequence that is a run of literal
/// characters and word boundaries (`\<`, `\>`), each once and with no
/// anchor, and refuses any other with [`Literal::REFUSAL`]. What it
/// compiles finds the run where it occurs and every boundary holds, across
/// the pieces' boundaries. A run may hold a line feed (`\n`), and a match
/// of it then runs past its row. Folded, it compares each character's
/// lower case where that is one character ([`fold_char`]), and the
/// character itself where it is not.
///
/// It is public, not `cfg(test)`, so the tests of any crate above the port
/// run on it.
#[derive(Debug, Default, Clone, Copy)]
pub struct Literal;

impl Literal {
    /// Why it refuses a sequence that is not a literal run.
    pub const REFUSAL: &str = "the literal engine compiles a run of literal characters only";
}

/// A run of literal characters and word boundaries, compiled by
/// [`Literal`].
#[derive(Debug, Clone)]
pub struct LiteralRun {
    /// The characters, folded when `fold`.
    text: Vec<char>,
    /// Each word boundary: the index in `text` of the character it sits
    /// before, and whether it is a start (`\<`) or an end (`\>`).
    words: Vec<(usize, bool)>,
    /// Whether case is folded.
    fold: bool,
}

/// `c` as the fake folds it: its lower case where that is one character,
/// and `c` itself where it is not.
pub fn fold_char(c: char) -> char {
    let mut lower = c.to_lowercase();
    match (lower.next(), lower.next()) {
        (Some(one), None) => one,
        _ => c,
    }
}

impl Engine for Literal {
    type Compiled = LiteralRun;

    fn compile(&mut self, sequence: &Sequence, fold: bool) -> Result<LiteralRun, Refusal> {
        let refused = || Refusal::new(Self::REFUSAL);
        if sequence.row_start() || sequence.row_end() {
            return Err(refused());
        }
        let mut run = LiteralRun {
            text: Vec::new(),
            words: Vec::new(),
            fold,
        };
        for item in sequence.items() {
            if item.repeat() != pattern::Repeat::ONCE {
                return Err(refused());
            }
            match item.atom() {
                pattern::Atom::Char(c) => run.text.push(if fold { fold_char(*c) } else { *c }),
                pattern::Atom::WordStart => run.words.push((run.text.len(), true)),
                pattern::Atom::WordEnd => run.words.push((run.text.len(), false)),
                _ => return Err(refused()),
            }
        }
        Ok(run)
    }
}

impl Compiled for LiteralRun {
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
        // The characters from `from` to the end of the row that holds
        // `to` when the run holds no line feed, so no occurrence that
        // starts by `to` goes further; when it holds one, to `to` and as
        // many bytes past it as the run's characters can take.
        let end = if self.text.contains(&'\n') {
            to.saturating_add(4 * self.text.len()).min(haystack.len())
        } else {
            haystack.row_end(to)
        };
        let window: Vec<(usize, char)> = haystack
            .chars_from(from)
            .take_while(|&(at, _)| at < end)
            .collect();
        // The place after each character of the window, and the window's
        // end after the last.
        let place = |index: usize| window.get(index).map_or(end, |&(at, _)| at);
        let fold = self.fold;
        // Each place a match may start: every character's, and the row's
        // end, where an empty run may match.
        (0..=window.len())
            .take_while(|&index| place(index) <= to)
            .find(|&index| {
                let have = window[index..]
                    .iter()
                    .map(|&(_, c)| if fold { fold_char(c) } else { c })
                    .take(self.text.len());
                have.eq(self.text.iter().copied())
                    && self.words.iter().all(|&(offset, start)| {
                        let at = place(index + offset);
                        if start {
                            haystack.word_starts_at(word, at)
                        } else {
                            haystack.word_ends_at(word, at)
                        }
                    })
            })
            .map(|index| place(index)..place(index + self.text.len()))
    }
}

/// Why a pattern, or an engine asked to compile it, gave no search: a
/// sentence for the user, as the echo area says it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Refusal {
    /// The sentence.
    reason: String,
}

impl Refusal {
    /// A refusal that says `reason`.
    pub fn new(reason: impl Into<String>) -> Self {
        Self {
            reason: reason.into(),
        }
    }

    /// The sentence.
    pub fn reason(&self) -> &str {
        &self.reason
    }
}

impl std::fmt::Display for Refusal {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str(&self.reason)
    }
}

impl std::error::Error for Refusal {}
