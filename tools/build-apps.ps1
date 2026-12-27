# Builds XDTools apps from source and collects the programs in <root>\dist\<app>\.
#
#   powershell -File tools\build-apps.ps1                 # every app in apps\
#   powershell -File tools\build-apps.ps1 -Only xdphoto,xdfilm
#
# Build files go to %USERPROFILE%\.xdtools\target\apps (outside OneDrive; safe to delete).
# A log per app is written to <root>\dist\logs\<app>.log, and a summary line is printed per app.
param([string[]] $Only, [switch] $Rebuild)

$root = Split-Path -Parent $PSScriptRoot
$dist = Join-Path $root 'dist'
$logs = Join-Path $dist 'logs'
New-Item -ItemType Directory -Force $logs | Out-Null
$env:CARGO_TARGET_DIR = Join-Path $env:USERPROFILE '.xdtools\target\apps'
# Optimised, but without the slow whole-program link step upstream uses for its releases.
$env:CARGO_PROFILE_RELEASE_LTO = 'off'
$env:CARGO_PROFILE_RELEASE_CODEGEN_UNITS = '16'
$env:CARGO_PROFILE_RELEASE_STRIP = 'symbols'

$apps = Get-ChildItem (Join-Path $root 'apps') -Directory | Where-Object { $_.Name -like 'xd*' } | Sort-Object { (Get-ChildItem $_.FullName -Recurse -Filter *.rs -File | Measure-Object Length -Sum).Sum }
foreach ($app in $apps) {
    $id = $app.Name
    if ($Only -and $Only -notcontains $id) { continue }
    $out = Join-Path $dist $id
    if (-not $Rebuild -and (Test-Path (Join-Path $out "$id.exe"))) { "$id  already built"; continue }
    $log = Join-Path $logs "$id.log"
    $start = Get-Date
    Push-Location $app.FullName
    cmd /c "cargo build --release -p $id > `"$log`" 2>&1"
    $code = $LASTEXITCODE
    Pop-Location
    $mins = [Math]::Round(((Get-Date) - $start).TotalMinutes, 1)
    $exe = Join-Path $env:CARGO_TARGET_DIR "release\$id.exe"
    if ($code -eq 0 -and (Test-Path $exe)) {
        New-Item -ItemType Directory -Force $out | Out-Null
        Copy-Item $exe $out -Force
        "$id  OK  ${mins} min  $([int]((Get-Item $exe).Length / 1MB)) MB"
    } else {
        $err = (Select-String -Path $log -Pattern '^error' | Select-Object -First 3 | ForEach-Object { $_.Line }) -join ' | '
        "$id  FAILED (exit $code)  ${mins} min  $err"
    }
}
"build-apps finished"
