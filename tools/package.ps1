# Builds the zip to upload to CurseForge: dist\FFALootWheel-<version>.zip, with the
# FFALootWheel folder at its top level, which is what the game and CurseForge expect.
#
#   powershell -File tools\package.ps1
#
# The version comes from the "## Version:" line of the .toc.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$addon = Join-Path $root 'FFALootWheel'
$toc = Get-Content (Join-Path $addon 'FFALootWheel.toc')

$version = ($toc | Where-Object { $_ -match '^## Version:\s*(.+)$' } | ForEach-Object { $Matches[1].Trim() } | Select-Object -First 1)
if (-not $version) { throw 'No "## Version:" line in FFALootWheel.toc' }

# Every Lua file the .toc lists must exist, or the game reports a missing file.
$missing = $toc | Where-Object { $_ -match '\.lua\s*$' -and $_ -notmatch '^\s*#' } |
    Where-Object { -not (Test-Path (Join-Path $addon $_.Trim())) }
if ($missing) { throw "Listed in the .toc but missing: $($missing -join ', ')" }

$dist = Join-Path $root 'dist'
New-Item -ItemType Directory -Force $dist | Out-Null
$zip = Join-Path $dist "FFALootWheel-$version.zip"
if (Test-Path $zip) { Remove-Item $zip }

Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
# Entries are added one by one so their paths use forward slashes. Windows PowerShell's
# own "zip this folder" writes backslashes, which other systems read as part of the name.
$out = [IO.Compression.ZipFile]::Open($zip, [IO.Compression.ZipArchiveMode]::Create)
try {
    Get-ChildItem $addon -Recurse -File | Sort-Object FullName | ForEach-Object {
        $name = 'FFALootWheel/' + $_.FullName.Substring($addon.Length + 1).Replace('\', '/')
        [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($out, $_.FullName, $name, [IO.Compression.CompressionLevel]::Optimal) | Out-Null
    }
} finally {
    $out.Dispose()
}

$archive = [IO.Compression.ZipFile]::OpenRead($zip)
try {
    $entries = $archive.Entries | Where-Object { $_.Name }
    "Built $zip"
    "  version $version, $($entries.Count) files, $([math]::Round((Get-Item $zip).Length / 1KB)) KB"
    $entries | ForEach-Object { "  $($_.FullName)" }
} finally {
    $archive.Dispose()
}
