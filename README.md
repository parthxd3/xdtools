# XDTools

Twenty native creative apps for Windows and one launcher to install and open them.

Website: https://parthxd3.github.io/xdtools/

1. Download [XDTools Launcher](https://github.com/parthxd3/xdtools/releases/latest/download/XDTools-Launcher-Setup.msi)
   and install it.
2. Open it, click *Install* on the apps you want.

Each app is installed as a normal Windows program: into `Program Files\XDTools`, with a Start menu shortcut and
its own entry in *Installed apps* (publisher Parthxd3.in). Windows asks for administrator approval. The apps
become the default for their file types (`.docx`, `.xlsx`, `.pptx`, `.pdf` and more). If you already chose
another program for a type, Windows keeps that choice; change it in *Settings > Apps > Default apps*.

The programs are not code-signed, so Windows SmartScreen may warn the first time you run the installer. The
launcher itself installs an app only when its checksum is in the app list signed with the XDTools key.

## Credit and license

XDTools is an independent build. It is **not affiliated with, sponsored or endorsed by the ArtCraft Team**.

It is based on the open-source Craft apps and ArtCraft Launcher by the ArtCraft Team and their
contributors (https://github.com/storytold), used under the MIT / Apache-2.0 licenses. Names, logos
and icons have been replaced; the ArtCraft name and marks belong to the ArtCraft Team. The original
copyright, license and notice files are kept unchanged in `launcher/` and inside every package.

## Building it yourself

Needs Rust, the Visual Studio C++ build tools, Python and Node, and the .NET SDK for the installers
(WiX Toolset 5.0.2 is fetched on first use).

| Command | What it does |
| --- | --- |
| `build.bat` | builds every app in `apps\` and the launcher into `dist\` |
| `build.bat xdphoto` | builds one app |
| `build.bat installers` | makes a setup installer for every built program in `dist\packages\` |
| `publish.bat` | uploads the installers as the latest release and updates the launcher's app list |

App sources are not in this repository. Download an app's source from upstream into `apps\<name>`
and run `python -I tools\rebrand.py apps\<name>` to rename it.

The launcher only trusts an app list signed with the key in
`%USERPROFILE%\.xdtools\keys\catalog-signing-key.pem`. That file is never committed; keep a backup.
