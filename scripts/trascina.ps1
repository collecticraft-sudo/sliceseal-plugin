<#
.SYNOPSIS
    The single entry point of SliceSeal: drop a logo, a model or a project here.

.DESCRIPTION
    Recognizes the file dropped on the "SliceSeal - drop here" icon:
      .svg          -> becomes the logo (Logo field = auto)
      .stl / .obj   -> becomes the model that gets the message (Model field = auto)
      .3mf          -> if the project already has a message, writes the STL with it;
                       otherwise uses the model of the project (Model field = auto)
    Shows the result in a window and writes a log in %LOCALAPPDATA%\SliceSeal.

.EXAMPLE
    powershell -File scripts\trascina.ps1 "C:\models\vase.stl"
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
        if ($IsError) { Write-Host "ERROR: $Text" } else { Write-Host $Text }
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
    throw "Models and projects need Node.js.`nGet it from https://nodejs.org (LTS version), install it and try again."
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
        Write-SliceSealLog "plugin not found: installing it"
        & (Join-Path $PSScriptRoot 'installa.ps1') -NoShortcuts | Out-Null
        $installed = Find-SliceSealInstalledBundle
        if (-not $installed) { throw "PrusaSlicer 3 was not found on this PC.`nOpen PrusaSlicer 3 at least once, then try again." }
    }
    return $installed
}

function Add-Model([string]$Path) {
    $installed = Ensure-Installed
    $r = Invoke-NodeTool 'aggiungi_modello.js' @('--installato', $installed, $Path)
    $errors = $r.Lines | Where-Object { $_ -like 'ERROR*' }
    $active = ($r.Lines | Where-Object { $_ -like 'ACTIVE: *' } | Select-Object -Last 1) -replace '^ACTIVE: ', ''
    if ($r.Code -ne 0 -or -not $active) {
        throw (($errors -join "`n") -replace '^ERROR with [^:]+: ', '')
    }
    $notes = @()
    if ($r.Lines | Where-Object { $_ -like '*, 0 usable levels*' }) {
        $notes += "WARNING: there is no room for a message with 3 mm of material around it (the model is hollow or too thin)."
    }
    if ($r.Lines | Where-Object { $_ -like 'WARNING:*intersect*' }) {
        $notes += "The mesh has small defects: to get the STL with the message, use this icon and not the PrusaSlicer export."
    }
    $others = $r.Lines | Where-Object { $_ -like "The project has*" }
    if ($others) { $notes += $others }
    $text = "Model ""$active"" ready!`n`nIn PrusaSlicer: Plugins > SliceSeal > Hide a message in your model > Run.`nThe Model field is already on ""auto"": it uses this model."
    if ($notes) { $text += "`n`n" + ($notes -join "`n") }
    return $text
}

function Export-Signed([string]$Path) {
    $r = Invoke-NodeTool 'esporta_firmato.js' @($Path)
    if ($r.Code -ne 0) { throw (($r.Lines | Where-Object { $_ -like 'ERROR*' }) -join "`n" -replace '^ERROR: ', '') }
    $outputs = @($r.Lines | Where-Object { $_ -like 'Written: *' } | ForEach-Object { $_ -replace '^Written: ', '' })
    $text = ''
    foreach ($out in $outputs) {
        $v = Invoke-NodeTool 'verifica_firma.js' @($out)
        $result = ($v.Lines | Where-Object { $_ -like 'RESULT:*' }) -replace '^RESULT: ', ''
        $wall = $v.Lines | Where-Object { $_ -like 'Minimum wall*' }
        $elements = $r.Lines | Where-Object { $_ -like '*ITEM *' } | ForEach-Object { $_.Trim() -replace '^ITEM (\d+):', 'Item $1:' }
        $text += "STL with the message created:`n$out`n`n$result`n$wall`n`n$($elements -join "`n")`n`n"
    }
    if ($outputs -and -not $Quiet) { Start-Process explorer.exe "/select,`"$($outputs[0])`"" }
    return $text.TrimEnd()
}

function Test-SignedProject([string]$Path) {
    $node = Get-Node
    $check = "const p=require(process.argv[1]).loadProject(process.argv[2]);process.stdout.write(String(p.some(o=>o.negatives.length>0&&o.positives.length>0)))"
    $answer = & $node -e $check (Join-Path $script:RepoRoot 'tools\esporta_firmato.js') $Path 2>&1
    if ($LASTEXITCODE -ne 0) { throw "Project not recognized: save it from PrusaSlicer 3 (File > Save project)." }
    return "$answer" -eq 'true'
}

if (-not $Files -or $Files.Count -eq 0) {
    Report ("Drop here:`n`n" +
        "- your logo (.svg): it goes inside the model`n" +
        "- your model (.stl, .obj): the one that gets the message`n" +
        "- a PrusaSlicer project (.3mf): if it already has a message you get the STL, otherwise its model is used`n`n" +
        "Then in PrusaSlicer: Plugins > SliceSeal > Hide a message in your model > Run.")
    exit 0
}

Write-SliceSealLog "trascina.ps1 started with: $($Files -join ' | ')"
$messages = @()
$hadError = $false
foreach ($f in $Files) {
    $name = [IO.Path]::GetFileName($f)
    try {
        switch ([IO.Path]::GetExtension($f).ToLowerInvariant()) {
            '.svg' {
                $logo = Install-Logo $f
                $messages += "Logo ""$($logo.Name)"" ready!`nThe Logo field is already on ""auto"": it uses this logo.$($logo.Warning)"
            }
            { $_ -in '.stl', '.obj' } { $messages += Add-Model $f }
            '.3mf' {
                if (Test-SignedProject $f) { $messages += Export-Signed $f } else { $messages += Add-Model $f }
            }
            default { throw "This format is not supported. Drop a logo (.svg), a model (.stl, .obj) or a PrusaSlicer project (.3mf)." }
        }
    } catch {
        $hadError = $true
        Write-SliceSealLog "ERROR with ${name}: $($_.Exception.Message) | $($_.InvocationInfo.PositionMessage)"
        $messages += "Could not use ""$name"":`n$($_.Exception.Message)"
    }
}

$footer = if ($hadError) { "`n`nDetails: $env:LOCALAPPDATA\SliceSeal\sliceseal.log" } else { '' }
Report (($messages -join "`n`n----------`n`n") + $footer) -IsError:$hadError
if ($hadError) { exit 1 }
