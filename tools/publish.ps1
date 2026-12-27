# Packages the built XDTools programs and publishes them to GitHub, connected to the launcher.
#
#   powershell -File tools\publish.ps1                    # everything in dist\
#   powershell -File tools\publish.ps1 -Only xdphoto      # just these apps
#   powershell -File tools\publish.ps1 -PackageOnly       # make the zips, installers and catalog, upload nothing
#
# What it does, in this order:
#   1. zips each dist\<app>\<app>.exe (with the app's license and notice files) as
#      dist\packages\<app>-<version>-windows-x64-portable.zip
#   2. writes the download links, sizes and SHA-256 sums into launcher\catalog\launcher-catalog.toml
#      and signs it (tools\sign-catalog.mjs)
#   3. rebuilds the launcher, which carries a copy of that catalog, and zips it too
#   4. makes a setup installer for the launcher and for each app (tools\make-installers.ps1):
#      dist\packages\<app>-<version>-windows-x64-setup.msi
#   5. creates ONE GitHub release (tag xdtools-<date>-<time>) holding every installer, zip and .exe
#   6. commits and pushes the repository, which makes the new catalog live for every launcher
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

function New-Package([string] $id, [string] $sourceDir) {
    $exe = Join-Path $dist "$id\$id.exe"
    $version = (Get-Item $exe).VersionInfo.ProductVersion
    if ($version -notmatch '^\d+\.\d+\.\d+') { throw "$id.exe has no usable version ('$version')" }
    $version = $version.Trim()
    $stage = Join-Path $pkgs "_stage\$id"
    if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }
    New-Item -ItemType Directory -Force $stage | Out-Null
    Copy-Item $exe $stage
    # The licenses require their text and the upstream notice to travel with the program.
    $names = @("$id.exe")
    foreach ($doc in 'LICENSE-APACHE', 'LICENSE-MIT', 'NOTICE') {
        $src = Join-Path $sourceDir $doc
        if (Test-Path $src) { Copy-Item $src (Join-Path $stage "$doc.txt"); $names += "$doc.txt" }
    }
    $asset = "$id-$version-windows-x64-portable.zip"
    $zip = Join-Path $pkgs $asset
    if (Test-Path $zip) { Remove-Item $zip -Force }
    # tar writes forward-slash entry names, which the launcher's unpacker requires.
    Invoke-Checked "zip $id" { tar.exe -a -c -f $zip -C $stage @names }
    [pscustomobject]@{
        id = $id; version = $version; asset = $asset; zip = $zip
        size_bytes = (Get-Item $zip).Length
        sha256 = (Get-FileHash $zip -Algorithm SHA256).Hash.ToLower()
        published_at = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
    }
}

# Every publish is one release; the newest one is the "latest release" the launcher is pointed at.
$tag = 'xdtools-' + (Get-Date).ToUniversalTime().ToString('yyyy.MM.dd-HHmm')

# 1. Package the apps.
New-Item -ItemType Directory -Force $pkgs | Out-Null
$apps = Get-ChildItem $dist -Directory | Where-Object { $_.Name -like 'xd*' -and $_.Name -ne 'xdtools-launcher' -and (Test-Path (Join-Path $_.FullName "$($_.Name).exe")) }
if ($Only) { $apps = $apps | Where-Object { $Only -contains $_.Name } }
if (-not $apps) { throw 'No built apps in dist\. Run build.bat first.' }
$released = foreach ($app in $apps) {
    $p = New-Package $app.Name (Join-Path $root "apps\$($app.Name)")
    $p | Add-Member tag $tag -PassThru
    "  packaged $($p.asset)  $([int]($p.size_bytes / 1MB)) MB" | Write-Host
}

# 2. Catalog: links and checksums, then the signature.
$json = Join-Path $pkgs 'releases.json'
$utf8 = New-Object System.Text.UTF8Encoding($false)
[IO.File]::WriteAllText($json, (ConvertTo-Json @($released | Select-Object id, version, tag, asset, size_bytes, sha256, published_at)), $utf8)
Invoke-Checked 'catalog' { python -I (Join-Path $PSScriptRoot 'add_releases.py') $root $slug $json }
Invoke-Checked 'sign' { node (Join-Path $PSScriptRoot 'sign-catalog.mjs') $root }

# 3. The launcher carries the catalog it was built with: rebuild it, then package it.
Invoke-Checked 'launcher build' { cmd /c "`"$(Join-Path $root 'build.bat')`" launcher" }
if (Select-String -Path (Join-Path $dist 'logs\xdtools-launcher.log') -Pattern '^error' -Quiet) { throw 'The launcher did not build: see dist\logs\xdtools-launcher.log' }
$launcher = New-Package 'xdtools-launcher' (Join-Path $root 'launcher')
$launcher | Add-Member tag $tag
"  packaged $($launcher.asset)"

# 4. Setup installers, for people who want a program installed rather than a bare .exe.
$all = @($released) + $launcher
$setups = @{}
& (Join-Path $PSScriptRoot 'make-installers.ps1') -Only ($all | ForEach-Object { $_.id }) | ForEach-Object { $setups[$_.id] = $_ }
foreach ($p in $all) { if (-not $setups[$p.id]) { throw "no installer was made for $($p.id)" } }

if ($PackageOnly) { "Packages are in $pkgs. Nothing was uploaded."; return }

# 5. Repository.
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

    # 6. One release that holds everything: each installer, each package the launcher installs, and each bare .exe.
    $files = @(); foreach ($p in $all) { $files += $setups[$p.id].msi; $files += $p.zip; $files += (Join-Path $dist "$($p.id)\$($p.id).exe") }
    $rows = $all | ForEach-Object { "| $($setups[$_.id].name) | $($_.version) | ``$(Split-Path -Leaf $setups[$_.id].msi)`` | ``$($setups[$_.id].sha256)`` |" }
    $notes = @("Every XDTools program for Windows (x64) in one place.", '',
        "Start with **$(Split-Path -Leaf $setups[$launcher.id].msi)**: it installs XDTools Launcher, which lists the apps and installs the ones you pick.",
        "Each app also has its own ``-setup.msi`` installer. They install for you only (no administrator prompt), add a Start menu shortcut and can be removed from Windows' *Installed apps*.",
        "Each ``.exe`` runs on its own without installing. The ``-portable.zip`` files are what the launcher downloads.", '',
        '| Program | Version | Installer | SHA-256 of the installer |', '| --- | --- | --- | --- |') + $rows
    $notesFile = Join-Path $pkgs 'release-notes.md'
    [IO.File]::WriteAllLines($notesFile, [string[]]$notes, $utf8)
    Invoke-Checked "release $tag" { & $gh release create $tag @files --repo $slug --title "XDTools $($tag -replace '^xdtools-','')" --notes-file $notesFile --latest }
    "  uploaded $($files.Count) files to release $tag"

    # 7. Push the catalog. Only now does every launcher start pointing at the new release.
    Invoke-Checked 'git push' { & $git push -u origin main }
} finally { Pop-Location }

# 8. Website: GitHub Pages serves the docs\ folder.
if (-not (Test-Native { & $gh api "repos/$slug/pages" })) {
    Invoke-Checked 'enable GitHub Pages' { & $gh api -X POST "repos/$slug/pages" -f 'source[branch]=main' -f 'source[path]=/docs' | Out-Null }
}

"Done."
"Release: https://github.com/$slug/releases/latest"
"Website: https://$owner.github.io/$Repo/"
