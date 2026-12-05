//! The search of a sequence that holds a word boundary (`\<`, `\>`) or may
//! match a line feed: the library's Thompson NFA, simulated here, so each
//! boundary is decided with the word class the port hands in, and a match
//! that runs past its row is read only as far as it may go.
//!
//! The library decides its own word looks with a class it fixes (ASCII, or
//! Unicode `\w`), which is not the text's, and offers no hook to change it;
//! so the library compiles the NFA, with `\<` and `\>` as its looks
//! `WordStartAscii` and `WordEndAscii`, which it never evaluates, and
//! [`PikeVm`] walks it. A sequence that may match a line feed is walked
//! here too: the library's meta regex would read on to the end of the span
//! it is shown to find a match's end, and the span of a match that may run
//! past its row is the rest of the text, so each question of a row's walk
//! would read the rest of the text. The walk instead stops as soon as no
//! thread is live past `to`. It is a Pike VM: every thread steps over the text
//! a byte at a time together, in priority order, and a state is taken once
//! a step, by the thread of highest priority that reaches it. So it keeps
//! leftmost-first priority, and `.*`, `\{-}` and alternation give the
//! answer a backtracking search would, as Vim's do, in time linear in the
//! bytes walked times the NFA's states.
//!
//! While no thread is live and no match is held, the walk asks a skip for
//! the next place a match may start, and jumps there: the adapter answers
//! with the library's regex for the sequence with its boundaries made
//! empty, whose matches start everywhere the sequence's do and more, shown
//! a window of the row of bounded length so each answer costs a bounded
//! number of bytes (`candidate` in the crate root).

use std::ops::Range;

use editor_search::{Pieces, Refusal};
use regex_automata::nfa::thompson::{self, NFA, State, WhichCaptures};
use regex_automata::util::look::Look;
use regex_automata::util::primitives::StateID;
use regex_syntax::hir::Hir;

use crate::TOO_LARGE;

/// A sequence with word boundaries, compiled: the library's NFA and the
/// scratch memory of its walks, made once and reused.
pub(crate) struct PikeVm {
    /// The NFA, anchored at each start the walk gives it.
    nfa: NFA,
    /// The threads at the place the walk is at.
    current: Threads,
    /// The threads at the place after it, as the step builds them.
    next: Threads,
    /// The states still to follow in an epsilon closure.
    stack: Vec<StateID>,
    /// The bytes stepped over, over every walk: the work the walks have
    /// done.
    pub(crate) stepped: usize,
}

/// The threads at one place of a walk, in priority order.
struct Threads {
    /// Each state that reads a byte or matches, with where its thread
    /// started.
    list: Vec<(StateID, usize)>,
    /// For each state, the generation in which it was last taken.
    taken: Vec<u64>,
    /// The generation of the place these threads are at.
    generation: u64,
}

impl Threads {
    /// No threads, for an NFA of `states` states.
    fn new(states: usize) -> Self {
        Self {
            list: Vec::new(),
            taken: vec![0; states],
            generation: 1,
        }
    }

    /// Drops every thread, for a new place.
    fn clear(&mut self) {
        self.list.clear();
        self.generation += 1;
    }
}

/// What the walk is asked about one text: the text, its word class, and
/// the place the closure is made at.
struct At<'h, 'p> {
    /// The text.
    haystack: &'h Pieces<'p>,
    /// Its word class.
    word: &'h dyn Fn(char) -> bool,
    /// The place.
    at: usize,
}

impl PikeVm {
    /// The NFA of `hir`, which holds `\<` and `\>` as the looks
    /// `WordStartAscii` and `WordEndAscii`; refused with Vim's sentence for
    /// a pattern too large when it is larger than `limit` bytes.
    pub(crate) fn new(hir: &Hir, limit: usize) -> Result<Self, Refusal> {
        let nfa = thompson::Compiler::new()
            .configure(
                thompson::Config::new()
                    .utf8(true)
                    .which_captures(WhichCaptures::None)
                    .nfa_size_limit(Some(limit)),
            )
            .build_from_hir(hir)
            .map_err(|_| Refusal::new(TOO_LARGE))?;
        let states = nfa.states().len();
        Ok(Self {
            nfa,
            current: Threads::new(states),
            next: Threads::new(states),
            stack: Vec::new(),
            stepped: 0,
        })
    }

    /// The leftmost-first match that starts in `from..=to`, walked up to
    /// `end` at the furthest (the end of the row that holds `to` for a
    /// sequence that does not cross rows, the text's end for one that
    /// does), with `word` the text's word class. The walk stops once no
    /// thread is live past `to`. `skip` answers, for a place, the first
    /// place at or after it and by `to` where a match may start, or none
    /// when none may.
    pub(crate) fn find(
        &mut self,
        haystack: &Pieces<'_>,
        word: &dyn Fn(char) -> bool,
        from: usize,
        to: usize,
        end: usize,
        skip: &mut dyn FnMut(usize) -> Option<usize>,
    ) -> Option<Range<usize>> {
        let mut bytes = Bytes::new(haystack, from);
        let Self {
            nfa,
            current,
            next,
            stack,
            stepped,
        } = self;
        current.clear();
        let mut matched: Option<Range<usize>> = None;
        let mut at = from;
        loop {
            let byte = (at < end).then(|| bytes.at(at));
            let boundary = byte.is_none_or(|byte| byte & 0xC0 != 0x80);
            if matched.is_none() && at <= to && boundary {
                if current.list.is_empty() {
                    // No thread is live: jump to where a match may start.
                    let Some(start) = skip(at) else {
                        break;
                    };
                    at = start;
                }
                let place = At { haystack, word, at };
                // The new thread is the last: every live one started
                // before it, so is leftmost and takes priority.
                close(nfa, stack, current, &place, nfa.start_anchored(), at);
            } else if current.list.is_empty() && (matched.is_some() || at > to) {
                break;
            }
            let byte = (at < end).then(|| bytes.at(at));
            next.clear();
            let place = At {
                haystack,
                word,
                at: at + 1,
            };
            for &(id, start) in &current.list {
                let goes = match nfa.state(id) {
                    State::Match { .. } => {
                        // The threads after this one have lower priority,
                        // and are cut.
                        matched = Some(start..at);
                        break;
                    }
                    State::ByteRange { trans } => byte
                        .filter(|&byte| trans.matches_byte(byte))
                        .map(|_| trans.next),
                    State::Sparse(sparse) => byte.and_then(|byte| sparse.matches_byte(byte)),
                    State::Dense(dense) => byte.and_then(|byte| dense.matches_byte(byte)),
                    _ => None,
                };
                if let Some(goes) = goes {
                    close(nfa, stack, next, &place, goes, start);
                }
            }
            std::mem::swap(current, next);
            if at >= end {
                break;
            }
            *stepped += 1;
            at += 1;
        }
        matched
    }
}

/// Adds to `threads` the states reached from `id` by epsilon transitions
/// at `place`, for a thread that started at `start`, in priority order,
/// each state once a generation.
fn close(
    nfa: &NFA,
    stack: &mut Vec<StateID>,
    threads: &mut Threads,
    place: &At<'_, '_>,
    id: StateID,
    start: usize,
) {
    stack.push(id);
    while let Some(id) = stack.pop() {
        let taken = &mut threads.taken[id.as_usize()];
        if *taken == threads.generation {
            continue;
        }
        *taken = threads.generation;
        match nfa.state(id) {
            State::ByteRange { .. } | State::Sparse(_) | State::Dense(_) | State::Match { .. } => {
                threads.list.push((id, start));
            }
            State::Look { look, next } => {
                if holds(*look, place) {
                    stack.push(*next);
                }
            }
            State::Union { alternates } => stack.extend(alternates.iter().rev()),
            State::BinaryUnion { alt1, alt2 } => stack.extend([*alt2, *alt1]),
            State::Capture { next, .. } => stack.push(*next),
            State::Fail => {}
        }
    }
}

/// Whether `look` holds at `place`. The adapter builds four looks: a row's
/// start and end, and `\<` and `\>` as the ASCII word looks, decided here
/// with the class handed in. Any other is never built, and holds nowhere.
fn holds(look: Look, place: &At<'_, '_>) -> bool {
    let At { haystack, word, at } = *place;
    match look {
        Look::StartLF => haystack.char_before(at).is_none_or(|c| c == '\n'),
        Look::EndLF => haystack.char_at(at).is_none_or(|c| c == '\n'),
        Look::WordStartAscii => haystack.word_starts_at(word, at),
        Look::WordEndAscii => haystack.word_ends_at(word, at),
        _ => false,
    }
}

/// The bytes of a text's pieces, read at places that never go back.
struct Bytes<'h, 'p> {
    /// The text.
    haystack: &'h Pieces<'p>,
    /// The index of the piece the last place read was in.
    index: usize,
}

impl<'h, 'p> Bytes<'h, 'p> {
    /// The bytes of `haystack`, to be read from `from` on.
    fn new(haystack: &'h Pieces<'p>, from: usize) -> Self {
        Self {
            haystack,
            index: haystack.piece_holding(from),
        }
    }

    /// The byte at `at`, which is before the text's end and not before
    /// the last place read.
    fn at(&mut self, at: usize) -> u8 {
        let pieces = self.haystack.pieces();
        while at >= self.haystack.start_of(self.index) + pieces[self.index].len() {
            self.index += 1;
        }
        pieces[self.index].as_bytes()[at - self.haystack.start_of(self.index)]
    }
}

#[cfg(test)]
mod tests {
    use std::ops::Range;

    use editor_search::{Pattern, Pieces};

    use super::PikeVm;
    use crate::{Boundaries, of_sequence};

    /// The text's word class, as `editor-text` states it.
    fn word(c: char) -> bool {
        c.is_ascii_alphanumeric() || c == '_' || u32::from(c) >= 0x80
    }

    /// Where `pattern`, one branch, first matches in `pieces` from `from`
    /// to `to`, walked with no skip: each place is tried.
    fn find(pattern: &str, pieces: &[&str], from: usize, to: usize) -> Option<Range<usize>> {
        let parsed = Pattern::parse(pattern).unwrap();
        let hir = of_sequence(parsed.branches()[0].sequence(), Boundaries::Looks, false);
        let mut vm = PikeVm::new(&hir, 1 << 20).unwrap();
        let haystack = Pieces::new(pieces);
        let end = if parsed.crosses_rows() {
            haystack.len()
        } else {
            haystack.row_end(to)
        };
        vm.find(&haystack, &word, from, to, end, &mut Some)
    }

    #[test]
    fn the_earlier_alternative_wins_unless_its_boundary_fails() {
        assert_eq!(find(r"\(a\|ab\)\>", &["ab"], 0, 2), Some(0..2));
        assert_eq!(find(r"\(a\|ab\)\>", &["a ab"], 0, 4), Some(0..1));
        assert_eq!(find(r"\(ab\|a\)", &["ab"], 0, 2), Some(0..2));
    }

    #[test]
    fn greedy_backs_off_and_lazy_reaches_to_a_word_end() {
        assert_eq!(find(r"\<x.*\>", &["xy z!"], 0, 5), Some(0..4));
        assert_eq!(find(r"\<x.\{-}\>", &["xy z!"], 0, 5), Some(0..2));
        assert_eq!(find(r"x.\{-}\>", &["xy z!"], 0, 5), Some(0..2));
    }

    #[test]
    fn a_match_starts_in_the_span_alone() {
        assert_eq!(find(r"\<b", &["b b b"], 1, 3), Some(2..3));
        assert_eq!(find(r"\<b", &["b b b"], 1, 1), None);
        // It may end past `to`.
        assert_eq!(find(r"\<bb\>", &["a bb"], 0, 2), Some(2..4));
    }

    #[test]
    fn the_anchors_and_boundaries_see_the_text_outside_the_span() {
        assert_eq!(find(r"^\<a", &["ba\na"], 1, 4), Some(3..4));
        assert_eq!(find(r"a\>$", &["ab\na"], 0, 4), Some(3..4));
        // An assertion at `from` sees the character before it.
        assert_eq!(find(r"\<a", &["ba a"], 1, 4), Some(3..4));
        assert_eq!(find(r"\<a", &["b", "a a"], 1, 4), Some(3..4));
    }

    #[test]
    fn the_walk_crosses_the_pieces_boundaries() {
        assert_eq!(find(r"\<x.*\>", &["x", "y ", "z!"], 0, 5), Some(0..4));
        assert_eq!(find(r"\<é\>", &["aé ", "é"], 0, 6), Some(4..6));
    }

    #[test]
    fn an_nfa_larger_than_the_limit_is_refused_with_vims_sentence() {
        let parsed = Pattern::parse(r"\<foo\>").unwrap();
        let hir = of_sequence(parsed.branches()[0].sequence(), Boundaries::Looks, false);
        let refusal = PikeVm::new(&hir, 16)
            .err()
            .map(|refusal| refusal.reason().to_owned());
        assert_eq!(
            refusal.as_deref(),
            Some("E363: pattern uses more memory than 'maxmempattern'")
        );
    }

    #[test]
    fn a_skip_that_says_none_may_start_ends_the_walk() {
        let parsed = Pattern::parse(r"\<a").unwrap();
        let hir = of_sequence(parsed.branches()[0].sequence(), Boundaries::Looks, false);
        let mut vm = PikeVm::new(&hir, 1 << 20).unwrap();
        let pieces = Pieces::new(&["a a"]);
        assert_eq!(vm.find(&pieces, &word, 0, 3, 3, &mut |_| None), None);
        // A skip to 2 passes over the match at 0.
        assert_eq!(
            vm.find(&pieces, &word, 0, 3, 3, &mut |at| Some(at.max(2))),
            Some(2..3)
        );
    }

    #[test]
    fn a_match_runs_past_its_row_up_to_the_end_it_is_given() {
        assert_eq!(find(r"a\nb", &["xa\nb"], 0, 1), Some(1..4));
        assert_eq!(find(r"a\nb", &["xa", "\n", "b"], 0, 1), Some(1..4));
        assert_eq!(find(r"\<a\nb\>", &["a\nbc a\nb"], 0, 7), Some(5..8));
        // Walked only to the end of `to`'s row, it is not seen.
        let parsed = Pattern::parse(r"a\nb").unwrap();
        let hir = of_sequence(parsed.branches()[0].sequence(), Boundaries::Looks, false);
        let mut vm = PikeVm::new(&hir, 1 << 20).unwrap();
        let haystack = Pieces::new(&["a\nb"]);
        assert_eq!(vm.find(&haystack, &word, 0, 0, 1, &mut Some), None);
    }
}
