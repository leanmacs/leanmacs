// The glue of the package `lsp`: between Lean's `@[extern]` calling
// convention (`Lsp/Real.lean`) and its library's plain C ABI
// (`rust/src/ffi.rs`).
//
// The package's lakefile compiles it against the toolchain's `lean.h`, with
// every warning an error, and links it beside the core's glue in every
// executable that imports `Lsp.Real` (the library `LspReal`'s
// `moreLinkObjs`). lsp's crate is not linked: it is a library of its own,
// which the package-set build stages beside every editor it links and
// records in `<executable>.libraries`. No path is compiled in here:
// `Lsp.Real`'s initialiser reads the staged path from that record when it
// runs, before Lean's `main`, and hands it to `lsp_glue_load_library` with
// the interface version this glue was compiled for (`LSP_INTERFACE`), which
// asks the core to load it (`editor_ffi_package_load`, in the core's Rust
// archive). The core reads the library's declaration, refuses one of
// another interface or a newer runtime, calls its init with the package
// runtime and hands back its table (`lsp_table`), through which every other
// `lsp_glue_*` function forwards (docs/design/packages.md, "A package's
// library, staged and loaded, as built"). Before a load, each answers false
// or `none`.
//
// It follows the core's conventions (`lean/ffi/glue.c`), as acp's glue
// does: a string crosses as a pointer and a byte length, borrowed for the
// call; a reply comes back as one record filled in one call, its text
// copied into a Lean string and handed straight back, through the table's
// `free`. The library is written against the package wrapper
// (`editor-package`), whose types each call crosses as: a text is its
// `Bytes`, `{ bytes, len }` by value; a reply's text is its `Lent`,
// `{ bytes, len }`, handed back by value to `free`; a reply's place is its
// `Out`, a plain pointer; and the table is its `Table`, the size first,
// then lsp's functions.

#include <lean/lean.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

// The wrapper's `Bytes`: bytes lent for the call.
typedef struct {
  const uint8_t *bytes;
  size_t len;
} lsp_bytes;

// The wrapper's `Lent`: a buffer the library lent, handed back to `free`.
typedef struct {
  uint8_t *bytes;
  size_t len;
} lsp_lent;

// The library's `RawReply`.
typedef struct {
  lsp_lent text;
} lsp_raw_reply;

// The wrapper's `Table` of the library's `LspFunctions`, member for member.
typedef struct {
  size_t size;
  bool (*start)(uint64_t request, uint64_t child, lsp_bytes root,
                lsp_bytes language);
  bool (*next)(uint64_t request, uint64_t session);
  bool (*open)(uint64_t request, uint64_t session, lsp_bytes path,
               uint64_t version, lsp_bytes text);
  bool (*change)(uint64_t request, uint64_t session, lsp_bytes path,
                 uint64_t version, lsp_bytes changes);
  bool (*save)(uint64_t request, uint64_t session, lsp_bytes path);
  bool (*close)(uint64_t request, uint64_t session, lsp_bytes path);
  bool (*hover)(uint64_t request, uint64_t session, lsp_bytes path,
                uint64_t line, uint64_t character);
  bool (*complete)(uint64_t request, uint64_t session, uint64_t ticket,
                   lsp_bytes path, uint64_t line, uint64_t character);
  bool (*resolve)(uint64_t request, uint64_t session, uint64_t ticket,
                  uint64_t completion, uint64_t index);
  bool (*end)(uint64_t request, uint64_t session);
  bool (*take)(uint64_t request, lsp_raw_reply *out);
  bool (*withdraw)(uint64_t request);
  void (*flush)(uint64_t request);
  void (*free)(lsp_lent text);
} lsp_table;

// The interface version this glue was compiled for: the shape of
// `lsp_table`, which the library declares too (`package! { interface 2; …
// }`, `rust/src/ffi.rs`). A change to the table's shape is a new version,
// here and in the library together: 2 added `complete` and `resolve` after
// `hover`.
#define LSP_INTERFACE 2u

// The core's loader of a package's library (`editor-ffi`'s
// `package_library.rs`): 0 with the table written, or a refusal, 1 to 8,
// with the two numbers it compared written to `versions` for a newer
// runtime (7) or another interface (8).
uint32_t editor_ffi_package_load(const uint8_t *path, size_t len,
                                 uint32_t interface, const void **table,
                                 uint64_t *versions);

// The table of the library loaded, or none yet: set once, by a load, and
// read by every call, from any thread.
static _Atomic(const lsp_table *) loaded = NULL;

// The table, if the library was loaded.
static const lsp_table *lsp_loaded(void) {
  return atomic_load_explicit(&loaded, memory_order_acquire);
}

// A borrowed Lean string as the wrapper's `Bytes`, without its terminating
// NUL.
static lsp_bytes bytes_of(b_lean_obj_arg text) {
  lsp_bytes bytes = {.bytes = (const uint8_t *)lean_string_cstr(text),
                     .len = lean_string_size(text) - 1};
  return bytes;
}

// `Lsp.Real.interface : IO UInt32`: the version this glue was compiled for.
lean_obj_res lsp_glue_interface(void) {
  return lean_io_result_mk_ok(lean_box_uint32(LSP_INTERFACE));
}

// `Lsp.Real.loadLibraryFrom : @& String → UInt32 → IO (UInt32 × UInt64 ×
// UInt64)`: asks the core to load the library at `path` for a glue of
// `interface`, keeps its table on 0, and answers the core's status and the
// two numbers it wrote, 0 and 0 when it wrote none.
lean_obj_res lsp_glue_load_library(b_lean_obj_arg path, uint32_t interface) {
  const void *table = NULL;
  uint64_t versions[2] = {0, 0};
  uint32_t status = editor_ffi_package_load(
      (const uint8_t *)lean_string_cstr(path), lean_string_size(path) - 1,
      interface, &table, versions);
  if (status == 0) {
    atomic_store_explicit(&loaded, (const lsp_table *)table,
                          memory_order_release);
  }
  lean_object *numbers = lean_alloc_ctor(0, 2, 0);
  lean_ctor_set(numbers, 0, lean_box_uint64(versions[0]));
  lean_ctor_set(numbers, 1, lean_box_uint64(versions[1]));
  lean_object *answer = lean_alloc_ctor(0, 2, 0);
  lean_ctor_set(answer, 0, lean_box_uint32(status));
  lean_ctor_set(answer, 1, numbers);
  return lean_io_result_mk_ok(answer);
}

// `Lsp.Real.start : UInt64 → UInt64 → @& String → @& String → IO Bool`
lean_obj_res lsp_glue_start(uint64_t request, uint64_t child,
                            b_lean_obj_arg root, b_lean_obj_arg language) {
  const lsp_table *table = lsp_loaded();
  return lean_io_result_mk_ok(
      lean_box(table != NULL && table->start(request, child, bytes_of(root),
                                             bytes_of(language))));
}

// `Lsp.Real.next : UInt64 → UInt64 → IO Bool`
lean_obj_res lsp_glue_next(uint64_t request, uint64_t session) {
  const lsp_table *table = lsp_loaded();
  return lean_io_result_mk_ok(
      lean_box(table != NULL && table->next(request, session)));
}

// `Lsp.Real.open : UInt64 → UInt64 → @& String → UInt64 → @& String →
// IO Bool`
lean_obj_res lsp_glue_open(uint64_t request, uint64_t session,
                           b_lean_obj_arg path, uint64_t version,
                           b_lean_obj_arg text) {
  const lsp_table *table = lsp_loaded();
  return lean_io_result_mk_ok(
      lean_box(table != NULL && table->open(request, session, bytes_of(path),
                                            version, bytes_of(text))));
}

// `Lsp.Real.change : UInt64 → UInt64 → @& String → UInt64 → @& String →
// IO Bool`: the changes as `Lsp.Codec.changesText` writes them.
lean_obj_res lsp_glue_change(uint64_t request, uint64_t session,
                             b_lean_obj_arg path, uint64_t version,
                             b_lean_obj_arg changes) {
  const lsp_table *table = lsp_loaded();
  return lean_io_result_mk_ok(
      lean_box(table != NULL && table->change(request, session, bytes_of(path),
                                              version, bytes_of(changes))));
}

// `Lsp.Real.save : UInt64 → UInt64 → @& String → IO Bool`
lean_obj_res lsp_glue_save(uint64_t request, uint64_t session,
                           b_lean_obj_arg path) {
  const lsp_table *table = lsp_loaded();
  return lean_io_result_mk_ok(
      lean_box(table != NULL && table->save(request, session, bytes_of(path))));
}

// `Lsp.Real.close : UInt64 → UInt64 → @& String → IO Bool`
lean_obj_res lsp_glue_close(uint64_t request, uint64_t session,
                            b_lean_obj_arg path) {
  const lsp_table *table = lsp_loaded();
  return lean_io_result_mk_ok(lean_box(
      table != NULL && table->close(request, session, bytes_of(path))));
}

// `Lsp.Real.hover : UInt64 → UInt64 → @& String → UInt64 → UInt64 →
// IO Bool`
lean_obj_res lsp_glue_hover(uint64_t request, uint64_t session,
                            b_lean_obj_arg path, uint64_t line,
                            uint64_t character) {
  const lsp_table *table = lsp_loaded();
  return lean_io_result_mk_ok(
      lean_box(table != NULL && table->hover(request, session, bytes_of(path),
                                             line, character)));
}

// `Lsp.Real.complete : UInt64 → UInt64 → UInt64 → @& String → UInt64 →
// UInt64 → IO Bool`
lean_obj_res lsp_glue_complete(uint64_t request, uint64_t session,
                               uint64_t ticket, b_lean_obj_arg path,
                               uint64_t line, uint64_t character) {
  const lsp_table *table = lsp_loaded();
  return lean_io_result_mk_ok(lean_box(
      table != NULL && table->complete(request, session, ticket, bytes_of(path),
                                       line, character)));
}

// `Lsp.Real.resolve : UInt64 → UInt64 → UInt64 → UInt64 → UInt64 →
// IO Bool`
lean_obj_res lsp_glue_resolve(uint64_t request, uint64_t session,
                              uint64_t ticket, uint64_t completion,
                              uint64_t index) {
  const lsp_table *table = lsp_loaded();
  return lean_io_result_mk_ok(
      lean_box(table != NULL &&
               table->resolve(request, session, ticket, completion, index)));
}

// `Lsp.Real.end : UInt64 → UInt64 → IO Bool`
lean_obj_res lsp_glue_end(uint64_t request, uint64_t session) {
  const lsp_table *table = lsp_loaded();
  return lean_io_result_mk_ok(
      lean_box(table != NULL && table->end(request, session)));
}

// `Lsp.Real.take : UInt64 → IO (Option String)`: the reply's text, copied
// into a Lean string and handed back through the table's `free`.
lean_obj_res lsp_glue_take(uint64_t request) {
  const lsp_table *table = lsp_loaded();
  lsp_raw_reply raw;
  if (table == NULL || !table->take(request, &raw)) {
    return lean_io_result_mk_ok(lean_box(0)); // `none`
  }
  lean_object *text =
      lean_mk_string_from_bytes((const char *)raw.text.bytes, raw.text.len);
  table->free(raw.text);
  lean_object *some = lean_alloc_ctor(1, 1, 0);
  lean_ctor_set(some, 0, text);
  return lean_io_result_mk_ok(some);
}

// `Lsp.Real.withdraw : UInt64 → IO Bool`
lean_obj_res lsp_glue_withdraw(uint64_t request) {
  const lsp_table *table = lsp_loaded();
  return lean_io_result_mk_ok(
      lean_box(table != NULL && table->withdraw(request)));
}

// `Lsp.Real.flush : UInt64 → IO Unit`
lean_obj_res lsp_glue_flush(uint64_t request) {
  const lsp_table *table = lsp_loaded();
  if (table != NULL) {
    table->flush(request);
  }
  return lean_io_result_mk_ok(lean_box(0));
}
