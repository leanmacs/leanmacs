//! A document's absolute path and its `file:` URI, both ways: our own code
//! over `lsp_types::Uri`, which is `fluent-uri`'s, reached through
//! `lsp-types` alone (the root `deny.toml`).
//!
//! - **A path's URI** ([`uri_of`]): `file://` and the path, each byte
//!   outside RFC 3986's unreserved set and `/` percent-encoded, so a path
//!   with a space, `#`, `%` or any non-ASCII character reads back as itself.
//! - **A URI's path** ([`path_of`]): a `file:` URI whose authority is empty
//!   or `localhost` gives its path percent-decoded, which must be UTF-8 and
//!   absolute; any other URI gives none, and a server's notification about
//!   it is no event (`docs/design/language-servers.md`, "The lsp crate, as
//!   built").
//!
//! `lsp-types` converts no path, and taking the `url` crate for this alone
//! would be a second URI library beside `fluent-uri`.

use std::str::FromStr;

use lsp_types::Uri;

/// Whether `byte` stands for itself in a `file:` URI's path: RFC 3986's
/// unreserved characters and the separator.
const fn plain(byte: u8) -> bool {
    byte.is_ascii_alphanumeric() || matches!(byte, b'-' | b'.' | b'_' | b'~' | b'/')
}

/// The `file:` URI of the absolute path `path`; none for a path that is not
/// absolute.
pub fn uri_of(path: &str) -> Option<Uri> {
    if !path.starts_with('/') {
        return None;
    }
    let mut text = String::from("file://");
    for &byte in path.as_bytes() {
        if plain(byte) {
            text.push(char::from(byte));
        } else {
            text.push_str(&format!("%{byte:02X}"));
        }
    }
    Uri::from_str(&text).ok()
}

/// The value of the hexadecimal digit `digit`.
fn hex(digit: u8) -> Option<u8> {
    char::from(digit)
        .to_digit(16)
        .and_then(|value| u8::try_from(value).ok())
}

/// `text` with its percent-escapes undone, as bytes; none for a `%` that
/// starts no escape.
fn decoded(text: &str) -> Option<Vec<u8>> {
    let bytes = text.as_bytes();
    let mut plain = Vec::with_capacity(bytes.len());
    let mut at = 0;
    while at < bytes.len() {
        if bytes[at] == b'%' {
            let high = hex(*bytes.get(at + 1)?)?;
            let low = hex(*bytes.get(at + 2)?)?;
            plain.push(high * 16 + low);
            at += 3;
        } else {
            plain.push(bytes[at]);
            at += 1;
        }
    }
    Some(plain)
}

/// The absolute path the `file:` URI `uri` names, if it names one: its
/// authority empty or `localhost`, its path decoded to UTF-8.
pub fn path_of(uri: &Uri) -> Option<String> {
    let text = uri.as_str();
    let (scheme, rest) = text.split_once(':')?;
    if !scheme.eq_ignore_ascii_case("file") {
        return None;
    }
    let rest = rest.strip_prefix("//")?;
    let (authority, path) = rest.split_at(rest.find('/')?);
    if !(authority.is_empty() || authority.eq_ignore_ascii_case("localhost")) {
        return None;
    }
    if path.contains(['?', '#']) {
        return None;
    }
    String::from_utf8(decoded(path)?).ok()
}

/// The path the URI text `text` names, if it is a URI that names one
/// ([`path_of`]).
pub fn path_of_text(text: &str) -> Option<String> {
    path_of(&Uri::from_str(text).ok()?)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_path_with_a_space_a_hash_a_percent_and_a_non_ascii_character_round_trips() {
        let path = "/work/example dir/a#b%c\u{2192}.lean";
        let uri = uri_of(path).expect("an absolute path has a URI");
        assert_eq!(
            uri.as_str(),
            "file:///work/example%20dir/a%23b%25c%E2%86%92.lean"
        );
        assert_eq!(path_of(&uri).as_deref(), Some(path));
        assert_eq!(
            uri_of("/work/example/Main.lean").map(|uri| uri.as_str().to_owned()),
            Some("file:///work/example/Main.lean".to_owned())
        );
    }

    #[test]
    fn a_localhost_authority_reads_as_its_path() {
        assert_eq!(path_of_text("file://localhost/a").as_deref(), Some("/a"));
        assert_eq!(path_of_text("file:///a").as_deref(), Some("/a"));
    }

    #[test]
    fn another_scheme_a_host_a_relative_path_or_bytes_that_are_not_utf_8_read_as_none() {
        assert_eq!(path_of_text("http://example.invalid/a"), None);
        assert_eq!(path_of_text("untitled:Untitled-1"), None);
        assert_eq!(path_of_text("file://server/a"), None);
        assert_eq!(path_of_text("file:a"), None);
        assert_eq!(path_of_text("file:///a%FF"), None);
        assert_eq!(path_of_text("file:///a?query"), None);
        assert_eq!(uri_of("relative/Main.lean"), None);
    }
}
