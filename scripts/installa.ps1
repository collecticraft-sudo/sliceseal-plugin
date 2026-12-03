<#
.SYNOPSIS
    Installs (or updates) the SliceSeal plugin in PrusaSlicer 3.

.DESCRIPTION
    Copies the com.collecticraft.sliceseal folder into the PrusaSlicer user plugins folder
    (<data folder>\lua). By default it uses the data folder of PrusaSlicer 3 alpha:
    %APPDATA%\PrusaSlicer3-dev. If you start PrusaSlicer with --datadir, pass the same folder.

    It also creates the "SliceSeal - drop here" icon on the desktop and the "SliceSeal" entry in "Send to".

.PARAMETER DataDir
    PrusaSlicer data folder (the one that contains "lua"). Optional.

.PARAMETER NoShortcuts
    Do not create the desktop icon and the "Send to" entry.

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
    throw "Plugin not found in $($script:BundleDir)"
}

$explicit = [bool]$DataDir
$DataDir = Get-SliceSealDataDir $DataDir
if (-not $explicit -and -not (Test-Path $DataDir)) {
    Write-Host "No PrusaSlicer 3 data folder found: using $DataDir" -ForegroundColor Yellow
    Write-Host "If the commands do not show up, open Plugins > Show User Plugins Folder in PrusaSlicer" -ForegroundColor Yellow
    Write-Host "and run: .\install.cmd '<folder that contains lua>'" -ForegroundColor Yellow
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
    throw "Installation failed: nested copy of the plugin in $target"
}
@{ DataDir = $DataDir } | ConvertTo-Json | Set-Content -Encoding UTF8 $script:InstallRecord

$version = (Get-Content (Join-Path $script:BundleDir 'manifest.json') -Raw | ConvertFrom-Json).version
Write-Host ''
Write-Host "SliceSeal $version installed in:" -ForegroundColor Green
Write-Host "  $target"
if ($preserved -gt 0) {
    Write-Host "  (kept $preserved of your files: models and logos already installed)" -ForegroundColor DarkGray
}

if (-not $NoShortcuts) {
    $shell = New-Object -ComObject WScript.Shell
    $powershell = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $dropScript = Join-Path $PSScriptRoot 'trascina.ps1'
    $icon = Join-Path $PSScriptRoot 'sliceseal.ico'
    $places = @(
        @{ Dir = [Environment]::GetFolderPath('Desktop'); Name = 'SliceSeal - drop here.lnk' },
        @{ Dir = [Environment]::GetFolderPath('SendTo');  Name = 'SliceSeal.lnk' }
    )
    foreach ($p in $places) {
        if (-not $p.Dir) { continue }
        $lnk = $shell.CreateShortcut((Join-Path $p.Dir $p.Name))
        $lnk.TargetPath = $powershell
        $lnk.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$dropScript`""
        $lnk.WorkingDirectory = $script:RepoRoot
        $lnk.IconLocation = "$icon,0"
        $lnk.Description = 'SliceSeal: drop a logo (.svg), a model (.stl/.obj) or a PrusaSlicer project (.3mf) here'
        $lnk.Save()
    }
    Write-Host ''
    Write-Host 'Icon created on your desktop: "SliceSeal - drop here" (logo, model or project)' -ForegroundColor Green
    Write-Host 'and in the right-click menu > Send to > "SliceSeal".'
}

Write-Host ''
Write-Host 'In PrusaSlicer: Plugins > Rescan Plugins, then Plugins > SliceSeal.'
