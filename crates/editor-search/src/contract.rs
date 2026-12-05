//! The contract of the engine port: the rules every [`Engine`] keeps, as a
//! check that runs one.
//!
//! [`check`] asks the engine it is given and returns the names of the
//! properties that fail. Every case is a literal, since the port's fake
//! answers nothing else: the rule is that a literal is found where it
//! first occurs in `from..=to`, across the pieces' boundaries, with case
//! kept unless the engine is asked to fold it ([`FOLD`]) and each scalar
//! value itself alone; a literal may hold a line feed
//! (`\n`), and a match of it then runs past its row ([`LINE_FEED`]).
//! [`SWEEP`] asks the rule of generated texts cut into generated pieces. Those cases are parsed from
//! their escaped spelling. The word properties ([`WORD_START`] to
//! [`WORD_ACROSS`]) ask literals with `\<` and `\>` among their
//! characters, parsed as written, with the word class each case hands in:
//! the boundaries hold where [`Pieces::word_starts_at`] and
//! [`Pieces::word_ends_at`] say, by that class. What only a regex shows
//! (`.`, collections, anchors, repetition, a boundary past a repetition) is
//! pinned by the adapter's own tests.

use std::ops::Range;

use crate::{Compiled, Engine, Pattern, Pieces};

/// Folded, a literal matches every case of its letters; kept, it does not.
pub const FOLD: &str =
    "folded, a literal matches every case of its letters, É and é too; kept, it does not";

/// A literal is found at its leftmost occurrence.
pub const LEFTMOST: &str = "a literal is found at its leftmost occurrence";
/// A literal is found across the pieces' boundaries, and empty pieces
/// change nothing.
pub const ACROSS: &str = "a literal is found across the pieces' boundaries";
/// A literal that is not in the text is not found, in an empty text too.
pub const ABSENT: &str = "a literal that is not in the text is not found";
/// Case is kept: a letter does not match its other case.
pub const CASE: &str = "a letter does not match its other case";
/// A Unicode scalar value matches itself alone: an accented letter is not
/// its base letter, and a composed character is not its decomposed form.
pub const SCALARS: &str = "a scalar value matches itself alone, composed or not";
/// A character that is syntax elsewhere, escaped in the pattern, is a
/// character to find.
pub const NO_SYNTAX: &str = "an escaped special is a character to find";
/// A match starts in `from..=to`: none that starts before `from` or after
/// `to` is answered, and one may end after `to`.
pub const SPAN: &str = "a match starts in from..=to and may end after to";
/// A literal without `\n` holds no line feed: one broken by a line feed is
/// not found, and a literal is found on any row.
pub const NO_LINE_FEED: &str = "a literal without \\n holds no line feed";
/// `\n` matches a line feed, and a match that starts by `to` may run past
/// its row.
pub const LINE_FEED: &str =
    "\\n matches a line feed, and a match that starts by to may run past its row";
/// Generated texts, cut into generated pieces, and literals, from a fixed
/// seed, over four small alphabets: each answer is a naive scan's.
pub const SWEEP: &str = "generated literals are found where a naive scan finds them";

/// `\<` holds where a word starts, beside a line feed too.
pub const WORD_START: &str = r"\< holds where a word starts";
/// `\>` holds where a word ends.
pub const WORD_END: &str = r"\> holds where a word ends";
/// `\<` and `\>` hold in the middle of a pattern as at its ends.
pub const WORD_MID: &str = r"\< and \> hold in the middle of a pattern";
/// The word class handed in is the one a boundary is decided by.
pub const WORD_CLASS: &str = "a word boundary is decided by the class handed in";
/// A boundary sees the character before it in the previous piece.
pub const WORD_ACROSS: &str = "a word boundary sees across the pieces' boundaries";

/// Every property, by name.
pub const PROPERTIES: [&str; 16] = [
    LEFTMOST,
    ACROSS,
    ABSENT,
    CASE,
    FOLD,
    SCALARS,
    NO_SYNTAX,
    SPAN,
    NO_LINE_FEED,
    LINE_FEED,
    SWEEP,
    WORD_START,
    WORD_END,
    WORD_MID,
    WORD_CLASS,
    WORD_ACROSS,
];

/// Holds `engine` to the contract, and returns the names of the properties
/// that fail: none when it keeps them all.
pub fn check(engine: &mut impl Engine) -> Vec<&'static str> {
    [
        (LEFTMOST, holds(engine, LEFTMOST_CASES)),
        (ACROSS, holds(engine, ACROSS_CASES)),
        (ABSENT, holds(engine, ABSENT_CASES)),
        (CASE, holds(engine, CASE_CASES)),
        (FOLD, folds_hold(engine)),
        (SCALARS, holds(engine, SCALARS_CASES)),
        (NO_SYNTAX, holds(engine, NO_SYNTAX_CASES)),
        (SPAN, holds(engine, SPAN_CASES)),
        (NO_LINE_FEED, holds(engine, NO_LINE_FEED_CASES)),
        (LINE_FEED, holds(engine, LINE_FEED_CASES)),
        (SWEEP, sweep_holds(engine)),
        (WORD_START, words_hold(engine, WORD_START_CASES)),
        (WORD_END, words_hold(engine, WORD_END_CASES)),
        (WORD_MID, words_hold(engine, WORD_MID_CASES)),
        (WORD_CLASS, words_hold(engine, WORD_CLASS_CASES)),
        (WORD_ACROSS, words_hold(engine, WORD_ACROSS_CASES)),
    ]
    .into_iter()
    .filter_map(|(name, holds)| (!holds).then_some(name))
    .collect()
}

/// The text's word class, as the editor hands it in: an ASCII letter or
/// digit, `_`, or any character from U+0080 up.
fn text_words(c: char) -> bool {
    c.is_ascii_alphanumeric() || c == '_' || u32::from(c) >= 0x80
}

/// A word class of the case's own, which holds `-` beside the text's.
fn dash_words(c: char) -> bool {
    c == '-' || text_words(c)
}

/// The pieces of a text, a pattern of literal characters and word
/// boundaries as written, the word class to hand in, `from` and `to`, and
/// the match the pattern answers there, as a start and an end, or none.
type WordCase = (
    &'static [&'static str],
    &'static str,
    fn(char) -> bool,
    usize,
    usize,
    Option<(usize, usize)>,
);

/// Whether `engine` answers each word case's match.
fn words_hold(engine: &mut impl Engine, cases: &[WordCase]) -> bool {
    cases
        .iter()
        .all(|&(pieces, pattern, word, from, to, expected)| {
            let haystack = Pieces::new(pieces);
            let expected = expected.map(|(start, end)| start..end);
            compiled(engine, pattern)
                .is_some_and(|mut run| run.find(&haystack, &word, from, to) == expected)
        })
}

/// [`WORD_START`]: past a word that holds the literal, and after a line
/// feed.
const WORD_START_CASES: &[WordCase] = &[
    (&["afoo foo"], r"\<foo", text_words, 0, 8, Some((5, 8))),
    (&["a\nfoo"], r"\<foo", text_words, 0, 5, Some((2, 5))),
    (&["foo"], r"\<foo", text_words, 0, 3, Some((0, 3))),
];

/// [`WORD_END`]: past a word that holds the literal, and at punctuation.
const WORD_END_CASES: &[WordCase] = &[
    (&["foob foo."], r"foo\>", text_words, 0, 9, Some((5, 8))),
    (&["xfoo"], r"foo\>", text_words, 0, 4, Some((1, 4))),
];

/// [`WORD_MID`]: a boundary between two characters of the literal.
const WORD_MID_CASES: &[WordCase] = &[
    (&["ab a b"], r"a\<b", text_words, 0, 6, None),
    (&["ab a b"], r"a\> \<b", text_words, 0, 6, Some((3, 6))),
    (
        &["foob-bar foo-bar"],
        r"foo\>-bar",
        text_words,
        0,
        16,
        Some((9, 16)),
    ),
];

/// [`WORD_CLASS`]: a character beyond ASCII by the text's class, and `-`
/// by a class that holds it and by one that does not.
const WORD_CLASS_CASES: &[WordCase] = &[
    (&["aé é"], r"\<é", text_words, 0, 6, Some((4, 6))),
    (&["-a a"], r"\<a", dash_words, 0, 4, Some((3, 4))),
    (&["-a a"], r"\<a", text_words, 0, 4, Some((1, 2))),
];

/// [`WORD_ACROSS`]: the character before the boundary in the piece before.
const WORD_ACROSS_CASES: &[WordCase] = &[
    (&["a", "foo foo"], r"\<foo", text_words, 0, 8, Some((5, 8))),
    (&["x ", "foo"], r"\<foo", text_words, 0, 5, Some((2, 5))),
    (&["foo", "x foo"], r"foo\>", text_words, 0, 8, Some((5, 8))),
];

/// The pieces of a text, a literal, `from` and `to`, and the match the
/// literal answers there, as a start and an end, or none.
type Case = (
    &'static [&'static str],
    &'static str,
    usize,
    usize,
    Option<(usize, usize)>,
);

/// Whether `engine` answers each case's match.
fn holds(engine: &mut impl Engine, cases: &[Case]) -> bool {
    cases.iter().all(|&(pieces, literal, from, to, expected)| {
        let haystack = Pieces::new(pieces);
        let expected = expected.map(|(start, end)| start..end);
        found(engine, literal, &haystack, from, to).is_some_and(|answer| answer == expected)
    })
}

/// What `engine` answers for `literal` in `haystack` from `from` to `to`;
/// none when it refuses to compile it.
fn found(
    engine: &mut impl Engine,
    literal: &str,
    haystack: &Pieces<'_>,
    from: usize,
    to: usize,
) -> Option<Option<Range<usize>>> {
    found_as(engine, literal, false, haystack, from, to)
}

/// What `engine` answers for `literal`, compiled folding case when `fold`,
/// in `haystack` from `from` to `to`; none when it refuses to compile it.
fn found_as(
    engine: &mut impl Engine,
    literal: &str,
    fold: bool,
    haystack: &Pieces<'_>,
    from: usize,
    to: usize,
) -> Option<Option<Range<usize>>> {
    let mut compiled = compiled_as(engine, &escaped(literal), fold)?;
    Some(compiled.find(haystack, &text_words, from, to))
}

/// `pattern`, one branch, parsed as written and compiled by `engine`,
/// case kept; none when it does not parse or the engine refuses it.
fn compiled<E: Engine>(engine: &mut E, pattern: &str) -> Option<E::Compiled> {
    compiled_as(engine, pattern, false)
}

/// `pattern`, one branch, parsed as written and compiled by `engine`,
/// folding case when `fold`; none when it does not parse or the engine
/// refuses it.
fn compiled_as<E: Engine>(engine: &mut E, pattern: &str, fold: bool) -> Option<E::Compiled> {
    let pattern = Pattern::parse(pattern).ok()?;
    let [branch] = pattern.branches() else {
        return None;
    };
    engine.compile(branch.sequence(), fold).ok()
}

/// The pieces of a text, a literal, whether it is compiled folding case,
/// `from` and `to`, and the match it answers there, or none.
type FoldCase = (
    &'static [&'static str],
    &'static str,
    bool,
    usize,
    usize,
    Option<(usize, usize)>,
);

/// [`FOLD`]: folded, every case of an ASCII letter and of `É`, across the
/// pieces' boundaries too; kept, neither.
const FOLD_CASES: &[FoldCase] = &[
    (&["x FOO"], "foo", true, 0, 5, Some((2, 5))),
    (&["x foo"], "FOO", true, 0, 5, Some((2, 5))),
    (&["x fOo"], "FoO", true, 0, 5, Some((2, 5))),
    (&["x F", "oO"], "foo", true, 0, 5, Some((2, 5))),
    (&["xÉ"], "é", true, 0, 3, Some((1, 3))),
    (&["xé"], "É", true, 0, 3, Some((1, 3))),
    (&["x FOO"], "foo", false, 0, 5, None),
    (&["xÉ"], "é", false, 0, 3, None),
];

/// Whether [`FOLD`] holds of `engine`.
fn folds_hold(engine: &mut impl Engine) -> bool {
    FOLD_CASES
        .iter()
        .all(|&(pieces, literal, fold, from, to, expected)| {
            let haystack = Pieces::new(pieces);
            let expected = expected.map(|(start, end)| start..end);
            found_as(engine, literal, fold, &haystack, from, to)
                .is_some_and(|answer| answer == expected)
        })
}

/// `literal` spelt as a pattern that matches it: each character the
/// syntax reads specially, escaped, and a line feed as `\n`.
fn escaped(literal: &str) -> String {
    let mut pattern = String::with_capacity(literal.len());
    for c in literal.chars() {
        if c == '\n' {
            pattern.push_str("\\n");
            continue;
        }
        if "\\.*[]~^$".contains(c) {
            pattern.push('\\');
        }
        pattern.push(c);
    }
    pattern
}

/// [`LEFTMOST`]: the first of several occurrences, at the start, the end
/// and the middle, overlapping too.
const LEFTMOST_CASES: &[Case] = &[
    (&["xabab"], "ab", 0, 5, Some((1, 3))),
    (&["abab"], "ab", 0, 4, Some((0, 2))),
    (&["xxab"], "ab", 0, 4, Some((2, 4))),
    (&["aaaa"], "aa", 0, 4, Some((0, 2))),
    (&["abcabc"], "c", 0, 6, Some((2, 3))),
];

/// [`ACROSS`]: a literal split between two pieces and three, with empty
/// pieces among them.
const ACROSS_CASES: &[Case] = &[
    (&["xa", "b"], "ab", 0, 3, Some((1, 3))),
    (&["fo", "o"], "foo", 0, 3, Some((0, 3))),
    (&["f", "o", "o"], "foo", 0, 3, Some((0, 3))),
    (&["", "f", "", "oo", ""], "foo", 0, 3, Some((0, 3))),
    (&["a", "b", "ab"], "ab", 1, 4, Some((2, 4))),
    (&["é", "漢"], "é漢", 0, 5, Some((0, 5))),
];

/// [`ABSENT`]: a missing character, a near miss and an empty text.
const ABSENT_CASES: &[Case] = &[
    (&["abc"], "x", 0, 3, None),
    (&["ab", "c"], "abd", 0, 3, None),
    (&["aab"], "abb", 0, 3, None),
    (&["ab"], "abc", 0, 2, None),
    (&[], "a", 0, 0, None),
    (&[""], "a", 0, 0, None),
];

/// [`CASE`]: each case of a letter.
const CASE_CASES: &[Case] = &[
    (&["A"], "a", 0, 1, None),
    (&["a"], "A", 0, 1, None),
    (&["Reload reload"], "reload", 0, 13, Some((7, 13))),
];

/// [`SCALARS`]: `é` is U+00E9, and `e\u{301}` its decomposed form.
const SCALARS_CASES: &[Case] = &[
    (&["e é"], "é", 0, 4, Some((2, 4))),
    (&["é"], "e", 0, 2, None),
    (&["é e\u{301}"], "e\u{301}", 0, 6, Some((3, 6))),
    (&["e\u{301}"], "é", 0, 3, None),
    (&["e\u{301}"], "e", 0, 3, Some((0, 1))),
    (&["x🙂"], "🙂", 0, 5, Some((1, 5))),
];

/// [`NO_SYNTAX`]: what a regex reads as a wildcard, a repeat, a class, an
/// anchor or a group.
const NO_SYNTAX_CASES: &[Case] = &[
    (&["axb a.b"], "a.b", 0, 7, Some((4, 7))),
    (&["aab a*b"], "a*b", 0, 7, Some((4, 7))),
    (&["a [a]"], "[a]", 0, 5, Some((2, 5))),
    (&["a^b ^"], "^", 0, 5, Some((1, 2))),
    (&["$a$"], "a$", 0, 3, Some((1, 3))),
    (&["x\\y"], "\\", 0, 3, Some((1, 2))),
    (&["~"], "~", 0, 1, Some((0, 1))),
    (&["ab (a|b)+"], "(a|b)+", 0, 9, Some((3, 9))),
    (&["a{2} \\s"], "{2} \\s", 0, 7, Some((1, 7))),
];

/// [`SPAN`]: `from` and `to` at, before and after an occurrence.
const SPAN_CASES: &[Case] = &[
    (&["abab"], "ab", 1, 4, Some((2, 4))),
    (&["abab"], "ab", 1, 1, None),
    (&["abab"], "ab", 2, 2, Some((2, 4))),
    (&["abab"], "ab", 0, 0, Some((0, 2))),
    (&["xab"], "ab", 0, 1, Some((1, 3))),
    (&["xxab"], "ab", 0, 1, None),
    (&["abab"], "ab", 3, 4, None),
    (&["ab\nab"], "ab", 1, 5, Some((3, 5))),
    (&["ab", "\na", "b"], "ab", 1, 3, Some((3, 5))),
];

/// [`NO_LINE_FEED`]: a literal broken by a line feed is not there, and a
/// literal on a later row is.
const NO_LINE_FEED_CASES: &[Case] = &[
    (&["a\nb"], "ab", 0, 3, None),
    (&["a\nb ab"], "ab", 0, 6, Some((4, 6))),
    (&["\n", "\na"], "a", 0, 3, Some((2, 3))),
    (&["ab\r\nab"], "b\r", 0, 6, Some((1, 3))),
];

/// [`LINE_FEED`]: a literal across one row's end and two, across pieces,
/// one that starts by `to` and ends rows later, and one whose line feed is
/// not there.
const LINE_FEED_CASES: &[Case] = &[
    (&["foo\nbar"], "foo\nbar", 0, 0, Some((0, 7))),
    (&["fo", "o\n", "b", "ar"], "foo\nbar", 0, 3, Some((0, 7))),
    (&["xa\nb"], "a\nb", 0, 1, Some((1, 4))),
    (&["a\n\nb"], "\n\n", 0, 4, Some((1, 3))),
    (&["ab"], "b\n", 0, 2, None),
    (&["a\nb a\nb"], "a\nb", 2, 5, Some((4, 7))),
    (&["a\nb"], "a\nb", 1, 3, None),
];

/// The alphabets [`SWEEP`] draws from: three letters; two cases, rows and
/// a carriage return; accented, combining, wide and astral characters; and
/// the characters of [`NO_SYNTAX`].
const ALPHABETS: [&[char]; 4] = [
    &['a', 'b', 'c'],
    &['a', 'A', 'b', ' ', '\n', '\r'],
    &['a', 'é', 'e', '\u{301}', '漢', '🙂', '\n'],
    &[
        '\\', '.', '*', '[', ']', '~', '^', '$', '(', '|', '+', '{', 'a', '\n',
    ],
];

/// How many texts [`SWEEP`] asks of, each with [`SWEEP_QUESTIONS`]
/// questions.
const SWEEP_TEXTS: u64 = 2_000;

/// How many questions [`SWEEP`] asks of each text.
const SWEEP_QUESTIONS: usize = 5;

/// Whether [`SWEEP`] holds of `engine`.
fn sweep_holds(engine: &mut impl Engine) -> bool {
    let mut generator = Generator(42);
    (0..SWEEP_TEXTS).all(|round| {
        let alphabet = ALPHABETS[usize::try_from(round).unwrap_or(0) % ALPHABETS.len()];
        let text = generator.text(alphabet, 12);
        let pieces = generator.cut(&text);
        let haystack = Pieces::new(&pieces);
        let positions: Vec<usize> = text
            .char_indices()
            .map(|(at, _)| at)
            .chain([text.len()])
            .collect();
        (0..SWEEP_QUESTIONS).all(|_| {
            let mut literal = generator.text(alphabet, 2);
            literal.push(alphabet[generator.below(alphabet.len())]);
            let from = positions[generator.below(positions.len())];
            let later: Vec<usize> = positions.iter().copied().filter(|&at| at >= from).collect();
            let to = later[generator.below(later.len())];
            found(engine, &literal, &haystack, from, to) == Some(scan(&text, &literal, from, to))
        })
    })
}

/// The rule itself, as the contract's own test: the first position in
/// `from..=to` where `text` continues with `literal`.
fn scan(text: &str, literal: &str, from: usize, to: usize) -> Option<Range<usize>> {
    (from..=to)
        .filter(|&at| text.is_char_boundary(at))
        .find(|&at| text[at..].starts_with(literal))
        .map(|at| at..at + literal.len())
}

/// A linear congruential generator: the same texts on every run, on every
/// machine.
struct Generator(u64);

impl Generator {
    /// The next number.
    fn next(&mut self) -> u64 {
        self.0 = self
            .0
            .wrapping_mul(6_364_136_223_846_793_005)
            .wrapping_add(1_442_695_040_888_963_407);
        self.0 >> 33
    }

    /// The next number below `bound`, which is not 0.
    fn below(&mut self, bound: usize) -> usize {
        usize::try_from(self.next()).unwrap_or(0) % bound
    }

    /// A text of at most `longest` characters of `alphabet`.
    fn text(&mut self, alphabet: &[char], longest: usize) -> String {
        let len = self.below(longest + 1);
        (0..len)
            .map(|_| alphabet[self.below(alphabet.len())])
            .collect()
    }

    /// `text` cut at character boundaries into up to five pieces, some of
    /// them empty.
    fn cut<'t>(&mut self, text: &'t str) -> Vec<&'t str> {
        let positions: Vec<usize> = text
            .char_indices()
            .map(|(at, _)| at)
            .chain([text.len()])
            .collect();
        let mut cuts: Vec<usize> = (0..self.below(5))
            .map(|_| positions[self.below(positions.len())])
            .collect();
        cuts.sort_unstable();
        let mut pieces = Vec::with_capacity(cuts.len() + 1);
        let mut start = 0;
        for cut in cuts {
            pieces.push(&text[start..cut]);
            start = cut;
        }
        pieces.push(&text[start..]);
        pieces
    }
}

#[cfg(test)]
mod tests {
    use std::ops::Range;

    use super::{
        ACROSS, CASE, FOLD, LEFTMOST, LINE_FEED, NO_LINE_FEED, NO_SYNTAX, PROPERTIES, SCALARS,
        SPAN, SWEEP, WORD_ACROSS, WORD_CLASS, WORD_END, WORD_MID, WORD_START, check,
    };
    use crate::pattern::Atom;
    use crate::{Compiled, Engine, Literal, LiteralRun, Pieces, Refusal, Sequence, fold_char};

    #[test]
    fn the_fake_keeps_the_contract() {
        assert_eq!(check(&mut Literal), [""; 0]);
    }

    #[test]
    fn the_properties_are_sixteen_and_each_is_named_once() {
        let mut names = PROPERTIES.to_vec();
        names.sort_unstable();
        names.dedup();
        assert_eq!(names.len(), 16);
    }

    /// `text` with each character folded as the fake folds it, which for
    /// the contract's cases keeps every character's length.
    fn folded(text: &str) -> String {
        text.chars().map(fold_char).collect()
    }

    /// The rule of a finder: the text as one string, the literal, `from`
    /// and `to`, and the answer.
    type Finder = fn(&str, &str, usize, usize) -> Option<Range<usize>>;

    /// An engine that compiles a literal run and answers what its finder
    /// says, over the text made one string, both folded when it is asked
    /// to fold. A run with a word boundary in it is the fake's to compile
    /// and answer, so each finder bends the literal rule alone and the word
    /// properties hold.
    struct By(Finder);

    /// A sequence compiled by [`By`]: a literal and its finder, or the
    /// fake's run of literal characters and word boundaries.
    enum ByRun {
        /// A literal run, answered by the finder, and whether it folds.
        Finder(Finder, String, bool),
        /// A run with a word boundary, answered by the fake.
        Words(LiteralRun),
    }

    impl Engine for By {
        type Compiled = ByRun;

        fn compile(&mut self, sequence: &Sequence, fold: bool) -> Result<ByRun, Refusal> {
            match sequence.literal() {
                Some(literal) => Ok(ByRun::Finder(self.0, literal, fold)),
                None => Ok(ByRun::Words(Literal.compile(sequence, fold)?)),
            }
        }
    }

    impl Compiled for ByRun {
        fn find(
            &mut self,
            haystack: &Pieces<'_>,
            word: &dyn Fn(char) -> bool,
            from: usize,
            to: usize,
        ) -> Option<Range<usize>> {
            match self {
                ByRun::Finder(finder, literal, fold) => {
                    let text: String = haystack.pieces().concat();
                    if *fold {
                        finder(&folded(&text), &folded(literal), from, to)
                    } else {
                        finder(&text, literal, from, to)
                    }
                }
                ByRun::Words(run) => run.find(haystack, word, from, to),
            }
        }
    }

    /// The rule, for the finders below to bend.
    fn first(text: &str, literal: &str, from: usize, to: usize) -> Option<Range<usize>> {
        (from..=to)
            .filter(|&at| text.is_char_boundary(at))
            .find(|&at| text[at..].starts_with(literal))
            .map(|at| at..at + literal.len())
    }

    #[test]
    fn an_engine_that_keeps_the_rule_keeps_the_contract() {
        assert_eq!(check(&mut By(first)), [""; 0]);
    }

    #[test]
    fn an_engine_that_finds_nothing_is_reported() {
        assert_eq!(
            check(&mut By(|_, _, _, _| None)),
            [
                LEFTMOST,
                ACROSS,
                CASE,
                FOLD,
                SCALARS,
                NO_SYNTAX,
                SPAN,
                NO_LINE_FEED,
                LINE_FEED,
                SWEEP
            ]
        );
    }

    #[test]
    fn an_engine_that_finds_the_rightmost_is_reported() {
        let rightmost = |text: &str, literal: &str, from: usize, to: usize| {
            (from..=to)
                .rev()
                .filter(|&at| text.is_char_boundary(at))
                .find(|&at| text[at..].starts_with(literal))
                .map(|at| at..at + literal.len())
        };
        assert_eq!(check(&mut By(rightmost)), [LEFTMOST, NO_SYNTAX, SWEEP]);
    }

    /// An engine that looks for a literal in the piece that holds `from`
    /// alone. A run with a word boundary is the fake's, as for [`By`].
    struct OnePiece;

    impl Engine for OnePiece {
        type Compiled = OnePieceRun;

        fn compile(&mut self, sequence: &Sequence, fold: bool) -> Result<OnePieceRun, Refusal> {
            match sequence.literal() {
                Some(literal) if fold => Ok(OnePieceRun::Literal(folded(&literal), true)),
                Some(literal) => Ok(OnePieceRun::Literal(literal, false)),
                None => Ok(OnePieceRun::Words(Literal.compile(sequence, fold)?)),
            }
        }
    }

    /// A sequence compiled by [`OnePiece`].
    enum OnePieceRun {
        /// A literal run, looked for in one piece, folded when the flag
        /// says.
        Literal(String, bool),
        /// A run with a word boundary, answered by the fake.
        Words(LiteralRun),
    }

    impl Compiled for OnePieceRun {
        fn find(
            &mut self,
            haystack: &Pieces<'_>,
            word: &dyn Fn(char) -> bool,
            from: usize,
            to: usize,
        ) -> Option<Range<usize>> {
            let (literal, fold) = match self {
                OnePieceRun::Literal(literal, fold) => (literal, *fold),
                OnePieceRun::Words(run) => return run.find(haystack, word, from, to),
            };
            let index = haystack.piece_holding(from);
            let piece = haystack.pieces().get(index)?;
            let piece = if fold {
                folded(piece)
            } else {
                (*piece).to_owned()
            };
            let start = haystack.start_of(index);
            let found = first(&piece, literal, from - start, (to - start).min(piece.len()))?;
            Some(found.start + start..found.end + start)
        }
    }

    /// An engine that compiles the characters of a run of literal
    /// characters and word boundaries, and drops the boundaries.
    struct IgnoresWords;

    impl Engine for IgnoresWords {
        type Compiled = ByRun;

        fn compile(&mut self, sequence: &Sequence, fold: bool) -> Result<ByRun, Refusal> {
            let literal = sequence
                .items()
                .iter()
                .filter_map(|item| match item.atom() {
                    Atom::Char(c) => Some(Some(*c)),
                    Atom::WordStart | Atom::WordEnd => None,
                    _ => Some(None),
                })
                .collect::<Option<String>>()
                .ok_or(Refusal::new("not literal"))?;
            Ok(ByRun::Finder(first, literal, fold))
        }
    }

    #[test]
    fn an_engine_that_ignores_word_boundaries_is_reported() {
        assert_eq!(
            check(&mut IgnoresWords),
            [WORD_START, WORD_END, WORD_MID, WORD_CLASS, WORD_ACROSS]
        );
    }

    /// The fake, deciding word boundaries with an ASCII class of its own
    /// in place of the one it is handed.
    struct AsciiWords;

    /// A run compiled by [`AsciiWords`].
    struct AsciiWordsRun(LiteralRun);

    impl Engine for AsciiWords {
        type Compiled = AsciiWordsRun;

        fn compile(&mut self, sequence: &Sequence, fold: bool) -> Result<AsciiWordsRun, Refusal> {
            Ok(AsciiWordsRun(Literal.compile(sequence, fold)?))
        }
    }

    impl Compiled for AsciiWordsRun {
        fn find(
            &mut self,
            haystack: &Pieces<'_>,
            _word: &dyn Fn(char) -> bool,
            from: usize,
            to: usize,
        ) -> Option<Range<usize>> {
            let ascii = |c: char| c.is_ascii_alphanumeric() || c == '_';
            self.0.find(haystack, &ascii, from, to)
        }
    }

    #[test]
    fn an_engine_that_decides_words_by_a_class_of_its_own_is_reported() {
        assert_eq!(check(&mut AsciiWords), [WORD_CLASS]);
    }

    #[test]
    fn an_engine_that_does_not_cross_a_pieces_boundary_is_reported() {
        assert_eq!(
            check(&mut OnePiece),
            [ACROSS, FOLD, SPAN, NO_LINE_FEED, LINE_FEED, SWEEP]
        );
    }

    #[test]
    fn an_engine_that_ignores_ascii_case_is_reported() {
        let folded = |text: &str, literal: &str, from: usize, to: usize| {
            first(
                &text.to_ascii_lowercase(),
                &literal.to_ascii_lowercase(),
                from,
                to,
            )
        };
        assert_eq!(check(&mut By(folded)), [CASE, FOLD, SWEEP]);
    }

    #[test]
    fn an_engine_that_strips_a_combining_mark_is_reported() {
        let stripped = |text: &str, literal: &str, from: usize, to: usize| {
            // The mark is taken for nothing: the literal without it is
            // looked for, and the answer keeps the text's offsets.
            let literal: String = literal.chars().filter(|&c| c != '\u{301}').collect();
            first(text, &literal, from, to)
        };
        assert_eq!(check(&mut By(stripped)), [SCALARS, SWEEP]);
    }

    #[test]
    fn an_engine_that_reads_a_dot_as_any_character_is_reported() {
        let wild = |text: &str, literal: &str, from: usize, to: usize| {
            (from..=to)
                .filter(|&at| text.is_char_boundary(at))
                .find(|&at| {
                    let mut have = text[at..].chars();
                    literal
                        .chars()
                        .all(|want| have.next().is_some_and(|c| want == '.' || c == want))
                })
                .map(|at| {
                    let len: usize = text[at..]
                        .chars()
                        .take(literal.chars().count())
                        .map(char::len_utf8)
                        .sum();
                    at..at + len
                })
        };
        assert_eq!(check(&mut By(wild)), [NO_SYNTAX, SWEEP]);
    }

    #[test]
    fn an_engine_that_ignores_to_is_reported() {
        let unbounded = |text: &str, literal: &str, from: usize, _to: usize| {
            first(text, literal, from, text.len())
        };
        assert_eq!(check(&mut By(unbounded)), [SPAN, SWEEP]);
    }

    #[test]
    fn an_engine_that_ignores_from_is_reported() {
        let unbounded =
            |text: &str, literal: &str, _from: usize, to: usize| first(text, literal, 0, to);
        assert_eq!(check(&mut By(unbounded)), [ACROSS, SPAN, LINE_FEED, SWEEP]);
    }

    #[test]
    fn an_engine_that_skips_line_feeds_is_reported() {
        let joined = |text: &str, literal: &str, from: usize, to: usize| {
            // The text's line feeds are passed over while matching, so a
            // match can hold one.
            (from..=to)
                .filter(|&at| text.is_char_boundary(at))
                .find_map(|at| {
                    let mut end = at;
                    for want in literal.chars() {
                        while text[end..].starts_with('\n') {
                            end += 1;
                        }
                        let have = text[end..].chars().next()?;
                        if have != want {
                            return None;
                        }
                        end += have.len_utf8();
                    }
                    Some(at..end)
                })
        };
        assert_eq!(
            check(&mut By(joined)),
            [SPAN, NO_LINE_FEED, LINE_FEED, SWEEP]
        );
    }

    #[test]
    fn an_engine_that_stops_at_the_end_of_tos_row_is_reported() {
        let one_row = |text: &str, literal: &str, from: usize, to: usize| {
            // What an engine that takes every match to end on its row
            // sees: the text up to the end of the row that holds `to`.
            let row_end = text[to..].find('\n').map_or(text.len(), |at| to + at);
            first(&text[..row_end], literal, from, to)
        };
        assert_eq!(check(&mut By(one_row)), [LINE_FEED, SWEEP]);
    }

    #[test]
    fn an_engine_that_refuses_everything_is_reported_on_every_property() {
        /// An engine that compiles nothing.
        struct Refuses;

        impl Engine for Refuses {
            type Compiled = ByRun;

            fn compile(&mut self, _: &Sequence, _: bool) -> Result<ByRun, Refusal> {
                Err(Refusal::new("no"))
            }
        }

        assert_eq!(check(&mut Refuses), PROPERTIES);
    }

    /// The fake, keeping case when asked to fold it.
    struct IgnoresFold;

    impl Engine for IgnoresFold {
        type Compiled = LiteralRun;

        fn compile(&mut self, sequence: &Sequence, _fold: bool) -> Result<LiteralRun, Refusal> {
            Literal.compile(sequence, false)
        }
    }

    /// The fake, folding ASCII letters alone when asked to fold.
    struct AsciiFold;

    impl Engine for AsciiFold {
        type Compiled = ByRun;

        fn compile(&mut self, sequence: &Sequence, fold: bool) -> Result<ByRun, Refusal> {
            let ascii = |text: &str, literal: &str, from: usize, to: usize| {
                first(
                    &text.to_ascii_lowercase(),
                    &literal.to_ascii_lowercase(),
                    from,
                    to,
                )
            };
            match sequence.literal() {
                Some(literal) if fold => Ok(ByRun::Finder(ascii, literal, false)),
                _ => By(first).compile(sequence, fold),
            }
        }
    }

    #[test]
    fn an_engine_that_does_not_fold_when_asked_is_reported() {
        assert_eq!(check(&mut IgnoresFold), [FOLD]);
        assert_eq!(check(&mut AsciiFold), [FOLD]);
    }
}
