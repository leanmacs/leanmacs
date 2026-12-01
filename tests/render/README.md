# The renderer's reference images

`frame.png` is one frame of real text as the headless renderer draws it,
and `preedit.png` the same text with an input method's uncommitted text
at the cursor. The gate compares the same frames, drawn again, with these
files (`crates/editor-render-wgpu/tests/reference.rs`). The files are
compiled into the test, so no test reads or writes a file when it runs.

| File | Size | Bytes | sha256 |
|---|---|---|---|
| `frame.png` | 256 by 96 pixels, 8 bits a channel, no alpha | 5335 | `2b9f77e7a7e212c1de5f73060e1772d46bdda2ebf07e54270be9c211f72bc9a8` |
| `preedit.png` | 256 by 96 pixels, 8 bits a channel, no alpha | 5194 | `e8de0c83a5b890b5b05ca17e739ec8e290ba4e7eec9a699cab620a9b01da7a40` |

They are kept small on purpose: at most 256 by 96 pixels and 20 KB, which
the test checks. It is the renderer's own reference image. Beside it,
`themes/` holds the built-in theme's picture, drawn from Lean through the
display's real binding and compared by `ffi-test theme-pictures`; its
README (`themes/README.md`) says what it shows and how it is made. The
shipped themes' pictures are in their package,
`packages/shipped-themes/tests/render/`.

## What it shows

The fixture frame of `crates/editor-render-wgpu/tests/common/mod.rs`: one
view, 256 by 96, laid out by the real shaper over the fixture fonts under
`tests/fonts`, drawn at scale 1 with subpixel antialiasing in the order
red, green, blue, and hinting.

- First row: `fine`, whose `f` and `i` are one glyph, a ligature; then a
  Hebrew word, which runs right to left; then a character of the CJK
  fallback font.
- The selection, in pale blue, is from the `n` of `fine` across the space
  to the first Hebrew letter, which is the rightmost of the word. Its
  head is on the second Hebrew letter: a red block cursor, with the
  letter drawn again in white.
- Second row: `under` in blue with a single underline; `line` on a
  yellow background with a red curly underline, which is drawn as a
  stepped line; then a face from the emoji fallback font, in outline (the
  fixture font has no colour glyphs).
- A status row across the bottom: light text on dark grey.
- The edges of the glyphs have colour fringes when enlarged: that is
  subpixel antialiasing, a coverage for each of a pixel's three stripes.

The file was looked at, enlarged four times, when it was made
(2026-11-14), and each of those was seen: by the agent that implemented
the renderer, and not yet by a person. A reference image nobody looked at
pins whatever was drawn, so whoever makes it again looks again. It was
made again on 2026-11-20, when the painter began to floor each glyph's
place to Core Text's own grid, thirds of a pixel at scale 1, instead of
rounding it to the nearest quarter of a pixel
(`crates/editor-render-wgpu/src/glyphs.rs`, `bin_of`): glyphs moved by
up to a third of a pixel, and the new file was looked at, enlarged, by
the agent that made it.

## What the preedit picture shows

The preedit variant of the fixture frame (`preedit_frame` in
`crates/editor-render-wgpu/tests/common/mod.rs`): the same view, text,
faces and settings, with no selection, a red bar cursor after `fine`, as
in an insert state, and `日`, a character of the CJK fallback font,
composing there as the focused view's preedit.

- First row: `fine`, then the preedit `日`, underlined once in the text's
  own colour (the fixture's face `preedit`), then the red bar cursor after
  it, then the space, the Hebrew word and the `日` that were after the
  cursor, moved on by the preedit's width.
- Second row and the decorations on it: as in `frame.png`.
- The status row reads `preedit.png  1:5`.

The file was looked at, enlarged four times, when it was made
(2026-11-28), by the agent that implemented the preedit's drawing, and not
yet by a person. The tests beside the comparison hold that it shows a
preedit: the same scene with no preedit does not match it.

## The tolerance

No channel of any pixel of the drawn frame may differ from the file by
more than 2 of 255. The drawing is deterministic on one machine: fixed
font bytes, a font set with the system's fonts off, glyphs rasterised on
the CPU, and a compositor of our own with no GPU, no clock and no
thread. The 2 is for what was never run: another processor's floating
point (the image was made on aarch64; x86_64 is unverified).

The tolerance is not slack, and the tests beside the comparison hold it
to that: the same frame with one letter changed does not match, and the
file differs from its own background in more than a stated number of
pixels. When the comparison was written it was seen to fail with the
rasteriser's subpixel bin ignored: 1479 pixels differed, one by 212.

## Making it again

```sh
mise run render-reference
```

which is `cargo run --locked --package editor-render-wgpu --example
reference -- frame tests/render/frame.png`, and the same with `preedit
tests/render/preedit.png` for the preedit picture. It is run by hand and
never by the gate, which builds the example and never runs it.

Make it again when the picture is meant to change: when the fixture
frame, the painter, the blend or the rasteriser's settings change, and
when the pin of Parley (shaping) or of swash (rasterising) moves, in the
commit that moves it. Then:

1. Open each new file, enlarged, and check it against "What it shows"
   and "What the preedit picture shows".
2. Update the table above: their bytes and their sha256.
3. Commit the files with the change that caused them.

If the comparison fails and nothing was meant to change, the picture
changed by accident: find out why before making the file again.
