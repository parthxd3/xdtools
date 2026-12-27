# XDTools Launcher app icon

The app icon is the **XD mark**: an X whose rising stroke carries on into the bowl of a D, in
white on a blue tile. It is original XDTools artwork, described as SVG in
[`tools/make_logos.py`](../../../tools/make_logos.py) at the root of the XDTools tree, which
renders every file in this directory. It replaces the upstream "A" mark, which forks may not ship.

## Files

- `xdtools-launcher.svg`: the tile; also the hicolor scalable icon.
- `xdtools-launcher-1024.png`: 1024 px render, with extra transparent margin for Apple's icon grid.
- `xdtools-launcher.icns`: macOS bundle icon (`CFBundleIconFile`), PNG pictures from 16 to 1024 px.
- `xdtools-launcher.ico`: Windows icon, 16–256 px, embedded in the `.exe` by
  `apps/xdtools-launcher/build.rs` and used by the MSI.
- `hicolor/<size>/apps/io.xdtools.xdtools-launcher.png` (16–512) and
  `hicolor/scalable/apps/io.xdtools.xdtools-launcher.svg`: Linux icon theme.
- The tray / menu-bar icon is the mark without its tile, rendered into
  `docs/brand/xdtools-mark-black-44.png` (macOS template, 22 pt @2x) and
  `docs/brand/xdtools-mark-64.png` (blue; Windows, Linux, FreeBSD).

## Regenerate

From the root of the XDTools tree, with `resvg` installed (`cargo install resvg`):

    python -I tools/make_logos.py . --only xdtools-launcher

Never edit these files by hand: change the drawing in `tools/make_logos.py` and run it again.
`packaging/icons.sh` is the upstream script for the old mark and is no longer the source of these files.
