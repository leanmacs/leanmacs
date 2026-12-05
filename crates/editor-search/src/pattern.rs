//! The pattern syntax: a subset of Vim's `magic` syntax, parsed into a tree
//! of the crate's own.
//!
//! [`Pattern::parse`] reads what the user typed. Its answer is a
//! [`Pattern`]: the top-level alternatives, each a [`Branch`]. A branch
//! holds a [`Sequence`], which is what an engine compiles: an optional `^`
//! and `$`, and the items between, each an [`Atom`] with its [`Repeat`]. A
//! group (`\(…\)`) is an atom that holds sequences of its own, one for each
//! of its alternatives. `\<` and `\>` are zero-width atoms, which an engine
//! decides with the word class it is handed (the crate docs, "The rule of
//! which match").
//!
//! # What is built
//!
//! | Typed | Means |
//! |---|---|
//! | Any other character, and `\` before one of `\ / . * [ ] ~ ^ $` | That character |
//! | `\n` | A line feed: a match may run past its row |
//! | `\_s \_S \_d \_D \_w \_W`, `\_.` | The class, or any character, or a line feed |
//! | `\_[…]`, `\_[^…]` | The collection, or a line feed (a negated one too). A `\_[` with no closing `]` is a literal `[` |
//! | `\n` inside a collection | A line feed, in a positive collection; a negated one is unchanged by it, as in Vim. It is never a range's end: `[a-\n]` is `a`, `-` and a line feed |
//! | `\_^`, `\_$`, anywhere in a sequence; `^` right after `\n`, `$` right before `\n` | The start and the end of a row (before its line feed, or the text's end), zero-width |
//! | `.` | Any character but a line feed |
//! | `[…]`, `[^…]` | A collection, with ranges `a-z`, `]` first literal, and `\\ \] \^ \- \t` inside. None matches a line feed, as in Vim without `\_[`: a range that spans U+000A (`[\t-~]`) is cut around it, and a negated one leaves it out. A `[` with no closing `]` is a literal `[` |
//! | `*` after an atom; `\+`; `\=` and `\?`; `\{n,m}` `\{n}` `\{n,}` `\{,m}` `\{}`; `\{-…}` | Greedy repetition; one or more; zero or one; counted; and the same lazily. `*` at the start of a sequence is a literal `*` |
//! | `^` at the start of a sequence, `$` at its end | The start and the end of a row. Elsewhere each is literal |
//! | `\(…\)`, `\|` | A group, and alternatives (leftmost-first) |
//! | `\s \S \d \D \w \W \t` | A space or a tab; not one; `[0-9]`; not; `[0-9A-Za-z_]`; not; a tab. A negated class never matches a line feed |
//! | `\<`, `\>`, anywhere in a branch or a group | A word starts there; a word ends there. Each is zero-width, and the word class is the one the engine is handed |
//! | `\c`, `\C`, anywhere, in a group too | Fold case, or keep it, for the whole pattern ([`Pattern::case_flag`]); `\c` wins when both are typed. Neither is an atom: the tree is the pattern's without them |
//!
//! Whether a pattern with neither flag folds case is the caller's
//! [`crate::Case`]: `ignorecase`, and `smartcase`, which keeps case for a
//! pattern that holds an upper-case letter ([`has_uppercase`]).
//!
//! A sequence is a top-level branch or one alternative of a group: `^`
//! after `\(` or `\|` is an anchor, as in Vim, and so is `$` before `\|`
//! or `\)`. `^` right after `\n` and `$` right before it are anchors too
//! (Vim's `magic` rule), held as [`Atom::RowStart`] and [`Atom::RowEnd`]
//! among the items, as `\_^` and `\_$` are anywhere.
//!
//! # What is refused
//!
//! Each refusal carries the sentence Vim gives where it has one:
//! `E54: Unmatched \(`, `E55: Unmatched \)`, `E51: Too many \(` (Vim
//! allows nine groups), `E64: \+ follows nothing` (and the same for `\=`,
//! `\?`, `\{`, and any multi after `\<`, `\>`, `\_^`, `\_$`, or `^` or
//! `$` held as an anchor beside `\n`, where Vim would repeat the zero-width
//! assertion), `E61: Nested *` and `E62: Nested \+`
//! (a multi after a multi), `E554: Syntax error in \{...}`,
//! `E944: Reverse range in character class`, `E63: Invalid use of \_`
//! (`\_` before anything but the forms above and the classes below, or at
//! the pattern's end), and, for `~`,
//! `E33: No previous substitute regular expression`. The empty pattern is
//! refused. The rest are refused as `<atom> is not built in a pattern`:
//! `\_x` for a class whose `\x` is not built (`\_i \_I \_k \_K \_f \_F
//! \_p \_P \_x \_X \_o \_O \_h \_H \_a \_A \_l \_L \_u \_U`), as its
//! `\x` is; `\%`, `\@`, `\z` and the back-references `\1` to `\9`; `\v`,
//! `\m`, `\M` and `\V`; `[:alpha:]`-style classes; and every
//! other escape. A line feed typed in the pattern itself (not `\n`) is
//! refused as `a typed line feed is not built in a pattern`: Vim matches
//! nothing with one.
//!
//! So a pattern matches a line feed only through `\n` and the `\_` forms:
//! [`Sequence::crosses_rows`] says whether a match of a sequence may hold
//! one, and so run past its row.

use crate::Refusal;

/// A parsed pattern: its top-level alternatives, in the order typed.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Pattern {
    /// The alternatives; never empty.
    branches: Vec<Branch>,
    /// What `\c` and `\C` say of case: fold (`\c`, which wins), keep
    /// (`\C`), or nothing when neither is typed.
    case: Option<bool>,
}

/// One top-level alternative of a pattern.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Branch {
    /// What an engine is asked to match.
    sequence: Sequence,
}

/// A run of items, with the row's anchors: what an engine compiles, and
/// each alternative of a group.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Sequence {
    /// Whether a match starts at a row's start (`^` first).
    row_start: bool,
    /// Whether a match ends at a row's end (`$` last): before its line
    /// feed, or at the text's end.
    row_end: bool,
    /// The items, in order.
    items: Vec<Item>,
}

/// An atom and how often it repeats.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Item {
    /// What is matched.
    atom: Atom,
    /// How often.
    repeat: Repeat,
}

/// What one item matches once.
///
/// An engine matches on it exhaustively: it must compile every variant,
/// and a new variant is a new thing every engine is asked to do.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Atom {
    /// This character. A line feed only from `\n`.
    Char(char),
    /// Any character but a line feed (`.`).
    Any,
    /// One of the backslash classes.
    Class(Class),
    /// A collection (`[…]`).
    Collection(Collection),
    /// A group (`\(…\)`): its alternatives, leftmost-first. Never empty.
    Group(Vec<Sequence>),
    /// `\<`: zero-width, where a word starts by the word class an engine
    /// is handed. Always once: no multi follows it.
    WordStart,
    /// `\>`: zero-width, where a word ends by the word class an engine is
    /// handed. Always once: no multi follows it.
    WordEnd,
    /// What the inner atom matches, or a line feed: `\_.`, `\_s` and the
    /// other `\_` classes, `\_[…]`, and a positive collection that holds
    /// `\n`. The inner atom is always [`Atom::Any`], [`Atom::Class`] or
    /// [`Atom::Collection`].
    OrLineFeed(Box<Atom>),
    /// Zero-width, the start of a row: `\_^`, or `^` right after `\n`.
    /// Always once: no multi follows it.
    RowStart,
    /// Zero-width, the end of a row, before its line feed or at the text's
    /// end: `\_$`, or `$` right before `\n`. Always once: no multi follows
    /// it.
    RowEnd,
}

/// A backslash class. None matches a line feed.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Class {
    /// `\s`: a space or a tab.
    Space,
    /// `\S`: any character but a space, a tab or a line feed.
    NotSpace,
    /// `\d`: `[0-9]`.
    Digit,
    /// `\D`: any character but `[0-9]` or a line feed.
    NotDigit,
    /// `\w`: `[0-9A-Za-z_]`.
    Word,
    /// `\W`: any character but `[0-9A-Za-z_]` or a line feed.
    NotWord,
}

/// A collection: the characters of its ranges, or every character but
/// those and a line feed.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Collection {
    /// Whether it is negated (`[^…]`).
    negated: bool,
    /// Its ranges, each inclusive and in order (a single character is a
    /// range of one). None holds a line feed.
    ranges: Vec<(char, char)>,
}

/// How often an atom repeats: from `min` to `max` times (no `max` is no
/// bound), as many as can (`greedy`) or as few.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Repeat {
    /// The fewest.
    min: u32,
    /// The most, or none for no bound.
    max: Option<u32>,
    /// Whether as many as can are matched.
    greedy: bool,
}

impl Pattern {
    /// Parses `text` as the user typed it, or refuses it with the sentence
    /// the module docs give.
    pub fn parse(text: &str) -> Result<Pattern, Refusal> {
        if text.is_empty() {
            return Err(Refusal::new(EMPTY));
        }
        let mut parser = Parser {
            chars: text.chars().collect(),
            at: 0,
            groups: 0,
            fold: false,
            keep: false,
        };
        let mut branches = Vec::new();
        loop {
            let sequence = parser.sequence()?;
            branches.push(Branch { sequence });
            if parser.eat_escaped('|') {
                continue;
            }
            if parser.at_escaped(')') {
                return Err(Refusal::new(UNMATCHED_CLOSE));
            }
            let case = if parser.fold {
                Some(true)
            } else if parser.keep {
                Some(false)
            } else {
                None
            };
            return Ok(Pattern { branches, case });
        }
    }

    /// What `\c` and `\C` say of case: `Some(true)` to fold it (`\c`, which
    /// wins when both are typed), `Some(false)` to keep it (`\C`), and
    /// none when neither is typed, so the caller's [`crate::Case`] decides.
    pub fn case_flag(&self) -> Option<bool> {
        self.case
    }

    /// Whether a search for this pattern, typed as `text`, folds case under
    /// `case`: what `\c` or `\C` says, if either is typed; else whether
    /// `ignorecase` is on and `smartcase` does not keep case for an
    /// upper-case letter in `text` ([`has_uppercase`]), Vim's
    /// `ignorecase_opt`.
    pub fn folds(&self, text: &str, case: crate::Case) -> bool {
        self.case
            .unwrap_or_else(|| case.ignore && !(case.smart && has_uppercase(text)))
    }

    /// The top-level alternatives, in the order typed; never empty.
    pub fn branches(&self) -> &[Branch] {
        &self.branches
    }

    /// Whether a match of one of its branches may hold a line feed
    /// ([`Sequence::crosses_rows`]).
    pub fn crosses_rows(&self) -> bool {
        self.branches
            .iter()
            .any(|branch| branch.sequence.crosses_rows())
    }
}

/// Whether `text`, a pattern as typed, holds an upper-case letter as
/// `smartcase` counts one: Vim 9.1's `pat_has_uppercase` under `magic`. The
/// character after a `\` does not count, nor the one after `\_` or `\%`;
/// any other counts when its lower case differs from it (Vim's
/// `utf_isupper`), so a capital beyond ASCII counts too.
pub fn has_uppercase(text: &str) -> bool {
    let chars: Vec<char> = text.chars().collect();
    let mut at = 0;
    while let Some(&c) = chars.get(at) {
        if c == '\\' {
            at += match (chars.get(at + 1), chars.get(at + 2)) {
                (Some('_' | '%'), Some(_)) => 3,
                (Some(_), _) => 2,
                (None, _) => 1,
            };
        } else if c.to_lowercase().ne([c]) {
            return true;
        } else {
            at += 1;
        }
    }
    false
}

/// The empty pattern's refusal.
const EMPTY: &str = "the pattern is empty";
/// A `\(` with no `\)`.
const UNMATCHED_OPEN: &str = r"E54: Unmatched \(";
/// A `\)` with no `\(`.
const UNMATCHED_CLOSE: &str = r"E55: Unmatched \)";
/// A tenth group.
const TOO_MANY_GROUPS: &str = r"E51: Too many \(";
/// `~`, the last substitute's string, while no `:s` has run.
const NO_SUBSTITUTE: &str = "E33: No previous substitute regular expression";
/// A `\{` that is not closed by `}` or `\}`, or holds something but
/// digits, `-` first and one `,`.
const BRACES: &str = r"E554: Syntax error in \{...}";
/// A collection's range from a character to one before it.
const REVERSE_RANGE: &str = "E944: Reverse range in character class";

/// A line feed typed in the pattern itself, where Vim matches nothing.
const TYPED_LINE_FEED: &str = "a typed line feed is not built in a pattern";

/// A `\_` before something it does not combine with.
const INVALID_UNDERSCORE: &str = r"E63: Invalid use of \_";

/// The refusal of `atom`, as typed, which the subset does not build.
fn not_built(atom: &str) -> Refusal {
    Refusal::new(format!("{atom} is not built in a pattern"))
}

/// The most groups a pattern may hold, as in Vim.
const MAX_GROUPS: u32 = 9;

/// A pattern's characters, read from left to right.
struct Parser {
    /// The pattern.
    chars: Vec<char>,
    /// The index of the next character to read.
    at: usize,
    /// How many groups have been opened.
    groups: u32,
    /// Whether `\c` has been read.
    fold: bool,
    /// Whether `\C` has been read.
    keep: bool,
}

/// One element of a collection, as read.
enum Element {
    /// A character, and the index after it.
    Char(char, usize),
    /// `\n`, a line feed, and the index after it.
    LineFeed(usize),
    /// Something not built, and the index after it.
    Refused(Refusal, usize),
}

impl Parser {
    /// The character `ahead` places after the next one to read.
    fn peek(&self, ahead: usize) -> Option<char> {
        self.chars.get(self.at + ahead).copied()
    }

    /// Whether the next two characters are `\` and `c`.
    fn at_escaped(&self, c: char) -> bool {
        self.peek(0) == Some('\\') && self.peek(1) == Some(c)
    }

    /// Reads `\` and `c` when they come next.
    fn eat_escaped(&mut self, c: char) -> bool {
        let there = self.at_escaped(c);
        if there {
            self.at += 2;
        }
        there
    }

    /// Reads `c` when it comes next.
    fn eat(&mut self, c: char) -> bool {
        let there = self.peek(0) == Some(c);
        if there {
            self.at += 1;
        }
        there
    }

    /// Whether a sequence ends `ahead` places on: at the pattern's end, or
    /// before `\|` or `\)`.
    fn ends(&self, ahead: usize) -> bool {
        match self.peek(ahead) {
            None => true,
            Some('\\') => matches!(self.peek(ahead + 1), Some('|' | ')')),
            Some(_) => false,
        }
    }

    /// Reads a sequence up to its end, which it leaves unread: a top-level
    /// branch, or an alternative of a group.
    fn sequence(&mut self) -> Result<Sequence, Refusal> {
        let row_start = self.eat('^');
        let mut sequence = Sequence {
            row_start,
            row_end: false,
            items: Vec::new(),
        };
        // Whether the last thing read was a multi, which no multi follows.
        let mut after_multi = false;
        // Whether the last thing read was `\n`, after which `^` is an
        // anchor.
        let mut after_line_feed = false;
        while !self.ends(0) {
            let line_feed_before = std::mem::take(&mut after_line_feed);
            match (self.peek(0), self.peek(1)) {
                (Some('$'), _) if self.ends(1) => {
                    self.at += 1;
                    sequence.row_end = true;
                }
                (Some('$'), Some('\\')) if self.peek(2) == Some('n') => {
                    // Before `\n`, `$` is the row's end, as in Vim.
                    self.at += 1;
                    sequence.items.push(Item {
                        atom: Atom::RowEnd,
                        repeat: Repeat::ONCE,
                    });
                    after_multi = false;
                }
                (Some('^'), _) if line_feed_before => {
                    // After `\n`, `^` is the row's start, as in Vim.
                    self.at += 1;
                    sequence.items.push(Item {
                        atom: Atom::RowStart,
                        repeat: Repeat::ONCE,
                    });
                    after_multi = false;
                }
                (Some('*'), _) if sequence.items.is_empty() => {
                    // At a sequence's start, after `^` too, a star is itself.
                    self.at += 1;
                    sequence.items.push(Item {
                        atom: Atom::Char('*'),
                        repeat: Repeat::ONCE,
                    });
                    after_multi = false;
                }
                (Some('*'), _) => {
                    self.at += 1;
                    let repeat = Repeat {
                        min: 0,
                        max: None,
                        greedy: true,
                    };
                    let Some(last) = sequence.items.last_mut().filter(|last| last.repeats()) else {
                        return Err(Refusal::new("E64: * follows nothing"));
                    };
                    if after_multi {
                        return Err(Refusal::new("E61: Nested *"));
                    }
                    last.repeat = repeat;
                    after_multi = true;
                }
                (Some('\\'), Some(multi @ ('+' | '=' | '?' | '{'))) => {
                    self.at += 2;
                    let Some(last) = sequence.items.last_mut().filter(|last| last.repeats()) else {
                        return Err(Refusal::new(format!(r"E64: \{multi} follows nothing")));
                    };
                    if after_multi {
                        return Err(Refusal::new(format!(r"E62: Nested \{multi}")));
                    }
                    last.repeat = match multi {
                        '+' => Repeat {
                            min: 1,
                            max: None,
                            greedy: true,
                        },
                        '{' => self.braces()?,
                        _ => Repeat {
                            min: 0,
                            max: Some(1),
                            greedy: true,
                        },
                    };
                    after_multi = true;
                }
                (Some('\\'), Some(flag @ ('c' | 'C'))) => {
                    // A flag for the whole pattern, and no atom: what is
                    // around it reads as if it were not typed.
                    self.at += 2;
                    if flag == 'c' {
                        self.fold = true;
                    } else {
                        self.keep = true;
                    }
                    after_line_feed = line_feed_before;
                }
                _ => {
                    let atom = self.atom()?;
                    after_line_feed = atom == Atom::Char('\n');
                    sequence.items.push(Item {
                        atom,
                        repeat: Repeat::ONCE,
                    });
                    after_multi = false;
                }
            }
        }
        Ok(sequence)
    }

    /// Reads one atom.
    fn atom(&mut self) -> Result<Atom, Refusal> {
        let Some(c) = self.peek(0) else {
            unreachable!("an atom is read only before a sequence's end");
        };
        self.at += 1;
        match c {
            '.' => Ok(Atom::Any),
            '~' => Err(Refusal::new(NO_SUBSTITUTE)),
            '\n' => Err(Refusal::new(TYPED_LINE_FEED)),
            '[' => self.bracket(false),
            '\\' => self.escaped(),
            c => Ok(Atom::Char(c)),
        }
    }

    /// Reads what follows a backslash, which has been read.
    fn escaped(&mut self) -> Result<Atom, Refusal> {
        let Some(c) = self.peek(0) else {
            // A trailing backslash is a backslash, as in Vim.
            return Ok(Atom::Char('\\'));
        };
        self.at += 1;
        match c {
            '\\' | '/' | '.' | '*' | '[' | ']' | '~' | '^' | '$' => Ok(Atom::Char(c)),
            't' => Ok(Atom::Char('\t')),
            'n' => Ok(Atom::Char('\n')),
            's' => Ok(Atom::Class(Class::Space)),
            'S' => Ok(Atom::Class(Class::NotSpace)),
            'd' => Ok(Atom::Class(Class::Digit)),
            'D' => Ok(Atom::Class(Class::NotDigit)),
            'w' => Ok(Atom::Class(Class::Word)),
            'W' => Ok(Atom::Class(Class::NotWord)),
            '(' => self.group(),
            '<' => Ok(Atom::WordStart),
            '>' => Ok(Atom::WordEnd),
            '_' => self.underscore(),
            '%' | 'z' => {
                // The atom is named with the character that says which.
                let mut atom = format!("\\{c}");
                if let Some(which) = self.peek(0) {
                    atom.push(which);
                }
                Err(not_built(&atom))
            }
            '@' => {
                let mut atom = String::from(r"\@");
                let mut ahead = 0;
                while let Some(which) = self
                    .peek(ahead)
                    .filter(|which| "<=!>".contains(*which) || which.is_ascii_digit())
                {
                    atom.push(which);
                    ahead += 1;
                }
                Err(not_built(&atom))
            }
            c => Err(not_built(&format!("\\{c}"))),
        }
    }

    /// Reads what follows `\_`, which has been read.
    fn underscore(&mut self) -> Result<Atom, Refusal> {
        let Some(c) = self.peek(0) else {
            return Err(Refusal::new(INVALID_UNDERSCORE));
        };
        self.at += 1;
        let class = |class| Ok(Atom::OrLineFeed(Box::new(Atom::Class(class))));
        match c {
            '.' => Ok(Atom::OrLineFeed(Box::new(Atom::Any))),
            '[' => self.bracket(true),
            '^' => Ok(Atom::RowStart),
            '$' => Ok(Atom::RowEnd),
            's' => class(Class::Space),
            'S' => class(Class::NotSpace),
            'd' => class(Class::Digit),
            'D' => class(Class::NotDigit),
            'w' => class(Class::Word),
            'W' => class(Class::NotWord),
            'i' | 'I' | 'k' | 'K' | 'f' | 'F' | 'p' | 'P' | 'x' | 'X' | 'o' | 'O' | 'h' | 'H'
            | 'a' | 'A' | 'l' | 'L' | 'u' | 'U' => Err(not_built(&format!("\\_{c}"))),
            _ => Err(Refusal::new(INVALID_UNDERSCORE)),
        }
    }

    /// The atom of a `[` that has been read: its collection, or a line
    /// feed too when `or_line_feed` (it came after `\_`) or a positive
    /// collection holds `\n`; a literal `[` when no `]` closes it.
    fn bracket(&mut self, or_line_feed: bool) -> Result<Atom, Refusal> {
        match self.collection(self.at - 1)? {
            Some((collection, line_feed, after)) => {
                self.at = after;
                let positive_with_line_feed = line_feed && !collection.negated;
                let atom = Atom::Collection(collection);
                if or_line_feed || positive_with_line_feed {
                    Ok(Atom::OrLineFeed(Box::new(atom)))
                } else {
                    Ok(atom)
                }
            }
            None => Ok(Atom::Char('[')),
        }
    }

    /// Reads a group, whose `\(` has been read, through its `\)`.
    fn group(&mut self) -> Result<Atom, Refusal> {
        self.groups += 1;
        if self.groups > MAX_GROUPS {
            return Err(Refusal::new(TOO_MANY_GROUPS));
        }
        let mut alternatives = Vec::new();
        loop {
            let sequence = self.sequence()?;
            alternatives.push(sequence);
            if self.eat_escaped('|') {
                continue;
            }
            if self.eat_escaped(')') {
                return Ok(Atom::Group(alternatives));
            }
            return Err(Refusal::new(UNMATCHED_OPEN));
        }
    }

    /// Reads the rest of a `\{…}`, whose `\{` has been read.
    fn braces(&mut self) -> Result<Repeat, Refusal> {
        let greedy = !self.eat('-');
        let first = self.digits();
        let (min, max) = if self.eat(',') {
            (first.unwrap_or(0), self.digits())
        } else {
            match first {
                Some(n) => (n, Some(n)),
                None => (0, None),
            }
        };
        // Either `}` or `\}` closes it, as in Vim.
        self.eat('\\');
        if !self.eat('}') {
            return Err(Refusal::new(BRACES));
        }
        // A reversed range is put in order, as in Vim.
        let (min, max) = match max {
            Some(max) if max < min => (max, Some(min)),
            max => (min, max),
        };
        Ok(Repeat { min, max, greedy })
    }

    /// Reads a run of decimal digits, if one comes next, as a number that
    /// stops at the largest.
    fn digits(&mut self) -> Option<u32> {
        let mut number: Option<u32> = None;
        while let Some(digit) = self.peek(0).and_then(|c| c.to_digit(10)) {
            self.at += 1;
            number = Some(number.unwrap_or(0).saturating_mul(10).saturating_add(digit));
        }
        number
    }

    /// The collection whose `[` is at `open`, whether it holds `\n`, and
    /// the index after its `]`; none when no `]` closes it, so its `[` is a
    /// character. Something not built inside a closed collection refuses
    /// the pattern.
    fn collection(&self, open: usize) -> Result<Option<(Collection, bool, usize)>, Refusal> {
        let chars = &self.chars;
        let mut at = open + 1;
        let negated = chars.get(at) == Some(&'^');
        if negated {
            at += 1;
        }
        let mut ranges = Vec::new();
        // Whether `\n` is among its elements.
        let mut line_feed = false;
        // The first refusal inside, which counts only once a `]` closes it.
        let mut refusal: Option<Refusal> = None;
        let mut first = true;
        loop {
            match chars.get(at) {
                None => return Ok(None),
                Some(']') if !first => break,
                Some(_) => {}
            }
            first = false;
            match self.element(at) {
                Element::Refused(why, after) => {
                    refusal.get_or_insert(why);
                    at = after;
                }
                Element::LineFeed(after) => {
                    // Never a range's start: a `-` after it is itself.
                    line_feed = true;
                    at = after;
                }
                Element::Char(low, after) => {
                    // A range, when a `-` follows with something but the
                    // closing `]` after it.
                    let ranged = chars.get(after) == Some(&'-')
                        && chars.get(after + 1).is_some_and(|&c| c != ']');
                    if !ranged {
                        ranges.push((low, low));
                        at = after;
                        continue;
                    }
                    match self.element(after + 1) {
                        Element::Refused(why, after) => {
                            refusal.get_or_insert(why);
                            at = after;
                        }
                        Element::LineFeed(after) => {
                            // Never a range's end: `a-\n` is `a`, `-` and
                            // a line feed, as in Vim.
                            ranges.push((low, low));
                            ranges.push(('-', '-'));
                            line_feed = true;
                            at = after;
                        }
                        Element::Char(high, after) => {
                            if high < low {
                                refusal.get_or_insert(Refusal::new(REVERSE_RANGE));
                            }
                            push_without_line_feed(&mut ranges, low, high);
                            at = after;
                        }
                    }
                }
            }
        }
        match refusal {
            Some(refusal) => Err(refusal),
            None => Ok(Some((Collection { negated, ranges }, line_feed, at + 1))),
        }
    }

    /// The element of a collection at `at`.
    fn element(&self, at: usize) -> Element {
        let chars = &self.chars;
        let c = chars[at];
        match (c, chars.get(at + 1).copied()) {
            ('[', Some(kind @ (':' | '=' | '.'))) => {
                // `[:name:]`, `[=x=]` or `[.x.]`, when it is closed;
                // otherwise the `[` is a character.
                let closing = (at + 2..chars.len().saturating_sub(1))
                    .find(|&end| chars[end] == kind && chars[end + 1] == ']');
                match closing {
                    Some(end) => {
                        let class: String = chars[at..end + 2].iter().collect();
                        Element::Refused(not_built(&class), end + 2)
                    }
                    None => Element::Char('[', at + 1),
                }
            }
            ('\\', Some(escaped @ ('\\' | ']' | '^' | '-'))) => Element::Char(escaped, at + 2),
            ('\\', Some('t')) => Element::Char('\t', at + 2),
            ('\\', Some('n')) => Element::LineFeed(at + 2),
            ('\\', Some(special @ ('e' | 'r' | 'b' | 'd' | 'o' | 'x' | 'u' | 'U'))) => {
                Element::Refused(not_built(&format!("\\{special}")), at + 2)
            }
            // A backslash before anything else is a backslash, as in Vim.
            ('\\', _) => Element::Char('\\', at + 1),
            ('\n', _) => Element::Refused(Refusal::new(TYPED_LINE_FEED), at + 1),
            (c, _) => Element::Char(c, at + 1),
        }
    }
}

/// Pushes the range `low..=high` onto `ranges` without the line feed: a
/// range that spans U+000A is cut into the part before it and the part
/// after it, as Vim leaves the end of a row out of a collection without
/// `\_[`. Neither end is a line feed, which an element refuses, so each
/// part pushed holds something.
fn push_without_line_feed(ranges: &mut Vec<(char, char)>, low: char, high: char) {
    if (low..=high).contains(&'\n') {
        ranges.push((low, '\t'));
        ranges.push(('\u{b}', high));
    } else {
        ranges.push((low, high));
    }
}

impl Branch {
    /// What an engine is asked to match: the whole branch, its word
    /// boundaries among its items.
    pub fn sequence(&self) -> &Sequence {
        &self.sequence
    }
}

impl Sequence {
    /// Whether a match starts at a row's start (`^`).
    pub fn row_start(&self) -> bool {
        self.row_start
    }

    /// Whether a match ends at a row's end (`$`): before its line feed, or
    /// at the text's end.
    pub fn row_end(&self) -> bool {
        self.row_end
    }

    /// The items, in order.
    pub fn items(&self) -> &[Item] {
        &self.items
    }

    /// Whether a match of it may hold a line feed, and so run past the row
    /// it starts on: it holds `\n` or an [`Atom::OrLineFeed`], in a group
    /// too.
    pub fn crosses_rows(&self) -> bool {
        self.items.iter().any(|item| item.atom.crosses_rows())
    }

    /// The characters of the sequence, when it is a run of literal
    /// characters, each once and no anchor; otherwise none.
    pub fn literal(&self) -> Option<String> {
        if self.row_start || self.row_end {
            return None;
        }
        self.items
            .iter()
            .map(|item| match item.atom {
                Atom::Char(c) if item.repeat == Repeat::ONCE => Some(c),
                _ => None,
            })
            .collect()
    }
}

impl Item {
    /// What is matched.
    pub fn atom(&self) -> &Atom {
        &self.atom
    }

    /// How often.
    pub fn repeat(&self) -> Repeat {
        self.repeat
    }

    /// Whether a multi may follow it: a word boundary and a row's start or
    /// end are zero-width, and a multi after one follows nothing (`E64`).
    fn repeats(&self) -> bool {
        !matches!(
            self.atom,
            Atom::WordStart | Atom::WordEnd | Atom::RowStart | Atom::RowEnd
        )
    }
}

impl Atom {
    /// Whether what it matches may hold a line feed.
    fn crosses_rows(&self) -> bool {
        match self {
            Atom::Char(c) => *c == '\n',
            Atom::OrLineFeed(_) => true,
            Atom::Group(alternatives) => alternatives.iter().any(Sequence::crosses_rows),
            Atom::Any
            | Atom::Class(_)
            | Atom::Collection(_)
            | Atom::WordStart
            | Atom::WordEnd
            | Atom::RowStart
            | Atom::RowEnd => false,
        }
    }
}

impl Collection {
    /// Whether it is negated (`[^…]`): it then matches every character but
    /// those of its ranges and a line feed.
    pub fn negated(&self) -> bool {
        self.negated
    }

    /// Its ranges, each inclusive, in the order typed. None holds a line
    /// feed.
    pub fn ranges(&self) -> &[(char, char)] {
        &self.ranges
    }
}

impl Repeat {
    /// Once: an atom with no multi after it.
    pub const ONCE: Repeat = Repeat {
        min: 1,
        max: Some(1),
        greedy: true,
    };

    /// The fewest times.
    pub fn min(&self) -> u32 {
        self.min
    }

    /// The most times, or none for no bound.
    pub fn max(&self) -> Option<u32> {
        self.max
    }

    /// Whether as many as can are matched (otherwise as few).
    pub fn greedy(&self) -> bool {
        self.greedy
    }
}

#[cfg(test)]
mod tests {
    use super::{Atom, Branch, Class, Collection, Item, Pattern, Repeat, Sequence, has_uppercase};
    use crate::Case;

    /// The reason `text` is refused, or a note that it parsed.
    fn refused(text: &str) -> String {
        match Pattern::parse(text) {
            Ok(pattern) => format!("parsed as {pattern:?}"),
            Err(refusal) => refusal.reason().to_owned(),
        }
    }

    /// The one branch `text` parses to.
    fn one(text: &str) -> Branch {
        let pattern = Pattern::parse(text).unwrap_or_else(|refusal| {
            panic!("{text:?} was refused: {}", refusal.reason());
        });
        assert_eq!(pattern.branches().len(), 1, "{text:?}");
        pattern.branches()[0].clone()
    }

    /// The items of the one branch `text` parses to, with no anchor.
    fn items(text: &str) -> Vec<Item> {
        let branch = one(text);
        let sequence = branch.sequence();
        assert!(!sequence.row_start() && !sequence.row_end(), "{text:?}");
        sequence.items().to_vec()
    }

    fn once(atom: Atom) -> Item {
        Item {
            atom,
            repeat: Repeat::ONCE,
        }
    }

    fn repeated(atom: Atom, min: u32, max: Option<u32>, greedy: bool) -> Item {
        Item {
            atom,
            repeat: Repeat { min, max, greedy },
        }
    }

    fn chars(text: &str) -> Vec<Item> {
        text.chars().map(|c| once(Atom::Char(c))).collect()
    }

    fn collection(negated: bool, ranges: &[(char, char)]) -> Atom {
        Atom::Collection(Collection {
            negated,
            ranges: ranges.to_vec(),
        })
    }

    fn sequence(row_start: bool, row_end: bool, items: Vec<Item>) -> Sequence {
        Sequence {
            row_start,
            row_end,
            items,
        }
    }

    #[test]
    fn a_character_is_itself_and_so_is_an_escaped_special() {
        assert_eq!(items("foo(a|b)+?{}"), chars("foo(a|b)+?{}"));
        assert_eq!(items(r"\\\/\.\*\[\]\~\^\$"), chars(r"\/.*[]~^$"));
        assert_eq!(items("é漢🙂\r"), chars("é漢🙂\r"));
        assert_eq!(items("a b"), chars("a b"));
    }

    #[test]
    fn a_trailing_backslash_is_a_backslash() {
        assert_eq!(items(r"a\"), chars(r"a\"));
    }

    #[test]
    fn a_dot_is_any_character_and_a_tab_escape_is_a_tab() {
        assert_eq!(
            items(r"a.\t"),
            [
                once(Atom::Char('a')),
                once(Atom::Any),
                once(Atom::Char('\t'))
            ]
        );
    }

    #[test]
    fn the_backslash_classes() {
        assert_eq!(
            items(r"\s\S\d\D\w\W"),
            [
                Class::Space,
                Class::NotSpace,
                Class::Digit,
                Class::NotDigit,
                Class::Word,
                Class::NotWord
            ]
            .map(|class| once(Atom::Class(class)))
        );
    }

    #[test]
    fn a_collection_with_ranges_and_its_escapes() {
        assert_eq!(
            items("[a-cx]"),
            [once(collection(false, &[('a', 'c'), ('x', 'x')]))]
        );
        assert_eq!(
            items("[^ab]"),
            [once(collection(true, &[('a', 'a'), ('b', 'b')]))]
        );
        // `]` first is literal, also after `^`.
        assert_eq!(
            items("[]a]"),
            [once(collection(false, &[(']', ']'), ('a', 'a')]))]
        );
        assert_eq!(items("[^]]"), [once(collection(true, &[(']', ']')]))]);
        // The escapes inside a collection.
        assert_eq!(
            items(r"[\\\]\^\-\t]"),
            [once(collection(
                false,
                &[
                    ('\\', '\\'),
                    (']', ']'),
                    ('^', '^'),
                    ('-', '-'),
                    ('\t', '\t')
                ]
            ))]
        );
        // `-` first or last is literal, and so is `^` not first.
        assert_eq!(
            items("[-a^-]"),
            [once(collection(
                false,
                &[('-', '-'), ('a', 'a'), ('^', '^'), ('-', '-')]
            ))]
        );
        // A backslash before any other character is a backslash, as in Vim.
        assert_eq!(
            items(r"[\a]"),
            [once(collection(false, &[('\\', '\\'), ('a', 'a')]))]
        );
        // Specials are themselves inside.
        assert_eq!(
            items("[.*~$]"),
            [once(collection(
                false,
                &[('.', '.'), ('*', '*'), ('~', '~'), ('$', '$')]
            ))]
        );
        assert_eq!(items("[é-ü]"), [once(collection(false, &[('é', 'ü')]))]);
    }

    #[test]
    fn a_range_that_spans_a_line_feed_is_cut_around_it() {
        // `\t-~` is U+0009 to U+007E: the line feed between is left out, as
        // Vim leaves the end of a row out of a collection without `\_[`.
        assert_eq!(
            items(r"[\t-~]"),
            [once(collection(false, &[('\t', '\t'), ('\u{b}', '~')]))]
        );
        assert_eq!(
            items(r"[^\t-~]"),
            [once(collection(true, &[('\t', '\t'), ('\u{b}', '~')]))]
        );
        assert_eq!(
            items("[\u{1}-\u{10ffff}]"),
            [once(collection(
                false,
                &[('\u{1}', '\t'), ('\u{b}', '\u{10ffff}')]
            ))]
        );
        // A range that ends beside the line feed keeps its end.
        assert_eq!(
            items("[\u{1}-\t\u{b}-\r]"),
            [once(collection(false, &[('\u{1}', '\t'), ('\u{b}', '\r')]))]
        );
    }

    #[test]
    fn no_parsed_collection_holds_a_line_feed() {
        // Without `\n` no collection matches a line feed: no range of one
        // holds it.
        fn holds_a_line_feed(sequence: &Sequence) -> bool {
            sequence.items().iter().any(|item| match item.atom() {
                Atom::Collection(collection) => collection
                    .ranges()
                    .iter()
                    .any(|&(low, high)| (low..=high).contains(&'\n')),
                Atom::Group(alternatives) => alternatives.iter().any(holds_a_line_feed),
                Atom::Char(c) => *c == '\n',
                Atom::OrLineFeed(_) => true,
                Atom::Any
                | Atom::Class(_)
                | Atom::WordStart
                | Atom::WordEnd
                | Atom::RowStart
                | Atom::RowEnd => false,
            })
        }
        let edges = [
            '\u{0}',
            '\u{1}',
            '\t',
            '\u{b}',
            '\r',
            ' ',
            '~',
            'é',
            '\u{10ffff}',
        ];
        for &low in &edges {
            for &high in edges.iter().filter(|&&high| high >= low) {
                for text in [
                    format!("[{low}-{high}]"),
                    format!("[^{low}-{high}]"),
                    format!("a\\([x{low}-{high}y]\\|b\\)c"),
                ] {
                    let pattern = Pattern::parse(&text).unwrap_or_else(|refusal| {
                        panic!("{text:?} was refused: {}", refusal.reason());
                    });
                    for branch in pattern.branches() {
                        assert!(!holds_a_line_feed(branch.sequence()), "{text:?}");
                    }
                }
            }
        }
    }

    #[test]
    fn a_bracket_with_no_closing_bracket_is_a_bracket() {
        assert_eq!(items("[ab"), chars("[ab"));
        assert_eq!(items("a["), chars("a["));
        assert_eq!(items("[^"), chars("[^"));
        // An escaped `]` does not close it.
        assert_eq!(items(r"[a\]"), chars(r"[a]"));
    }

    #[test]
    fn the_multis() {
        let a = || Atom::Char('a');
        assert_eq!(items("a*"), [repeated(a(), 0, None, true)]);
        assert_eq!(items(r"a\+"), [repeated(a(), 1, None, true)]);
        assert_eq!(items(r"a\="), [repeated(a(), 0, Some(1), true)]);
        assert_eq!(items(r"a\?"), [repeated(a(), 0, Some(1), true)]);
        assert_eq!(items(r"a\{2,5}"), [repeated(a(), 2, Some(5), true)]);
        assert_eq!(items(r"a\{3}"), [repeated(a(), 3, Some(3), true)]);
        assert_eq!(items(r"a\{3,}"), [repeated(a(), 3, None, true)]);
        assert_eq!(items(r"a\{,4}"), [repeated(a(), 0, Some(4), true)]);
        assert_eq!(items(r"a\{}"), [repeated(a(), 0, None, true)]);
        assert_eq!(items(r"a\{,}"), [repeated(a(), 0, None, true)]);
        // Lazily.
        assert_eq!(items(r"a\{-}"), [repeated(a(), 0, None, false)]);
        assert_eq!(items(r"a\{-1,3}"), [repeated(a(), 1, Some(3), false)]);
        assert_eq!(items(r"a\{-2}"), [repeated(a(), 2, Some(2), false)]);
        // `\}` closes it too, and a reversed range is put in order, as in Vim.
        assert_eq!(items(r"a\{2,5\}"), [repeated(a(), 2, Some(5), true)]);
        assert_eq!(items(r"a\{5,2}"), [repeated(a(), 2, Some(5), true)]);
        // A multi takes the atom before it alone.
        assert_eq!(
            items("ab*"),
            [
                once(Atom::Char('a')),
                repeated(Atom::Char('b'), 0, None, true)
            ]
        );
        assert_eq!(items(".*"), [repeated(Atom::Any, 0, None, true)]);
    }

    #[test]
    fn a_star_at_the_start_of_a_sequence_is_a_star() {
        assert_eq!(items("*a"), chars("*a"));
        assert_eq!(one("^*").sequence(), &sequence(true, false, chars("*")));
        assert_eq!(
            items(r"\(*\)"),
            [once(Atom::Group(vec![sequence(false, false, chars("*"))]))]
        );
        let pattern = Pattern::parse(r"a\|*").unwrap();
        assert_eq!(
            pattern.branches()[1].sequence(),
            &sequence(false, false, chars("*"))
        );
    }

    #[test]
    fn a_group_and_its_alternatives() {
        assert_eq!(
            items(r"x\(ab\|c\)*"),
            [
                once(Atom::Char('x')),
                repeated(
                    Atom::Group(vec![
                        sequence(false, false, chars("ab")),
                        sequence(false, false, chars("c"))
                    ]),
                    0,
                    None,
                    true
                )
            ]
        );
        // An empty group, and an empty alternative.
        assert_eq!(
            items(r"\(\|a\)"),
            [once(Atom::Group(vec![
                sequence(false, false, vec![]),
                sequence(false, false, chars("a"))
            ]))]
        );
    }

    #[test]
    fn top_level_alternatives_are_branches_in_order() {
        let pattern = Pattern::parse(r"foo\|bar\|").unwrap();
        let sequences: Vec<&Sequence> = pattern.branches().iter().map(Branch::sequence).collect();
        assert_eq!(
            sequences,
            [
                &sequence(false, false, chars("foo")),
                &sequence(false, false, chars("bar")),
                &sequence(false, false, vec![])
            ]
        );
    }

    #[test]
    fn a_caret_first_and_a_dollar_last_are_the_rows_anchors() {
        assert_eq!(one("^foo$").sequence(), &sequence(true, true, chars("foo")));
        assert_eq!(one("^").sequence(), &sequence(true, false, vec![]));
        assert_eq!(one("$").sequence(), &sequence(false, true, vec![]));
        // Elsewhere each is itself.
        assert_eq!(items("a^b$c"), chars("a^b$c"));
        assert_eq!(one("^^$$").sequence(), &sequence(true, true, chars("^$")));
        // At each branch's ends, and at a group alternative's.
        let pattern = Pattern::parse(r"^a$\|^b$").unwrap();
        for branch in pattern.branches() {
            assert!(branch.sequence().row_start() && branch.sequence().row_end());
        }
        assert_eq!(
            items(r"\(^a\|b$\)"),
            [once(Atom::Group(vec![
                sequence(true, false, chars("a")),
                sequence(false, true, chars("b"))
            ]))]
        );
    }

    #[test]
    fn word_boundaries_at_a_branchs_ends() {
        let start = || once(Atom::WordStart);
        let end = || once(Atom::WordEnd);
        let mut whole = vec![start()];
        whole.extend(chars("foo"));
        whole.push(end());
        assert_eq!(items(r"\<foo\>"), whole);
        assert_eq!(items(r"\<foo")[0], start());
        assert_eq!(items(r"foo\>").last(), Some(&end()));
        // With the row's anchors outside them.
        assert_eq!(
            one(r"^\<foo\>$").sequence(),
            &sequence(true, true, whole.clone())
        );
        // On each branch.
        let pattern = Pattern::parse(r"\<foo\>\|\<bar\>").unwrap();
        assert_eq!(pattern.branches().len(), 2);
        assert_eq!(pattern.branches()[0].sequence().items(), whole);
    }

    #[test]
    fn word_boundaries_anywhere_are_zero_width_atoms() {
        let start = || once(Atom::WordStart);
        let end = || once(Atom::WordEnd);
        let a = || once(Atom::Char('a'));
        let b = || once(Atom::Char('b'));
        assert_eq!(items(r"a\<b"), [a(), start(), b()]);
        assert_eq!(items(r"a\>b"), [a(), end(), b()]);
        assert_eq!(items(r"\<\<a"), [start(), start(), a()]);
        assert_eq!(items(r"a\>\>"), [a(), end(), end()]);
        assert_eq!(
            items(r"\(\<a\)"),
            [once(Atom::Group(vec![sequence(
                false,
                false,
                vec![start(), a()]
            )]))]
        );
        assert_eq!(
            items(r"\(a\>\)"),
            [once(Atom::Group(vec![sequence(
                false,
                false,
                vec![a(), end()]
            )]))]
        );
        let mut first = chars("ab");
        first.push(once(Atom::Group(vec![
            sequence(false, false, vec![end()]),
            sequence(false, false, chars("c")),
        ])));
        assert_eq!(items(r"ab\(\>\|c\)"), first);
        // `^` after `\<` is a character, and `$` before `\>`.
        let mut kept = vec![start()];
        kept.extend(chars("^a$"));
        kept.push(end());
        assert_eq!(items(r"\<^a$\>"), kept);
    }

    #[test]
    fn a_multi_after_a_word_boundary_follows_nothing() {
        assert_eq!(refused(r"\<*"), r"E64: * follows nothing");
        assert_eq!(refused(r"a\<*"), r"E64: * follows nothing");
        assert_eq!(refused(r"a\>\+"), r"E64: \+ follows nothing");
        assert_eq!(refused(r"\(\<\=\)"), r"E64: \= follows nothing");
        assert_eq!(refused(r"a\>\{2}"), r"E64: \{ follows nothing");
    }

    #[test]
    fn a_literal_sequence_answers_its_characters() {
        assert_eq!(one(r"a\.b").sequence().literal().as_deref(), Some("a.b"));
        // A word boundary is no character, so a sequence that holds one is
        // not a literal run.
        assert_eq!(one(r"\<foo\>").sequence().literal(), None);
        assert_eq!(one("a.b").sequence().literal(), None);
        assert_eq!(one("^ab").sequence().literal(), None);
        assert_eq!(one("ab$").sequence().literal(), None);
        assert_eq!(one("ab*").sequence().literal(), None);
        assert_eq!(one("[a]").sequence().literal(), None);
    }

    #[test]
    fn the_sentences_vim_gives() {
        assert_eq!(refused(r"\(a"), r"E54: Unmatched \(");
        assert_eq!(refused(r"\(a\|b"), r"E54: Unmatched \(");
        assert_eq!(refused(r"a\)"), r"E55: Unmatched \)");
        assert_eq!(refused(r"a\|b\)"), r"E55: Unmatched \)");
        assert_eq!(refused(r"\+"), r"E64: \+ follows nothing");
        assert_eq!(refused(r"\="), r"E64: \= follows nothing");
        assert_eq!(refused(r"\?"), r"E64: \? follows nothing");
        assert_eq!(refused(r"\{2}"), r"E64: \{ follows nothing");
        assert_eq!(refused(r"a\|\+"), r"E64: \+ follows nothing");
        assert_eq!(refused(r"\(\+\)"), r"E64: \+ follows nothing");
        assert_eq!(refused(r"^\+"), r"E64: \+ follows nothing");
        assert_eq!(
            refused("~"),
            "E33: No previous substitute regular expression"
        );
        assert_eq!(
            refused("a~"),
            "E33: No previous substitute regular expression"
        );
        assert_eq!(refused("a**"), "E61: Nested *");
        assert_eq!(refused(r"a*\+"), r"E62: Nested \+");
        assert_eq!(refused(r"a\{2}\="), r"E62: Nested \=");
        assert_eq!(refused(r"a\+\{2}"), r"E62: Nested \{");
        assert_eq!(refused(r"a\{2"), r"E554: Syntax error in \{...}");
        assert_eq!(refused(r"a\{x}"), r"E554: Syntax error in \{...}");
        assert_eq!(refused(r"a\{1,2,3}"), r"E554: Syntax error in \{...}");
        assert_eq!(refused("[z-a]"), "E944: Reverse range in character class");
        assert_eq!(
            refused(r"\(\(\(\(\(\(\(\(\(\(a\)\)\)\)\)\)\)\)\)\)"),
            r"E51: Too many \("
        );
        assert_eq!(
            refused(r"\(a\)\(a\)\(a\)\(a\)\(a\)\(a\)\(a\)\(a\)\(a\)\(a\)"),
            r"E51: Too many \("
        );
        // Nine groups are allowed.
        assert!(Pattern::parse(r"\(a\)\(a\)\(a\)\(a\)\(a\)\(a\)\(a\)\(a\)\(a\)").is_ok());
    }

    #[test]
    fn the_empty_pattern_is_refused() {
        assert_eq!(refused(""), "the pattern is empty");
    }

    #[test]
    fn what_is_not_built_is_refused_by_name() {
        for (text, atom) in [
            (r"\_a", r"\_a"),
            (r"\_x", r"\_x"),
            (r"\_i", r"\_i"),
            (r"\_U", r"\_U"),
            (r"\%(a\)", r"\%("),
            (r"\%V", r"\%V"),
            (r"\%^", r"\%^"),
            (r"a\@=", r"\@="),
            (r"a\@<!", r"\@<!"),
            (r"\zs", r"\zs"),
            (r"\z(", r"\z("),
            (r"\(a\)\1", r"\1"),
            (r"\9", r"\9"),
            (r"\v", r"\v"),
            (r"\m", r"\m"),
            (r"\M", r"\M"),
            (r"\V", r"\V"),
            ("[[:alpha:]]", "[:alpha:]"),
            ("[[=a=]]", "[=a=]"),
            ("[[.a.]]", "[.a.]"),
            (r"\i", r"\i"),
            (r"\k", r"\k"),
            (r"\a", r"\a"),
            (r"\x", r"\x"),
            (r"\u", r"\u"),
            (r"\e", r"\e"),
            (r"\r", r"\r"),
            (r"\&", r"\&"),
            (r"\-", r"\-"),
            (r"[\e]", r"\e"),
            (r"[\d65]", r"\d"),
        ] {
            assert_eq!(
                refused(text),
                format!("{atom} is not built in a pattern"),
                "{text:?}"
            );
        }
    }

    #[test]
    fn a_line_feed_escape_is_a_line_feed() {
        let feed = || once(Atom::Char('\n'));
        assert_eq!(
            items(r"a\nb"),
            [once(Atom::Char('a')), feed(), once(Atom::Char('b'))]
        );
        assert_eq!(items(r"\n\+"), [repeated(Atom::Char('\n'), 1, None, true)]);
        assert_eq!(
            items(r"\n\{2}"),
            [repeated(Atom::Char('\n'), 2, Some(2), true)]
        );
        assert_eq!(one(r"a\nb").sequence().literal().as_deref(), Some("a\nb"));
    }

    #[test]
    fn a_sequence_crosses_rows_when_it_holds_a_line_feed() {
        let crosses = |text: &str| Pattern::parse(text).unwrap().crosses_rows();
        assert!(crosses(r"a\nb"));
        assert!(crosses(r"x\(a\|b\n\)"));
        assert!(crosses(r"a\|\n"));
        assert!(!crosses("a.b"));
        assert!(!crosses(r"[^a]\S\(x\|y\)*"));
        assert!(one(r"\(\n\)").sequence().crosses_rows());
        assert!(!one(r"\(n\)").sequence().crosses_rows());
    }

    #[test]
    fn an_underscore_class_is_the_class_or_a_line_feed() {
        let or = |atom: Atom| once(Atom::OrLineFeed(Box::new(atom)));
        assert_eq!(
            items(r"\_s\_S\_d\_D\_w\_W"),
            [
                Class::Space,
                Class::NotSpace,
                Class::Digit,
                Class::NotDigit,
                Class::Word,
                Class::NotWord
            ]
            .map(|class| or(Atom::Class(class)))
        );
        assert_eq!(items(r"\_."), [or(Atom::Any)]);
        assert_eq!(items(r"\_[a-z]"), [or(collection(false, &[('a', 'z')]))]);
        assert_eq!(items(r"\_[^b]"), [or(collection(true, &[('b', 'b')]))]);
        // `\_[` with no closing `]` is a literal `[`, as in Vim.
        assert_eq!(items(r"\_[ab"), chars("[ab"));
        assert_eq!(
            items(r"\_s\+"),
            [Item {
                atom: Atom::OrLineFeed(Box::new(Atom::Class(Class::Space))),
                repeat: Repeat {
                    min: 1,
                    max: None,
                    greedy: true
                }
            }]
        );
    }

    #[test]
    fn a_line_feed_escape_in_a_collection() {
        let or = |atom: Atom| once(Atom::OrLineFeed(Box::new(atom)));
        // In a positive collection it adds a line feed; in a negated one
        // it adds nothing, as in Vim.
        assert_eq!(items(r"[b\n]"), [or(collection(false, &[('b', 'b')]))]);
        assert_eq!(items(r"[^x\n]"), [once(collection(true, &[('x', 'x')]))]);
        assert_eq!(items(r"\_[^x\n]"), [or(collection(true, &[('x', 'x')]))]);
        // Never a range's end or start: the `-` beside it is itself.
        assert_eq!(
            items(r"[a-\n]"),
            [or(collection(false, &[('a', 'a'), ('-', '-')]))]
        );
        assert_eq!(
            items(r"[\n-x]"),
            [or(collection(false, &[('-', '-'), ('x', 'x')]))]
        );
    }

    #[test]
    fn a_rows_start_and_end_anywhere_and_beside_a_line_feed() {
        let start = || once(Atom::RowStart);
        let end = || once(Atom::RowEnd);
        let feed = || once(Atom::Char('\n'));
        let mut both = chars("foo");
        both.extend([end(), feed()]);
        both.extend(chars("bar"));
        assert_eq!(items(r"foo$\nbar"), both);
        let mut after = chars("foo");
        after.extend([feed(), start()]);
        after.extend(chars("bar"));
        assert_eq!(items(r"foo\n^bar"), after);
        // Elsewhere mid-pattern each is itself.
        let mut kept = chars("x^");
        kept.push(feed());
        kept.extend(chars("bar"));
        assert_eq!(items(r"x^\nbar"), kept);
        let mut starred = chars("b");
        starred.push(repeated(Atom::Char('\n'), 0, None, true));
        starred.extend(chars("^c"));
        assert_eq!(items(r"b\n*^c"), starred);
        // `\_^` and `\_$` anywhere.
        let mut anywhere = chars("o");
        anywhere.push(end());
        anywhere.push(once(Atom::OrLineFeed(Box::new(Atom::Any))));
        anywhere.push(start());
        anywhere.extend(chars("b"));
        assert_eq!(items(r"o\_$\_.\_^b"), anywhere);
    }

    #[test]
    fn the_underscore_refusals() {
        assert_eq!(refused(r"\_t"), r"E63: Invalid use of \_");
        assert_eq!(refused(r"\_z"), r"E63: Invalid use of \_");
        assert_eq!(refused(r"a\_"), r"E63: Invalid use of \_");
        assert_eq!(refused(r"\_$*"), r"E64: * follows nothing");
        assert_eq!(refused(r"\_^\+b"), r"E64: \+ follows nothing");
        assert_eq!(refused(r"a$\n^\="), r"E64: \= follows nothing");
    }

    #[test]
    fn what_may_cross_rows_beyond_a_line_feed_escape() {
        let crosses = |text: &str| Pattern::parse(text).unwrap().crosses_rows();
        assert!(crosses(r"\_s"));
        assert!(crosses(r"\_."));
        assert!(crosses(r"[b\n]"));
        assert!(crosses(r"\(\_[^a]\)"));
        assert!(!crosses(r"[^x\n]"));
        assert!(!crosses(r"\_^a\_$"));
    }

    #[test]
    fn a_typed_line_feed_is_refused() {
        // Vim matches nothing with a line feed typed in the pattern; `\n`
        // is how one is matched.
        for text in ["a\nb", "\n", "[\n]", "[a\nb]"] {
            assert_eq!(
                refused(text),
                "a typed line feed is not built in a pattern",
                "{text:?}"
            );
        }
    }

    #[test]
    fn an_unclosed_collection_with_something_unbuilt_in_it_is_a_bracket() {
        // The class inside is not refused: with no `]` to close the outer
        // collection, its `[` is a character, and what follows is read
        // again, as a collection of the characters `:alph`.
        assert_eq!(
            items("[[:alpha:]"),
            [
                once(Atom::Char('[')),
                once(collection(
                    false,
                    &[
                        (':', ':'),
                        ('a', 'a'),
                        ('l', 'l'),
                        ('p', 'p'),
                        ('h', 'h'),
                        ('a', 'a'),
                        (':', ':')
                    ]
                ))
            ]
        );
    }

    #[test]
    fn a_case_flag_anywhere_parses_to_the_tree_without_it() {
        let plain = Pattern::parse("foo").unwrap();
        for (text, flag) in [
            (r"\cfoo", Some(true)),
            (r"foo\c", Some(true)),
            (r"f\coo", Some(true)),
            (r"\Cfoo", Some(false)),
            (r"foo\C", Some(false)),
            (r"fo\Co", Some(false)),
            ("foo", None),
        ] {
            let pattern = Pattern::parse(text).unwrap();
            assert_eq!(pattern.branches(), plain.branches(), "{text:?}");
            assert_eq!(pattern.case_flag(), flag, "{text:?}");
        }
        // In a group, and in a later branch, it is the whole pattern's.
        let grouped = Pattern::parse(r"x\(a\c\|b\)").unwrap();
        assert_eq!(
            grouped.branches(),
            Pattern::parse(r"x\(a\|b\)").unwrap().branches()
        );
        assert_eq!(grouped.case_flag(), Some(true));
        assert_eq!(Pattern::parse(r"a\|b\C").unwrap().case_flag(), Some(false));
        // `\c` wins over `\C`, whichever comes first, as in Vim.
        assert_eq!(Pattern::parse(r"\c\CFOO").unwrap().case_flag(), Some(true));
        assert_eq!(Pattern::parse(r"\C\cFOO").unwrap().case_flag(), Some(true));
        // The atom before it still takes a multi after it.
        assert_eq!(items(r"a\c*"), items("a*"));
        // Inside a collection it is no flag.
        let collected = Pattern::parse(r"[\c]").unwrap();
        assert_eq!(collected.case_flag(), None);
    }

    #[test]
    fn smartcase_counts_an_upper_case_letter_as_vim_does() {
        for text in ["Foo", "[A-Z]oo", r"\_[F]oo", r"\<A", "É", "fOo"] {
            assert!(has_uppercase(text), "{text:?}");
        }
        // The character after `\`, `\_` or `\%` does not count.
        for text in [
            "foo", r"\Soo", r"\Woo", r"\Doo", r"\%V", r"\_S", r"a\C", "é", "",
        ] {
            assert!(!has_uppercase(text), "{text:?}");
        }
    }

    #[test]
    fn a_pattern_folds_by_its_flag_else_by_the_case_it_is_searched_with() {
        let folds = |text: &str, ignore: bool, smart: bool| {
            Pattern::parse(text)
                .unwrap()
                .folds(text, Case { ignore, smart })
        };
        // Vim 9.1's answers (Table C of the phase's plan).
        assert!(!folds("foo", false, false));
        assert!(folds(r"foo\c", false, false));
        assert!(folds("foo", true, false));
        assert!(!folds(r"foo\C", true, false));
        assert!(folds(r"\c\CFOO", false, false));
        assert!(folds("FOO", true, false));
        assert!(folds("foo", true, true));
        assert!(!folds("FOO", true, true));
        assert!(folds(r"fOo\c", true, true));
        // `smartcase` alone does nothing.
        assert!(!folds("fOO", false, true));
        assert!(!folds("foo", false, true));
        assert!(!Pattern::parse("foo").unwrap().folds("foo", Case::default()));
    }
}
