# Cuts a part of a game screenshot and blurs the given boxes (player names) for documentation.
#   powershell -NoProfile -File tools\blur_names.ps1 -In raw.png -Out media\shot.png -Crop "x,y,w,h" -Blur "x,y,w,h;x,y,w,h"
# Crop is in screenshot pixels; the blur boxes are in pixels of the cropped image. Omit -Crop for the whole picture.
param(
	[Parameter(Mandatory = $true)][string]$In,
	[Parameter(Mandatory = $true)][string]$Out,
	[string]$Crop = "",
	[string]$Blur = ""
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

# Resolve against PowerShell's $PWD (not .NET's process working directory).
$inPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($In)
$outPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Out)
if (-not (Test-Path -LiteralPath $inPath)) { throw "Input image not found: $inPath" }

$outDir = Split-Path -Parent $outPath
if ($outDir -and -not (Test-Path -LiteralPath $outDir)) {
	New-Item -ItemType Directory -Force -Path $outDir | Out-Null
}

$attr = New-Object System.Drawing.Imaging.ImageAttributes
$attr.SetWrapMode([System.Drawing.Drawing2D.WrapMode]::TileFlipXY) # no see-through edges

function Get-Box([string]$s, [int]$maxW, [int]$maxH, [string]$label) {
	$n = $s.Split(",") | ForEach-Object { [int]$_.Trim() }
	if ($n.Count -ne 4) { throw "Invalid $label box '$s': expected 'x,y,w,h'" }
	$x = [Math]::Max(0, [Math]::Min($n[0], $maxW - 1))
	$y = [Math]::Max(0, [Math]::Min($n[1], $maxH - 1))
	$w = [Math]::Min($n[2], $maxW - $x)
	$h = [Math]::Min($n[3], $maxH - $y)
	if ($w -le 0 -or $h -le 0) { throw "Out-of-bounds $label box '$s' for ${maxW}x${maxH} image" }
	return [System.Drawing.Rectangle]::new($x, $y, $w, $h)
}

$src = [System.Drawing.Bitmap]::new($inPath)
try {
	$box = if ($Crop) { Get-Box $Crop $src.Width $src.Height 'Crop' } else { [System.Drawing.Rectangle]::new(0, 0, $src.Width, $src.Height) }
	$img = $src.Clone($box, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
} finally {
	$src.Dispose()
}

try {
	$g = [System.Drawing.Graphics]::FromImage($img)
	try {
		$g.CompositingMode = [System.Drawing.Drawing2D.CompositingMode]::SourceCopy
		$g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
		foreach ($part in ($Blur.Split(";") | Where-Object { $_.Trim() })) {
			$rect = Get-Box $part $img.Width $img.Height 'Blur'
			# three passes of shrink-and-grow: letters become a smooth smear, the colours stay
			foreach ($pass in 1..3) {
				$piece = $img.Clone($rect, $img.PixelFormat)
				$sw = [Math]::Max(2, [int]($rect.Width / 22))
				$sh = [Math]::Max(2, [int]($rect.Height / 22))
				$small = New-Object System.Drawing.Bitmap $sw, $sh
				try {
					$gs = [System.Drawing.Graphics]::FromImage($small)
					try {
						$gs.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBilinear
						$gs.DrawImage($piece, [System.Drawing.Rectangle]::new(0, 0, $sw, $sh), 0, 0, $rect.Width, $rect.Height, [System.Drawing.GraphicsUnit]::Pixel, $attr)
					} finally {
						$gs.Dispose()
					}
					$g.DrawImage($small, $rect, 0, 0, $sw, $sh, [System.Drawing.GraphicsUnit]::Pixel, $attr)
				} finally {
					$small.Dispose()
					$piece.Dispose()
				}
			}
		}
	} finally {
		$g.Dispose()
	}
	$img.Save($outPath, [System.Drawing.Imaging.ImageFormat]::Png)
} finally {
	$img.Dispose()
	$attr.Dispose()
}
Write-Output "written $outPath"
