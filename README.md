# XDTools

Twenty native creative apps for Windows and one launcher to install and open them.

Website: https://parthxd3.github.io/xdtools/

Get the launcher from the [latest release](../../releases/latest), which holds every program: download `xdtools-launcher-…-windows-x64-portable.zip`,
unpack it and run `xdtools-launcher.exe`. It lists every app and installs the ones you pick.
Each app can also be downloaded on its own from the same page.

The programs are not code-signed, so Windows SmartScreen may warn the first time you run one.

## Credit and license

XDTools is an independent build. It is **not affiliated with, sponsored or endorsed by the ArtCraft Team**.

It is based on the open-source Craft apps and ArtCraft Launcher by the ArtCraft Team and their
contributors (https://github.com/storytold), used under the MIT / Apache-2.0 licenses. Names, logos
and icons have been replaced; the ArtCraft name and marks belong to the ArtCraft Team. The original
copyright, license and notice files are kept unchanged in `launcher/` and inside every package.

## Building it yourself

Needs Rust, the Visual Studio C++ build tools, Python and Node.

| Command | What it does |
| --- | --- |
| `build.bat` | builds every app in `apps\` and the launcher into `dist\` |
| `build.bat xdphoto` | builds one app |
| `publish.bat` | packages `dist\`, uploads releases and updates the launcher's app list |

App sources are not in this repository. Download an app's source from upstream into `apps\<name>`
and run `python -I tools\rebrand.py apps\<name>` to rename it.

The launcher only trusts an app list signed with the key in
`%USERPROFILE%\.xdtools\keys\catalog-signing-key.pem`. That file is never committed; keep a backup.
