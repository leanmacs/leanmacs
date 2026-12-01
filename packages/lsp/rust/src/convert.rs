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

use lsp_types::{
    DiagnosticSeverity, Hover, HoverContents, MarkedString, NumberOrString,
    PublishDiagnosticsParams,
};
use serde_json::Value;

use crate::reply::{Diagnostic, Position, Range, Severity};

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
}
