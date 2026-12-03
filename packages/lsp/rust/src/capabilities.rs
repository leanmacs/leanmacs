//! What the client offers in `initialize`, and what it reads back from the
//! server's answer: the position encoding and how documents are synced.
//!
//! - **The params** ([`initialize_params`]): `processId` `null`, the root as
//!   `rootUri` and as the one `workspaceFolders` entry, and the client
//!   capabilities, which the replay fixtures' `initialize` line pins:
//!   - `general.positionEncodings` `["utf-8", "utf-16"]`: UTF-8 first, and
//!     never UTF-32, which `lsp-api` has no case for;
//!   - `textDocument.synchronization` with no dynamic registration and
//!     `didSave`; `textDocument.publishDiagnostics` with `versionSupport`;
//!     `textDocument.hover` taking markdown, then plain text;
//!     `textDocument.completion` whose items' documentation is markdown,
//!     then plain text, and may be left to a resolve (`resolveSupport` of
//!     `documentation`); no snippets and no insert-or-replace edits, so a
//!     server sends an item's text plain and its edit as one range;
//!   - `window.workDoneProgress`, and `workspace.configuration` and
//!     `workspace.workspaceFolders`.
//!
//!   Nothing under `lean`, no `clientInfo` and no `initializationOptions`:
//!   so Lean's server sends each document's diagnostics whole, never
//!   incrementally, which is `lsp-api`'s meaning of a `diagnostics` event.
//! - **The encoding** ([`encoding_of`]): `utf-8` is UTF-8; `utf-16`, or none,
//!   the protocol's default, is UTF-16; any other was never offered, and
//!   breaks the protocol.
//! - **The sync** ([`sync_of`]): incremental only when the server says
//!   `2`, as a number or as its options' `change`; otherwise, a server that
//!   offers no sync among them, full.

use lsp_types::{PositionEncodingKind, TextDocumentSyncCapability, TextDocumentSyncKind};
use serde_json::{Value, json};

use crate::reply::{Encoding, Sync};
use crate::uri;

/// The params of `initialize` for a session in the root `root`, its URI
/// `root_uri`.
pub fn initialize_params(root: &str, root_uri: &str) -> Value {
    let name = root
        .rsplit('/')
        .find(|part| !part.is_empty())
        .unwrap_or("/");
    json!({
        "processId": null,
        "rootUri": root_uri,
        "workspaceFolders": [{"uri": root_uri, "name": name}],
        "capabilities": {
            "general": {"positionEncodings": ["utf-8", "utf-16"]},
            "textDocument": {
                "synchronization": {"dynamicRegistration": false, "didSave": true},
                "publishDiagnostics": {"versionSupport": true},
                "hover": {"contentFormat": ["markdown", "plaintext"]},
                "completion": {
                    "completionItem": {
                        "documentationFormat": ["markdown", "plaintext"],
                        "resolveSupport": {"properties": ["documentation"]},
                    },
                },
            },
            "window": {"workDoneProgress": true},
            "workspace": {"configuration": true, "workspaceFolders": true},
        },
    })
}

/// The params of `initialize` for a session in the absolute path `root`;
/// none for a root that is not absolute.
pub fn initialize_params_of(root: &str) -> Option<Value> {
    let root_uri = uri::uri_of(root)?;
    Some(initialize_params(root, root_uri.as_str()))
}

/// The encoding the `initialize` result `result` chose, or why it breaks
/// the protocol.
pub fn encoding_of(result: &Value) -> Result<Encoding, String> {
    let chosen = &result["capabilities"]["positionEncoding"];
    if chosen.is_null() {
        return Ok(Encoding::Utf16);
    }
    match serde_json::from_value::<PositionEncodingKind>(chosen.clone()) {
        Ok(kind) if kind == PositionEncodingKind::UTF8 => Ok(Encoding::Utf8),
        Ok(kind) if kind == PositionEncodingKind::UTF16 => Ok(Encoding::Utf16),
        _ => Err(format!(
            "the server chose the position encoding {chosen}, which was not offered"
        )),
    }
}

/// How the server of the `initialize` result `result` takes a document's
/// changes.
pub fn sync_of(result: &Value) -> Sync {
    let offered = serde_json::from_value::<TextDocumentSyncCapability>(
        result["capabilities"]["textDocumentSync"].clone(),
    );
    let kind = match offered {
        Ok(TextDocumentSyncCapability::Kind(kind)) => Some(kind),
        Ok(TextDocumentSyncCapability::Options(options)) => options.change,
        Err(_) => None,
    };
    if kind == Some(TextDocumentSyncKind::INCREMENTAL) {
        Sync::Incremental
    } else {
        Sync::Full
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A result whose capabilities are `capabilities`.
    fn result(capabilities: &Value) -> Value {
        json!({ "capabilities": capabilities })
    }

    #[test]
    fn the_initialize_params_offer_utf_8_first_and_the_capabilities_the_fixtures_pin() {
        // The same value is the `initialize` line of every replay fixture
        // (tests/fixtures/*.jsonl).
        assert_eq!(
            initialize_params_of("/work/example"),
            Some(json!({
                "processId": null,
                "rootUri": "file:///work/example",
                "workspaceFolders": [{"uri": "file:///work/example", "name": "example"}],
                "capabilities": {
                    "general": {"positionEncodings": ["utf-8", "utf-16"]},
                    "textDocument": {
                        "synchronization": {"dynamicRegistration": false, "didSave": true},
                        "publishDiagnostics": {"versionSupport": true},
                        "hover": {"contentFormat": ["markdown", "plaintext"]},
                        "completion": {
                            "completionItem": {
                                "documentationFormat": ["markdown", "plaintext"],
                                "resolveSupport": {"properties": ["documentation"]}
                            }
                        }
                    },
                    "window": {"workDoneProgress": true},
                    "workspace": {"configuration": true, "workspaceFolders": true}
                }
            }))
        );
        assert_eq!(initialize_params_of("work/example"), None);
    }

    #[test]
    fn utf_8_is_utf8_utf_16_or_none_is_utf16_and_utf_32_is_refused() {
        assert_eq!(
            encoding_of(&result(&json!({"positionEncoding": "utf-8"}))),
            Ok(Encoding::Utf8)
        );
        assert_eq!(
            encoding_of(&result(&json!({"positionEncoding": "utf-16"}))),
            Ok(Encoding::Utf16)
        );
        assert_eq!(encoding_of(&result(&json!({}))), Ok(Encoding::Utf16));
        assert_eq!(encoding_of(&json!({})), Ok(Encoding::Utf16));
        assert!(encoding_of(&result(&json!({"positionEncoding": "utf-32"}))).is_err());
        assert!(encoding_of(&result(&json!({"positionEncoding": 8}))).is_err());
    }

    #[test]
    fn no_sync_none_full_or_options_without_an_incremental_change_are_full_and_2_is_incremental() {
        for full in [
            json!({}),
            json!({"textDocumentSync": 0}),
            json!({"textDocumentSync": 1}),
            json!({"textDocumentSync": {"change": 1}}),
            json!({"textDocumentSync": {}}),
            json!({"textDocumentSync": "odd"}),
        ] {
            assert_eq!(sync_of(&result(&full)), Sync::Full, "{full}");
        }
        for incremental in [
            json!({"textDocumentSync": 2}),
            json!({"textDocumentSync": {"openClose": true, "change": 2, "save": {"includeText": true}}}),
        ] {
            assert_eq!(
                sync_of(&result(&incremental)),
                Sync::Incremental,
                "{incremental}"
            );
        }
    }
}
