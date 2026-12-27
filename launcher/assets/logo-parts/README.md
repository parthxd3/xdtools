# Logo parts

White copies of the XDTools logo's parts, for the header logo styles in Settings > Appearance
(`crates/ui-egui/src/brand.rs`). The launcher tints them with theme colours, so they are white.

| File | What it holds |
|---|---|
| `a.svg` | The XD mark alone, in a square view box |
| `wordmark-a.svg` | The XD mark, placed where it sits in the wordmark |
| `wordmark-letters.svg` | The letters XDTOOLS, placed where they sit in the wordmark |

`wordmark-a.svg` and `wordmark-letters.svg` keep the wordmark's view box (`-4 -4 1038.05 108`,
the aspect `XDTOOLS_LOGO_ASPECT` in `crates/ui-egui/src/icons.rs`), so drawn in one rectangle
they make the wordmark again. The file names keep "a" from the upstream mark they replace.

All three are original XDTools artwork, written by `tools/make_logos.py` at the root of the
XDTools tree. Change the drawing there, not here.
