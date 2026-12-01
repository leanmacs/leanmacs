//! A language's entry: what the generic loop asks about every notification
//! it does not know, so a server's own extensions are read in their
//! language's module and never in the loop (`session.rs`).
//!
//! The loop tracks the protocol's own progress, `$/progress` work-done
//! tokens, itself. An entry adds what its server reports beside them: the
//! session is `checking` while a token is open or [`Entry::in_progress`]
//! says so, and `checked` otherwise. [`for_language`] picks the entry of a
//! session's language: Lean's ([`crate::lean::Lean`]) for `lean`, and for
//! any other the generic entry, which knows nothing.
//!
//! The loop tells an entry each document it opens and closes, so an entry
//! keeps its own record of which documents are open, and ignores a
//! notification about any other.

use serde_json::Value;

use crate::lean::Lean;

/// A language's reading of the notifications the generic loop does not know.
pub trait Entry: Send {
    /// Reads the notification of `method` with `params`, if it is one of
    /// this entry's; any other is dropped.
    fn notification(&mut self, method: &str, params: &Value);

    /// The document at `path` was opened.
    fn opened(&mut self, path: &str);

    /// The document at `path` was closed: its progress is forgotten.
    fn closed(&mut self, path: &str);

    /// Whether, as far as this entry knows, an open document's check is in
    /// progress.
    fn in_progress(&self) -> bool;
}

/// The entry of a language with no extension: it reads nothing.
#[derive(Debug, Clone, Copy, Default)]
pub struct Generic;

impl Entry for Generic {
    fn notification(&mut self, _method: &str, _params: &Value) {}

    fn opened(&mut self, _path: &str) {}

    fn closed(&mut self, _path: &str) {}

    fn in_progress(&self) -> bool {
        false
    }
}

/// The entry of the language `language`, as the session's language names
/// it.
pub fn for_language(language: &str) -> Box<dyn Entry> {
    match language {
        "lean" => Box::new(Lean::default()),
        _ => Box::new(Generic),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn lean_gets_lean_s_entry_and_any_other_language_the_generic_one_which_reads_nothing() {
        // Lean's entry counts a just-opened document as in progress
        // (`lean.rs`); the generic one knows no progress of a document.
        let mut lean = for_language("lean");
        lean.opened("/work/example/Main.lean");
        assert!(lean.in_progress());

        let mut other = for_language("rust");
        other.opened("/work/example/Main.lean");
        assert!(!other.in_progress());
    }
}
