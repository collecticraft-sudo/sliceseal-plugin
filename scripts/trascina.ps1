<#
.SYNOPSIS
    Punto unico di SliceSeal: trascina qui logo, modello o progetto.

.DESCRIPTION
    Riconosce il file trascinato sull'icona "SliceSeal - trascina qui":
      .svg          -> diventa il logo (campo Logo = auto)
      .stl / .obj   -> diventa il modello da firmare (campo Modello = auto)
      .3mf          -> se il progetto contiene gia' la firma crea l'STL firmato;
                       altrimenti usa il modello del progetto (campo Modello = auto)
    Mostra il risultato in una finestra e scrive un registro in %LOCALAPPDATA%\SliceSeal.

.EXAMPLE
    powershell -File scripts\trascina.ps1 "C:\modelli\vaso.stl"
#>
param(
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$Files,
    [switch]$Quiet
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'comune.ps1')
. (Join-Path $PSScriptRoot 'logo_funzioni.ps1')

function Report([string]$Text, [switch]$IsError) {
    if ($Quiet) {
        if ($IsError) { Write-Host "ERRORE: $Text" } else { Write-Host $Text }
    } else {
        Show-SliceSealMessage -Text $Text -IsError:$IsError
    }
}

function Get-Node {
    $node = Get-Command node -ErrorAction SilentlyContinue
    if ($node) { return $node.Source }
    foreach ($p in "$env:ProgramFiles\nodejs\node.exe", "${env:ProgramFiles(x86)}\nodejs\node.exe", "$env:LOCALAPPDATA\Programs\nodejs\node.exe") {
        if ($p -and (Test-Path $p)) { return $p }
    }
    throw "Per modelli e progetti serve Node.js.`nScaricalo da https://nodejs.org (versione LTS), installalo e riprova."
}

# Esegue uno strumento Node e restituisce l'output; in caso di errore lancia con il testo dell'errore.
function Invoke-NodeTool([string]$Tool, [string[]]$Arguments) {
    $node = Get-Node
    $script = Join-Path $script:RepoRoot "tools\$Tool"
    $output = & $node $script @Arguments 2>&1 | ForEach-Object { "$_" }
    $code = $LASTEXITCODE
    Write-SliceSealLog "$Tool $($Arguments -join ' ') -> exit $code`n$($output -join "`n")"
    return @{ Code = $code; Lines = @($output) }
}

function Ensure-Installed {
    $installed = Find-SliceSealInstalledBundle
    if (-not $installed) {
        Write-SliceSealLog "plugin non trovato: installazione automatica"
        & (Join-Path $PSScriptRoot 'installa.ps1') -NoShortcuts | Out-Null
        $installed = Find-SliceSealInstalledBundle
        if (-not $installed) { throw "Non trovo PrusaSlicer 3 su questo PC.`nApri PrusaSlicer 3 almeno una volta, poi riprova." }
    }
    return $installed
}

function Add-Model([string]$Path) {
    $installed = Ensure-Installed
    $r = Invoke-NodeTool 'aggiungi_modello.js' @('--installato', $installed, $Path)
    $errors = $r.Lines | Where-Object { $_ -like 'ERRORE*' }
    $active = ($r.Lines | Where-Object { $_ -like 'ATTIVO: *' } | Select-Object -Last 1) -replace '^ATTIVO: ', ''
    if ($r.Code -ne 0 -or -not $active) {
        throw (($errors -join "`n") -replace '^ERRORE con [^:]+: ', '')
    }
    $notes = @()
    if ($r.Lines | Where-Object { $_ -like '*0 quote utilizzabili*' }) {
        $notes += "ATTENZIONE: il modello non ha spazio per una firma con 3 mm di materiale intorno (cavo o troppo sottile)."
    }
    if ($r.Lines | Where-Object { $_ -like 'ATTENZIONE:*auto-intersecano*' }) {
        $notes += "Il modello ha piccoli difetti nella mesh: per l'STL firmato usa questa icona (non l'export di PrusaSlicer)."
    }
    $others = $r.Lines | Where-Object { $_ -like "Nel progetto ci sono*" }
    if ($others) { $notes += $others }
    $text = "Modello ""$active"" pronto!`n`nIn PrusaSlicer: Plugins > SliceSeal > Firma modello STL > Run.`nIl campo Modello e' gia' su ""auto"": viene usato questo modello."
    if ($notes) { $text += "`n`n" + ($notes -join "`n") }
    return $text
}

function Export-Signed([string]$Path) {
    $r = Invoke-NodeTool 'esporta_firmato.js' @($Path)
    if ($r.Code -ne 0) { throw (($r.Lines | Where-Object { $_ -like 'ERRORE*' }) -join "`n" -replace '^ERRORE: ', '') }
    $outputs = @($r.Lines | Where-Object { $_ -like 'Scritto: *' } | ForEach-Object { $_ -replace '^Scritto: ', '' })
    $text = ''
    foreach ($out in $outputs) {
        $v = Invoke-NodeTool 'verifica_firma.js' @($out)
        $result = ($v.Lines | Where-Object { $_ -like 'RISULTATO:*' }) -replace '^RISULTATO: ', ''
        $wall = $v.Lines | Where-Object { $_ -like 'Parete minima*' }
        $elements = $r.Lines | Where-Object { $_ -like '*ELEMENTO *' } | ForEach-Object { $_.Trim() -replace '^ELEMENTO (\d+):', 'Elemento $1:' }
        $text += "STL firmato creato:`n$out`n`n$result`n$wall`n`n$($elements -join "`n")`n`n"
    }
    if ($outputs -and -not $Quiet) { Start-Process explorer.exe "/select,`"$($outputs[0])`"" }
    return $text.TrimEnd()
}

function Test-SignedProject([string]$Path) {
    $node = Get-Node
    $check = "const p=require(process.argv[1]).loadProject(process.argv[2]);process.stdout.write(String(p.some(o=>o.negatives.length>0&&o.positives.length>0)))"
    $answer = & $node -e $check (Join-Path $script:RepoRoot 'tools\esporta_firmato.js') $Path 2>&1
    if ($LASTEXITCODE -ne 0) { throw "Progetto non riconosciuto: salvalo da PrusaSlicer 3 (File > Save project)." }
    return "$answer" -eq 'true'
}

if (-not $Files -or $Files.Count -eq 0) {
    Report ("Trascina qui:`n`n" +
        "- il logo (.svg): diventa il logo della firma`n" +
        "- il modello (.stl, .obj): diventa il modello da firmare`n" +
        "- il progetto PrusaSlicer (.3mf): se e' gia' firmato crea l'STL firmato, altrimenti ne usa il modello`n`n" +
        "Poi in PrusaSlicer: Plugins > SliceSeal > Firma modello STL > Run.")
    exit 0
}

Write-SliceSealLog "trascina.ps1 avviato con: $($Files -join ' | ')"
$messages = @()
$hadError = $false
foreach ($f in $Files) {
    $name = [IO.Path]::GetFileName($f)
    try {
        switch ([IO.Path]::GetExtension($f).ToLowerInvariant()) {
            '.svg' {
                $logo = Install-Logo $f
                $messages += "Logo ""$($logo.Name)"" pronto!`nIl campo Logo e' gia' su ""auto"": viene usato questo logo.$($logo.Warning)"
            }
            { $_ -in '.stl', '.obj' } { $messages += Add-Model $f }
            '.3mf' {
                if (Test-SignedProject $f) { $messages += Export-Signed $f } else { $messages += Add-Model $f }
            }
            default { throw "Formato non supportato. Trascina un logo (.svg), un modello (.stl, .obj) o un progetto PrusaSlicer (.3mf)." }
        }
    } catch {
        $hadError = $true
        Write-SliceSealLog "ERRORE con ${name}: $($_.Exception.Message) | $($_.InvocationInfo.PositionMessage)"
        $messages += "Impossibile usare ""$name"":`n$($_.Exception.Message)"
    }
}

$footer = if ($hadError) { "`n`nDettagli: $env:LOCALAPPDATA\SliceSeal\sliceseal.log" } else { '' }
Report (($messages -join "`n`n----------`n`n") + $footer) -IsError:$hadError
if ($hadError) { exit 1 }
