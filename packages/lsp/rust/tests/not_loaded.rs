//! The library's table before its init has run: each of its functions
//! answers false, or none, and does nothing, as the glue's forwarders do
//! when no table was loaded. `start` starts no session, `next`, `open`,
//! `change`, `save`, `close`, `hover`, `complete`, `resolve` and `end`
//! start nothing, `take` fills no reply, `withdraw` withdraws nothing, and
//! `flush` asks for no completion.
//!
//! An integration test of its own, a process in which nothing calls the
//! init: the library, once loaded, stays loaded for the process
//! (`tests/init.rs` loads it).

#![deny(unsafe_code)]

use editor_package::buffer::{Bytes, Lent, Out};
use lsp_service::ffi::{PACKAGE, RawReply};

#[test]
fn each_table_function_answers_false_or_none_before_the_library_is_loaded() {
    let functions = PACKAGE.table().functions();
    assert!(PACKAGE.state().is_none());

    let path = Bytes::of(b"/work/example/Main.lean");
    assert!(
        !(functions.start)(41, 7, Bytes::of(b"/work/example"), Bytes::of(b"lean")),
        "start"
    );
    assert!(!(functions.next)(42, 1), "next");
    assert!(!(functions.open)(43, 1, path, 1, Bytes::of(b"")), "open");
    assert!(
        !(functions.change)(44, 1, path, 2, Bytes::of(b"whole\ttext=x")),
        "change"
    );
    assert!(!(functions.save)(45, 1, path), "save");
    assert!(!(functions.close)(46, 1, path), "close");
    assert!(!(functions.hover)(47, 1, path, 0, 4), "hover");
    assert!(!(functions.complete)(50, 1, 5, path, 0, 17), "complete");
    assert!(!(functions.resolve)(51, 1, 6, 5, 0), "resolve");
    assert!(!(functions.end)(48, 1), "end");
    (functions.flush)(49);
    let mut reply = RawReply {
        text: Lent::empty(),
    };
    assert!(!(functions.take)(48, Out::of(&mut reply)), "take");
    assert!(!(functions.withdraw)(48), "withdraw");
    assert_eq!(reply.text.as_bytes(), b"", "nothing filled");
}
