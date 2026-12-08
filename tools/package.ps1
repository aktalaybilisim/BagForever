# Builds CurseForge / GitHub upload zips with the addon folder at the zip root (the layout WoW wants in
# Interface\AddOns). Automatically packages both classic/forever (<Addon>\) and retail (retail\<Addon>\) when present.
# Run from anywhere: powershell -NoProfile -File tools\package.ps1
param(
	[string]$Addon = "",
	[ValidateSet("all", "classic", "retail")]
	[string]$Flavor = "all",
	[switch]$SkipVersionCheck
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot

if (-not $Addon) {
	$found = Get-ChildItem $root -Directory | Where-Object { Test-Path (Join-Path $_.FullName ($_.Name + '.toc')) }
	if (@($found).Count -ne 1) { throw ('Pass -Addon <folder>: found ' + @($found).Count + ' addon folders') }
	$Addon = @($found)[0].Name
}
$Addon = $Addon.TrimEnd('\', '/')

$out = Join-Path $root '.release'
New-Item -ItemType Directory -Force $out | Out-Null
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem

$excludeName = '^(Thumbs\.db|\.DS_Store|desktop\.ini|\.git.*)$'
$excludeExt = '\.(bak|tmp|swp|orig)$'

function Build-Zip([string]$sourceDir, [string]$suffix) {
	$sourceDir = $sourceDir.TrimEnd('\', '/')
	$tocPath = Join-Path $sourceDir "$Addon.toc"
	if (-not (Test-Path $tocPath)) { throw "Missing TOC: $tocPath" }

	$toc = Get-Content -Encoding UTF8 $tocPath
	$version = ($toc | Where-Object { $_ -match '^## Version:\s*(\S+)' } | ForEach-Object { $Matches[1] }) | Select-Object -First 1
	if (-not $version) { throw "No ## Version in $tocPath" }

	if (-not $SkipVersionCheck) {
		$dataPath = Join-Path $sourceDir 'Data.lua'
		if (Test-Path $dataPath) {
			$dataVer = (Get-Content -Encoding UTF8 $dataPath |
				Where-Object { $_ -match 'ns\.VERSION\s*=\s*"([^"]+)"' } |
				ForEach-Object { $Matches[1] }) | Select-Object -First 1
			if ($dataVer -and $dataVer -ne $version) {
				throw "Version mismatch in ${sourceDir}: TOC=$version vs Data.lua=$dataVer"
			}
		}
	}

	$zip = Join-Path $out "$Addon-$version$suffix.zip"
	if (Test-Path $zip) { Remove-Item $zip }

	$archive = [System.IO.Compression.ZipFile]::Open($zip, 'Create')
	try {
		Get-ChildItem $sourceDir -Recurse -File | Where-Object {
			$_.Name -notmatch $excludeName -and $_.Name -notmatch $excludeExt
		} | ForEach-Object {
			# forward slashes inside the zip: some unzip tools mishandle backslashes
			$entry = "$Addon/" + $_.FullName.Substring($sourceDir.Length + 1).Replace('\', '/')
			[System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive, $_.FullName, $entry, 'Optimal') | Out-Null
		}
	} finally {
		$archive.Dispose()
	}
	Write-Output "$zip ($([math]::Round((Get-Item $zip).Length / 1KB)) KB)"
}

$classicDir = Join-Path $root $Addon
$retailDir = Join-Path (Join-Path $root 'retail') $Addon
$built = 0

if (($Flavor -eq 'all' -or $Flavor -eq 'classic') -and (Test-Path (Join-Path $classicDir "$Addon.toc"))) {
	Build-Zip $classicDir ''
	$built++
}
if (($Flavor -eq 'all' -or $Flavor -eq 'retail') -and (Test-Path (Join-Path $retailDir "$Addon.toc"))) {
	Build-Zip $retailDir '-retail'
	$built++
}
if ($built -eq 0) { throw "No matching addon TOC found for -Addon $Addon -Flavor $Flavor" }
