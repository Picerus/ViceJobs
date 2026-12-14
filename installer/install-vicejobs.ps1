# ViceJobs installer (Lua mod for ViceMenu / ViceHook 0.9.0+). Run "Install ViceJobs.bat" (double-click) or:
#   powershell -ExecutionPolicy Bypass -File install-vicejobs.ps1 [mods_folder ...] [-Zip vicejobs-X.Y.Z.zip]
#                                                                 [-Plugin ViceJobsBank.asi]
#
# Copies the mod into scripts\vicejobs\ and the ViceJobsBank.asi payout plugin (next to ViceMenu.asi) in every mods
# folder that holds ViceMenu.asi:
#   VODKA   the mods folder next to vodka.exe (searched on the drives), %LARP_MODS_DIR%
#   larp    %LOCALAPPDATA%\larp\mods, the mods folder next to larp.exe
#   VIctory %LOCALAPPDATA%\victory\mods;  darner  %DARNER_HOME%\mods, %LOCALAPPDATA%\darner\mods
# You can also give the mods folder (or drag it onto the .bat file). Files the mod writes (save.txt, roads.txt,
# blip.txt, bank_*.txt) stay: only the mod's own files are overwritten. Nothing outside scripts\vicejobs\ and
# ViceJobsBank.asi is touched.
[CmdletBinding()]
param(
    [Parameter(Position = 0, ValueFromRemainingArguments = $true)][string[]]$ModsFolder = @(),
    [string]$Zip = '',
    [string]$Plugin = '',
    [string[]]$SearchRoot = @(),
    [int]$Depth = 5,
    [switch]$NoSearch,
    [string]$LocalAppData = $env:LOCALAPPDATA
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem

function Say([string]$t) { Write-Host $t }

# ---- mod package ------------------------------------------------------------------------------------------------
if (-not $Zip) {
    $found = Get-ChildItem -LiteralPath $PSScriptRoot -Filter 'vicejobs-*.zip' -File |
        Sort-Object { [version]($_.BaseName -replace '^vicejobs-', '') } -Descending | Select-Object -First 1
    if (-not $found) { Say "No vicejobs-X.Y.Z.zip next to the installer ($PSScriptRoot)."; exit 1 }
    $Zip = $found.FullName
}
$Zip = (Resolve-Path -LiteralPath $Zip).Path
$archive = [IO.Compression.ZipFile]::OpenRead($Zip)
try {
    $entries = @($archive.Entries | Where-Object { $_.FullName -and -not $_.FullName.EndsWith('/') } | ForEach-Object { $_.FullName })
} finally { $archive.Dispose() }
$bad = @($entries | Where-Object { $_ -notmatch '^scripts/vicejobs/[^:\\]+$' -or $_ -match '(^|/)\.\.(/|$)' })
if ($entries.Count -eq 0 -or $bad.Count -gt 0 -or ($entries -notcontains 'scripts/vicejobs/main.lua')) {
    Say "$Zip is not a ViceJobs package (every file in scripts/vicejobs/, with main.lua)."
    exit 1
}
Say "Package: $Zip ($($entries.Count) files)"

# ---- payout plugin (BuckMe / cash) ---------------------------------------------------------------------------
if (-not $Plugin) { $Plugin = Join-Path $PSScriptRoot 'ViceJobsBank.asi' }
if (Test-Path -LiteralPath $Plugin -PathType Leaf) {
    $Plugin = (Resolve-Path -LiteralPath $Plugin).Path
    $head = New-Object byte[] 2
    $fs = [IO.File]::OpenRead($Plugin)
    try { $null = $fs.Read($head, 0, 2) } finally { $fs.Dispose() }
    if ($head[0] -ne 0x4D -or $head[1] -ne 0x5A) { Say "$Plugin is not an .asi plugin (a DLL file)."; exit 1 }
    Say "Payout plugin: $Plugin"
} else {
    Say "No ViceJobsBank.asi next to the installer: the mod works, but earnings will not reach BuckMe or cash."
    $Plugin = ''
}

# ---- mods folders -----------------------------------------------------------------------------------------------
$targets = [ordered]@{}
function Add-Target([string]$why, [string]$path) {
    if (-not $path) { return }
    try { $full = [IO.Path]::GetFullPath($path).TrimEnd('\', '/') } catch { return }
    if (-not (Test-Path -LiteralPath $full -PathType Container)) { return }
    if (-not $targets.Contains($full)) { $targets[$full] = $why }
}

foreach ($m in $ModsFolder) {
    if (-not $m) { continue }
    if (-not (Test-Path -LiteralPath $m -PathType Container)) { Say "No such folder: $m"; continue }
    $full = (Resolve-Path -LiteralPath $m).Path
    # A game folder (with vodka.exe) given instead of the mods folder: take the mods folder in it.
    if (-not (Test-Path -LiteralPath (Join-Path $full 'ViceMenu.asi')) -and (Test-Path -LiteralPath (Join-Path $full 'mods') -PathType Container)) {
        $full = Join-Path $full 'mods'
    }
    Add-Target 'podany recznie' $full
}
if ($env:LARP_MODS_DIR) { Add-Target 'LARP_MODS_DIR' $env:LARP_MODS_DIR }
if ($LocalAppData) {
    foreach ($layer in 'larp', 'victory', 'darner') { Add-Target $layer (Join-Path (Join-Path $LocalAppData $layer) 'mods') }
}
if ($env:DARNER_HOME) { Add-Target 'darner (DARNER_HOME)' (Join-Path $env:DARNER_HOME 'mods') }

if (-not $NoSearch -and $ModsFolder.Count -eq 0) {
    if ($SearchRoot.Count -eq 0) {
        $SearchRoot = @([IO.DriveInfo]::GetDrives() | Where-Object { $_.DriveType -eq 'Fixed' -and $_.IsReady } | ForEach-Object { $_.RootDirectory.FullName })
        if ($env:USERPROFILE) { $SearchRoot += $env:USERPROFILE }
    }
    $skip = @('Windows', '$Recycle.Bin', 'System Volume Information', 'ProgramData', 'Recovery', 'PerfLogs', 'node_modules',
        '.git', 'AppData', 'WinSxS', 'Microsoft', 'Temp', 'Windows Kits', 'Microsoft Visual Studio')
    Say "Looking for vodka.exe and larp.exe (up to $Depth folders deep, this can take a minute)..."
    $queue = New-Object System.Collections.Generic.Queue[object]
    foreach ($r in $SearchRoot) { if (Test-Path -LiteralPath $r -PathType Container) { $queue.Enqueue(@($r, 0)) } }
    $seen = @{}
    while ($queue.Count -gt 0) {
        $item = $queue.Dequeue()
        $dir, $level = $item[0], $item[1]
        if ($seen.ContainsKey($dir)) { continue }
        $seen[$dir] = $true
        foreach ($exe in 'vodka.exe', 'larp.exe') {
            if ([IO.File]::Exists((Join-Path $dir $exe))) {
                $layer = if ($exe -eq 'vodka.exe') { 'VODKA' } else { 'larp' }
                $mods = Join-Path $dir 'mods'
                if (-not (Test-Path -LiteralPath $mods -PathType Container) -and (Split-Path $dir -Leaf) -eq 'bin') {
                    $mods = Join-Path (Split-Path $dir) 'mods'
                }
                if (Test-Path -LiteralPath $mods -PathType Container) { Add-Target "$layer ($dir)" $mods }
                else { Say "  $exe in $dir, but no mods folder: skipped (start the game with mods once, or give the folder)" }
            }
        }
        if ($level -ge $Depth) { continue }
        try { $subs = [IO.Directory]::EnumerateDirectories($dir) } catch { continue }
        try {
            foreach ($s in $subs) {
                $name = Split-Path $s -Leaf
                if ($skip -contains $name -or $name.StartsWith('.')) { continue }
                try { if (([IO.File]::GetAttributes($s) -band [IO.FileAttributes]::ReparsePoint) -ne 0) { continue } } catch { continue }
                $queue.Enqueue(@($s, $level + 1))
            }
        } catch { continue }
    }
}

# ---- install -------------------------------------------------------------------------------------------------
$ok = 0
$noMenu = @()
foreach ($t in $targets.Keys) {
    if (-not (Test-Path -LiteralPath (Join-Path $t 'ViceMenu.asi'))) { $noMenu += "$t ($($targets[$t]))"; continue }
    $archive = [IO.Compression.ZipFile]::OpenRead($Zip)
    try {
        foreach ($e in $archive.Entries) {
            if (-not $e.FullName -or $e.FullName.EndsWith('/')) { continue }
            $dest = Join-Path $t ($e.FullName -replace '/', [IO.Path]::DirectorySeparatorChar)
            New-Item -ItemType Directory -Force -Path (Split-Path $dest) | Out-Null
            [IO.Compression.ZipFileExtensions]::ExtractToFile($e, $dest, $true)
        }
    } finally { $archive.Dispose() }
    Say "Installed: $(Join-Path $t 'scripts' | Join-Path -ChildPath 'vicejobs')   [$($targets[$t])]"
    if ($Plugin) {
        try {
            Copy-Item -LiteralPath $Plugin -Destination (Join-Path $t 'ViceJobsBank.asi') -Force
            Say "Installed: $(Join-Path $t 'ViceJobsBank.asi') (payouts to BuckMe / cash)"
        } catch {
            Say "Could not copy ViceJobsBank.asi to $t ($($_.Exception.Message)). Is the game still running? Close it, or copy the file there yourself."
        }
    }
    $ok++
}

if ($noMenu.Count -gt 0) {
    Say ''
    Say 'mods folders without ViceMenu.asi (install ViceHook 0.9.0+ first: https://github.com/0x000NULL/vicehook/releases):'
    $noMenu | ForEach-Object { Say "  $_" }
}
Say ''
if ($ok -eq 0) {
    Say 'ViceJobs was not installed: no mods folder with ViceMenu.asi found.'
    Say '1. Install ViceHook 0.9.0 or newer (its install.bat copies ViceHook.dll and ViceMenu.asi into the mods folder).'
    Say '2. Run this installer again, or drag the mods folder (next to vodka.exe) onto "Install ViceJobs.bat".'
    exit 1
}
Say "Done ($ok). In game: F4 (ViceMenu) > Lua mods > ViceJobs."
Say 'If the game is running: close it and start it again, so the ViceJobsBank.asi plugin loads.'
Say 'Play: get into an ambulance or a taxi as the driver and honk (N). The game shows the GPS route.'
Say 'Check payouts: ViceMenu > Lua mods > ViceJobs > Diagnostics > Bank plugin status / Test transfer $1.'
exit 0
