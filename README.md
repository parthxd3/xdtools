# XDTools

Twenty native creative apps for Windows and one launcher to install and open them.

Website: https://parthxd3.github.io/xdtools/

Get the launcher from the [latest release](../../releases/latest), which holds every program: download
`xdtools-launcher-…-windows-x64-setup.msi` and run it. It installs XDTools Launcher, which lists every app
and installs the ones you pick. Each app also has its own `…-setup.msi` installer on the same page.

The installers install for you only, so they never ask for administrator rights. They add a Start menu
shortcut (and a desktop shortcut if you want one) and can be removed from Windows' *Installed apps*, where
the publisher is shown as Parthxd3.in. If you would rather not install anything, each program is also
there as a bare `.exe`, and the launcher as a `…-portable.zip`.

The programs and installers are not code-signed, so Windows SmartScreen may warn the first time you run one.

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
| `publish.bat` | packages `dist\`, makes the installers, uploads the release and updates the launcher's app list |

App sources are not in this repository. Download an app's source from upstream into `apps\<name>`
and run `python -I tools\rebrand.py apps\<name>` to rename it.

The launcher only trusts an app list signed with the key in
`%USERPROFILE%\.xdtools\keys\catalog-signing-key.pem`. That file is never committed; keep a backup.
