#!/usr/bin/env python3
"""Rebrand an upstream ArtCraft / Craft App source tree to XDTools.

Usage: python -I rebrand.py <repo-dir> [--dry-run]

What it does, in one pass over the tree:
  * rewrites names inside text files (ordered, case-sensitive pairs below)
  * renames files and folders that carry an old name
  * leaves licence, notice and attribution files untouched, so upstream credit stays intact
  * leaves Cargo dependency lines that point at upstream git repositories untouched

It is idempotent: running it twice changes nothing the second time.
"""
import os
import re
import sys

# The name Windows shows as a program's company and its installer's publisher.
PUBLISHER = "Parthxd3.in"

# id -> (new id, new CamelCase name, display name)
APPS = {
    "photocraft": ("xdphoto", "XDPhoto", "XD Photo"),
    "vectorcraft": ("xdvector", "XDVector", "XD Vector"),
    "filmcraft": ("xdfilm", "XDFilm", "XD Film"),
    "lightcraft": ("xdlight", "XDLight", "XD Light"),
    "pdfcraft": ("xdpdf", "XDPdf", "XD PDF"),
    "printcraft": ("xdprint", "XDPrint", "XD Print"),
    "effectcraft": ("xdeffects", "XDEffects", "XD Effects"),
    "anicraft": ("xdanimate", "XDAnimate", "XD Animate"),
    "designcraft": ("xdlayout", "XDLayout", "XD Layout"),
    "figcraft": ("xdinterface", "XDInterface", "XD Interface"),
    "wordcraft": ("xdwriter", "XDWriter", "XD Writer"),
    "soundcraft": ("xdaudio", "XDAudio", "XD Audio"),
    "deckcraft": ("xdslides", "XDSlides", "XD Slides"),
    "cadcraft": ("xdcad", "XDCad", "XD CAD"),
    "gridcraft": ("xdsheets", "XDSheets", "XD Sheets"),
    "texturecraft": ("xdtexture", "XDTexture", "XD Texture"),
    "materialcraft": ("xdmaterial", "XDMaterial", "XD Material"),
    "stencilcraft": ("xdstencil", "XDStencil", "XD Stencil"),
    "loopcraft": ("xdbeats", "XDBeats", "XD Beats"),
    "boxcraft": ("xdbox", "XDBox", "XD Box"),
    "themecraft": ("xdtheme", "XDTheme", "XD Theme"),
    "fontcraft": ("xdfonts", "XDFonts", "XD Fonts"),
    "solidcraft": ("xdsolid", "XDSolid", "XD Solid"),
    "mailcraft": ("xdmail", "XDMail", "XD Mail"),
    "notecraft": ("xdnotes", "XDNotes", "XD Notes"),
}

# Upstream CamelCase spellings that are not simply Capitalised + "Craft".
CAMEL = {
    "pdfcraft": ["PdfCraft", "PDFCraft"],
    "cadcraft": ["CADCraft", "CadCraft"],
}


def build_pairs():
    pairs = []
    # Whole-phrase names first, longest first.
    pairs += [
        ("Craft Anything", "XD Anything"),
        ("craft-anything", "xdanything"),
        ("craft_anything", "xdanything"),
        ("CraftAnything", "XDAnything"),
        ("CRAFT_ANYTHING", "XDANYTHING"),
        ("ArtCraft Launcher", "XDTools Launcher"),
        ("ArtCraft Studio", "XDTools Studio"),
        ("Craft App Suite", "XDTools Suite"),
        ("Craft Apps Suite", "XDTools Suite"),
        ("Crafting Apps", "XDTools apps"),
        ("Craft Apps", "XDTools apps"),
        ("Craft apps", "XDTools apps"),
        ("Craft App", "XDTools app"),
        ("Craft app", "XDTools app"),
        ("Learning Machines LLC", PUBLISHER),
        ("ai.storyteller.", "io.xdtools."),
        ("ai_storyteller_", "io_xdtools_"),
        ("getartcraft.com", "xdtools.invalid"),
        ("discord.gg/artcraft", "xdtools.invalid/community"),
    ]
    for old, (new, camel, _display) in APPS.items():
        stem = old[: -len("craft")]
        for c in CAMEL.get(old, []) + [stem.capitalize() + "Craft", stem.capitalize() + "craft"]:
            pairs.append((c, camel))
        pairs.append((old.upper(), new.upper()))
        pairs.append((old, new))
    pairs += [
        ("ArtCraft", "XDTools"),
        ("Artcraft", "XDTools"),
        ("ARTCRAFT", "XDTOOLS"),
        ("artcraft", "xdtools"),
    ]
    # De-duplicate, keep order.
    seen, out = set(), []
    for p in pairs:
        if p[0] not in seen:
            seen.add(p[0])
            out.append(p)
    return out


PAIRS = build_pairs()
# Shared upstream libraries are named `craft-<app>-…` (craft-deckcraft-format): those are
# dependencies, not ours to rename, so a name right after `craft-` / `craft_` is left alone.
PATTERN = re.compile("(?<![Cc]raft[-_])(?:" + "|".join(re.escape(a) for a, _ in PAIRS) + ")")
LOOKUP = dict(PAIRS)

SKIP_DIRS = {".git", "target", "node_modules", ".direnv", "dist"}
# Upstream credit and licence text stays exactly as written.
# Upper-case document names only: `notices.rs` and `license.rs` are code and must be renamed.
KEEP_NAMES = re.compile(r"^(LICEN[CS]E|NOTICE|ATTRIBUTION|UPSTREAM_COMMIT|OFL|COPYING|AUTHORS|CONTRIBUTORS)[A-Za-z0-9_-]*(\.(txt|md|TXT|MD))?$")
KEEP_DIRS = {"licenses", "LICENSES"}
MANIFESTS = {"Cargo.toml", "config.toml", "Cargo.lock"}
# A dependency line that names an upstream repository keeps its crate names.
UPSTREAM_DEP = re.compile(r"github\.com/storytold|registry\+|^source = ")


def sub(text):
    return PATTERN.sub(lambda m: LOOKUP[m.group(0)], text)


# The shared update library keeps a table of the upstream apps (`craft::update::suite::DECKCRAFT`).
# A renamed app is not in it, so it describes itself instead. Its "repository" is a name GitHub
# can never issue (owners cannot contain a dot), so the app never looks for or downloads updates.
TAGLINES = {
    "xdphoto": "Image editing", "xdvector": "Vector art", "xdfilm": "Video editing",
    "xdlight": "Photo development", "xdpdf": "PDF reading and editing", "xdeffects": "Motion graphics and compositing",
    "xdanimate": "2D animation", "xdlayout": "Page and layout design", "xdinterface": "Interface design and prototyping",
    "xdwriter": "Word processing", "xdaudio": "Recording, editing and mixing audio", "xdslides": "Presentations and slide shows",
    "xdcad": "Computer-aided design and drafting", "xdsheets": "Spreadsheets and data", "xdtexture": "3D texture painting",
    "xdmaterial": "Material design", "xdstencil": "Cutting prep", "xdbeats": "Music production", "xdbox": "Virtual machines",
    "xdanything": "Understand how software works",
}
DISPLAY = {new: display for new, _camel, display in APPS.values()}
DISPLAY["xdanything"] = "XD Anything"
SUITE_REF = re.compile(r"\b((?:craft::update|craft_update))::suite::(XD[A-Z]+)\b")


def own_identity(m):
    app_id = m.group(2).lower()
    if app_id not in TAGLINES:
        return m.group(0)
    app = m.group(1) + "::app::App"
    return f'{app} {{ developer: "{PUBLISHER}", ..{app}::new("{app_id}", "{DISPLAY[app_id]}", "{TAGLINES[app_id]}", "local.invalid/{app_id}") }}'


RES_COMPILE = re.compile(r"^([ \t]*)(?:if let Err\(\w+\) = |let _ = )?(\w+)\.compile\(\)", re.M)


def with_company(text):
    """Some upstream apps leave the company out of their .exe's version resource. Sets it, once,
    just before the resource is compiled."""
    if "WindowsResource" not in text or '"CompanyName"' in text:
        return text
    m = RES_COMPILE.search(text)
    if not m:
        return text
    return text[: m.start()] + f'{m.group(1)}{m.group(2)}.set("CompanyName", "{PUBLISHER}");\n' + text[m.start():]


DEP_KEY = re.compile(r"^(\s*)([A-Za-z0-9_-]+)(\s*=\s*\{)(.*)$")


def upstream_dep(line, name):
    """An app may use another app's crates straight from upstream (`vectorcraft-engine = { git = … }`).
    The crate keeps its upstream name; Cargo's `package =` lets our code call it by the new one."""
    if name == "Cargo.lock":
        return line
    m = DEP_KEY.match(line)
    if not m or "package" in m.group(4):
        return line
    key = m.group(2)
    new_key = sub(key)
    if new_key == key:
        return line
    return f'{m.group(1)}{new_key}{m.group(3)} package = "{key}",{m.group(4)}'


def rewrite(path, name, dry):
    try:
        with open(path, "rb") as f:
            raw = f.read()
    except OSError:
        return False
    if b"\0" in raw[:8192]:
        return False
    try:
        text = raw.decode("utf-8")
    except UnicodeDecodeError:
        return False
    if name in MANIFESTS:
        lines = text.split("\n")
        new = "\n".join(upstream_dep(l, name) if UPSTREAM_DEP.search(l) else sub(l) for l in lines)
    else:
        new = sub(text)
        if name.endswith(".rs"):
            new = SUITE_REF.sub(own_identity, new)
        if name == "build.rs":
            new = with_company(new)
    if new == text:
        return False
    if not dry:
        with open(path, "wb") as f:
            f.write(new.encode("utf-8"))
    return True


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    dry = "--dry-run" in sys.argv
    if len(args) != 1 or not os.path.isdir(args[0]):
        sys.exit(__doc__)
    root = os.path.abspath(args[0])
    changed = renamed = 0
    for cur, dirs, files in os.walk(root, topdown=False):
        rel = os.path.relpath(cur, root).replace("\\", "/").split("/")
        if any(p in SKIP_DIRS for p in rel):
            continue
        kept_dir = any(p in KEEP_DIRS for p in rel)
        for name in files:
            # The generated catalog is signed: one changed byte and the launcher rejects it.
            if kept_dir or KEEP_NAMES.match(name) or name.startswith("launcher-catalog.toml"):
                continue
            path = os.path.join(cur, name)
            if os.path.islink(path):
                continue
            if rewrite(path, name, dry):
                changed += 1
            new_name = sub(name)
            if new_name != name:
                renamed += 1
                if not dry:
                    os.replace(path, os.path.join(cur, new_name))
        for name in dirs:
            if name in SKIP_DIRS or name in KEEP_DIRS:
                continue
            new_name = sub(name)
            if new_name != name:
                renamed += 1
                if not dry:
                    os.replace(os.path.join(cur, name), os.path.join(cur, new_name))
    print(f"{'would change' if dry else 'changed'} {changed} files, renamed {renamed} paths in {root}")


if __name__ == "__main__":
    main()
