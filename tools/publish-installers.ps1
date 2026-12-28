# Publishes the setup installers in dist\packages as one GitHub release and makes it the latest.
#
#   build.bat installers                               # make them first
#   powershell -File tools\publish-installers.ps1      # or: publish.bat installers
#
# The launcher's app list is not touched: it keeps pointing at the release that holds the
# portable .exe files, so do not delete that one.
param([string] $Repo = 'xdtools')

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$dist = Join-Path $root 'dist'
$pkgs = Join-Path $dist 'packages'
$gh = (Get-Command gh -ErrorAction SilentlyContinue).Source; if (-not $gh) { $gh = 'C:\Program Files\GitHub CLI\gh.exe' }
$owner = (& $gh api user --jq .login)
if ($LASTEXITCODE -ne 0 -or -not $owner) { throw 'Not signed in to GitHub. Run: gh auth login' }
$slug = "$owner/$Repo"

# One installer per built program, matching its version and no older than the program itself.
$rows = @(); $files = @()
foreach ($dir in Get-ChildItem $dist -Directory | Where-Object { $_.Name -like 'xd*' } | Sort-Object { $_.Name -ne 'xdtools-launcher' }, Name) {
    $exe = Get-Item (Join-Path $dir.FullName "$($dir.Name).exe") -ErrorAction SilentlyContinue
    if (-not $exe) { continue }
    $version = "$($exe.VersionInfo.ProductVersion)".Trim()
    $msi = Get-Item (Join-Path $pkgs "$($dir.Name)-$version-windows-x64-setup.msi") -ErrorAction SilentlyContinue
    if (-not $msi) { throw "no installer for $($dir.Name) $version. Run: build.bat installers" }
    if ($msi.LastWriteTime -lt $exe.LastWriteTime) { throw "$($msi.Name) is older than its program. Run: build.bat installers" }
    $files += $msi.FullName
    $rows += "| $($exe.VersionInfo.ProductName) | $version | [``$($msi.Name)``](https://github.com/$slug/releases/download/{TAG}/$($msi.Name)) | ``$((Get-FileHash $msi.FullName -Algorithm SHA256).Hash.ToLower())`` |"
}
if (-not $files) { throw 'No installers. Run: build.bat installers' }

$tag = 'xdtools-installers-' + (Get-Date).ToUniversalTime().ToString('yyyy.MM.dd-HHmm')
$notes = @(
    'Setup installers for every XDTools program (Windows x64). Download one and run it.', '',
    '- They install for you only, with no administrator prompt, and can be removed from Windows'' *Installed apps*.',
    '- Each app opens its own documents on double-click, and is listed under **Open with** for the other types it can read.',
    '- To make an app the default for a type another program already has (such as `.psd`, `.pdf` or `.pptx`), go to **Settings > Apps > Default apps** and pick the app. Windows only lets you make that choice, not an installer.',
    '- They are not code-signed, so SmartScreen may warn the first time: choose *More info*, then *Run anyway*.', '',
    "Prefer a single ``.exe`` without installing? See the other releases on [this page](https://github.com/$slug/releases).", '',
    '| Program | Version | Installer | SHA-256 |', '| --- | --- | --- | --- |') + ($rows | ForEach-Object { $_.Replace('{TAG}', $tag) })
$notesFile = Join-Path $pkgs 'installer-notes.md'
[IO.File]::WriteAllLines($notesFile, [string[]]$notes, (New-Object System.Text.UTF8Encoding($false)))

$ErrorActionPreference = 'Continue'
& $gh release create $tag @files --repo $slug --title "XDTools installers $($tag -replace '^xdtools-installers-','')" --notes-file $notesFile --latest
if ($LASTEXITCODE -ne 0) { throw "release $tag failed (exit $LASTEXITCODE)" }
"uploaded $($files.Count) installers: https://github.com/$slug/releases/tag/$tag"
