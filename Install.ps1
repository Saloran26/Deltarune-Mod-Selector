<#
  Install.ps1 -- Automatischer 1-Klick-Installer fuer den Deltarune Mod-Selector v1.6.0
#>
[CmdletBinding()]
param(
    [string]$GameDir,
    [switch]$Silent
)
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path

function Find-DeltaruneDir {
    $candidates = @(
        "C:\Program Files (x86)\Steam\steamapps\common\DELTARUNE",
        "C:\Program Files\Steam\steamapps\common\DELTARUNE",
        "D:\SteamLibrary\steamapps\common\DELTARUNE",
        "E:\SteamLibrary\steamapps\common\DELTARUNE"
    )
    foreach ($vdf in @(
        "C:\Program Files (x86)\Steam\steamapps\libraryfolders.vdf",
        "C:\Program Files\Steam\steamapps\libraryfolders.vdf"
    )) {
        if (Test-Path -LiteralPath $vdf) {
            try {
                $content = Get-Content -LiteralPath $vdf -Raw -ErrorAction SilentlyContinue
                $matches = [regex]::Matches($content, '"path"\s+"([^"]+)"')
                foreach ($m in $matches) {
                    $lib = $m.Groups[1].Value.Replace('\\', '\')
                    $candidates += Join-Path $lib "steamapps\common\DELTARUNE"
                }
            } catch {}
        }
    }
    foreach ($c in ($candidates | Select-Object -Unique)) {
        if (Test-Path -LiteralPath (Join-Path $c "DELTARUNE.exe")) { return $c }
    }
    return $null
}

Write-Host "=====================================================" -ForegroundColor Cyan
Write-Host "  Deltarune Mod-Selector v1.6.0 - Installer" -ForegroundColor Cyan
Write-Host "=====================================================" -ForegroundColor Cyan

if (-not $GameDir) {
    $GameDir = Find-DeltaruneDir
}
if (-not $GameDir -or -not (Test-Path -LiteralPath (Join-Path $GameDir "DELTARUNE.exe"))) {
    if ($Silent) {
        Write-Host "[FEHLER] DELTARUNE.exe nicht gefunden." -ForegroundColor Red
        exit 1
    }
    $GameDir = Read-Host "Pfad zu deinem DELTARUNE-Ordner eingeben (dort liegt DELTARUNE.exe)"
}
$GameDir = $GameDir.Trim().Trim('"', "'")
if (-not (Test-Path -LiteralPath (Join-Path $GameDir "DELTARUNE.exe"))) {
    Write-Host "[FEHLER] In '$GameDir' wurde keine DELTARUNE.exe gefunden." -ForegroundColor Red
    exit 1
}

if (Get-Process -Name "*ELTARUNE*" -ErrorAction SilentlyContinue) {
    Write-Host "[FEHLER] DELTARUNE laeuft noch! Bitte schliesse das Spiel zuerst." -ForegroundColor Red
    exit 1
}

Write-Host "`nSpielordner gefunden: $GameDir" -ForegroundColor Green

# 1. Loader & Scripts kopieren
Write-Host "[1/3] Installiere ModLoader & Importer..." -ForegroundColor Yellow
$mlDir = Join-Path $GameDir "ModLoader"
if (-not (Test-Path -LiteralPath $mlDir)) { New-Item -ItemType Directory -Path $mlDir -Force | Out-Null }

Copy-Item -LiteralPath (Join-Path $here "Loader\modloader.ps1") -Destination (Join-Path $GameDir "modloader.ps1") -Force
Copy-Item -LiteralPath (Join-Path $here "Loader\ModLoader\ModLoader.psm1") -Destination (Join-Path $mlDir "ModLoader.psm1") -Force
Copy-Item -LiteralPath (Join-Path $here "Patch\InjectModMenu.csx") -Destination (Join-Path $mlDir "InjectModMenu.csx") -Force

if (Test-Path -LiteralPath (Join-Path $here "Import-Mod.bat")) {
    Copy-Item -LiteralPath (Join-Path $here "Import-Mod.bat") -Destination (Join-Path $GameDir "Import-Mod.bat") -Force
}
if (Test-Path -LiteralPath (Join-Path $here "Import-Mod.ps1")) {
    Copy-Item -LiteralPath (Join-Path $here "Import-Mod.ps1") -Destination (Join-Path $GameDir "Import-Mod.ps1") -Force
}

$modsDir = Join-Path $GameDir "mods"
if (-not (Test-Path -LiteralPath $modsDir)) { New-Item -ItemType Directory -Path $modsDir -Force | Out-Null }
if (Test-Path -LiteralPath (Join-Path $here "mods\HIER-MODS-REINLEGEN.txt")) {
    Copy-Item -LiteralPath (Join-Path $here "mods\HIER-MODS-REINLEGEN.txt") -Destination (Join-Path $modsDir "HIER-MODS-REINLEGEN.txt") -Force
}

# Thesi assets (optional helper files in _tools)
$toolsDir = Join-Path $GameDir "_tools"
if (-not (Test-Path -LiteralPath $toolsDir)) { New-Item -ItemType Directory -Path $toolsDir -Force | Out-Null }
if (Test-Path -LiteralPath (Join-Path $here "Thesi\ImportGraphicsCli.csx")) {
    Copy-Item -LiteralPath (Join-Path $here "Thesi\ImportGraphicsCli.csx") -Destination (Join-Path $toolsDir "ImportGraphicsCli.csx") -Force
}
if (Test-Path -LiteralPath (Join-Path $here "Thesi\ThesiSprites")) {
    $tsDst = Join-Path $toolsDir "ThesiSprites"
    if (-not (Test-Path -LiteralPath $tsDst)) { New-Item -ItemType Directory -Path $tsDst -Force | Out-Null }
    Copy-Item -Path (Join-Path $here "Thesi\ThesiSprites\*") -Destination $tsDst -Recurse -Force
}

# 2. Modul laden & UTMT bereitstellen
Write-Host "[2/3] Pruefe UndertaleModTool CLI & patche data.win..." -ForegroundColor Yellow
Import-Module (Join-Path $mlDir "ModLoader.psm1") -Force -DisableNameChecking
$cfg = Get-ModLoaderConfig -GameDir $GameDir
$cli = Get-UtmtCli $cfg -AllowDownload
if (-not $cli) {
    Write-Host "[FEHLER] UndertaleModTool CLI konnte nicht geladen werden (Internetverbindung pruefen)." -ForegroundColor Red
    exit 1
}

$patched = Invoke-DataWinRepatch $cfg
if (-not $patched) {
    Write-Host "[FEHLER] Patchen von data.win fehlgeschlagen." -ForegroundColor Red
    exit 1
}
Write-Host "  [OK] In-Game-Menue erfolgreich in data.win eingebaut!" -ForegroundColor Green

# 3. Steam-Startoption anzeigen
$launchOpt = "powershell -ExecutionPolicy Bypass -File `"$GameDir\modloader.ps1`" %command%"
try { Set-Clipboard -Value $launchOpt } catch {}

Write-Host "`n[3/3] Installation abgeschlossen!" -ForegroundColor Green
Write-Host "`nWICHTIG - Steam-Startoptionen (wurde in die Zwischenablage kopiert):" -ForegroundColor Cyan
Write-Host "  $launchOpt" -ForegroundColor White
Write-Host "`nSo richtest du es in Steam ein (einmalig):" -ForegroundColor Gray
Write-Host "  Steam -> Rechtsklick auf DELTARUNE -> Eigenschaften -> Allgemein -> Startoptionen" -ForegroundColor Gray

if (-not $Silent) {
    Write-Host "`nDruecke ENTER zum Schliessen..." -ForegroundColor DarkGray
    $null = Read-Host
}
