//! The rule of which match a search answers (the crate docs, "The rule of
//! which match"), over an engine of the port.

use std::ops::Range;

use crate::{Case, Compiled, Engine, Pattern, Pieces, Refusal};

/// What a search answers.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Searched {
    /// A match from `start` to `stop`, byte offsets; `wrapped` when the
    /// search went past the text's end (forward) or its start (backward)
    /// to find it.
    Found {
        /// Where the match starts.
        start: usize,
        /// Where it stops.
        stop: usize,
        /// Whether the search wrapped round the text to find it.
        wrapped: bool,
    },
    /// The pattern matches nowhere in the text.
    NotFound,
}

/// Where a search starts, which way it goes and what of a match it counts
/// (the crate docs, "The rule of which match").
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Seek {
    /// Forward when true, backward otherwise.
    pub forward: bool,
    /// The byte offset the search starts from; none for outside the text,
    /// before its start forward and past its end backward, where Vim's
    /// search starts once an offset's subtraction runs off an end.
    pub from: Option<usize>,
    /// Whether a match counts by its last character rather than by its
    /// start, as Vim's search for an `e` offset does (`SEARCH_END`).
    pub by_end: bool,
}

/// Why an offset was refused: it is not a position of the text.
const NOT_A_POSITION: &str = "the offset is not a position in the text";
/// Why a range was refused: it is not two positions in order.
const NOT_A_RANGE: &str = "the range is not two positions in order";

/// The match of `pattern` that a search from `offset` answers in the text
/// made of `pieces`, forward or backward: the crate docs' rule, with case
/// as `case` and the pattern's `\c` or `\C` say ([`Pattern::folds`]), and
/// `word` the text's word class, which the engine is handed for `\<` and
/// `\>`.
///
/// Refused when the pattern does not parse, when `engine` refuses one of
/// its branches, or when `offset` is not a position of the text (past its
/// end, or inside a character).
pub fn search(
    engine: &mut impl Engine,
    pattern: &str,
    case: Case,
    pieces: &[&str],
    word: &dyn Fn(char) -> bool,
    forward: bool,
    offset: usize,
) -> Result<Searched, Refusal> {
    let seek = Seek {
        forward,
        from: Some(offset),
        by_end: false,
    };
    search_from(engine, pattern, case, pieces, word, seek)
}

/// The match of `pattern` that a search as `seek` says answers in the text
/// made of `pieces`: from an offset or from outside the text, forward or
/// backward, counting a match by its start or by its end (the crate docs'
/// rule), with case and `word` as for [`search`].
///
/// Refused as [`search`] is, the offset being `seek`'s when it has one.
pub fn search_from(
    engine: &mut impl Engine,
    pattern: &str,
    case: Case,
    pieces: &[&str],
    word: &dyn Fn(char) -> bool,
    seek: Seek,
) -> Result<Searched, Refusal> {
    let mut compiled = CompiledPattern::with_case(engine, pattern, case)?;
    let haystack = Pieces::new(pieces);
    let mut walk = Walk::new(&mut compiled.branches, &haystack, word);
    let answer = match seek.from {
        Some(offset) if !haystack.is_position(offset) => {
            return Err(Refusal::new(NOT_A_POSITION));
        }
        Some(offset) if seek.forward => walk.forward(offset, seek.by_end),
        Some(offset) if seek.by_end => walk.backward_by_end(offset),
        Some(offset) => walk.backward(offset),
        None => walk.outside(seek.forward),
    };
    Ok(match answer {
        Some((found, wrapped)) => Searched::Found {
            start: found.start,
            stop: found.end,
            wrapped,
        },
        None => Searched::NotFound,
    })
}

/// The matches of `pattern` in the text made of `pieces` that start at or
/// after `start` and before `stop`, in order: the crate docs' rule, with
/// case as `case` and the pattern say, as for [`search`], and `word` the
/// text's word class, which the engine is handed for `\<` and `\>`.
///
/// Refused when the pattern does not parse, when `engine` refuses one of
/// its branches, or when `start` and `stop` are not two positions of the
/// text in order.
pub fn matches(
    engine: &mut impl Engine,
    pattern: &str,
    case: Case,
    pieces: &[&str],
    word: &dyn Fn(char) -> bool,
    start: usize,
    stop: usize,
) -> Result<Vec<Range<usize>>, Refusal> {
    CompiledPattern::with_case(engine, pattern, case)?.matches(pieces, word, start, stop)
}

/// A pattern parsed and compiled once, to be asked of many texts: what a
/// search of many files compiles before it reads the first, so its engine
/// compiles each branch once a search, not once a text.
pub struct CompiledPattern<C> {
    /// The pattern's top-level branches, in order, each compiled.
    branches: Vec<Branch<C>>,
    /// Whether a match of the pattern may hold a line feed.
    crosses_rows: bool,
}

impl<C: Compiled> CompiledPattern<C> {
    /// `pattern` parsed, and each of its top-level branches compiled by
    /// `engine`, case kept unless the pattern says `\c`. Refused when the
    /// pattern does not parse, or when `engine` refuses one of its
    /// branches.
    pub fn new<E: Engine<Compiled = C>>(engine: &mut E, pattern: &str) -> Result<Self, Refusal> {
        Self::with_case(engine, pattern, Case::default())
    }

    /// `pattern` parsed, and each of its top-level branches compiled by
    /// `engine`, folding case when `case` and the pattern's `\c` or `\C`
    /// say to ([`Pattern::folds`]). Refused as [`CompiledPattern::new`].
    pub fn with_case<E: Engine<Compiled = C>>(
        engine: &mut E,
        pattern: &str,
        case: Case,
    ) -> Result<Self, Refusal> {
        let typed = pattern;
        let pattern = Pattern::parse(typed)?;
        let fold = pattern.folds(typed, case);
        let branches = pattern
            .branches()
            .iter()
            .map(|branch| {
                Ok(Branch {
                    compiled: engine.compile(branch.sequence(), fold)?,
                })
            })
            .collect::<Result<_, Refusal>>()?;
        Ok(Self {
            branches,
            crosses_rows: pattern.crosses_rows(),
        })
    }

    /// Whether a match of the pattern may hold a line feed, and so run
    /// past its row ([`Pattern::crosses_rows`]): what a search that decides
    /// a row at a time refuses.
    pub fn crosses_rows(&self) -> bool {
        self.crosses_rows
    }

    /// The matches of the pattern in the text made of `pieces` that start
    /// at or after `start` and before `stop`, in order: what [`matches()`]
    /// answers, with nothing compiled again.
    ///
    /// Refused when `start` and `stop` are not two positions of the text
    /// in order.
    pub fn matches(
        &mut self,
        pieces: &[&str],
        word: &dyn Fn(char) -> bool,
        start: usize,
        stop: usize,
    ) -> Result<Vec<Range<usize>>, Refusal> {
        let haystack = Pieces::new(pieces);
        if start > stop || !haystack.is_position(start) || !haystack.is_position(stop) {
            return Err(Refusal::new(NOT_A_RANGE));
        }
        Ok(Walk::new(&mut self.branches, &haystack, word).within(start, stop))
    }
}

/// A top-level branch, compiled.
struct Branch<C> {
    /// The branch, as the engine compiled it.
    compiled: C,
}

/// The walk of a pattern's matches over one text.
struct Walk<'h, 'a, 'b, C> {
    /// The text.
    haystack: &'h Pieces<'a>,
    /// The text's word class.
    word: &'h dyn Fn(char) -> bool,
    /// The pattern's top-level branches, in order, compiled.
    branches: &'b mut [Branch<C>],
}

impl<'h, 'a, 'b, C: Compiled> Walk<'h, 'a, 'b, C> {
    /// The walk of the compiled `branches` over `haystack`.
    fn new(
        branches: &'b mut [Branch<C>],
        haystack: &'h Pieces<'a>,
        word: &'h dyn Fn(char) -> bool,
    ) -> Self {
        Self {
            haystack,
            word,
            branches,
        }
    }

    /// The next match of the walk from `at` whose start is at most `to`:
    /// the leftmost of the branches' answers, the earlier branch's on a
    /// tie, each branch's answer being the engine's, which has decided its
    /// word boundaries with the walk's word class.
    fn next(&mut self, at: usize, to: usize) -> Option<Range<usize>> {
        let haystack = self.haystack;
        let word = self.word;
        let mut best: Option<Range<usize>> = None;
        for branch in self.branches.iter_mut() {
            // A later branch wins only by starting before the best so far.
            let limit = match &best {
                Some(found) if found.start == at => break,
                Some(found) => previous(haystack, found.start),
                None => to,
            };
            let Some(candidate) = branch.compiled.find(haystack, word, at, limit) else {
                continue;
            };
            // An answer outside what was asked is taken for none, so the
            // walk always moves on.
            let sound = at <= candidate.start
                && candidate.start <= limit
                && candidate.start <= candidate.end
                && candidate.end <= haystack.len();
            if sound {
                best = Some(candidate);
            }
        }
        best
    }

    /// Where the walk goes on after `found`: from its end, or one character
    /// further when it is empty.
    fn after(&self, found: &Range<usize>) -> usize {
        if found.is_empty() {
            next(self.haystack, found.end)
        } else {
            found.end
        }
    }

    /// Where a row's search walk goes on after `found`, which starts on
    /// the row that ends at `row_end`: [`Walk::after`] it, while that is
    /// before the row's end; none once a match reaches the row's end or
    /// runs past it, which ends the row's walk, as Vim's does.
    fn goes_on(&self, found: &Range<usize>, row_end: usize) -> Option<usize> {
        let at = self.after(found);
        (at < row_end).then_some(at)
    }

    /// Whether a match that starts at `start` starts after `offset`, as a
    /// forward search counts it: a match that starts at the end of a row
    /// that is not empty counts as starting on that row's last character,
    /// so `$` does not hold a search there.
    fn after_offset(&self, start: usize, offset: usize) -> bool {
        let haystack = self.haystack;
        let at_a_rows_end = haystack.row_end(start) == start && haystack.row_start(start) < start;
        let start = if at_a_rows_end {
            previous(haystack, start)
        } else {
            start
        };
        start > offset
    }

    /// Whether `found`, which starts on `offset`'s row, which ends at
    /// `row_end`, counts as after `offset` for a search forward: by its
    /// start ([`Walk::after_offset`]), or, `by_end`, when its last character
    /// is after `offset` or it runs past the row (Vim's `SEARCH_END`, whose
    /// test is the match's last byte against the end of `offset`'s
    /// character). An empty match's last character is the one before it.
    fn counts_after(
        &self,
        found: &Range<usize>,
        offset: usize,
        row_end: usize,
        by_end: bool,
    ) -> bool {
        if by_end {
            found.end > next(self.haystack, offset) || found.end > row_end
        } else {
            self.after_offset(found.start, offset)
        }
    }

    /// The first search match that counts as after `offset`
    /// ([`Walk::counts_after`]): `offset`'s row walked from its start, then
    /// the first match of the rows below; or else the text's first match,
    /// wrapped.
    fn forward(&mut self, offset: usize, by_end: bool) -> Option<(Range<usize>, bool)> {
        let len = self.haystack.len();
        let row_end = self.haystack.row_end(offset);
        let mut at = self.haystack.row_start(offset);
        while let Some(found) = self.next(at, len) {
            // A match past the row's end is the first match of its row, as
            // the leftmost from `at`.
            if found.start > row_end || self.counts_after(&found, offset, row_end, by_end) {
                return Some((found, false));
            }
            match self.goes_on(&found, row_end) {
                Some(next) => at = next,
                None => {
                    // The row's walk has ended: the first match of the
                    // rows below, if there are any.
                    if row_end < len
                        && let Some(found) = self.next(row_end + 1, len)
                    {
                        return Some((found, false));
                    }
                    break;
                }
            }
        }
        // No match counts as after `offset`, so the text's first match, if
        // any, is on its row or above.
        if by_end {
            self.next(0, len).map(|found| (found, true))
        } else {
            // It starts at or before `offset`, or at the end of its row just
            // after it.
            self.wrap_forward(offset)
        }
    }

    /// The text's first match, wrapped, which starts at or before `offset`,
    /// or at the end of `offset`'s row when that is one character after it
    /// (a match there counts as starting at `offset`).
    fn wrap_forward(&mut self, offset: usize) -> Option<(Range<usize>, bool)> {
        let haystack = self.haystack;
        let limit = if offset < haystack.len() && haystack.row_end(offset) == next(haystack, offset)
        {
            next(haystack, offset)
        } else {
            offset
        };
        self.next(0, limit).map(|found| (found, true))
    }

    /// The last match that starts before `offset`, walking rows upward
    /// from its row, or else the text's last match, wrapped.
    fn backward(&mut self, offset: usize) -> Option<(Range<usize>, bool)> {
        if offset > 0 {
            let before = previous(self.haystack, offset);
            if let Some(found) = self.last(before, 0) {
                return Some((found, false));
            }
        }
        // No match starts before `offset`, so the text's last match, if
        // any, is on its row or below.
        let floor = self.haystack.row_start(offset);
        self.last(self.haystack.len(), floor)
            .map(|found| (found, true))
    }

    /// The last search match whose last character is before `offset`
    /// (its end at or before it, Vim's `SEARCH_END` backward): the rows
    /// walked from `offset`'s upward, each from its start while its matches
    /// end at or before `offset`; or else the text's last match, wrapped.
    fn backward_by_end(&mut self, offset: usize) -> Option<(Range<usize>, bool)> {
        let mut row = self.haystack.row_start(offset);
        loop {
            let row_end = self.haystack.row_end(row);
            let mut at = Some(row);
            let mut last = None;
            while let Some(from) = at {
                let Some(found) = self.next(from, row_end) else {
                    break;
                };
                if found.end > offset {
                    break;
                }
                at = self.goes_on(&found, row_end);
                last = Some(found);
            }
            if let Some(found) = last {
                return Some((found, false));
            }
            if row == 0 {
                break;
            }
            // The row above ends at the line feed before this one.
            row = self.haystack.row_start(row - 1);
        }
        self.last(self.haystack.len(), 0).map(|found| (found, true))
    }

    /// A search from outside the text: forward from before its start, the
    /// text's first match, and backward from past its end, its last; never
    /// wrapped, by start or by end alike.
    fn outside(&mut self, forward: bool) -> Option<(Range<usize>, bool)> {
        let len = self.haystack.len();
        let found = if forward {
            self.next(0, len)
        } else {
            self.last(len, 0)
        };
        found.map(|found| (found, false))
    }

    /// The last search match that starts at or before `to`, walking each
    /// row from its start, from `to`'s row upward, and no row that starts
    /// before `floor`.
    fn last(&mut self, mut to: usize, floor: usize) -> Option<Range<usize>> {
        let mut row = self.haystack.row_start(to);
        loop {
            let row_end = self.haystack.row_end(row);
            let mut at = Some(row);
            let mut last = None;
            while let Some(from) = at.filter(|&from| from <= to) {
                let Some(found) = self.next(from, to) else {
                    break;
                };
                at = self.goes_on(&found, row_end);
                last = Some(found);
            }
            if last.is_some() {
                return last;
            }
            if row == 0 || row <= floor {
                return None;
            }
            // The row above ends at the line feed before this one.
            to = row - 1;
            row = self.haystack.row_start(to);
        }
    }

    /// The matches that start in `start..stop`, walked from `start`'s row
    /// start: one walk across rows, with no stop at a row's end (the
    /// crate docs, "The matches in a range are one walk").
    fn within(&mut self, start: usize, stop: usize) -> Vec<Range<usize>> {
        let mut found = Vec::new();
        if stop <= start {
            return found;
        }
        let to = previous(self.haystack, stop);
        let mut at = self.haystack.row_start(start);
        while at <= to {
            let Some(next) = self.next(at, to) else {
                break;
            };
            at = self.after(&next);
            if next.start >= start {
                found.push(next);
            }
        }
        found
    }
}

/// The position one character after `at`; one past the text's end at its
/// end.
fn next(haystack: &Pieces<'_>, at: usize) -> usize {
    at + haystack.char_at(at).map_or(1, char::len_utf8)
}

/// The position one character before `at`, which is after the text's
/// start.
fn previous(haystack: &Pieces<'_>, at: usize) -> usize {
    at - haystack.char_before(at).map_or(1, char::len_utf8)
}

#[cfg(test)]
mod tests {
    use std::cell::RefCell;
    use std::ops::Range;
    use std::rc::Rc;

    use super::{CompiledPattern, Searched, Seek, matches, search, search_from};
    use crate::{Case, Compiled, Engine, Literal, LiteralRun, Pieces, Refusal, Sequence};

    /// The text's word class, as `editor-text` states it: an ASCII letter
    /// or digit, `_`, or any character from U+0080 up.
    fn word(c: char) -> bool {
        c.is_ascii_alphanumeric() || c == '_' || u32::from(c) >= 0x80
    }

    /// A search forward from `offset` in `text`, cut into `pieces` pieces
    /// of about equal length.
    fn forward(pattern: &str, text: &str, offset: usize) -> Searched {
        search(
            &mut Literal,
            pattern,
            Case::default(),
            &cut(text, 3),
            &word,
            true,
            offset,
        )
        .unwrap()
    }

    /// A search backward from `offset` in `text`.
    fn backward(pattern: &str, text: &str, offset: usize) -> Searched {
        search(
            &mut Literal,
            pattern,
            Case::default(),
            &cut(text, 3),
            &word,
            false,
            offset,
        )
        .unwrap()
    }

    /// A search of `text` as `seek` says, cut into pieces as [`forward`]
    /// cuts it.
    fn sought(pattern: &str, text: &str, seek: Seek) -> Searched {
        search_from(
            &mut Literal,
            pattern,
            Case::default(),
            &cut(text, 3),
            &word,
            seek,
        )
        .unwrap()
    }

    /// A search forward from `offset` by the matches' ends.
    fn forward_by_end(pattern: &str, text: &str, offset: usize) -> Searched {
        sought(
            pattern,
            text,
            Seek {
                forward: true,
                from: Some(offset),
                by_end: true,
            },
        )
    }

    /// A search backward from `offset` by the matches' ends.
    fn backward_by_end(pattern: &str, text: &str, offset: usize) -> Searched {
        sought(
            pattern,
            text,
            Seek {
                forward: false,
                from: Some(offset),
                by_end: true,
            },
        )
    }

    /// The matches in `start..stop` of `text`.
    fn within(pattern: &str, text: &str, start: usize, stop: usize) -> Vec<(usize, usize)> {
        matches(
            &mut Literal,
            pattern,
            Case::default(),
            &cut(text, 3),
            &word,
            start,
            stop,
        )
        .unwrap()
        .into_iter()
        .map(|found| (found.start, found.end))
        .collect()
    }

    /// `text` cut at character boundaries into `count` pieces or fewer.
    fn cut(text: &str, count: usize) -> Vec<&str> {
        let size = text.len().div_ceil(count).max(1);
        let mut pieces = Vec::new();
        let mut start = 0;
        while start < text.len() {
            let mut end = (start + size).min(text.len());
            while !text.is_char_boundary(end) {
                end += 1;
            }
            pieces.push(&text[start..end]);
            start = end;
        }
        pieces
    }

    fn found(start: usize, stop: usize) -> Searched {
        Searched::Found {
            start,
            stop,
            wrapped: false,
        }
    }

    fn wrapped(start: usize, stop: usize) -> Searched {
        Searched::Found {
            start,
            stop,
            wrapped: true,
        }
    }

    #[test]
    fn forward_from_before_at_and_inside_a_match_answers_the_next_one() {
        let text = "x foo foo";
        assert_eq!(forward("foo", text, 0), found(2, 5));
        assert_eq!(forward("foo", text, 1), found(2, 5));
        // At a match's start, and inside it, the next one.
        assert_eq!(forward("foo", text, 2), found(6, 9));
        assert_eq!(forward("foo", text, 3), found(6, 9));
    }

    #[test]
    fn forward_goes_on_from_the_end_of_a_match_at_or_before_the_offset() {
        // `cpo-c`: the walk from the row's start takes `abab` at 0, then
        // goes on from its end, so the overlapping one at 2 is never a
        // match.
        assert_eq!(forward("abab", "abababab", 0), found(4, 8));
        assert_eq!(forward("abab", "abababab", 1), found(4, 8));
        assert_eq!(forward("abab", "abababab", 4), wrapped(0, 4));
        // The walk starts at the offset's row start, not the text's.
        assert_eq!(forward("abab", "ab\nabababab", 3), found(7, 11));
        assert_eq!(forward("abab", "ab\nbabababab", 4), found(8, 12));
    }

    #[test]
    fn forward_finds_the_first_match_after_the_cursor_on_its_row_or_below() {
        assert_eq!(forward("b", "abab", 1), found(3, 4));
        assert_eq!(forward("foo", "x\nfoo\nfoo", 0), found(2, 5));
        assert_eq!(forward("foo", "x\nfoo\nfoo", 2), found(6, 9));
    }

    #[test]
    fn forward_wraps_to_the_texts_first_match() {
        assert_eq!(forward("foo", "foo bar\nbaz", 5), wrapped(0, 3));
        assert_eq!(forward("a", "a\nb a\nc", 4), wrapped(0, 1));
        // The only match, at the offset itself: the same match, wrapped.
        assert_eq!(forward("foo", "x foo y", 2), wrapped(2, 5));
    }

    #[test]
    fn backward_answers_the_last_match_that_starts_before_the_offset() {
        let text = "foo foo foo";
        assert_eq!(backward("foo", text, 10), found(8, 11));
        assert_eq!(backward("foo", text, 9), found(8, 11));
        // A match at the offset itself is not taken.
        assert_eq!(backward("foo", text, 8), found(4, 7));
        assert_eq!(backward("foo", text, 5), found(4, 7));
        // Rows upward.
        assert_eq!(backward("foo", "foo\nbar\nbaz", 9), found(0, 3));
        assert_eq!(backward("ba", "foo\nbar\nbaz", 11), found(8, 10));
        assert_eq!(backward("ba", "foo\nbar\nbaz", 8), found(4, 6));
    }

    #[test]
    fn backward_takes_each_rows_matches_from_its_start() {
        // The row's walk takes 0 and 4, never 2.
        assert_eq!(backward("abab", "abababab", 8), found(4, 8));
        assert_eq!(backward("abab", "abababab", 4), found(0, 4));
        assert_eq!(backward("abab", "abababab", 3), found(0, 4));
        assert_eq!(backward("abab", "abababab\nx", 10), found(4, 8));
    }

    #[test]
    fn backward_wraps_to_the_texts_last_match() {
        assert_eq!(backward("foo", "foo foo", 0), wrapped(4, 7));
        assert_eq!(backward("foo", "x\nfoo\nfoo foo", 1), wrapped(10, 13));
        assert_eq!(backward("foo", "x foo y", 2), wrapped(2, 5));
        assert_eq!(backward("foo", "x foo y", 1), wrapped(2, 5));
    }

    #[test]
    fn forward_by_end_answers_the_first_match_whose_last_character_is_after_the_offset() {
        // Vim 9.1's `/foo/e` and its `n` in `xx foo bar foo`.
        let text = "xx foo bar foo";
        assert_eq!(forward_by_end("foo", text, 2), found(3, 6));
        // A match under the offset counts by its end.
        assert_eq!(forward_by_end("foo", text, 3), found(3, 6));
        assert_eq!(forward_by_end("foo", text, 4), found(3, 6));
        assert_eq!(forward_by_end("foo", text, 5), found(11, 14));
        assert_eq!(forward_by_end("foo", "foo bar foo", 0), found(0, 3));
        // The row's walk goes on from each match's end (`cpo-c`): `/aa/e`
        // then `n` in `aaaaaa` goes from the second `a` to the fourth.
        assert_eq!(forward_by_end("aa", "aaaaaa", 1), found(2, 4));
        assert_eq!(forward_by_end("aa", "aaaaaa", 3), found(4, 6));
        // The rows below, and a match that runs past its row.
        assert_eq!(forward_by_end("foo", "foo\nx foo", 2), found(6, 9));
        assert_eq!(forward_by_end(r"b\nc", "ab\ncd\nab\ncd", 3), found(7, 10));
        assert_eq!(forward_by_end(r"b\n", "ab\ncd", 0), found(1, 3));
    }

    #[test]
    fn forward_by_end_wraps_to_the_texts_first_match() {
        assert_eq!(forward_by_end("foo", "xx foo bar foo", 13), wrapped(3, 6));
        assert_eq!(forward_by_end("foo", "foo", 2), wrapped(0, 3));
        assert_eq!(forward_by_end("foo", "foo\nx", 4), wrapped(0, 3));
    }

    #[test]
    fn backward_by_end_answers_the_last_match_whose_last_character_is_before_the_offset() {
        // Vim 9.1's `?foo?e` from the `o` at 31 of `xx foo bar foo⏎  foo
        // baz⏎end foo`: that row's match ends after it, so the row above's.
        let text = "xx foo bar foo\n  foo baz\nend foo";
        assert_eq!(backward_by_end("foo", text, 31), found(17, 20));
        assert_eq!(backward_by_end("foo", text, 32), found(29, 32));
        assert_eq!(backward_by_end("foo", "xx foo bar foo", 13), found(3, 6));
        assert_eq!(backward_by_end("foo", "xx foo bar foo", 14), found(11, 14));
        assert_eq!(backward_by_end("foo", "xx foo bar foo", 6), found(3, 6));
        assert_eq!(backward_by_end("aa", "aaaaaa", 5), found(2, 4));
        assert_eq!(backward_by_end(r"b\nc", "ab\ncd\nab\ncd", 10), found(7, 10));
        assert_eq!(backward_by_end(r"b\nc", "ab\ncd\nab\ncd", 9), found(1, 4));
    }

    #[test]
    fn backward_by_end_wraps_to_the_texts_last_match() {
        assert_eq!(backward_by_end("foo", "xx foo bar foo", 5), wrapped(11, 14));
        assert_eq!(backward_by_end("foo", "foo\nx foo", 1), wrapped(6, 9));
    }

    #[test]
    fn a_search_from_outside_the_text_answers_its_first_or_last_match_not_wrapped() {
        let outside = |forward, by_end| Seek {
            forward,
            from: None,
            by_end,
        };
        let text = "foo bar foo";
        assert_eq!(sought("foo", text, outside(true, false)), found(0, 3));
        assert_eq!(sought("foo", text, outside(true, true)), found(0, 3));
        assert_eq!(sought("foo", text, outside(false, false)), found(8, 11));
        assert_eq!(sought("foo", text, outside(false, true)), found(8, 11));
        assert_eq!(
            sought("foo", "foo\nx foo\ny", outside(false, false)),
            found(6, 9)
        );
        assert_eq!(sought("x", text, outside(true, false)), Searched::NotFound);
        assert_eq!(sought("x", "", outside(false, true)), Searched::NotFound);
    }

    #[test]
    fn a_seek_from_an_offset_not_by_end_is_the_plain_search() {
        let text = "foo\nbar foo baz foo";
        for offset in [0, 2, 3, 4, 9, 12, 19] {
            for ahead in [true, false] {
                let seek = Seek {
                    forward: ahead,
                    from: Some(offset),
                    by_end: false,
                };
                let plain = if ahead {
                    forward("foo", text, offset)
                } else {
                    backward("foo", text, offset)
                };
                assert_eq!(sought("foo", text, seek), plain, "{ahead} {offset}");
            }
        }
    }

    #[test]
    fn a_pattern_that_matches_nowhere_is_not_found() {
        assert_eq!(forward("x", "foo\nbar", 2), Searched::NotFound);
        assert_eq!(backward("x", "foo\nbar", 2), Searched::NotFound);
        assert_eq!(forward("x", "", 0), Searched::NotFound);
        assert_eq!(backward("x", "", 0), Searched::NotFound);
        assert_eq!(within("x", "", 0, 0), []);
    }

    #[test]
    fn a_word_start_and_end_are_checked_with_the_texts_class() {
        let whole = r"\<foo\>";
        assert_eq!(forward(whole, "food foo", 0), found(5, 8));
        assert_eq!(forward(whole, "_foo foo", 0), found(5, 8));
        assert_eq!(forward(whole, "foo_ foo", 0), found(5, 8));
        // A character from U+0080 up is a word character.
        assert_eq!(forward(whole, "éfoo foo", 0), found(6, 9));
        assert_eq!(forward(whole, "fooé foo", 0), found(6, 9));
        // Punctuation and a row's ends are not.
        assert_eq!(forward(whole, "x(foo)", 0), found(2, 5));
        assert_eq!(forward(whole, "x\nfoo\n", 0), found(2, 5));
        assert_eq!(forward(whole, "food", 0), Searched::NotFound);
        // `\<` alone, and `\>` alone.
        assert_eq!(forward(r"\<oo", "foo oo", 0), found(4, 6));
        assert_eq!(forward(r"fo\>", "foo fo", 0), found(4, 6));
        assert_eq!(backward(whole, "foo food", 8), found(0, 3));
    }

    #[test]
    fn a_word_boundary_mid_pattern_is_the_engines_to_check() {
        assert_eq!(forward(r"a\> \<b", "ab a b", 0), found(3, 6));
        assert_eq!(within(r"x\>\|y", "xa y x", 0, 6), [(3, 4), (5, 6)]);
        assert_eq!(forward(r"a\<b", "ab a b", 0), Searched::NotFound);
    }

    #[test]
    fn a_start_whose_word_check_fails_is_passed_for_the_next_character() {
        // `aa` at 0 ends inside a word; the engine tries 1, not 2, and
        // finds `aa` at 1, which ends at the word's end.
        assert_eq!(within(r"aa\>", "aaa", 0, 3), [(1, 3)]);
        assert_eq!(within(r"\<aa", "aaa aa", 0, 6), [(0, 2), (4, 6)]);
        // One character is a whole character.
        assert_eq!(within(r"éé\>", "ééé", 0, 6), [(2, 6)]);
    }

    #[test]
    fn alternatives_are_searched_one_by_one_and_the_leftmost_wins() {
        assert_eq!(forward(r"\<foo\>\|\<bar\>", "xbar bar foo", 0), found(5, 8));
        assert_eq!(forward(r"foo\|bar", "bar foo", 0), found(4, 7));
        assert_eq!(within(r"foo\|bar", "bar foo", 0, 7), [(0, 3), (4, 7)]);
        // Of two that start together, the earlier.
        assert_eq!(within(r"ab\|a", "ab", 0, 2), [(0, 2)]);
        assert_eq!(within(r"a\|ab", "ab", 0, 2), [(0, 1)]);
    }

    #[test]
    fn an_empty_match_steps_one_character() {
        // The second alternative is empty, so it matches everywhere the
        // first does not.
        assert_eq!(within(r"x\|", "ab", 0, 2), [(0, 0), (1, 1)]);
        assert_eq!(within(r"x\|", "éa", 0, 3), [(0, 0), (2, 2)]);
        assert_eq!(within(r"a\|", "ab", 0, 2), [(0, 1), (1, 1)]);
        assert_eq!(forward(r"x\|", "ab", 0), found(1, 1));
        assert_eq!(forward(r"x\|", "ab", 2), wrapped(0, 0));
        assert_eq!(backward(r"x\|", "ab", 2), found(1, 1));
    }

    #[test]
    fn a_rows_search_walk_ends_where_a_match_reaches_the_rows_end() {
        // The search walk of a row goes on from a match only while that
        // place is before the row's end, as Vim's does: after `1..1` it
        // would go on from 2, the row's end, so `2..2` is no search match.
        assert_eq!(backward(r"x\|", "ab\nc", 3), found(1, 1));
        assert_eq!(forward(r"x\|", "ab\nc", 1), found(3, 3));
        // The matches in a range are one walk, with no such stop.
        assert_eq!(
            within(r"x\|", "ab\nc", 0, 4),
            [(0, 0), (1, 1), (2, 2), (3, 3)]
        );
    }

    #[test]
    fn a_line_feed_in_a_pattern_finds_a_match_across_rows_as_vim_does() {
        // Vim 9.1's answers (Table A of the phase's plan).
        let text = "foo\nbar\nfoo\nbar";
        assert_eq!(forward(r"foo\nbar", text, 0), found(8, 15));
        assert_eq!(forward(r"foo\nbar", text, 8), wrapped(0, 7));
        assert_eq!(backward(r"foo\nbar", text, 0), wrapped(8, 15));
        assert_eq!(backward(r"foo\nbar", text, 9), found(8, 15));
        assert_eq!(backward(r"foo\nbar", text, 8), found(0, 7));
        // The search matches of two rows may overlap: each row's walk
        // starts at the row's start.
        let text = "a\na\na";
        assert_eq!(forward(r"a\na", text, 0), found(2, 5));
        assert_eq!(forward(r"a\na", text, 2), wrapped(0, 3));
        assert_eq!(backward(r"a\na", text, 4), found(2, 5));
        assert_eq!(backward(r"a\na", text, 2), found(0, 3));
        let text = "ab\nab\nab";
        assert_eq!(forward(r"b\na", text, 0), found(1, 4));
        assert_eq!(forward(r"b\na", text, 1), found(4, 7));
        assert_eq!(forward(r"b\na", text, 4), wrapped(1, 4));
        assert_eq!(backward(r"b\na", text, 3), found(1, 4));
        assert_eq!(backward(r"b\na", text, 1), wrapped(4, 7));
    }

    #[test]
    fn a_match_that_starts_on_a_lines_end_counts_as_on_its_last_character() {
        // `1..3` starts at the end of `a`'s row, so forward from 0 it
        // counts as starting at 0 and is passed over.
        let text = "a\n\n\nb\n\nc";
        assert_eq!(forward(r"\n\n", text, 0), found(2, 4));
        assert_eq!(forward(r"\n\n", text, 2), found(5, 7));
        assert_eq!(forward(r"\n\n", text, 4), wrapped(1, 3));
        assert_eq!(backward(r"\n\n", text, 3), found(2, 4));
        assert_eq!(backward(r"\n\n", text, 2), found(1, 3));
        assert_eq!(backward(r"\n\n", text, 0), wrapped(5, 7));
        let text = "a\nb\nc\n";
        assert_eq!(forward(r"\n", text, 0), found(3, 4));
        assert_eq!(forward(r"\n", text, 2), found(5, 6));
        assert_eq!(forward(r"\n", text, 4), wrapped(1, 2));
        assert_eq!(backward(r"\n", text, 2), found(1, 2));
        assert_eq!(backward(r"\n", text, 0), wrapped(5, 6));
        // On the last row the search wraps to that same match.
        assert_eq!(forward(r"\n", "ab\n", 1), wrapped(2, 3));
    }

    #[test]
    fn a_rows_last_character_is_a_whole_character_however_many_bytes_it_takes() {
        // Vim 9.1's answers. `2..3` starts at the end of `é`'s row, so it
        // counts as starting on `é`, at 0, not at 1.
        assert_eq!(forward(r"\n", "é\nb\nc\n", 0), found(4, 5));
        // From `a` the match at the row's end starts after the offset. From
        // `漢`, the row's last character, it is passed over and wrapped to:
        // the wrap reaches one character past the offset, three bytes.
        assert_eq!(forward(r"\n", "ab漢\n", 0), found(5, 6));
        assert_eq!(forward(r"\n", "ab漢\n", 2), wrapped(5, 6));
    }

    #[test]
    fn a_line_feed_after_a_match_that_ends_its_row_is_no_search_match() {
        // `b` ends the row's walk at its end, so the line feed after it is
        // a match in a range but never a search's.
        let text = "ab\ncd\n";
        assert_eq!(forward(r"b\|\n", text, 0), found(1, 2));
        assert_eq!(forward(r"b\|\n", text, 1), found(5, 6));
        assert_eq!(backward(r"b\|\n", text, 3), found(1, 2));
        assert_eq!(within(r"b\|\n", text, 0, 6), [(1, 2), (2, 3), (5, 6)]);
    }

    #[test]
    fn the_matches_in_a_range_are_one_walk_across_rows() {
        // Vim 9.1's `hlsearch` (Table B of the phase's plan).
        assert_eq!(within(r"\n\n", "a\n\n\nb\n\nc", 0, 8), [(1, 3), (5, 7)]);
        assert_eq!(within(r"a\na", "a\na\na", 0, 5), [(0, 3)]);
        assert_eq!(within(r"a\na", "a\na\na", 2, 5), [(2, 5)]);
        assert_eq!(within(r"b\na", "ab\nab\nab", 0, 8), [(1, 4), (4, 7)]);
        // A match that starts in the range and ends past its stop.
        assert_eq!(within(r"foo\nbar", "foo\nbar", 0, 2), [(0, 7)]);
        // One that starts above the range's row is not answered.
        assert_eq!(within(r"foo\nbar", "foo\nbar\nfoo\nbar", 4, 15), [(8, 15)]);
    }

    #[test]
    fn escaped_specials_case_and_offsets_in_bytes() {
        assert_eq!(forward(r"a\.b", "axb a.b", 0), found(4, 7));
        assert_eq!(forward("Foo", "foo Foo", 0), found(4, 7));
        assert_eq!(forward("漢字", "é漢字 漢字", 0), found(2, 8));
        assert_eq!(forward("漢字", "é漢字 漢字", 2), found(9, 15));
    }

    #[test]
    fn a_carriage_return_is_a_character_of_its_row() {
        let text = "foo\r\nfoo\r\n";
        assert_eq!(forward(r"\<foo\>", text, 0), found(5, 8));
        assert_eq!(forward("o\r", text, 0), found(2, 4));
        assert_eq!(backward("foo", text, 10), found(5, 8));
        assert_eq!(within("\r", text, 0, 10), [(3, 4), (8, 9)]);
    }

    #[test]
    fn matches_in_a_range_are_walked_from_its_starts_row_start() {
        assert_eq!(within("aa", "aaaa", 1, 4), [(2, 4)]);
        assert_eq!(within("aa", "aaaa", 0, 4), [(0, 2), (2, 4)]);
        assert_eq!(within("aa", "x\naaaa", 3, 6), [(4, 6)]);
        // A match that starts in the range and ends after it is answered.
        assert_eq!(within("foo", "foo foo", 0, 5), [(0, 3), (4, 7)]);
        assert_eq!(within("foo", "foo foo", 0, 4), [(0, 3)]);
        assert_eq!(within("foo", "foo foo", 1, 4), []);
        assert_eq!(within("foo", "foo\nfoo\nfoo", 2, 9), [(4, 7), (8, 11)]);
        assert_eq!(within("foo", "foo foo", 3, 3), []);
    }

    #[test]
    fn a_pattern_that_does_not_parse_or_compile_is_refused() {
        let pieces = ["a.b"];
        let refused = |pattern: &str| {
            search(
                &mut Literal,
                pattern,
                Case::default(),
                &pieces,
                &word,
                true,
                0,
            )
            .unwrap_err()
            .reason()
            .to_owned()
        };
        assert_eq!(refused(r"\("), r"E54: Unmatched \(");
        assert_eq!(
            refused("~"),
            "E33: No previous substitute regular expression"
        );
        assert_eq!(refused(""), "the pattern is empty");
        assert_eq!(refused("a.b"), Literal::REFUSAL);
        assert_eq!(refused(r"a\|."), Literal::REFUSAL);
        // The fake compiles no `\_` form, nor a row's start or end.
        assert_eq!(refused(r"a\_sb"), Literal::REFUSAL);
        assert_eq!(refused(r"a\_$"), Literal::REFUSAL);
        assert_eq!(
            matches(&mut Literal, "a*", Case::default(), &pieces, &word, 0, 3)
                .unwrap_err()
                .reason(),
            Literal::REFUSAL
        );
    }

    #[test]
    fn an_offset_that_is_not_a_position_is_refused() {
        let pieces = ["é", "a"];
        let reason = |result: Result<Searched, Refusal>| result.unwrap_err().reason().to_owned();
        assert_eq!(
            reason(search(
                &mut Literal,
                "a",
                Case::default(),
                &pieces,
                &word,
                true,
                1
            )),
            "the offset is not a position in the text"
        );
        assert_eq!(
            reason(search(
                &mut Literal,
                "a",
                Case::default(),
                &pieces,
                &word,
                false,
                4
            )),
            "the offset is not a position in the text"
        );
        assert!(search(&mut Literal, "a", Case::default(), &pieces, &word, true, 3).is_ok());
        let range = |start, stop| {
            matches(
                &mut Literal,
                "a",
                Case::default(),
                &pieces,
                &word,
                start,
                stop,
            )
            .unwrap_err()
            .reason()
            .to_owned()
        };
        assert_eq!(range(2, 1), "the range is not two positions in order");
        assert_eq!(range(1, 3), "the range is not two positions in order");
        assert_eq!(range(0, 4), "the range is not two positions in order");
    }

    /// Each question an engine was asked: `from` and `to`.
    type Asked = Rc<RefCell<Vec<(usize, usize)>>>;

    /// The fake, recording each question it is asked.
    struct Recording(Asked);

    /// A run compiled by [`Recording`].
    struct RecordingRun(LiteralRun, Asked);

    impl Engine for Recording {
        type Compiled = RecordingRun;

        fn compile(&mut self, sequence: &Sequence, fold: bool) -> Result<RecordingRun, Refusal> {
            Ok(RecordingRun(
                Literal.compile(sequence, fold)?,
                Rc::clone(&self.0),
            ))
        }
    }

    impl Compiled for RecordingRun {
        fn find(
            &mut self,
            haystack: &Pieces<'_>,
            word: &dyn Fn(char) -> bool,
            from: usize,
            to: usize,
        ) -> Option<Range<usize>> {
            self.1.borrow_mut().push((from, to));
            self.0.find(haystack, word, from, to)
        }
    }

    /// The fake, counting the sequences it compiles.
    struct Counting(Rc<RefCell<usize>>);

    impl Engine for Counting {
        type Compiled = LiteralRun;

        fn compile(&mut self, sequence: &Sequence, fold: bool) -> Result<LiteralRun, Refusal> {
            *self.0.borrow_mut() += 1;
            Literal.compile(sequence, fold)
        }
    }

    #[test]
    fn a_compiled_pattern_compiles_each_branch_once_and_answers_matches_in_many_texts() {
        let compiled = Rc::new(RefCell::new(0));
        let mut engine = Counting(Rc::clone(&compiled));
        let mut pattern = CompiledPattern::new(&mut engine, r"\<foo\>\|bar").expect("it compiles");
        let mut answers = Vec::new();
        for text in ["foo bar", "food", "x\nbar foo", ""] {
            let pieces = cut(text, 2);
            let found = pattern
                .matches(&pieces, &word, 0, text.len())
                .expect("a range");
            answers.push(
                found
                    .into_iter()
                    .map(|m| (m.start, m.end))
                    .collect::<Vec<_>>(),
            );
        }

        assert_eq!(*compiled.borrow(), 2, "one compile a branch");
        assert_eq!(
            answers,
            [vec![(0, 3), (4, 7)], vec![], vec![(2, 5), (6, 9)], vec![]]
        );
        assert_eq!(
            pattern.matches(&["ab"], &word, 2, 1).unwrap_err().reason(),
            "the range is not two positions in order"
        );
        assert_eq!(
            CompiledPattern::new(&mut Literal, r"\(")
                .err()
                .map(|r| r.reason().to_owned()),
            Some(r"E54: Unmatched \(".to_owned())
        );
    }

    #[test]
    fn a_backward_search_asks_each_row_once_within_the_row() {
        // The match is on the first row, and the search starts at the
        // last: every row is walked, each with one question inside it.
        let rows = 2_000;
        let text = format!("foo\n{}", "x\n".repeat(rows));
        let asked = Asked::default();
        let mut engine = Recording(Rc::clone(&asked));
        let pieces = cut(&text, 7);
        let answer = search(
            &mut engine,
            "foo",
            Case::default(),
            &pieces,
            &word,
            false,
            text.len(),
        )
        .unwrap();
        assert_eq!(answer, found(0, 3));
        let haystack = Pieces::new(&pieces);
        let asked = asked.borrow();
        assert!(asked.len() <= rows + 3, "{} questions", asked.len());
        for &(from, to) in asked.iter() {
            assert_eq!(
                haystack.row_start(from),
                haystack.row_start(to),
                "{from}..={to}"
            );
        }
    }

    #[test]
    fn a_backward_search_with_a_crossing_pattern_asks_each_row_once_within_the_row() {
        let rows = 2_000;
        let text = format!("foo\n{}", "x\n".repeat(rows));
        let asked = Asked::default();
        let mut engine = Recording(Rc::clone(&asked));
        let pieces = cut(&text, 7);
        let answer = search(
            &mut engine,
            r"foo\nx",
            Case::default(),
            &pieces,
            &word,
            false,
            text.len(),
        )
        .unwrap();
        assert_eq!(answer, found(0, 5));
        let haystack = Pieces::new(&pieces);
        let asked = asked.borrow();
        assert!(asked.len() <= rows + 3, "{} questions", asked.len());
        for &(from, to) in asked.iter() {
            assert_eq!(
                haystack.row_start(from),
                haystack.row_start(to),
                "{from}..={to}"
            );
        }
    }

    #[test]
    fn a_forward_search_with_a_crossing_pattern_asks_once_past_the_offsets_row() {
        let text = format!("x\n{}foo\nz", "y\n".repeat(2_000));
        let asked = Asked::default();
        let mut engine = Recording(Rc::clone(&asked));
        let pieces = cut(&text, 7);
        let answer = search(
            &mut engine,
            r"foo\nz",
            Case::default(),
            &pieces,
            &word,
            true,
            0,
        )
        .unwrap();
        assert_eq!(answer, found(text.len() - 5, text.len()));
        assert_eq!(asked.borrow().len(), 1);
    }

    #[test]
    fn a_compiled_pattern_says_whether_a_match_may_cross_rows() {
        let crosses =
            |pattern: &str| CompiledPattern::new(&mut Literal, pattern).map(|p| p.crosses_rows());
        assert_eq!(crosses(r"foo\nbar"), Ok(true));
        assert_eq!(crosses(r"foo\|\n"), Ok(true));
        assert_eq!(crosses("foo"), Ok(false));
    }

    #[test]
    fn a_backward_search_that_wraps_walks_each_row_once_more_at_most() {
        let rows = 2_000;
        let text = format!("{}foo", "x\n".repeat(rows));
        let asked = Asked::default();
        let mut engine = Recording(Rc::clone(&asked));
        let pieces = cut(&text, 7);
        let answer = search(
            &mut engine,
            "foo",
            Case::default(),
            &pieces,
            &word,
            false,
            1,
        )
        .unwrap();
        assert_eq!(answer, wrapped(2 * rows, 2 * rows + 3));
        assert!(asked.borrow().len() <= 2 * rows + 3);
    }

    #[test]
    fn a_forward_search_asks_once_past_the_offsets_row() {
        let text = format!("x\n{}foo", "y\n".repeat(2_000));
        let asked = Asked::default();
        let mut engine = Recording(Rc::clone(&asked));
        let pieces = cut(&text, 7);
        let answer = search(&mut engine, "foo", Case::default(), &pieces, &word, true, 0).unwrap();
        assert_eq!(answer, found(text.len() - 3, text.len()));
        assert_eq!(asked.borrow().len(), 1);
    }

    /// A search forward from `offset` in `text` with `case`.
    fn cased(pattern: &str, text: &str, offset: usize, ignore: bool, smart: bool) -> Searched {
        search(
            &mut Literal,
            pattern,
            Case { ignore, smart },
            &cut(text, 3),
            &word,
            true,
            offset,
        )
        .unwrap()
    }

    #[test]
    fn case_is_folded_as_the_pattern_and_the_case_say_as_in_vim() {
        // Vim 9.1's answers (Table C of the phase's plan): in
        // `x Foo foo FOO` from 0, folding finds `Foo` at 2, keeping `foo`
        // at 6.
        let text = "x Foo foo FOO";
        let (fold, kept) = (found(2, 5), found(6, 9));
        assert_eq!(cased("foo", text, 0, false, false), kept);
        for pattern in [r"foo\c", r"\cfoo", r"f\coo", r"FOO\c"] {
            assert_eq!(cased(pattern, text, 0, false, false), fold, "{pattern:?}");
        }
        assert_eq!(cased("foo", text, 0, true, false), fold);
        assert_eq!(cased(r"foo\C", text, 0, true, false), kept);
        assert_eq!(cased(r"\Cfoo", text, 0, true, false), kept);
        assert_eq!(cased(r"\c\CFOO", text, 0, false, false), fold);
        assert_eq!(cased(r"\C\cFOO", text, 0, false, false), fold);
        assert_eq!(cased("FOO", text, 0, true, false), fold);
        assert_eq!(cased("foo", text, 0, true, true), fold);
        assert_eq!(cased("FOO", text, 2, true, true), found(10, 13));
        assert_eq!(cased("Foo", text, 0, true, true), fold);
        assert_eq!(cased(r"fOo\c", text, 0, true, true), fold);
        // `smartcase` alone does nothing.
        assert_eq!(cased("fOO", text, 0, false, true), Searched::NotFound);
        // The matches in a range fold the same way.
        let all = matches(
            &mut Literal,
            "foo",
            Case {
                ignore: true,
                smart: false,
            },
            &cut(text, 3),
            &word,
            0,
            text.len(),
        )
        .unwrap();
        assert_eq!(all, [2..5, 6..9, 10..13]);
        // A compiled pattern made by `new` keeps case, whatever it holds
        // but `\c`.
        let mut kept_case = CompiledPattern::new(&mut Literal, "foo").unwrap();
        let kept_matches = kept_case.matches(&[text], &word, 0, text.len()).unwrap();
        assert_eq!(kept_matches.first(), Some(&(6..9)));
        assert_eq!(kept_matches.len(), 1);
        let mut flagged = CompiledPattern::new(&mut Literal, r"\cfoo").unwrap();
        assert_eq!(
            flagged.matches(&[text], &word, 0, text.len()),
            Ok(vec![2..5, 6..9, 10..13])
        );
    }

    #[test]
    fn folding_reaches_beyond_ascii_and_answers_the_texts_own_offsets() {
        assert_eq!(cased("é", "xÉ é", 0, true, false), found(1, 3));
        // `É` is upper case, so `smartcase` keeps it.
        assert_eq!(cased("É", "é É", 0, true, true), found(3, 5));
        // A match's end is the text's, whatever the pattern's characters
        // take: `K` (U+212A, three bytes) folds to `k`.
        assert_eq!(cased("k", "x \u{212a} k", 0, true, false), found(2, 5));
    }
}
