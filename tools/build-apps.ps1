# Builds XDTools apps from source and collects the programs in <root>\dist\<app>\.
#
#   powershell -File tools\build-apps.ps1                     # every app in apps\
#   powershell -File tools\build-apps.ps1 -Only xdphoto,xdfilm
#   powershell -File tools\build-apps.ps1 -Jobs 3             # how many apps to build at the same time (or set XDTOOLS_JOBS=3)
#   powershell -File tools\build-apps.ps1 -Rebuild            # also rebuild apps that are already in dist\
#
# Several apps are built at once. cargo already uses every CPU core while it compiles one app, but
# the last steps of each app (its biggest crates, then linking) use only a few, so running apps side
# by side keeps the processor busy. Each app needs several GB of memory while it builds, so the
# default number of jobs comes from the installed memory: 1 below 24 GB, 2 up to 47 GB, 3 above.
#
# Build files go to %USERPROFILE%\.xdtools\target\apps, apps-2, apps-3 (one folder per job, outside
# OneDrive; safe to delete). A log per app is written to <root>\dist\logs\<app>.log, and a summary
# line is printed per app as it finishes.
param([string[]] $Only, [switch] $Rebuild, [int] $Jobs = 0)

$root = Split-Path -Parent $PSScriptRoot
$dist = Join-Path $root 'dist'
$logs = Join-Path $dist 'logs'
New-Item -ItemType Directory -Force $logs | Out-Null

$cores = [Environment]::ProcessorCount
if ($Jobs -lt 1 -and $env:XDTOOLS_JOBS -match '^\d+$') { $Jobs = [int]$env:XDTOOLS_JOBS }
if ($Jobs -lt 1) {
    $gb = (Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB
    $Jobs = if ($gb -ge 47) { 3 } elseif ($gb -ge 24) { 2 } else { 1 }
}
$Jobs = [Math]::Max(1, [Math]::Min($Jobs, 8))

# Optimised, but without the slow whole-program link step upstream uses for its releases.
$env:CARGO_PROFILE_RELEASE_LTO = 'off'
$env:CARGO_PROFILE_RELEASE_CODEGEN_UNITS = '16'
$env:CARGO_PROFILE_RELEASE_STRIP = 'symbols'
# Compiler processes per app: all cores for one job, a little over an even share for several.
$env:CARGO_BUILD_JOBS = if ($Jobs -eq 1) { $cores } else { [Math]::Max(4, [int][Math]::Ceiling($cores * 1.5 / $Jobs)) }

$queue = New-Object System.Collections.Queue
foreach ($app in (Get-ChildItem (Join-Path $root 'apps') -Directory | Where-Object { $_.Name -like 'xd*' } | Sort-Object Name)) {
    $id = $app.Name
    if ($Only -and $Only -notcontains $id) { continue }
    if (-not $Rebuild -and (Test-Path (Join-Path $dist "$id\$id.exe"))) { "$id  already built"; continue }
    $queue.Enqueue($app)
}
"Building $($queue.Count) app(s), $Jobs at a time, $($env:CARGO_BUILD_JOBS) compiler processes each ($cores cores)"

function Start-Build($app, [int] $slot) {
    $id = $app.Name
    $target = Join-Path $env:USERPROFILE ('.xdtools\target\apps' + $(if ($slot -gt 0) { "-$($slot + 1)" }))
    $log = Join-Path $logs "$id.log"
    $env:CARGO_TARGET_DIR = $target
    $p = Start-Process cmd -ArgumentList '/c', "cargo build --release -p $id > `"$log`" 2>&1" -WorkingDirectory $app.FullName -WindowStyle Hidden -PassThru
    $null = $p.Handle   # keeps the exit code readable after the process ends
    @{ id = $id; proc = $p; slot = $slot; target = $target; log = $log; start = Get-Date }
}

function Complete-Build($job) {
    $id = $job.id
    $mins = [Math]::Round(((Get-Date) - $job.start).TotalMinutes, 1)
    $exe = Join-Path $job.target "release\$id.exe"
    if ($job.proc.ExitCode -eq 0 -and (Test-Path $exe)) {
        $out = Join-Path $dist $id
        New-Item -ItemType Directory -Force $out | Out-Null
        Copy-Item $exe $out -Force
        "$id  OK  ${mins} min  $([int]((Get-Item $exe).Length / 1MB)) MB"
    } else {
        $err = (Select-String -Path $job.log -Pattern '^error' | Select-Object -First 3 | ForEach-Object { $_.Line }) -join ' | '
        "$id  FAILED (exit $($job.proc.ExitCode))  ${mins} min  $err"
    }
}

$running = @()
$began = Get-Date
while ($queue.Count -gt 0 -or $running.Count -gt 0) {
    while ($queue.Count -gt 0 -and $running.Count -lt $Jobs) {
        $slot = (0..($Jobs - 1) | Where-Object { $running.slot -notcontains $_ } | Select-Object -First 1)
        $running += , (Start-Build $queue.Dequeue() $slot)
    }
    Start-Sleep -Seconds 2
    $still = @()
    foreach ($job in $running) {
        if ($job.proc.HasExited) { Complete-Build $job } else { $still += , $job }
    }
    $running = $still
}
"build-apps finished in $([Math]::Round(((Get-Date) - $began).TotalMinutes, 1)) min"
