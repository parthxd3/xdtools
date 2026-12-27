# Replaces every upstream app icon in an app's source tree with an XDTools one.
#
#   powershell -File make-icons.ps1 -AppDir <path-to-app> -Mono Ph -Color '#2f7bf5'
#
# Every .png under assets\app-icon is redrawn at its own pixel size, every .ico is rebuilt from
# 16/24/32/48/64/256 px renders and every .svg is rewritten. Files whose name contains "nightly"
# get a darkened tile, so developer builds stay recognisable. .icns files (macOS only) are left.
param(
    [Parameter(Mandatory)] [string] $AppDir,
    [Parameter(Mandatory)] [string] $Mono,
    [Parameter(Mandatory)] [string] $Color,
    [string] $IconDir = 'assets\app-icon'
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

function New-IconBitmap([int] $w, [int] $h, [string] $mono, [System.Drawing.Color] $fill) {
    $bmp = New-Object System.Drawing.Bitmap($w, $h, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'
    $g.TextRenderingHint = 'AntiAliasGridFit'
    $g.Clear([System.Drawing.Color]::Transparent)
    $s = [Math]::Min($w, $h)
    $x0 = ($w - $s) / 2.0; $y0 = ($h - $s) / 2.0
    $pad = $s * 0.06; $side = $s - 2 * $pad; $r = $side * 0.2
    $path = New-Object System.Drawing.Drawing2D.GraphicsPath
    $d = 2 * $r; $l = $x0 + $pad; $t = $y0 + $pad
    $path.AddArc($l, $t, $d, $d, 180, 90)
    $path.AddArc($l + $side - $d, $t, $d, $d, 270, 90)
    $path.AddArc($l + $side - $d, $t + $side - $d, $d, $d, 0, 90)
    $path.AddArc($l, $t + $side - $d, $d, $d, 90, 90)
    $path.CloseFigure()
    $brush = New-Object System.Drawing.SolidBrush($fill)
    $g.FillPath($brush, $path)
    $white = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::White)
    $fmt = New-Object System.Drawing.StringFormat
    $fmt.Alignment = 'Center'; $fmt.LineAlignment = 'Center'
    # Small sizes carry one letter: two don't survive 16 px.
    $text = if ($s -lt 40) { $mono.Substring(0, 1) } else { $mono }
    $em = if ($s -lt 40) { $side * 0.62 } else { $side * 0.44 }
    $font = New-Object System.Drawing.Font('Segoe UI', [single] $em, [System.Drawing.FontStyle]::Bold, [System.Drawing.GraphicsUnit]::Pixel)
    $rect = New-Object System.Drawing.RectangleF([single] $l, [single] ($t + $side * 0.02), [single] $side, [single] $side)
    $g.DrawString($text, $font, $white, $rect, $fmt)
    if ($s -ge 96) {
        $tag = New-Object System.Drawing.Font('Segoe UI', [single] ($side * 0.11), [System.Drawing.FontStyle]::Bold, [System.Drawing.GraphicsUnit]::Pixel)
        $soft = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(200, 255, 255, 255))
        $g.DrawString('XD', $tag, $soft, [single] ($l + $side * 0.09), [single] ($t + $side * 0.07))
        $tag.Dispose(); $soft.Dispose()
    }
    $font.Dispose(); $white.Dispose(); $brush.Dispose(); $path.Dispose(); $g.Dispose()
    return $bmp
}

function Get-PngBytes($bmp) {
    $ms = New-Object System.IO.MemoryStream
    $bmp.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png)
    return , $ms.ToArray()
}

function Write-Ico([string] $path, [string] $mono, [System.Drawing.Color] $fill) {
    $sizes = 16, 24, 32, 48, 64, 256
    $images = foreach ($n in $sizes) { $b = New-IconBitmap $n $n $mono $fill; $p = Get-PngBytes $b; $b.Dispose(); , $p }
    $ms = New-Object System.IO.MemoryStream
    $bw = New-Object System.IO.BinaryWriter($ms)
    $bw.Write([uint16] 0); $bw.Write([uint16] 1); $bw.Write([uint16] $sizes.Count)
    $offset = 6 + 16 * $sizes.Count
    for ($i = 0; $i -lt $sizes.Count; $i++) {
        $n = $sizes[$i]; $dim = if ($n -ge 256) { 0 } else { $n }
        $bw.Write([byte] $dim); $bw.Write([byte] $dim); $bw.Write([byte] 0); $bw.Write([byte] 0)
        $bw.Write([uint16] 1); $bw.Write([uint16] 32)
        $bw.Write([uint32] $images[$i].Length); $bw.Write([uint32] $offset)
        $offset += $images[$i].Length
    }
    foreach ($p in $images) { $bw.Write($p) }
    $bw.Flush()
    [System.IO.File]::WriteAllBytes($path, $ms.ToArray())
}

$base = [System.Drawing.ColorTranslator]::FromHtml($Color)
$dark = [System.Drawing.Color]::FromArgb(255, [int] ($base.R * 0.38), [int] ($base.G * 0.38), [int] ($base.B * 0.38))
$root = Join-Path $AppDir $IconDir
if (-not (Test-Path $root)) { throw "no icon folder: $root" }
$count = 0
foreach ($f in Get-ChildItem $root -Recurse -File) {
    $fill = if ($f.Name -match 'nightly') { $dark } else { $base }
    switch ($f.Extension.ToLower()) {
        '.png' {
            $img = [System.Drawing.Image]::FromFile($f.FullName); $w = $img.Width; $h = $img.Height; $img.Dispose()
            $b = New-IconBitmap $w $h $Mono $fill
            [System.IO.File]::WriteAllBytes($f.FullName, (Get-PngBytes $b)); $b.Dispose(); $count++
        }
        '.ico' { Write-Ico $f.FullName $Mono $fill; $count++ }
        '.svg' {
            $hex = '#{0:x2}{1:x2}{2:x2}' -f $fill.R, $fill.G, $fill.B
            $svg = "<svg xmlns=`"http://www.w3.org/2000/svg`" viewBox=`"0 0 128 128`"><rect x=`"8`" y=`"8`" width=`"112`" height=`"112`" rx=`"22`" fill=`"$hex`"/><text x=`"64`" y=`"82`" text-anchor=`"middle`" font-family=`"Segoe UI, Arial, sans-serif`" font-weight=`"700`" font-size=`"50`" fill=`"#fff`">$Mono</text></svg>"
            [System.IO.File]::WriteAllText($f.FullName, $svg, (New-Object System.Text.UTF8Encoding($false))); $count++
        }
    }
}
"$count icon files rewritten in $root"
