//! A session's events not yet taken, and the rules that filter them before
//! they reach Lean.
//!
//! An event reaches Lean when a `next` takes it (`lsp-api`'s
//! `LspApi/Request.lean`, "Which requests are withdrawn"), so each rule is
//! applied to the events already queued as well as to one arriving:
//!
//! - **Superseded diagnostics** ([`Queue::diagnostics`]): a document's
//!   diagnostics replace any of the same document still queued, whatever
//!   their versions, so of two that arrive before a `next`, Lean sees the
//!   second's. Every other event keeps its place.
//! - **Withdrawn answers** ([`Queue::withdraw`]): the answer of a hover,
//!   a completion or a resolve is queued under its request's id
//!   ([`Queue::answer`]), and a withdrawn request's queued answer is
//!   removed by it.
//! - **Closed documents** ([`Queue::close`]): closing a document removes its
//!   queued diagnostics.
//! - **Progress, coalesced** ([`Queue::state`]): the session's state is
//!   posted only when it differs from the last one posted, so a run of
//!   notices that leave it `checking` gives one `state checking`.
//!
//! The rules that decide what arrives (a document not open, a URI that is
//! no file's, a withdrawn request's response) are the session's
//! (`session.rs`), which pushes here only what Lean may see.

use crate::reply::{Event, Progress, Stop};

/// A session's events not yet taken, oldest first, and the last state
/// posted.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct Queue {
    /// The events, oldest first, each answer with its request's id.
    events: Vec<(Option<u64>, Event)>,
    /// The last state posted, taken or not; none before the first.
    posted: Option<Progress>,
}

impl Queue {
    /// Queues a document's diagnostics, `event`, removing any of the same
    /// document still queued.
    pub fn diagnostics(&mut self, event: Event) {
        if let Event::Diagnostics { path, .. } = &event {
            self.events.retain(
                |(_, queued)| !matches!(queued, Event::Diagnostics { path: of, .. } if of == path),
            );
        }
        self.events.push((None, event));
    }

    /// Queues `event`, the answer to the request `id`: a hover, a
    /// completion or a resolve.
    pub fn answer(&mut self, id: u64, event: Event) {
        self.events.push((Some(id), event));
    }

    /// Posts the session's state `progress`, unless it is the last one
    /// posted.
    pub fn state(&mut self, progress: Progress) {
        if self.posted != Some(progress) {
            self.posted = Some(progress);
            self.events.push((None, Event::State(progress)));
        }
    }

    /// Queues the session's last event.
    pub fn stopped(&mut self, stop: Stop) {
        self.events.push((None, Event::Stopped(stop)));
    }

    /// Removes the queued answer to the request `id`: whether there was
    /// one.
    pub fn withdraw(&mut self, id: u64) -> bool {
        let before = self.events.len();
        self.events.retain(|(answers, _)| *answers != Some(id));
        self.events.len() != before
    }

    /// Removes the queued diagnostics of the closed document `path`.
    pub fn close(&mut self, path: &str) {
        self.events.retain(
            |(_, queued)| !matches!(queued, Event::Diagnostics { path: of, .. } if of == path),
        );
    }

    /// Takes every queued event, oldest first.
    pub fn take(&mut self) -> Vec<Event> {
        std::mem::take(&mut self.events)
            .into_iter()
            .map(|(_, event)| event)
            .collect()
    }

    /// Whether no event is queued.
    pub fn is_empty(&self) -> bool {
        self.events.is_empty()
    }

    /// The last state posted; none before the first.
    pub const fn posted(&self) -> Option<Progress> {
        self.posted
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::reply::Encoding;

    /// The diagnostics of `path` at `version`, with none.
    fn diagnostics(path: &str, version: u32) -> Event {
        Event::Diagnostics {
            path: path.into(),
            version: Some(version),
            encoding: Encoding::Utf16,
            items: Vec::new(),
        }
    }

    /// The answer of the hover `request`.
    fn hover(request: u64) -> Event {
        Event::Hover {
            request,
            encoding: Encoding::Utf16,
            contents: "x".into(),
            range: None,
        }
    }

    #[test]
    fn a_second_diagnostics_of_a_path_replaces_the_queued_first_and_another_path_s_stays_in_place()
    {
        let mut queue = Queue::default();
        queue.diagnostics(diagnostics("/a", 1));
        queue.diagnostics(diagnostics("/b", 1));
        queue.diagnostics(diagnostics("/a", 1));
        assert_eq!(
            queue.take(),
            [diagnostics("/b", 1), diagnostics("/a", 1)],
            "one of /a, the second's, after /b's"
        );
        queue.diagnostics(diagnostics("/a", 2));
        queue.diagnostics(diagnostics("/a", 1));
        assert_eq!(
            queue.take(),
            [diagnostics("/a", 1)],
            "whatever the versions"
        );
    }

    /// The answer of the completion `ticket`, with no item.
    fn completion(ticket: u64) -> Event {
        Event::Completion {
            ticket,
            encoding: Encoding::Utf16,
            incomplete: false,
            items: Vec::new(),
        }
    }

    /// The answer of the resolve `ticket`, with no documentation.
    fn resolved(ticket: u64) -> Event {
        Event::Resolved {
            ticket,
            documentation: None,
        }
    }

    #[test]
    fn a_withdrawn_hover_s_queued_answer_is_removed_and_another_s_stays() {
        let mut queue = Queue::default();
        queue.answer(1, hover(1));
        queue.answer(2, hover(2));
        assert!(queue.withdraw(1));
        assert!(!queue.withdraw(1), "removed once");
        assert_eq!(queue.take(), [hover(2)]);
    }

    #[test]
    fn a_withdrawn_completion_s_or_resolve_s_queued_answer_is_removed_by_its_request_id() {
        let mut queue = Queue::default();
        queue.answer(1, completion(10));
        queue.state(Progress::Checking);
        queue.answer(2, resolved(11));
        queue.answer(3, completion(12));
        queue.answer(4, resolved(13));
        assert!(queue.withdraw(1));
        assert!(queue.withdraw(4));
        assert!(!queue.withdraw(10), "by its request's id, not its ticket");
        assert_eq!(
            queue.take(),
            [
                Event::State(Progress::Checking),
                resolved(11),
                completion(12)
            ]
        );
        assert!(!queue.withdraw(2), "an answer taken is handed to Lean");
    }

    #[test]
    fn a_close_removes_its_document_s_diagnostics_and_leaves_another_s() {
        let mut queue = Queue::default();
        queue.diagnostics(diagnostics("/a", 1));
        queue.state(Progress::Checking);
        queue.diagnostics(diagnostics("/b", 1));
        queue.close("/a");
        assert_eq!(
            queue.take(),
            [Event::State(Progress::Checking), diagnostics("/b", 1)]
        );
    }

    #[test]
    fn a_state_equal_to_the_last_posted_is_not_posted_even_once_that_one_is_taken() {
        let mut queue = Queue::default();
        assert_eq!(queue.posted(), None);
        queue.state(Progress::Checking);
        queue.state(Progress::Checking);
        assert_eq!(queue.take(), [Event::State(Progress::Checking)]);
        queue.state(Progress::Checking);
        assert!(queue.is_empty());
        assert_eq!(queue.posted(), Some(Progress::Checking));
    }

    #[test]
    fn checking_then_checked_with_diagnostics_between_posts_both() {
        let mut queue = Queue::default();
        queue.state(Progress::Checking);
        queue.diagnostics(diagnostics("/a", 1));
        queue.state(Progress::Checking);
        queue.state(Progress::Checked);
        queue.stopped(Stop::ShutDown);
        assert_eq!(
            queue.take(),
            [
                Event::State(Progress::Checking),
                diagnostics("/a", 1),
                Event::State(Progress::Checked),
                Event::Stopped(Stop::ShutDown),
            ]
        );
    }
}
