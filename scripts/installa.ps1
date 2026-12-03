<#
.SYNOPSIS
    Installa (o aggiorna) il plugin SliceSeal in PrusaSlicer 3.

.DESCRIPTION
    Copia la cartella com.collecticraft.sliceseal nella cartella dei plugin utente di PrusaSlicer
    (<cartella dati>\lua). Di default usa la cartella dati di PrusaSlicer 3 alpha:
    %APPDATA%\PrusaSlicer3-dev. Se avvii PrusaSlicer con --datadir, passa la stessa cartella.

    Crea anche l'icona "SliceSeal - trascina qui" sul desktop e la voce "SliceSeal" nel menu "Invia a".

.PARAMETER DataDir
    Cartella dati di PrusaSlicer (quella che contiene "lua"). Facoltativa.

.PARAMETER NoShortcuts
    Non creare l'icona sul desktop e la voce "Invia a".

.EXAMPLE
    .\scripts\installa.ps1
.EXAMPLE
    .\scripts\installa.ps1 -DataDir "D:\PrusaSlicer3\datadir"
#>
param(
    [string]$DataDir,
    [switch]$NoShortcuts
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'comune.ps1')

if (-not (Test-Path (Join-Path $script:BundleDir 'manifest.json'))) {
    throw "Non trovo il plugin in $($script:BundleDir)"
}

$explicit = [bool]$DataDir
$DataDir = Get-SliceSealDataDir $DataDir
if (-not $explicit -and -not (Test-Path $DataDir)) {
    Write-Host "Nessuna cartella dati di PrusaSlicer 3 trovata: uso $DataDir" -ForegroundColor Yellow
    Write-Host "Se i comandi non compaiono, in PrusaSlicer apri Plugins > Show User Plugins Folder" -ForegroundColor Yellow
    Write-Host "e rilancia: .\installa.cmd '<cartella che contiene lua>'" -ForegroundColor Yellow
}

$pluginsDir = Join-Path $DataDir 'lua'
$target = Join-Path $pluginsDir 'com.collecticraft.sliceseal'
New-Item -ItemType Directory -Force $pluginsDir | Out-Null
# I modelli e i loghi gia' installati (quelli aggiunti dall'utente trascinandoli sull'icona) si mettono
# da parte: se questa copia della repo non li ha, vanno rimessi al loro posto dopo la copia.
New-Item -ItemType Directory -Force $target | Out-Null
# .FullName: $env:TEMP puo' essere in formato corto (C:\Users\NOME~1\...) e i percorsi non combacerebbero
$backup = (New-Item -ItemType Directory -Force -Path (Join-Path $env:TEMP ("sliceseal_utente_" + [Guid]::NewGuid().ToString('N')))).FullName
$preserved = 0
foreach ($sub in 'modelli', 'loghi') {
    $src = Join-Path $target $sub
    if (Test-Path -LiteralPath $src) {
        New-Item -ItemType Directory -Force (Join-Path $backup $sub) | Out-Null
        Copy-Item -Path (Join-Path $src '*') -Destination (Join-Path $backup $sub) -Recurse -Force
    }
}

# Si svuota la cartella e si copia il CONTENUTO del plugin: con "Copy-Item cartella destinazione"
# PowerShell, se la destinazione esiste gia', copia la cartella DENTRO di essa (plugin doppio annidato).
Get-ChildItem -LiteralPath $target -Force | Remove-Item -Recurse -Force
Copy-Item -Path (Join-Path $script:BundleDir '*') -Destination $target -Recurse -Force

if (Test-Path -LiteralPath $backup) {
    foreach ($item in Get-ChildItem -LiteralPath $backup -Recurse -File -Force) {
        $rel = $item.FullName.Substring($backup.Length + 1)
        $dest = Join-Path $target $rel
        if (-not (Test-Path -LiteralPath $dest)) {
            New-Item -ItemType Directory -Force (Split-Path $dest) | Out-Null
            Copy-Item -LiteralPath $item.FullName -Destination $dest -Force
            $preserved++
        }
    }
    Remove-Item -LiteralPath $backup -Recurse -Force
}
if (Test-Path -LiteralPath (Join-Path $target 'com.collecticraft.sliceseal')) {
    throw "Installazione non riuscita: copia annidata del plugin in $target"
}
@{ DataDir = $DataDir } | ConvertTo-Json | Set-Content -Encoding UTF8 $script:InstallRecord

$version = (Get-Content (Join-Path $script:BundleDir 'manifest.json') -Raw | ConvertFrom-Json).version
Write-Host ''
Write-Host "SliceSeal $version installato in:" -ForegroundColor Green
Write-Host "  $target"
if ($preserved -gt 0) {
    Write-Host "  (mantenuti $preserved file tuoi: modelli e loghi gia' installati)" -ForegroundColor DarkGray
}

if (-not $NoShortcuts) {
    $shell = New-Object -ComObject WScript.Shell
    $powershell = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $dropScript = Join-Path $PSScriptRoot 'trascina.ps1'
    $icon = Join-Path $PSScriptRoot 'sliceseal.ico'
    # icone delle versioni precedenti (sostituite dall'icona unica)
    foreach ($old in (Join-Path ([Environment]::GetFolderPath('Desktop')) 'SliceSeal - trascina qui il tuo logo.lnk'),
                     (Join-Path ([Environment]::GetFolderPath('SendTo')) 'SliceSeal - usa come logo.lnk')) {
        if (Test-Path -LiteralPath $old) { Remove-Item -LiteralPath $old -Force }
    }
    $places = @(
        @{ Dir = [Environment]::GetFolderPath('Desktop'); Name = 'SliceSeal - trascina qui.lnk' },
        @{ Dir = [Environment]::GetFolderPath('SendTo');  Name = 'SliceSeal.lnk' }
    )
    foreach ($p in $places) {
        if (-not $p.Dir) { continue }
        $lnk = $shell.CreateShortcut((Join-Path $p.Dir $p.Name))
        $lnk.TargetPath = $powershell
        $lnk.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$dropScript`""
        $lnk.WorkingDirectory = $script:RepoRoot
        $lnk.IconLocation = "$icon,0"
        $lnk.Description = 'SliceSeal: trascina qui logo (.svg), modello (.stl/.obj) o progetto PrusaSlicer (.3mf)'
        $lnk.Save()
    }
    Write-Host ''
    Write-Host 'Icona creata sul desktop: "SliceSeal - trascina qui" (logo, modello o progetto)' -ForegroundColor Green
    Write-Host 'e nel menu clic destro > Invia a > "SliceSeal".'
}

Write-Host ''
Write-Host 'In PrusaSlicer: Plugins > Rescan Plugins, poi Plugins > SliceSeal.'
