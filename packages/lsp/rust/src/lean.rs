//! Lean's entry (`entry.rs`): its server's `$/lean/fileProgress`, the one
//! place a method of Lean's extension is read.
//!
//! Lean's server reports a document's check as the ranges still being
//! processed: a document is in progress while its `processing` holds an
//! entry of kind 1 (`processing`, the default when no kind is given); an
//! entry of kind 2 (`fatalError`) counts as finished, since the worker has
//! stopped; and an empty array means finished. A just-opened document is in
//! progress from its open until its first progress notice says otherwise,
//! so the first state a session posts after an open is `checking`. A notice
//! of a document not open, or of a URI that is no file's, is ignored.

use std::collections::HashMap;

use serde_json::Value;

use crate::entry::Entry;
use crate::uri;

/// The method of Lean's progress notification.
const FILE_PROGRESS: &str = "$/lean/fileProgress";

/// The kind of a processing entry that is still being checked.
const PROCESSING: u64 = 1;

/// Lean's entry: whether each open document's check is in progress.
#[derive(Debug, Clone, Default)]
pub struct Lean {
    /// Each open document, by path, and whether its check is in progress.
    documents: HashMap<String, bool>,
}

impl Entry for Lean {
    fn notification(&mut self, method: &str, params: &Value) {
        if method != FILE_PROGRESS {
            return;
        }
        let Some(path) = params["textDocument"]["uri"]
            .as_str()
            .and_then(uri::path_of_text)
        else {
            return;
        };
        let Some(Value::Array(processing)) = params.get("processing") else {
            return;
        };
        if let Some(progress) = self.documents.get_mut(&path) {
            *progress = processing.iter().any(|entry| {
                entry.get("kind").map_or(Some(PROCESSING), Value::as_u64) == Some(PROCESSING)
            });
        }
    }

    fn opened(&mut self, path: &str) {
        self.documents.insert(path.to_owned(), true);
    }

    fn closed(&mut self, path: &str) {
        self.documents.remove(path);
    }

    fn in_progress(&self) -> bool {
        self.documents.values().any(|&progress| progress)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    /// The document the tests open.
    const MAIN: &str = "/work/example/Main.lean";

    /// A `$/lean/fileProgress` of the document `uri` whose `processing` is
    /// `processing`.
    fn progress(uri: &str, processing: &Value) -> Value {
        json!({"textDocument": {"uri": uri, "version": 1}, "processing": processing})
    }

    /// A processing entry of line 0, of `kind` when it has one.
    fn entry(kind: Option<u64>) -> Value {
        let mut entry = json!({"range": {"start": {"line": 0, "character": 0}, "end": {"line": 1, "character": 0}}});
        if let Some(kind) = kind {
            entry["kind"] = json!(kind);
        }
        entry
    }

    /// Lean's entry with `MAIN` open.
    fn opened() -> Lean {
        let mut lean = Lean::default();
        lean.opened(MAIN);
        lean
    }

    #[test]
    fn a_just_opened_document_is_in_progress_until_its_first_notice() {
        let lean = opened();
        assert!(lean.in_progress());
        assert!(!Lean::default().in_progress(), "nothing open");
    }

    #[test]
    fn processing_non_empty_is_in_progress_and_empty_is_finished() {
        let mut lean = opened();
        let uri = "file:///work/example/Main.lean";
        lean.notification(FILE_PROGRESS, &progress(uri, &json!([entry(Some(1))])));
        assert!(lean.in_progress());
        lean.notification(FILE_PROGRESS, &progress(uri, &json!([])));
        assert!(!lean.in_progress());
        lean.notification(FILE_PROGRESS, &progress(uri, &json!([entry(None)])));
        assert!(lean.in_progress(), "no kind is processing");
    }

    #[test]
    fn repeated_identical_notices_change_nothing() {
        let mut lean = opened();
        let uri = "file:///work/example/Main.lean";
        let notice = progress(uri, &json!([entry(Some(1))]));
        lean.notification(FILE_PROGRESS, &notice);
        let before = lean.clone().documents;
        lean.notification(FILE_PROGRESS, &notice);
        lean.notification(FILE_PROGRESS, &notice);
        assert_eq!(lean.documents, before);
        assert!(lean.in_progress());
    }

    #[test]
    fn a_fatal_error_counts_as_finished() {
        let mut lean = opened();
        lean.notification(
            FILE_PROGRESS,
            &progress("file:///work/example/Main.lean", &json!([entry(Some(2))])),
        );
        assert!(!lean.in_progress());
    }

    #[test]
    fn a_document_not_open_a_uri_that_is_no_file_s_and_another_method_are_ignored() {
        let mut lean = Lean::default();
        lean.notification(
            FILE_PROGRESS,
            &progress("file:///work/example/Other.lean", &json!([entry(Some(1))])),
        );
        assert!(!lean.in_progress(), "not open");

        let mut lean = opened();
        lean.notification(
            FILE_PROGRESS,
            &progress("file:///work/example/Main.lean", &json!([])),
        );
        lean.notification(
            FILE_PROGRESS,
            &progress("untitled:Main.lean", &json!([entry(Some(1))])),
        );
        lean.notification(
            "$/progress",
            &progress("file:///work/example/Main.lean", &json!([entry(Some(1))])),
        );
        assert!(!lean.in_progress());
    }

    #[test]
    fn with_two_documents_the_session_is_finished_only_once_both_are() {
        let mut lean = opened();
        lean.opened("/work/example/Other.lean");
        lean.notification(
            FILE_PROGRESS,
            &progress("file:///work/example/Main.lean", &json!([])),
        );
        assert!(lean.in_progress(), "Other.lean is still being checked");
        lean.notification(
            FILE_PROGRESS,
            &progress("file:///work/example/Other.lean", &json!([])),
        );
        assert!(!lean.in_progress());
        lean.notification(
            FILE_PROGRESS,
            &progress("file:///work/example/Other.lean", &json!([entry(Some(1))])),
        );
        lean.closed("/work/example/Other.lean");
        assert!(
            !lean.in_progress(),
            "a closed document's progress is forgotten"
        );
    }
}
