# Funzioni comuni agli script di SliceSeal (caricate con: . "$PSScriptRoot\comune.ps1").

$script:RepoRoot = Split-Path -Parent $PSScriptRoot
$script:BundleDir = Join-Path $script:RepoRoot 'com.collecticraft.sliceseal'
$script:InstallRecord = Join-Path $script:RepoRoot '.installazione.json'

# Cartella dati di PrusaSlicer 3: quella usata all'ultima installazione, altrimenti la predefinita.
function Get-SliceSealDataDir {
    param([string]$DataDir)
    if ($DataDir) { return $DataDir }
    if (Test-Path $script:InstallRecord) {
        try {
            $saved = (Get-Content $script:InstallRecord -Raw | ConvertFrom-Json).DataDir
            if ($saved) { return $saved }
        } catch { }
    }
    $candidates = @(
        (Join-Path $env:APPDATA 'PrusaSlicer3-dev'),
        (Join-Path $env:APPDATA 'PrusaSlicer3'),
        (Join-Path $env:APPDATA 'PrusaSlicer-alpha')
    )
    $found = $candidates | Where-Object { Test-Path $_ } | Select-Object -First 1
    if ($found) { return $found }
    return $candidates[0]
}

function Get-SliceSealInstalledBundle {
    param([string]$DataDir)
    return Join-Path (Join-Path (Get-SliceSealDataDir $DataDir) 'lua') 'com.collecticraft.sliceseal'
}

# Plugin installato: prima la cartella dell'ultima installazione, poi tutte le cartelle note di PrusaSlicer 3.
function Find-SliceSealInstalledBundle {
    $candidates = @(Get-SliceSealInstalledBundle)
    foreach ($name in 'PrusaSlicer3-dev', 'PrusaSlicer3', 'PrusaSlicer-alpha') {
        $candidates += Join-Path (Join-Path (Join-Path $env:APPDATA $name) 'lua') 'com.collecticraft.sliceseal'
    }
    foreach ($c in $candidates) {
        if (Test-Path -LiteralPath (Join-Path $c 'manifest.json')) { return $c }
    }
    return $null
}

# Registro degli script lanciati dalle icone (non hanno console): %LOCALAPPDATA%\SliceSeal\sliceseal.log
function Write-SliceSealLog {
    param([string]$Message)
    try {
        $dir = Join-Path $env:LOCALAPPDATA 'SliceSeal'
        New-Item -ItemType Directory -Force $dir | Out-Null
        Add-Content -LiteralPath (Join-Path $dir 'sliceseal.log') -Encoding UTF8 -Value "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') $Message"
    } catch { }
}

# Messaggio a finestra (gli script lanciati dall'icona non hanno una console visibile).
function Show-SliceSealMessage {
    param([string]$Text, [string]$Title = 'SliceSeal', [switch]$IsError)
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    $icon = if ($IsError) { 'Error' } else { 'Information' }
    # finestra proprietaria invisibile "sempre in primo piano": il messaggio non finisce dietro PrusaSlicer
    $owner = New-Object System.Windows.Forms.Form
    $owner.TopMost = $true
    $owner.ShowInTaskbar = $false
    $owner.FormBorderStyle = 'None'
    $owner.StartPosition = 'CenterScreen'
    $owner.Size = New-Object System.Drawing.Size(1, 1)
    $owner.Opacity = 0
    $owner.Show()
    $owner.Activate()
    [void][System.Windows.Forms.MessageBox]::Show($owner, $Text, $Title, 'OK', $icon)
    $owner.Close()
}
