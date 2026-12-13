# Instalator ViceJobs (mod Lua dla ViceMenu / ViceHook 0.9.0+). Uruchom "Zainstaluj ViceJobs.bat" (dwuklik) albo:
#   powershell -ExecutionPolicy Bypass -File install-vicejobs.ps1 [folder_mods ...] [-Zip vicejobs-X.Y.Z.zip]
#                                                                 [-Plugin ViceJobsBank.asi]
#
# Kopiuje mod do scripts\vicejobs\ i wtyczke wyplat ViceJobsBank.asi (obok ViceMenu.asi) w kazdym folderze mods,
# w ktorym lezy ViceMenu.asi:
#   VODKA   folder mods obok vodka.exe (szukany na dyskach), %LARP_MODS_DIR%
#   larp    %LOCALAPPDATA%\larp\mods, folder mods obok larp.exe
#   VIctory %LOCALAPPDATA%\victory\mods;  darner  %DARNER_HOME%\mods, %LOCALAPPDATA%\darner\mods
# Folder mods mozna tez podac recznie (albo przeciagnac go na plik .bat). Pliki zapisane przez mod (save.txt,
# roads.txt, blip.txt, bank_*.txt) zostaja: nadpisywane sa tylko pliki moda. Nic poza scripts\vicejobs\ i
# ViceJobsBank.asi nie jest ruszane.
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

# ---- paczka moda ------------------------------------------------------------------------------------------------
if (-not $Zip) {
    $found = Get-ChildItem -LiteralPath $PSScriptRoot -Filter 'vicejobs-*.zip' -File |
        Sort-Object { [version]($_.BaseName -replace '^vicejobs-', '') } -Descending | Select-Object -First 1
    if (-not $found) { Say "Nie ma pliku vicejobs-X.Y.Z.zip obok instalatora ($PSScriptRoot)."; exit 1 }
    $Zip = $found.FullName
}
$Zip = (Resolve-Path -LiteralPath $Zip).Path
$archive = [IO.Compression.ZipFile]::OpenRead($Zip)
try {
    $entries = @($archive.Entries | Where-Object { $_.FullName -and -not $_.FullName.EndsWith('/') } | ForEach-Object { $_.FullName })
} finally { $archive.Dispose() }
$bad = @($entries | Where-Object { $_ -notmatch '^scripts/vicejobs/[^:\\]+$' -or $_ -match '(^|/)\.\.(/|$)' })
if ($entries.Count -eq 0 -or $bad.Count -gt 0 -or ($entries -notcontains 'scripts/vicejobs/main.lua')) {
    Say "$Zip nie jest paczka ViceJobs (kazdy plik w scripts/vicejobs/, z main.lua)."
    exit 1
}
Say "Paczka: $Zip ($($entries.Count) plikow)"

# ---- wtyczka wyplat (BuckMe / gotowka) ---------------------------------------------------------------------------
if (-not $Plugin) { $Plugin = Join-Path $PSScriptRoot 'ViceJobsBank.asi' }
if (Test-Path -LiteralPath $Plugin -PathType Leaf) {
    $Plugin = (Resolve-Path -LiteralPath $Plugin).Path
    $head = New-Object byte[] 2
    $fs = [IO.File]::OpenRead($Plugin)
    try { $null = $fs.Read($head, 0, 2) } finally { $fs.Dispose() }
    if ($head[0] -ne 0x4D -or $head[1] -ne 0x5A) { Say "$Plugin nie jest wtyczka .asi (plik DLL)."; exit 1 }
    Say "Wtyczka wyplat: $Plugin"
} else {
    Say "Brak ViceJobsBank.asi obok instalatora: mod zadziala, ale zarobki nie trafia do BuckMe ani do gotowki."
    $Plugin = ''
}

# ---- foldery mods -----------------------------------------------------------------------------------------------
$targets = [ordered]@{}
function Add-Target([string]$why, [string]$path) {
    if (-not $path) { return }
    try { $full = [IO.Path]::GetFullPath($path).TrimEnd('\', '/') } catch { return }
    if (-not (Test-Path -LiteralPath $full -PathType Container)) { return }
    if (-not $targets.Contains($full)) { $targets[$full] = $why }
}

foreach ($m in $ModsFolder) {
    if (-not $m) { continue }
    if (-not (Test-Path -LiteralPath $m -PathType Container)) { Say "Nie ma folderu: $m"; continue }
    $full = (Resolve-Path -LiteralPath $m).Path
    # Podany folder gry (z vodka.exe) zamiast folderu mods: wez mods obok.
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
    Say "Szukam vodka.exe i larp.exe (do $Depth folderow w glab, to moze potrwac minute)..."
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
                else { Say "  $exe w $dir, ale bez folderu mods: pominiety (uruchom raz gre z modami albo podaj folder recznie)" }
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

# ---- instalacja -------------------------------------------------------------------------------------------------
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
    Say "Zainstalowano: $(Join-Path $t 'scripts' | Join-Path -ChildPath 'vicejobs')   [$($targets[$t])]"
    if ($Plugin) {
        try {
            Copy-Item -LiteralPath $Plugin -Destination (Join-Path $t 'ViceJobsBank.asi') -Force
            Say "Zainstalowano: $(Join-Path $t 'ViceJobsBank.asi') (wyplaty na BuckMe / do gotowki)"
        } catch {
            Say "Nie udalo sie skopiowac ViceJobsBank.asi do $t ($($_.Exception.Message)). Skopiuj go tam recznie."
        }
    }
    $ok++
}

if ($noMenu.Count -gt 0) {
    Say ''
    Say 'Foldery mods bez ViceMenu.asi (najpierw zainstaluj ViceHook 0.9.0+: https://github.com/0x000NULL/vicehook/releases):'
    $noMenu | ForEach-Object { Say "  $_" }
}
Say ''
if ($ok -eq 0) {
    Say 'Nie zainstalowano ViceJobs: nie znalazlem folderu mods z ViceMenu.asi.'
    Say '1. Zainstaluj ViceHook 0.9.0 lub nowszy (jego install.bat kopiuje ViceHook.dll i ViceMenu.asi do folderu mods).'
    Say '2. Uruchom ten instalator jeszcze raz albo przeciagnij folder mods (obok vodka.exe) na "Zainstaluj ViceJobs.bat".'
    exit 1
}
Say "Gotowe ($ok). W grze: F4 (ViceMenu) > Lua mods > ViceJobs."
Say 'Jesli gra juz dziala: klawisz Insert (ViceHook wczyta wtyczke ViceJobsBank.asi), potem ViceMenu > Lua mods > Reload Lua mods.'
Say 'Graj: wsiadz do karetki lub zoltej taksowki jako kierowca i zatrab (klawisz N). Gra pokaze trase GPS do celu.'
Say 'Sprawdz wyplaty: ViceMenu > Lua mods > ViceJobs > Diagnostyka > Stan wtyczki bankowej / Przelew testowy $1.'
exit 0
