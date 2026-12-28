# Makes a setup installer (.msi) for each built XDTools program, the launcher included.
#
#   powershell -File tools\make-installers.ps1                    # everything in dist\
#   powershell -File tools\make-installers.ps1 -Only xdphoto      # just these (xdtools-launcher is the launcher)
#
# Each installer is written to dist\packages\<app>-<version>-windows-x64.msi. It installs
# for everyone on the PC (Windows asks for approval) into Program Files\XDTools\<App>, adds
# a Start menu shortcut and an optional desktop shortcut, and shows up in "Installed apps" with
# the publisher below, from where it can be removed. A newer installer replaces the older copy.
#
# XDTools Launcher installs apps with these same files: it knows them by this name, and trusts one
# only when the signed app list holds its checksum (tools\publish.ps1 writes that list).
#
# It also tells Windows which files the app opens (tools\installer\file-types.json): the app's own
# documents open in it on double-click, and so do its main common types (.docx for XD Writer) unless
# the wizard's box is unticked. Other types it reads are listed in "Open with" and Settings > Default
# apps. A type another program has registered or the user has chosen a program for is left alone.
#
# Several installers are made at the same time (-Jobs, 4 by default).
#
# Needs the .NET SDK. WiX Toolset 5.0.2 and its two extensions are fetched on first use.
# Prints one object per installer: id, version, msi, size_bytes, sha256.
param([string[]] $Only, [int] $Jobs = 4, [string] $ResultFile)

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

# The registry entries that make Windows offer the app for its file types, as a WiX fragment.
function New-FileTypes([string] $id, [string] $name, [string] $summary, [string] $out) {
    $types = (Get-Content -Raw -Encoding UTF8 (Join-Path $here 'file-types.json') | ConvertFrom-Json).$id
    $own = @($types.own | Where-Object { $_ }); $open = @($types.open | Where-Object { $_ }); $default = @($types.default | Where-Object { $_ })
    $esc = { param($s) [Security.SecurityElement]::Escape($s) }
    $rows = New-Object System.Collections.Generic.List[string]
    $add = { param($key, $valueName, $value, $extra)
        $n = if ($valueName) { " Name=`"$(& $esc $valueName)`"" }
        $rows.Add("        <RegistryValue Root=`"HKLM`" Key=`"$(& $esc $key)`"$n Value=`"$(& $esc $value)`" Type=`"string`"$extra />") }
    if ($own.Count + $open.Count) {
        $caps = "Software\$name\Capabilities"
        & $add "Software\RegisteredApplications" $name $caps ' KeyPath="yes"'
        & $add $caps 'ApplicationName' $name
        & $add $caps 'ApplicationDescription' $summary
        & $add $caps 'ApplicationIcon' '[#AppExe],0'
        $command = '"[#AppExe]" "%1"'
        foreach ($kind in @(@("XDTools.$id.Document", "$name document", $own), @("XDTools.$id.File", "$name file", $open))) {
            $progId, $label, $exts = $kind
            if (-not $exts.Count) { continue }
            $class = "Software\Classes\$progId"
            & $add $class '' $label
            & $add "$class\DefaultIcon" '' '[#AppExe],0'
            & $add "$class\Application" 'ApplicationName' $name
            & $add "$class\shell\open\command" '' $command
            foreach ($ext in $exts) {
                & $add "Software\Classes\.$ext\OpenWithProgids" $progId ''
                & $add "$caps\FileAssociations" ".$ext" $progId
                & $add "Software\Classes\Applications\$id.exe\SupportedTypes" ".$ext" ''
            }
        }
        & $add "Software\Classes\Applications\$id.exe" 'FriendlyAppName' $name
        & $add "Software\Classes\Applications\$id.exe\shell\open\command" '' $command
    }
    $body = if ($rows.Count) {
        "      <Component Id=`"FileTypes`" Directory=`"INSTALLFOLDER`" Guid=`"$(New-NameGuid "parthxd3.in/xdtools/$id/machine/file-types")`">`n$($rows -join "`n")`n      </Component>`n"
    }
    # The type's own default, one component each. Left alone when another program holds the
    # entry, so that removing this app never takes another program's setting with it.
    $search = ''
    foreach ($ext in $own + $default) {
        $progId = if ($own -contains $ext) { "XDTools.$id.Document" } else { "XDTools.$id.File" }
        $have = "HAVE_$($ext.ToUpper())"
        $when = "(NOT $have OR $have = &quot;$progId&quot;)"
        if ($own -notcontains $ext) { $when = "SETDEFAULTS = &quot;1&quot; AND $when" }
        $search += "    <Property Id=`"$have`"><RegistrySearch Id=`"$have`" Root=`"HKLM`" Key=`"Software\Classes\.$ext`" Type=`"raw`" /></Property>`n"
        $body += "      <Component Id=`"Default_$ext`" Directory=`"INSTALLFOLDER`" Guid=`"$(New-NameGuid "parthxd3.in/xdtools/$id/machine/default/$ext")`" Condition=`"$when`">`n" +
            "        <RegistryValue Root=`"HKLM`" Key=`"Software\Classes\.$ext`" Value=`"$progId`" Type=`"string`" KeyPath=`"yes`" />`n      </Component>`n"
    }
    $xml = "<?xml version=`"1.0`" encoding=`"utf-8`"?>`n<Wix xmlns=`"http://wixtoolset.org/schemas/v4/wxs`">`n  <Fragment>`n$search    <ComponentGroup Id=`"FileTypes`">`n$body    </ComponentGroup>`n  </Fragment>`n</Wix>`n"
    [IO.File]::WriteAllText($out, $xml, (New-Object Text.UTF8Encoding($false)))
    $shown = ($default | Select-Object -First 4 | ForEach-Object { ".$_" }) -join ', '
    [pscustomobject]@{ open = $open.Count; defaults = [int][bool]$default.Count
        label = "Open $shown$(if ($default.Count -gt 4) { ' and similar' }) files with $name" }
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
    if ($isLauncher) {
        $helper = Join-Path $dist "$id\$id-helper.exe"
        if (-not (Test-Path $helper)) { throw 'The launcher helper is missing. Run: build.bat launcher' }
        Copy-Item $helper $stage
    }
    $has = @{}
    foreach ($doc in 'LICENSE-APACHE', 'LICENSE-MIT', 'NOTICE') {
        $src = Join-Path $source $doc
        $has[$doc] = [int](Test-Path $src)
        if ($has[$doc]) { Copy-Item $src (Join-Path $stage "$doc.txt") }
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

    $msi = Join-Path $pkgs "$id-$version-windows-x64.msi"
    if (Test-Path $msi) { Remove-Item $msi -Force }
    $common = @('-arch', 'x64', '-ext', 'WixToolset.UI.wixext', '-ext', 'WixToolset.Util.wixext', '-culture', 'en-US',
        '-d', "Version=$msiVersion", '-d', "DisplayVersion=$version", '-d', "IconPath=$icon", '-d', "BannerBmp=$banner", '-d', "DialogBmp=$dialog",
        '-intermediateFolder', (Join-Path $stage 'obj'), '-o', $msi)
    # The launcher keeps the identity it has always had: it looks itself up under these names.
    $regKey = if ($isLauncher) { "Software\$Publisher\$name" } else { "Software\$name" }
    $aumid = if ($isLauncher) { 'io.xdtools.xdtools-launcher' } else { '' }
    $upgrade = if ($isLauncher) { 'B4525790-1DDD-537E-B6B8-38DF2964CCC0' } else { New-NameGuid "parthxd3.in/xdtools/$id/upgrade" }
    $fileTypes = Join-Path $stage 'file-types.wxs'
    $reg = New-FileTypes $id $name $summary $fileTypes
    $hint = if ($reg.open) { " If a file type still opens in another program, pick $name for it in Settings, Apps, Default apps." } else { '' }
    $specific = @((Join-Path $here 'app.wxs'), $fileTypes, '-d', "DefaultAppsHint=$hint", '-d', "HasDefaults=$($reg.defaults)", '-d', "DefaultsLabel=$($reg.label)", '-loc', (Join-Path $here 'app.en-us.wxl'),
        '-d', "AppId=$id", '-d', "AppName=$name", '-d', "Summary=$summary", '-d', "Publisher=$Publisher",
        '-d', "UpgradeCode=$upgrade", '-d', "RegKey=$regKey", '-d', "Aumid=$aumid", '-d', "HasHelper=$([int]$isLauncher)", '-d', "AppGuid=$(New-NameGuid "parthxd3.in/xdtools/$id/machine/app")",
        '-d', "StartMenuGuid=$(New-NameGuid "parthxd3.in/xdtools/$id/machine/start-menu")", '-d', "DesktopGuid=$(New-NameGuid "parthxd3.in/xdtools/$id/machine/desktop")", '-d', "StageDir=$stage",
        '-d', "HasApache=$($has['LICENSE-APACHE'])", '-d', "HasMit=$($has['LICENSE-MIT'])", '-d', "HasNotice=$($has['NOTICE'])")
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

# Several at once: each runs in a process of its own, with its own staging folder and output file.
if (@($built).Count -gt 1 -and $Jobs -gt 1) {
    $queue = New-Object System.Collections.Queue (, @($built | Sort-Object { -(Get-Item (Join-Path $_.FullName "$($_.Name).exe")).Length }))
    $logs = Join-Path $dist 'logs'; New-Item -ItemType Directory -Force $logs | Out-Null
    $running = @(); $failed = @()
    while ($queue.Count -or $running.Count) {
        while ($queue.Count -and $running.Count -lt $Jobs) {
            $id = $queue.Dequeue().Name
            $result = Join-Path $pkgs "_$id-setup.json"; Remove-Item $result -Force -ErrorAction SilentlyContinue
            $log = Join-Path $logs "$id-setup.log"
            $p = Start-Process powershell -WindowStyle Hidden -PassThru -RedirectStandardOutput $log -RedirectStandardError "$log.err" -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"", '-Only', $id, '-Jobs', '1', '-ResultFile', "`"$result`""
            $null = $p.Handle
            $running += [pscustomobject]@{ id = $id; proc = $p; result = $result; log = $log }
        }
        Start-Sleep -Milliseconds 300
        foreach ($job in @($running | Where-Object { $_.proc.HasExited })) {
            if ($job.proc.ExitCode -eq 0 -and (Test-Path $job.result)) {
                $made = Get-Content -Raw -Encoding UTF8 $job.result | ConvertFrom-Json
                Remove-Item $job.result, "$($job.log).err" -Force -ErrorAction SilentlyContinue
                Write-Host "  installer $(Split-Path -Leaf $made.msi)  $([int]($made.size_bytes / 1MB)) MB"
                $made
            } else { $failed += $job.id; Write-Host "  installer for $($job.id) FAILED: see $($job.log)" }
        }
        $running = @($running | Where-Object { -not $_.proc.HasExited })
    }
    if ($failed) { throw "no installer was made for: $($failed -join ', ')" }
    return
}

foreach ($program in $built) {
    $made = New-Installer $wix $program.Name $names
    if ($ResultFile) { [IO.File]::WriteAllText($ResultFile, ($made | ConvertTo-Json), (New-Object Text.UTF8Encoding($false))) }
    Write-Host "  installer $(Split-Path -Leaf $made.msi)  $([int]($made.size_bytes / 1MB)) MB"
    $made
}
