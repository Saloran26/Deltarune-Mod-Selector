<#
  Install.ps1 -- Wiederverwendbarer 1-Klick-Installer & Updater fuer den Deltarune Mod-Selector
  Prueft automatisch auf die neueste Version auf GitHub und installiert/aktualisiert sie.
#>
[CmdletBinding()]
param(
    [string]$GameDir,
    [switch]$Silent,
    [switch]$SkipOnlineCheck
)
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$repoOwner = 'Saloran26'
$repoName  = 'Deltarune-Mod-Selector'

function Compare-InstallerSemVer([string]$A, [string]$B) {
    $pa = @(); foreach ($p in (($A -replace '^[vV]+', '').Trim() -split '[.\-+]')) { if ($p -match '^\d+$') { $pa += [int]$p } else { break } }
    $pb = @(); foreach ($p in (($B -replace '^[vV]+', '').Trim() -split '[.\-+]')) { if ($p -match '^\d+$') { $pb += [int]$p } else { break } }
    while ($pa.Count -lt 3) { $pa += 0 }
    while ($pb.Count -lt 3) { $pb += 0 }
    for ($i = 0; $i -lt 3; $i++) {
        if ($pa[$i] -lt $pb[$i]) { return -1 }
        if ($pa[$i] -gt $pb[$i]) { return 1 }
    }
    return 0
}

function Get-LocalInstallerVersion {
    $vFile = Join-Path $here 'VERSION'
    if (Test-Path -LiteralPath $vFile) {
        try { return (Get-Content -LiteralPath $vFile -Raw).Trim() } catch {}
    }
    return '0.0.0'
}

Write-Host "=====================================================" -ForegroundColor Cyan
Write-Host "  Deltarune Mod-Selector - Installer & Updater" -ForegroundColor Cyan
Write-Host "=====================================================" -ForegroundColor Cyan

# Online-Check: Immer auf die neueste GitHub-Release-Version pruefen
$localVer = Get-LocalInstallerVersion
$hasLocalFiles = (Test-Path -LiteralPath (Join-Path $here 'Loader\ModLoader\ModLoader.psm1'))
if (-not $SkipOnlineCheck) {
    Write-Host "`n[0/3] Suche auf GitHub nach der neuesten Version..." -ForegroundColor Yellow
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $rel = Invoke-RestMethod -Uri "https://api.github.com/repos/$repoOwner/$repoName/releases/latest" -Headers @{ 'User-Agent' = 'DeltaruneModSelector-Installer' } -TimeoutSec 10 -ErrorAction Stop
        $remoteVer = ($rel.tag_name -replace '^[vV]+', '').Trim()
        $zipAsset = @($rel.assets) | Where-Object { $_.name -like '*.zip' } | Select-Object -First 1
        if ($remoteVer -and $zipAsset -and ((-not $hasLocalFiles) -or (Compare-InstallerSemVer $localVer $remoteVer) -lt 0)) {
            Write-Host "  Neue Version gefunden: v$remoteVer (lokal: v$localVer). Lade herunter..." -ForegroundColor Green
            $tmpUpdate = Join-Path $env:TEMP ("dr_inst_" + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $tmpUpdate -Force | Out-Null
            try {
                $zipFile = Join-Path $tmpUpdate 'release.zip'
                $oldPref = $ProgressPreference; $ProgressPreference = 'SilentlyContinue'
                Invoke-WebRequest -Uri $zipAsset.browser_download_url -OutFile $zipFile -TimeoutSec 120 -UseBasicParsing
                $ProgressPreference = $oldPref
                Add-Type -AssemblyName System.IO.Compression.FileSystem
                [System.IO.Compression.ZipFile]::ExtractToDirectory($zipFile, $tmpUpdate)
                $newRoot = Get-ChildItem -LiteralPath $tmpUpdate -Directory | Where-Object { Test-Path (Join-Path $_.FullName 'Loader') } | Select-Object -First 1
                if ($newRoot) {
                    $newInstaller = Join-Path $newRoot.FullName 'Install.ps1'
                    if (Test-Path -LiteralPath $newInstaller) {
                        Write-Host "  Starte Installer v$remoteVer..." -ForegroundColor Cyan
                        $fwdArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $newInstaller, '-SkipOnlineCheck')
                        if ($GameDir) { $fwdArgs += @('-GameDir', $GameDir) }
                        if ($Silent)  { $fwdArgs += '-Silent' }
                        & powershell @fwdArgs
                        $exitCode = $LASTEXITCODE
                        Remove-Item -LiteralPath $tmpUpdate -Recurse -Force -ErrorAction SilentlyContinue
                        exit $exitCode
                    } else {
                        # Aelteres Release ohne Install.ps1 -> Dateien aus dem geladenen Paket installieren
                        $here = $newRoot.FullName
                        $localVer = $remoteVer
                    }
                }
            } catch {
                Write-Host "  [Hinweis] Download der neuesten Version fehlgeschlagen ($($_.Exception.Message)). Nutze lokale Dateien." -ForegroundColor DarkYellow
            }
        } elseif ($remoteVer) {
            Write-Host "  Du hast bereits die neueste Version (v$localVer)." -ForegroundColor Green
        }
    } catch {
        Write-Host "  [Hinweis] Offline oder GitHub nicht erreichbar. Nutze lokale Dateien (v$localVer)." -ForegroundColor DarkYellow
    }
}

if (-not (Test-Path -LiteralPath (Join-Path $here 'Loader\ModLoader\ModLoader.psm1'))) {
    Write-Host "[FEHLER] Installationsdateien (Loader/) nicht gefunden und Download fehlgeschlagen." -ForegroundColor Red
    exit 1
}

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

Write-Host "`nSpielordner gefunden: $GameDir (Version v$localVer)" -ForegroundColor Green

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
