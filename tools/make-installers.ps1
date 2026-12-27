# Makes a setup installer (.msi) for each built XDTools program, the launcher included.
#
#   powershell -File tools\make-installers.ps1                    # everything in dist\
#   powershell -File tools\make-installers.ps1 -Only xdphoto      # just these (xdtools-launcher is the launcher)
#
# Each installer is written to dist\packages\<app>-<version>-windows-x64-setup.msi. It installs
# for the current user (no administrator prompt) into %LOCALAPPDATA%\Programs\XDTools\<App>, adds
# a Start menu shortcut and an optional desktop shortcut, and shows up in "Installed apps" with
# the publisher below, from where it can be removed. A newer installer replaces the older copy.
#
# The file name ends in -setup on purpose: the launcher reads <app>-<version>-windows-x64.msi as
# a package it should install itself, machine-wide, which only works for signed packages.
#
# Needs the .NET SDK. WiX Toolset 5.0.2 and its two extensions are fetched on first use.
# Prints one object per installer: id, version, msi, size_bytes, sha256.
param([string[]] $Only)

$ErrorActionPreference = 'Stop'
$Publisher = 'Parthxd3.in'
$LauncherId = 'xdtools-launcher'
$root = Split-Path -Parent $PSScriptRoot
$dist = Join-Path $root 'dist'
$pkgs = Join-Path $dist 'packages'
$here = Join-Path $PSScriptRoot 'installer'

function Invoke-Checked([string] $what, [scriptblock] $run) {
    $ErrorActionPreference = 'Continue'
    & $run | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "$what failed (exit $LASTEXITCODE)" }
}

# WiX: use the one on PATH or in the .NET tools folder, else install it. nuget.config beside the
# installer sources names nuget.org, so this works whatever the machine's own NuGet settings are.
function Get-Wix {
    $wix = (Get-Command wix -ErrorAction SilentlyContinue).Source
    $local = Join-Path $env:USERPROFILE '.dotnet\tools\wix.exe'
    if (-not $wix -and (Test-Path $local)) { $wix = $local }
    Push-Location $here
    try {
        if (-not $wix) {
            if (-not (Get-Command dotnet -ErrorAction SilentlyContinue)) { throw 'The .NET SDK is needed to make installers: https://dotnet.microsoft.com/download' }
            Write-Host 'Installing WiX Toolset 5.0.2...'
            Invoke-Checked 'install WiX' { dotnet tool install --global wix --version 5.0.2 }
            $wix = $local
        }
        $have = (& $wix extension list -g) -join "`n"
        foreach ($ext in 'WixToolset.UI.wixext', 'WixToolset.Util.wixext') {
            if ($have -notmatch [regex]::Escape("$ext 5.0.2")) { Invoke-Checked "add $ext" { & $wix extension add -g "$ext/5.0.2" } }
        }
    } finally { Pop-Location }
    $wix
}

# The same GUID for the same text, every time: an app's UpgradeCode and component ids must never change.
function New-NameGuid([string] $name) {
    $md5 = [System.Security.Cryptography.MD5]::Create()
    try { [guid]::new($md5.ComputeHash([Text.Encoding]::UTF8.GetBytes($name))).ToString().ToUpper() } finally { $md5.Dispose() }
}

# App names as the launcher lists them ("XD Photo"), read from its catalog.
function Get-CatalogNames {
    $names = @{}
    $id = $null
    foreach ($line in Get-Content -LiteralPath (Join-Path $root 'launcher\catalog\launcher-catalog.toml') -Encoding UTF8) {
        if ($line -match '^\[\[apps\]\]') { $id = $null }
        elseif ($line -match '^id = "([^"]+)"') { $id = $Matches[1] }
        elseif ($id -and -not $names.ContainsKey($id) -and $line -match '^name = "([^"]+)"') { $names[$id] = $Matches[1] }
    }
    $names
}

# An .ico that holds one PNG, for an app whose source tree (and so its own .ico) is not here.
function Convert-PngToIco([string] $png, [string] $ico) {
    Add-Type -AssemblyName System.Drawing
    $bytes = [IO.File]::ReadAllBytes($png)
    $image = [System.Drawing.Image]::FromFile($png)
    try { $w = $image.Width; $h = $image.Height } finally { $image.Dispose() }
    $out = New-Object IO.MemoryStream
    $bw = New-Object IO.BinaryWriter $out
    $bw.Write([uint16]0); $bw.Write([uint16]1); $bw.Write([uint16]1)
    $bw.Write([byte]($w % 256)); $bw.Write([byte]($h % 256)); $bw.Write([byte]0); $bw.Write([byte]0)
    $bw.Write([uint16]1); $bw.Write([uint16]32); $bw.Write([uint32]$bytes.Length); $bw.Write([uint32]22)
    $bw.Write($bytes); $bw.Flush()
    [IO.File]::WriteAllBytes($ico, $out.ToArray())
    $bw.Dispose()
}

# The wizard's art, both 24-bit BMPs: a 493x312 backdrop for the Welcome and Finish pages (their
# text sits on the right, so only the left panel is ours) and a 493x58 strip across the top of the
# inner pages (the page title is drawn over its left side, so only the right end is ours).
function New-InstallerArt([string] $picture, [string] $label, [string] $bannerOut, [string] $dialogOut) {
    Add-Type -AssemblyName System.Drawing
    $ink = [System.Drawing.ColorTranslator]::FromHtml('#121316')
    $accent = [System.Drawing.ColorTranslator]::FromHtml('#2d81ff')
    $muted = [System.Drawing.Color]::FromArgb(242, 241, 238)
    $icon = if ($picture) { [System.Drawing.Image]::FromFile($picture) } else { $null }
    $wordmark = [System.Drawing.Image]::FromFile((Join-Path $root 'launcher\docs\brand\xdtools-logo-white.png'))
    $fonts = New-Object System.Drawing.Text.PrivateFontCollection
    $fonts.AddFontFile((Join-Path $root 'launcher\assets\fonts\GeistMono-Variable.ttf'))
    $font = New-Object System.Drawing.Font $fonts.Families[0], 10, ([System.Drawing.FontStyle]::Regular), ([System.Drawing.GraphicsUnit]::Pixel)
    try {
        foreach ($spec in @(@($bannerOut, 493, 58), @($dialogOut, 493, 312))) {
            $bmp = New-Object System.Drawing.Bitmap $spec[1], $spec[2], ([System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
            $g = [System.Drawing.Graphics]::FromImage($bmp)
            $panel = New-Object System.Drawing.SolidBrush $ink
            $stripe = New-Object System.Drawing.SolidBrush $accent
            $text = New-Object System.Drawing.SolidBrush $muted
            try {
                $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
                $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
                $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
                $g.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::AntiAliasGridFit
                $g.Clear([System.Drawing.Color]::White)
                if ($spec[2] -eq 58) {
                    $g.FillRectangle($panel, 405, 0, 88, 58)
                    $g.FillRectangle($stripe, 405, 0, 2, 58)
                    if ($icon) { $g.DrawImage($icon, 431, 11, 36, 36) }
                } else {
                    $g.FillRectangle($panel, 0, 0, 164, 312)
                    $g.FillRectangle($stripe, 162, 0, 2, 312)
                    if ($icon) { $g.DrawImage($icon, 33, 56, 96, 96) }
                    $centred = New-Object System.Drawing.StringFormat
                    $centred.Alignment = [System.Drawing.StringAlignment]::Center
                    $g.DrawString($label.ToUpper(), $font, $text, (New-Object System.Drawing.RectangleF 4, 168, 154, 32), $centred)
                    $centred.Dispose()
                    $g.DrawImage($wordmark, 41, 268, 80, [int](80 * $wordmark.Height / $wordmark.Width))
                }
            } finally { $panel.Dispose(); $stripe.Dispose(); $text.Dispose(); $g.Dispose() }
            $bmp.Save($spec[0], [System.Drawing.Imaging.ImageFormat]::Bmp)
            $bmp.Dispose()
        }
    } finally {
        $font.Dispose(); $fonts.Dispose(); $wordmark.Dispose()
        if ($icon) { $icon.Dispose() }
    }
}

function New-Installer([string] $wix, [string] $id, [hashtable] $names) {
    $exe = Join-Path $dist "$id\$id.exe"
    $info = (Get-Item $exe).VersionInfo
    $version = "$($info.ProductVersion)".Trim()
    if ($version -notmatch '^\d+\.\d+\.\d+') { throw "$id.exe has no usable version ('$version')" }
    # Windows Installer versions are numbers only; a pre-release tag stays in the wizard's text.
    $msiVersion = $Matches[0]
    $isLauncher = $id -eq $LauncherId
    $source = if ($isLauncher) { Join-Path $root 'launcher' } else { Join-Path $root "apps\$id" }
    $name = if ($isLauncher) { 'XDTools Launcher' } elseif ($names[$id]) { $names[$id] } else { "$($info.ProductName)".Trim() }
    if (-not $name) { throw "no name known for $id" }
    $summary = "$($info.FileDescription)".Trim(); if (-not $summary) { $summary = $name }

    $stage = Join-Path $pkgs "_stage\$id-setup"
    if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }
    New-Item -ItemType Directory -Force $stage | Out-Null
    Copy-Item $exe $stage
    $has = @{}
    foreach ($doc in 'LICENSE-APACHE', 'LICENSE-MIT', 'NOTICE') {
        $src = Join-Path $source $doc
        $has[$doc] = [int](Test-Path $src)
        # The launcher's installer source names its notice file without an extension.
        if ($has[$doc]) { Copy-Item $src (Join-Path $stage "$doc.txt"); if ($isLauncher) { Copy-Item $src (Join-Path $stage $doc) } }
    }

    $catalogPng = Get-ChildItem (Join-Path $root 'launcher\catalog\launcher-app-icons') -Filter "$id-*.png" -ErrorAction SilentlyContinue | Select-Object -First 1
    $picture = @((Join-Path $source "assets\app-icon\hicolor\256x256\apps\io.xdtools.$id.png"), $catalogPng.FullName) | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
    $icon = Join-Path $source "assets\app-icon\$id.ico"
    if (-not (Test-Path $icon)) {
        if (-not $picture) { throw "no icon found for $id" }
        $icon = Join-Path $stage 'installer-icon.ico'
        Convert-PngToIco $picture $icon
    }
    $banner = Join-Path $stage 'installer-banner.bmp'
    $dialog = Join-Path $stage 'installer-dialog.bmp'
    New-InstallerArt $picture $name $banner $dialog

    $msi = Join-Path $pkgs "$id-$version-windows-x64-setup.msi"
    if (Test-Path $msi) { Remove-Item $msi -Force }
    $common = @('-arch', 'x64', '-ext', 'WixToolset.UI.wixext', '-ext', 'WixToolset.Util.wixext', '-culture', 'en-US',
        '-d', "Version=$msiVersion", '-d', "DisplayVersion=$version", '-d', "IconPath=$icon", '-d', "BannerBmp=$banner", '-d', "DialogBmp=$dialog",
        '-intermediateFolder', (Join-Path $stage 'obj'), '-o', $msi)
    if ($isLauncher) {
        if (-not $has['NOTICE']) { throw 'launcher\NOTICE is missing' }
        $wxs = Join-Path $root 'launcher\packaging\windows'
        $specific = @((Join-Path $wxs "$id.wxs"), '-loc', (Join-Path $wxs "$id.en-us.wxl"), '-d', "BinDir=$stage")
    } else {
        $specific = @((Join-Path $here 'app.wxs'), '-loc', (Join-Path $here 'app.en-us.wxl'),
            '-d', "AppId=$id", '-d', "AppName=$name", '-d', "Summary=$summary", '-d', "Publisher=$Publisher",
            '-d', "UpgradeCode=$(New-NameGuid "parthxd3.in/xdtools/$id/upgrade")", '-d', "AppGuid=$(New-NameGuid "parthxd3.in/xdtools/$id/component/app")",
            '-d', "StartMenuGuid=$(New-NameGuid "parthxd3.in/xdtools/$id/component/start-menu")", '-d', "DesktopGuid=$(New-NameGuid "parthxd3.in/xdtools/$id/component/desktop")", '-d', "StageDir=$stage",
            '-d', "HasApache=$($has['LICENSE-APACHE'])", '-d', "HasMit=$($has['LICENSE-MIT'])", '-d', "HasNotice=$($has['NOTICE'])")
    }
    Invoke-Checked "installer for $id" { & $wix build @specific @common }
    # wix writes its debug symbols next to the installer; they are not part of a release.
    Remove-Item -Force -ErrorAction SilentlyContinue ([IO.Path]::ChangeExtension($msi, '.wixpdb'))
    Remove-Item $stage -Recurse -Force
    [pscustomobject]@{
        id = $id; name = $name; version = $version; msi = $msi
        size_bytes = (Get-Item $msi).Length
        sha256 = (Get-FileHash $msi -Algorithm SHA256).Hash.ToLower()
    }
}

New-Item -ItemType Directory -Force $pkgs | Out-Null
$built = Get-ChildItem $dist -Directory | Where-Object { $_.Name -like 'xd*' -and (Test-Path (Join-Path $_.FullName "$($_.Name).exe")) }
if ($Only) { $built = $built | Where-Object { $Only -contains $_.Name } }
if (-not $built) { throw 'No built programs in dist\. Run build.bat first.' }
$wix = Get-Wix
$names = Get-CatalogNames
foreach ($program in $built) {
    $made = New-Installer $wix $program.Name $names
    Write-Host "  installer $(Split-Path -Leaf $made.msi)  $([int]($made.size_bytes / 1MB)) MB"
    $made
}
