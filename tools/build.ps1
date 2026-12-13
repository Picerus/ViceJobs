# Builds ViceJobs' release files into dist\ (Windows PowerShell 5.1 or PowerShell 7, Windows or Linux):
#   dist\vicejobs-<version>.zip            the Lua mod: every file under scripts/vicejobs/, the layout ViceMenu reads
#                                          (beside ViceMenu.asi) and ViceHook's installer takes (install.bat -Mod <zip>)
#   dist\ViceJobs-<version>-instalator.zip the one-click installer (Zainstaluj ViceJobs.bat) with the mod zip inside
# Runs the offline tests first (tools/test.lua, then tools/fuzz.lua with -Fuzz seeds) with a Lua 5.4.
#   pwsh tools/build.ps1 [-Lua lua5.4] [-SkipTests] [-Fuzz 10]
[CmdletBinding()]
param([string]$Lua = 'lua', [switch]$SkipTests, [int]$Fuzz = 10)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$mod = Join-Path $root 'mod'

$manifest = @{}
foreach ($line in Get-Content -LiteralPath (Join-Path $mod 'manifest.ini')) {
    if ($line -match '^\s*([\w]+)\s*=\s*(.*?)\s*$') { $manifest[$Matches[1]] = $Matches[2] }
}
$id, $version = $manifest['id'], $manifest['version']
if ($id -notmatch '^[A-Za-z0-9_-]+$') { throw "manifest.ini: id must be letters, digits, - and _ (it is '$id')" }
if ($version -notmatch '^\d+\.\d+\.\d+$') { throw "manifest.ini: version must be like 1.0.0 (it is '$version')" }
$luaText = Get-Content -LiteralPath (Join-Path $mod 'main.lua') -Raw
if ($luaText -notmatch "local VERSION = `"$([regex]::Escape($version))`"") { throw "main.lua's VERSION is not $version (manifest.ini)" }

if (-not $SkipTests) {
    if (Test-Path -LiteralPath $Lua -PathType Leaf) { $Lua = (Resolve-Path -LiteralPath $Lua).Path }
    if (-not (Get-Command $Lua -ErrorAction SilentlyContinue)) { throw "No Lua 5.4 '$Lua' found: give -Lua <path> or -SkipTests" }
    Push-Location $root
    try {
        & $Lua tools/test.lua
        if ($LASTEXITCODE) { throw 'the tests failed: no zip made' }
        if ($Fuzz -gt 0) {
            & $Lua tools/fuzz.lua $Fuzz
            if ($LASTEXITCODE) { throw 'the fuzz run failed: no zip made' }
        }
    } finally { Pop-Location }
}

Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
$dist = Join-Path $root 'dist'
New-Item -ItemType Directory -Force -Path $dist | Out-Null

function Add-File($zip, [string]$file, [string]$name) {
    [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $file, $name, 'Optimal') | Out-Null
}

# 1. The mod zip: scripts/<id>/ and nothing else.
$modZip = Join-Path $dist "$id-$version.zip"
if (Test-Path -LiteralPath $modZip) { Remove-Item -LiteralPath $modZip }
$zip = [IO.Compression.ZipFile]::Open($modZip, 'Create')
try {
    $base = (Resolve-Path -LiteralPath $mod).Path
    foreach ($f in Get-ChildItem -LiteralPath $mod -Recurse -File | Sort-Object FullName) {
        if ($f.Extension -eq '.tmp') { continue }
        $rel = $f.FullName.Substring($base.Length).TrimStart('\', '/').Replace('\', '/')
        Add-File $zip $f.FullName "scripts/$id/$rel"
    }
    foreach ($doc in 'README.md', 'CHANGELOG.md', 'LICENSE', 'NOTICE.md') {
        $f = Join-Path $root $doc
        if (Test-Path -LiteralPath $f) { Add-File $zip $f "scripts/$id/$doc" }
    }
} finally { $zip.Dispose() }

# 2. The installer zip: one folder with the .bat, the script, the mod zip and the docs.
$top = "ViceJobs-$version"
$instZip = Join-Path $dist "ViceJobs-$version-instalator.zip"
if (Test-Path -LiteralPath $instZip) { Remove-Item -LiteralPath $instZip }
$zip = [IO.Compression.ZipFile]::Open($instZip, 'Create')
try {
    Add-File $zip (Join-Path $root 'installer/Zainstaluj ViceJobs.bat') "$top/Zainstaluj ViceJobs.bat"
    Add-File $zip (Join-Path $root 'installer/install-vicejobs.ps1') "$top/install-vicejobs.ps1"
    Add-File $zip $modZip "$top/$id-$version.zip"
    foreach ($doc in 'README.md', 'LICENSE', 'NOTICE.md') { Add-File $zip (Join-Path $root $doc) "$top/$doc" }
} finally { $zip.Dispose() }

foreach ($z in $modZip, $instZip) {
    Write-Host "Made $z"
    $check = [IO.Compression.ZipFile]::OpenRead($z)
    try { $check.Entries | ForEach-Object { Write-Host ("  {0,8}  {1}" -f $_.Length, $_.FullName) } } finally { $check.Dispose() }
}
