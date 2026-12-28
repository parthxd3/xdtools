# Packages the built XDTools programs and publishes them to GitHub, connected to the launcher.
#
#   powershell -File tools\publish.ps1                    # everything in dist\
#   powershell -File tools\publish.ps1 -Only xdphoto      # just these apps
#   powershell -File tools\publish.ps1 -PackageOnly       # make the installers and the list, upload nothing
#
# What it does, in this order:
#   1. makes an installer for each dist\<app>\<app>.exe that has no up-to-date one
#      (tools\make-installers.ps1): dist\packages\<app>-<version>-windows-x64.msi
#   2. writes the download links, sizes and SHA-256 sums into launcher\catalog\launcher-catalog.toml
#      and signs it (tools\sign-catalog.mjs): the launcher installs only what that list names
#   3. rebuilds the launcher, which carries a copy of that list, and makes its installer,
#      XDTools-Launcher-Setup.msi: the one file people download
#   4. creates ONE GitHub release (tag xdtools-<date>-<time>) holding every installer
#   5. commits and pushes the repository, which makes the new list live for every launcher
#
# Needs: git and gh (signed in: gh auth login), node, python, cargo, and the .NET SDK for the installers.
param([string[]] $Only, [switch] $PackageOnly, [string] $Repo = 'xdtools')

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$dist = Join-Path $root 'dist'
$pkgs = Join-Path $dist 'packages'
$gh = (Get-Command gh -ErrorAction SilentlyContinue).Source; if (-not $gh) { $gh = 'C:\Program Files\GitHub CLI\gh.exe' }
$git = (Get-Command git -ErrorAction SilentlyContinue).Source; if (-not $git) { $git = 'C:\Program Files\Git\cmd\git.exe' }
foreach ($tool in $gh, $git) { if (-not (Test-Path $tool)) { throw "not found: $tool" } }

function Invoke-Checked([string] $what, [scriptblock] $run) {
    $ErrorActionPreference = 'Continue'
    & $run
    if ($LASTEXITCODE -ne 0) { throw "$what failed (exit $LASTEXITCODE)" }
}

# True when a probing command succeeds; its error text (e.g. "no such repository") is expected.
function Test-Native([scriptblock] $run) { $ErrorActionPreference = 'Continue'; & $run *> $null; return $LASTEXITCODE -eq 0 }

$owner = (& $gh api user --jq .login)
if ($LASTEXITCODE -ne 0 -or -not $owner) { throw 'Not signed in to GitHub. Run: gh auth login' }
$slug = "$owner/$Repo"
"Publishing to https://github.com/$slug"

# The app's installer as the list and the release describe it. The licenses require their text and
# the upstream notice to stay available: they also go in the repository.
function Get-Package($program, [string] $sourceDir) {
    $lic = Join-Path $root "licenses\$($program.id)"
    New-Item -ItemType Directory -Force $lic | Out-Null
    foreach ($doc in 'LICENSE-APACHE', 'LICENSE-MIT', 'NOTICE') {
        $src = Join-Path $sourceDir $doc
        if (Test-Path $src) { Copy-Item $src (Join-Path $lic "$doc.txt") -Force }
    }
    [pscustomobject]@{
        id = $program.id; version = $program.version; asset = Split-Path -Leaf $program.msi; file = $program.msi
        size_bytes = (Get-Item $program.msi).Length
        sha256 = (Get-FileHash $program.msi -Algorithm SHA256).Hash.ToLower()
        published_at = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
    }
}

# The installer already made for a program, when it is newer than the program itself.
function Get-Made([string] $id) {
    $exe = Get-Item (Join-Path $dist "$id\$id.exe")
    $version = "$($exe.VersionInfo.ProductVersion)".Trim()
    $msi = Get-Item (Join-Path $pkgs "$id-$version-windows-x64.msi") -ErrorAction SilentlyContinue
    if ($msi -and $msi.LastWriteTime -gt $exe.LastWriteTime) { [pscustomobject]@{ id = $id; version = $version; msi = $msi.FullName } }
}

# Every publish is one release; the newest one is the "latest release" the launcher is pointed at.
$tag = 'xdtools-' + (Get-Date).ToUniversalTime().ToString('yyyy.MM.dd-HHmm')

# 1. Package the apps.
New-Item -ItemType Directory -Force $pkgs | Out-Null
$apps = Get-ChildItem $dist -Directory | Where-Object { $_.Name -like 'xd*' -and $_.Name -ne 'xdtools-launcher' -and (Test-Path (Join-Path $_.FullName "$($_.Name).exe")) }
if ($Only) { $apps = $apps | Where-Object { $Only -contains $_.Name } }
if (-not $apps) { throw 'No built apps in dist\. Run build.bat first.' }
$todo = @($apps | Where-Object { -not (Get-Made $_.Name) } | ForEach-Object { $_.Name })
if ($todo) { & (Join-Path $PSScriptRoot 'make-installers.ps1') -Only $todo | Out-Null }
$released = foreach ($app in $apps) {
    $made = Get-Made $app.Name
    if (-not $made) { throw "no installer was made for $($app.Name)" }
    $p = Get-Package $made (Join-Path $root "apps\$($app.Name)")
    $p | Add-Member tag $tag -PassThru
    "  $($p.asset)  $([int]($p.size_bytes / 1MB)) MB" | Write-Host
}

# 2. Catalog: links and checksums, then the signature.
$json = Join-Path $pkgs 'releases.json'
$utf8 = New-Object System.Text.UTF8Encoding($false)
[IO.File]::WriteAllText($json, (ConvertTo-Json @($released | Select-Object id, version, tag, asset, size_bytes, sha256, published_at)), $utf8)
Invoke-Checked 'catalog' { python -I (Join-Path $PSScriptRoot 'add_releases.py') $root $slug $json }
Invoke-Checked 'sign' { node (Join-Path $PSScriptRoot 'sign-catalog.mjs') $root }

# 3. The launcher carries the catalog it was built with: rebuild it, then make its installer.
Invoke-Checked 'launcher build' { cmd /c "`"$(Join-Path $root 'build.bat')`" launcher" }
if (Select-String -Path (Join-Path $dist 'logs\xdtools-launcher.log') -Pattern '^error' -Quiet) { throw 'The launcher did not build: see dist\logs\xdtools-launcher.log' }
& (Join-Path $PSScriptRoot 'make-installers.ps1') -Only 'xdtools-launcher' | Out-Null
$made = Get-Made 'xdtools-launcher'
if (-not $made) { throw 'no installer was made for the launcher' }
$launcher = Get-Package $made (Join-Path $root 'launcher')
$launcher | Add-Member tag $tag
# The published list also names the launcher, which is how an installed one finds its own update.
# (The copy inside the launcher can't: it would have to hold its own checksum.)
$listed = @($released) + $launcher | Select-Object id, version, tag, asset, size_bytes, sha256, published_at
[IO.File]::WriteAllText($json, (ConvertTo-Json @($listed)), $utf8)
Invoke-Checked 'catalog' { python -I (Join-Path $PSScriptRoot 'add_releases.py') $root $slug $json }
Invoke-Checked 'sign' { node (Join-Path $PSScriptRoot 'sign-catalog.mjs') $root }
# The same file under a name that never changes, so that the website can link to the newest one.
$setup = Join-Path $pkgs 'XDTools-Launcher-Setup.msi'
Copy-Item $made.msi $setup -Force
"  $($launcher.asset)"
$all = @($launcher) + @($released)

if ($PackageOnly) { "Packages are in $pkgs. Nothing was uploaded."; return }

# 4. Repository.
if (-not (Test-Native { & $gh repo view $slug --json name })) {
    Invoke-Checked 'create repository' { & $gh repo create $slug --public --description 'XDTools: native creative apps and their launcher. Based on the open-source Craft apps by the ArtCraft Team.' }
}
Push-Location $root
try {
    if (-not (Test-Path '.git')) { Invoke-Checked 'git init' { & $git init -b main } }
    if (-not (Test-Native { & $git config user.name })) {
        $id = (& $gh api user --jq .id)
        & $git config user.name $owner
        & $git config user.email "$id+$owner@users.noreply.github.com"
    }
    if (-not (Test-Native { & $git remote get-url origin })) { Invoke-Checked 'git remote' { & $git remote add origin "https://github.com/$slug.git" } }
    Invoke-Checked 'git add' { & $git add -A }
    if (-not (Test-Native { & $git diff --cached --quiet })) { Invoke-Checked 'git commit' { & $git commit -q -m "Release $tag" } }
    # GitHub only accepts a release in a repository that already has a commit.
    if (-not (Test-Native { & $git ls-remote --exit-code origin main })) { Invoke-Checked 'git push' { & $git push -u origin main } }

    # 5. One release that holds every installer.
    $files = @($setup) + @($all | ForEach-Object { $_.file })
    $rows = $all | ForEach-Object { "| $($_.id) | $($_.version) | ``$($_.asset)`` | ``$($_.sha256)`` |" }
    $notes = @("### [Download XDTools Launcher](https://github.com/$slug/releases/download/$tag/XDTools-Launcher-Setup.msi) ($([int]($launcher.size_bytes / 1MB)) MB, Windows x64)", '',
        'Install it, open it and click **Install** on the apps you want. Each app is installed properly:', '',
        '- into `Program Files\XDTools`, with a Start menu shortcut and its own entry in Windows'' *Installed apps*',
        '- as the program that opens its files: `.xlsx` in XD Sheets, `.docx` in XD Writer, `.pptx` in XD Slides, `.pdf` in XD PDF, and so on. If you already chose another program for a type, Windows keeps your choice; change it in **Settings > Apps > Default apps**', '',
        'Windows asks for administrator approval. The programs are not code-signed, so SmartScreen may warn the first time: choose *More info*, then *Run anyway*.', '',
        'An older XDTools Launcher cannot install these apps: install this one first.', '',
        '### All files', '', 'The launcher downloads these for you. Each also works by itself.', '',
        '| Program | Version | File | SHA-256 |', '| --- | --- | --- | --- |') + $rows
    $notesFile = Join-Path $pkgs 'release-notes.md'
    [IO.File]::WriteAllLines($notesFile, [string[]]$notes, $utf8)
    Invoke-Checked "release $tag" { & $gh release create $tag @files --repo $slug --title "XDTools $($tag -replace '^xdtools-','')" --notes-file $notesFile --latest }
    "  uploaded $($files.Count) files to release $tag"

    # 6. Push the catalog. Only now does every launcher start pointing at the new release.
    Invoke-Checked 'git push' { & $git push -u origin main }
} finally { Pop-Location }

# 7. Website: GitHub Pages serves the docs\ folder.
if (-not (Test-Native { & $gh api "repos/$slug/pages" })) {
    Invoke-Checked 'enable GitHub Pages' { & $gh api -X POST "repos/$slug/pages" -f 'source[branch]=main' -f 'source[path]=/docs' | Out-Null }
}

"Done."
"Release: https://github.com/$slug/releases/latest"
"Website: https://$owner.github.io/$Repo/"
