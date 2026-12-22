param(
    [Parameter(Mandatory = $true)]
    [string]$SourcePath,
    [string]$OutputDirectory = (Join-Path $PSScriptRoot '..\assets\branding')
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
if (-not ('HourLinkIconLoader' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class HourLinkIconLoader {
    [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    public static extern IntPtr LoadImage(IntPtr instance, string name, uint type, int width, int height, uint flags);
    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool DestroyIcon(IntPtr icon);
}
'@
}

$sourceFile = (Resolve-Path -LiteralPath $SourcePath).Path
[void][System.IO.Directory]::CreateDirectory($OutputDirectory)
$outputPath = (Resolve-Path -LiteralPath $OutputDirectory).Path
$pngPath = Join-Path $outputPath 'hourlink-512.png'
$iconPath = Join-Path $outputPath 'hourlink.ico'
$masterPath = Join-Path $outputPath 'hourlink-master.png'

foreach ($destination in @($pngPath, $iconPath, $masterPath)) {
    if (Test-Path -LiteralPath $destination) {
        throw "Refusing to overwrite existing artwork: $destination"
    }
}

function Resize-Logo([System.Drawing.Image]$Original, [int]$Size) {
    $bitmap = [System.Drawing.Bitmap]::new(
        $Size, $Size, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
    $attributes = [System.Drawing.Imaging.ImageAttributes]::new()
    try {
        $graphics.CompositingMode = [System.Drawing.Drawing2D.CompositingMode]::SourceCopy
        $graphics.CompositingQuality = [System.Drawing.Drawing2D.CompositingQuality]::HighQuality
        $graphics.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $graphics.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
        $attributes.SetWrapMode([System.Drawing.Drawing2D.WrapMode]::TileFlipXY)
        $graphics.DrawImage($Original, [System.Drawing.Rectangle]::new(0, 0, $Size, $Size),
            0, 0, $Original.Width, $Original.Height,
            [System.Drawing.GraphicsUnit]::Pixel, $attributes)
    }
    catch {
        $bitmap.Dispose()
        throw
    }
    finally {
        $attributes.Dispose()
        $graphics.Dispose()
    }
    return $bitmap
}

$original = [System.Drawing.Image]::FromFile($sourceFile)
try {
    if ($original.Width -ne $original.Height -or $original.Width -lt 512) {
        throw 'The source artwork must be square and at least 512 pixels wide.'
    }
    $original.Save($masterPath, [System.Drawing.Imaging.ImageFormat]::Png)
    $master512 = Resize-Logo $original 512
    try {
        $master512.Save($pngPath, [System.Drawing.Imaging.ImageFormat]::Png)
    }
    finally { $master512.Dispose() }

    # ICO directory dimensions use one byte: zero represents 256 pixels.
    # Keep a separate 512 px PNG and use standard, interoperable ICO sizes.
    $sizes = @(16, 24, 32, 48, 64, 128, 256)
    $frames = @()
    foreach ($size in $sizes) {
        $bitmap = Resize-Logo $original $size
        $stream = [System.IO.MemoryStream]::new()
        try {
            if ($size -eq 256) {
                $bitmap.Save($stream, [System.Drawing.Imaging.ImageFormat]::Png)
                $frame = $stream.ToArray()
            }
            else {
                # Small sizes use a 32-bit DIB plus an opaque AND mask.
                $bitmap.Save($stream, [System.Drawing.Imaging.ImageFormat]::Bmp)
                $bmp = $stream.ToArray()
                if ([BitConverter]::ToInt32($bmp, 14) -ne 40 -or
                    [BitConverter]::ToInt16($bmp, 28) -ne 32) {
                    throw 'Unexpected bitmap encoding.'
                }
                $maskLength = [int]([Math]::Ceiling($size / 32.0) * 4 * $size)
                $frame = [byte[]]::new($bmp.Length - 14 + $maskLength)
                [Array]::Copy($bmp, 14, $frame, 0, $bmp.Length - 14)
                [Array]::Copy([BitConverter]::GetBytes([int]($size * 2)), 0, $frame, 8, 4)
                [Array]::Copy([BitConverter]::GetBytes([int]0), 0, $frame, 20, 4)
            }
            $frames += ,$frame
        }
        finally {
            $stream.Dispose()
            $bitmap.Dispose()
        }
    }

    $file = [System.IO.File]::Open($iconPath, [System.IO.FileMode]::CreateNew)
    $writer = [System.IO.BinaryWriter]::new($file)
    try {
        $writer.Write([uint16]0)
        $writer.Write([uint16]1)
        $writer.Write([uint16]$sizes.Count)
        $offset = 6 + 16 * $sizes.Count
        for ($index = 0; $index -lt $sizes.Count; $index++) {
            $dimension = if ($sizes[$index] -eq 256) { 0 } else { $sizes[$index] }
            $writer.Write([byte]$dimension)
            $writer.Write([byte]$dimension)
            $writer.Write([byte]0)
            $writer.Write([byte]0)
            $writer.Write([uint16]1)
            $writer.Write([uint16]32)
            $writer.Write([uint32]$frames[$index].Length)
            $writer.Write([uint32]$offset)
            $offset += $frames[$index].Length
        }
        foreach ($frame in $frames) { $writer.Write([byte[]]$frame) }
    }
    finally { $writer.Dispose() }
}
finally { $original.Dispose() }

foreach ($size in $sizes) {
    # The Windows loader correctly handles the PNG-compressed 256 px frame.
    $handle = [HourLinkIconLoader]::LoadImage([IntPtr]::Zero, $iconPath, 1, $size, $size, 16)
    if ($handle -eq [IntPtr]::Zero) { throw "Windows could not load the $size px icon." }
    $icon = $null
    try {
        $icon = [System.Drawing.Icon]::FromHandle($handle)
        if ($icon.Width -ne $size -or $icon.Height -ne $size) {
            throw "ICO verification failed at size $size."
        }
    }
    finally {
        if ($icon) { $icon.Dispose() }
        [void][HourLinkIconLoader]::DestroyIcon($handle)
    }
}
Write-Output "Saved: $pngPath (512 x 512)"
Write-Output "Saved: $iconPath (16, 24, 32, 48, 64, 128, 256 px)"
Write-Output "Saved: $masterPath"
