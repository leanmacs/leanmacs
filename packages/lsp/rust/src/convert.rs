//! The protocol's messages, read through `lsp-types`, into the plain values
//! of `reply.rs`: so no `lsp-types` type leaves this module's callers.
//!
//! - **Diagnostics** ([`diagnostics`]): a diagnostic with no severity, or one
//!   the protocol does not name, is an error, as most clients read it; a
//!   code, the protocol's integer or string, is text; related information,
//!   tags and any field the server adds beside the protocol's (Lean's
//!   `fullRange`) are not carried.
//! - **A hover's answer** ([`hover`]): its contents flattened into markdown
//!   (a `MarkupContent`'s value; a marked string's text, or a fenced block
//!   in its language; an array's items joined by a blank line), with its
//!   range; `null`, or a result that does not read, is no information:
//!   empty contents and no range.
//! - **A completion's answer** ([`completion`]): an array of items, which
//!   is complete, or a `CompletionList`, which says whether it is; `null`,
//!   or a result that does not read, is a complete answer with no item.
//!   Each item is read on its own, so one that does not read is left out
//!   and the rest are kept: its label; its kind as the protocol's number,
//!   which Lean maps; its detail; its documentation, a string as plain text
//!   and a `MarkupContent` as its kind says; the text it inserts, its
//!   `textEdit`'s `newText` (an `InsertReplaceEdit`'s with its `insert`
//!   range), else its `insertText`, else its label; and that edit's range.
//!   Each item read is kept beside it as the JSON value it came as, which a
//!   resolve sends back unchanged (Lean's carries its `data`).
//! - **A resolved item** ([`resolved`]): its documentation, read as an
//!   item's is; none for `null`, or an answer with none that reads.

use lsp_types::{
    CompletionItem, CompletionTextEdit, DiagnosticSeverity, Hover, HoverContents, MarkedString,
    MarkupKind, NumberOrString, PublishDiagnosticsParams,
};
use serde_json::Value;

use crate::reply::{Diagnostic, Documentation, Format, Item, Position, Range, Severity};

/// `range` as a plain range.
pub const fn range(range: lsp_types::Range) -> Range {
    Range {
        start: Position {
            line: range.start.line,
            character: range.start.character,
        },
        stop: Position {
            line: range.end.line,
            character: range.end.character,
        },
    }
}

/// `position` as the protocol's.
pub const fn position(position: Position) -> lsp_types::Position {
    lsp_types::Position {
        line: position.line,
        character: position.character,
    }
}

/// `range` as the protocol's.
pub const fn protocol_range(range: Range) -> lsp_types::Range {
    lsp_types::Range {
        start: position(range.start),
        end: position(range.stop),
    }
}

/// How severe `severity` says: an error when it says nothing, or something
/// the protocol does not name.
pub fn severity(severity: Option<DiagnosticSeverity>) -> Severity {
    match severity {
        Some(DiagnosticSeverity::WARNING) => Severity::Warning,
        Some(DiagnosticSeverity::INFORMATION) => Severity::Information,
        Some(DiagnosticSeverity::HINT) => Severity::Hint,
        _ => Severity::Error,
    }
}

/// A code as text.
pub fn code(code: Option<NumberOrString>) -> Option<String> {
    code.map(|code| match code {
        NumberOrString::Number(number) => number.to_string(),
        NumberOrString::String(text) => text,
    })
}

/// The diagnostics `params` holds, as plain ones, in order.
pub fn diagnostics(params: PublishDiagnosticsParams) -> Vec<Diagnostic> {
    params
        .diagnostics
        .into_iter()
        .map(|diagnostic| Diagnostic {
            range: range(diagnostic.range),
            severity: severity(diagnostic.severity),
            message: diagnostic.message,
            source: diagnostic.source,
            code: code(diagnostic.code),
        })
        .collect()
}

/// A marked string as markdown.
fn marked(string: MarkedString) -> String {
    match string {
        MarkedString::String(text) => text,
        MarkedString::LanguageString(block) => {
            format!("```{}\n{}\n```", block.language, block.value)
        }
    }
}

/// The contents and range of the hover result `result`: empty contents
/// and no range for `null`, or for a result that does not read.
pub fn hover(result: Value) -> (String, Option<Range>) {
    let Ok(Some(answer)) = serde_json::from_value::<Option<Hover>>(result) else {
        return (String::new(), None);
    };
    let contents = match answer.contents {
        HoverContents::Markup(markup) => markup.value,
        HoverContents::Scalar(string) => marked(string),
        HoverContents::Array(strings) => strings
            .into_iter()
            .map(marked)
            .collect::<Vec<_>>()
            .join("\n\n"),
    };
    (contents, answer.range.map(range))
}

/// A completion's answer, read.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct Completion {
    /// Whether the server said the list is incomplete.
    pub incomplete: bool,
    /// The items that read, in the server's order.
    pub items: Vec<Item>,
    /// Each of those items as the JSON value it came as, in the same order.
    pub raw: Vec<Value>,
}

/// `documentation` as plain documentation: a string is plain text, a
/// `MarkupContent` as its kind says.
fn documentation(documentation: lsp_types::Documentation) -> Documentation {
    match documentation {
        lsp_types::Documentation::String(text) => Documentation {
            format: Format::Plaintext,
            text,
        },
        lsp_types::Documentation::MarkupContent(markup) => Documentation {
            format: match markup.kind {
                MarkupKind::Markdown => Format::Markdown,
                MarkupKind::PlainText => Format::Plaintext,
            },
            text: markup.value,
        },
    }
}

/// The item `raw` reads as, if it reads.
fn item(raw: &Value) -> Option<Item> {
    let item = serde_json::from_value::<CompletionItem>(raw.clone()).ok()?;
    let (text, edit) = match item.text_edit {
        Some(CompletionTextEdit::Edit(edit)) => (edit.new_text, Some(range(edit.range))),
        Some(CompletionTextEdit::InsertAndReplace(edit)) => {
            (edit.new_text, Some(range(edit.insert)))
        }
        None => (item.insert_text.unwrap_or_else(|| item.label.clone()), None),
    };
    Some(Item {
        kind: raw["kind"]
            .as_u64()
            .and_then(|kind| u32::try_from(kind).ok()),
        label: item.label,
        detail: item.detail,
        documentation: item.documentation.map(documentation),
        text,
        edit,
    })
}

/// The completion result `result`, read: an array of items is complete, a
/// `CompletionList` says whether it is, and anything else is complete with
/// no item. An item that does not read is left out.
pub fn completion(result: Value) -> Completion {
    let (incomplete, raws) = match result {
        Value::Array(raws) => (false, raws),
        Value::Object(mut list) => match list.remove("items") {
            Some(Value::Array(raws)) => (
                list.get("isIncomplete").and_then(Value::as_bool) == Some(true),
                raws,
            ),
            _ => (false, Vec::new()),
        },
        _ => (false, Vec::new()),
    };
    let mut answer = Completion {
        incomplete,
        ..Completion::default()
    };
    for raw in raws {
        if let Some(item) = item(&raw) {
            answer.items.push(item);
            answer.raw.push(raw);
        }
    }
    answer
}

/// The documentation of the resolved item `result`: none for `null`, or
/// for an item with none that reads.
pub fn resolved(result: Value) -> Option<Documentation> {
    let Value::Object(mut item) = result else {
        return None;
    };
    serde_json::from_value::<lsp_types::Documentation>(item.remove("documentation")?)
        .ok()
        .map(documentation)
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    /// The params of a `publishDiagnostics` of one diagnostic, `diagnostic`.
    fn published(diagnostic: &Value) -> PublishDiagnosticsParams {
        serde_json::from_value(json!({
            "uri": "file:///work/example/Main.lean",
            "version": 1,
            "diagnostics": [diagnostic],
        }))
        .expect("the params read")
    }

    /// A range of the first line, from `start` to `stop`, as plain data.
    fn first_line(start: u32, stop: u32) -> Range {
        Range {
            start: Position {
                line: 0,
                character: start,
            },
            stop: Position {
                line: 0,
                character: stop,
            },
        }
    }

    #[test]
    fn no_severity_is_an_error_and_each_of_the_protocol_s_four_maps() {
        let range =
            json!({"start": {"line": 0, "character": 15}, "end": {"line": 0, "character": 18}});
        let of = |severity: Option<i32>| {
            let mut diagnostic = json!({"range": range, "message": "m"});
            if let Some(severity) = severity {
                diagnostic["severity"] = json!(severity);
            }
            diagnostics(published(&diagnostic))[0].severity
        };
        assert_eq!(of(None), Severity::Error);
        assert_eq!(of(Some(1)), Severity::Error);
        assert_eq!(of(Some(2)), Severity::Warning);
        assert_eq!(of(Some(3)), Severity::Information);
        assert_eq!(of(Some(4)), Severity::Hint);
    }

    #[test]
    fn a_numeric_code_is_text_and_lean_s_extra_fields_are_ignored() {
        let read = diagnostics(published(&json!({
            "range": {"start": {"line": 0, "character": 15}, "end": {"line": 0, "character": 18}},
            "fullRange": {"start": {"line": 0, "character": 15}, "end": {"line": 0, "character": 18}},
            "severity": 1,
            "source": "Lean 4",
            "code": 42,
            "message": "type mismatch",
        })));
        assert_eq!(
            read,
            [Diagnostic {
                range: first_line(15, 18),
                severity: Severity::Error,
                message: "type mismatch".into(),
                source: Some("Lean 4".into()),
                code: Some("42".into()),
            }]
        );
        let named = diagnostics(published(&json!({
            "range": {"start": {"line": 0, "character": 0}, "end": {"line": 0, "character": 1}},
            "code": "unused",
            "message": "m",
        })));
        assert_eq!(named[0].code.as_deref(), Some("unused"));
    }

    #[test]
    fn a_hover_s_markup_string_language_string_and_array_flatten_to_markdown_and_null_is_empty() {
        let range =
            json!({"start": {"line": 0, "character": 4}, "end": {"line": 0, "character": 5}});
        assert_eq!(
            hover(
                json!({"contents": {"kind": "markdown", "value": "```lean\nx : Nat\n```"}, "range": range})
            ),
            ("```lean\nx : Nat\n```".to_owned(), Some(first_line(4, 5)))
        );
        assert_eq!(
            hover(json!({"contents": "plain *text*"})),
            ("plain *text*".to_owned(), None)
        );
        assert_eq!(
            hover(json!({"contents": {"language": "lean", "value": "x : Nat"}})),
            ("```lean\nx : Nat\n```".to_owned(), None)
        );
        assert_eq!(
            hover(json!({"contents": ["one", {"language": "lean", "value": "x"}]})),
            ("one\n\n```lean\nx\n```".to_owned(), None)
        );
        assert_eq!(hover(Value::Null), (String::new(), None));
        assert_eq!(hover(json!({"no": "contents"})), (String::new(), None));
    }

    /// The one item of a completion answering `[item]`, and its raw value.
    fn one(item: &Value) -> (Item, Value) {
        let answer = completion(json!([item]));
        assert_eq!(answer.items.len(), 1, "{item}");
        assert_eq!(answer.raw, std::slice::from_ref(item), "kept as it came");
        (answer.items[0].clone(), answer.raw[0].clone())
    }

    #[test]
    fn an_item_s_text_is_its_text_edit_s_then_its_insert_text_then_its_label() {
        let edit =
            json!({"start": {"line": 0, "character": 15}, "end": {"line": 0, "character": 17}});
        let replace =
            json!({"start": {"line": 0, "character": 15}, "end": {"line": 0, "character": 20}});
        let (item, _) = one(&json!({
            "label": "foldl",
            "insertText": "not this",
            "textEdit": {"range": edit, "newText": "foldl"},
        }));
        assert_eq!(
            (item.text.as_str(), item.edit),
            ("foldl", Some(first_line(15, 17)))
        );
        let (item, _) = one(&json!({
            "label": "foldl",
            "textEdit": {"newText": "foldl", "insert": edit, "replace": replace},
        }));
        assert_eq!(
            (item.text.as_str(), item.edit),
            ("foldl", Some(first_line(15, 17))),
            "an insert-replace edit's insert range"
        );
        let (item, _) = one(&json!({"label": "foldl", "insertText": "foldl x"}));
        assert_eq!((item.text.as_str(), item.edit), ("foldl x", None));
        let (item, _) = one(&json!({"label": "foldl"}));
        assert_eq!((item.text.as_str(), item.edit), ("foldl", None));
    }

    #[test]
    fn an_item_s_kind_number_and_detail_pass_through_and_lean_s_data_is_kept_raw() {
        let raw = json!({
            "label": "foldl_eq",
            "kind": 23,
            "detail": "Nat -> Nat",
            "data": ["file:///work/example/Complete.lean", 0, 17, 0, "example"],
        });
        let (item, kept) = one(&raw);
        assert_eq!(
            item,
            Item {
                label: "foldl_eq".into(),
                kind: Some(23),
                detail: Some("Nat -> Nat".into()),
                documentation: None,
                text: "foldl_eq".into(),
                edit: None,
            }
        );
        assert_eq!(kept, raw);
        assert_eq!(one(&json!({"label": "x"})).0.kind, None);
    }

    #[test]
    fn documentation_as_a_string_is_plain_text_and_as_markup_its_kind() {
        let documented = |documentation: Value| {
            one(&json!({"label": "x", "documentation": documentation}))
                .0
                .documentation
        };
        assert_eq!(
            documented(json!("plain *text*")),
            Some(Documentation {
                format: Format::Plaintext,
                text: "plain *text*".into(),
            })
        );
        assert_eq!(
            documented(json!({"kind": "markdown", "value": "Folds *left*."})),
            Some(Documentation {
                format: Format::Markdown,
                text: "Folds *left*.".into(),
            })
        );
        assert_eq!(
            documented(json!({"kind": "plaintext", "value": "Folds."})),
            Some(Documentation {
                format: Format::Plaintext,
                text: "Folds.".into(),
            })
        );
    }

    #[test]
    fn an_array_is_complete_a_list_says_whether_it_is_and_null_is_no_item() {
        let array = completion(json!([{"label": "a"}, {"label": "b"}]));
        assert!(!array.incomplete);
        assert_eq!(
            array
                .items
                .iter()
                .map(|item| item.label.as_str())
                .collect::<Vec<_>>(),
            ["a", "b"]
        );
        let list = completion(json!({"isIncomplete": true, "items": [{"label": "a"}]}));
        assert!(list.incomplete);
        assert_eq!(list.items.len(), 1);
        assert_eq!(
            completion(json!({"isIncomplete": false, "items": []})),
            Completion::default()
        );
        assert_eq!(completion(Value::Null), Completion::default());
        assert_eq!(completion(json!("odd")), Completion::default());
    }

    #[test]
    fn an_item_that_does_not_read_is_left_out_of_both_lists_and_the_rest_are_kept() {
        let answer = completion(json!([{"label": "a"}, {"kind": 3}, {"label": "c"}]));
        assert_eq!(
            answer
                .items
                .iter()
                .map(|item| item.label.as_str())
                .collect::<Vec<_>>(),
            ["a", "c"]
        );
        assert_eq!(answer.raw, [json!({"label": "a"}), json!({"label": "c"})]);
    }

    #[test]
    fn a_resolved_item_s_documentation_is_read_and_none_or_null_is_none() {
        assert_eq!(
            resolved(json!({
                "label": "foldl",
                "detail": "Nat -> Nat",
                "documentation": {"kind": "markdown", "value": "Folds *left*."},
            })),
            Some(Documentation {
                format: Format::Markdown,
                text: "Folds *left*.".into(),
            })
        );
        assert_eq!(resolved(json!({"label": "foldl"})), None);
        assert_eq!(resolved(Value::Null), None);
    }
}
