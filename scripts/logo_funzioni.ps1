# Funzioni per i loghi di SliceSeal (caricate con: . "$PSScriptRoot\logo_funzioni.ps1").
# Install-Logo prepara un SVG per il plugin e lo imposta come logo "auto":
#   - toglie stili CSS e classi e forza il riempimento pieno delle forme;
#   - lo salva in 39 larghezze (10-200 mm), perche' i plugin di PrusaSlicer non possono ridimensionare le forme;
#   - lo scrive sia nella repo sia nel plugin installato (niente reinstallazione ne' Rescan).
# Richiede comune.ps1 gia' caricato.

function Get-SafeName([string]$Name) {
    $normalized = $Name.Normalize([Text.NormalizationForm]::FormD)
    $ascii = -join ($normalized.ToCharArray() | Where-Object {
        [Globalization.CharUnicodeInfo]::GetUnicodeCategory($_) -ne 'NonSpacingMark' })
    $safe = ($ascii.ToLowerInvariant() -replace '[^a-z0-9_-]+', '_').Trim('_')
    if (-not $safe) { $safe = 'logo' }
    return $safe
}

# lunghezza SVG in "unita' utente" (px a 96 dpi): serve solo per il rapporto altezza/larghezza
function Convert-SvgLength([string]$Value) {
    if (-not $Value) { return $null }
    $m = [regex]::Match($Value.Trim(), '^([0-9.]+)\s*(px|mm|cm|in|pt)?$', 'IgnoreCase')
    if (-not $m.Success) { return $null }
    $factor = @{ '' = 1.0; 'px' = 1.0; 'mm' = 96 / 25.4; 'cm' = 96 / 2.54; 'in' = 96.0; 'pt' = 96 / 72 }
    return [double]::Parse($m.Groups[1].Value, [Globalization.CultureInfo]::InvariantCulture) * $factor[$m.Groups[2].Value.ToLowerInvariant()]
}

function Get-Attr([string]$Tag, [string]$Name) {
    $m = [regex]::Match($Tag, "\s$Name\s*=\s*(""([^""]*)""|'([^']*)')", 'IgnoreCase')
    if (-not $m.Success) { return $null }
    if ($m.Groups[2].Success) { return $m.Groups[2].Value }
    return $m.Groups[3].Value
}

function Install-Logo([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { throw "File non trovato: $Path" }
    if ([IO.Path]::GetExtension($Path).ToLowerInvariant() -ne '.svg') {
        throw "'$([IO.Path]::GetFileName($Path))' non e' un file SVG.`nEsporta il logo come SVG (forme piene) e riprova."
    }
    $svg = [IO.File]::ReadAllText($Path)

    if (-not [regex]::IsMatch($svg, '<(path|rect|circle|ellipse|polygon|polyline)\b', 'IgnoreCase')) {
        if ([regex]::IsMatch($svg, '<image\b', 'IgnoreCase')) {
            throw "Questo SVG contiene solo un'immagine (PNG/JPG) incorporata, non forme vettoriali.`nServe un logo vettoriale: ricalcalo o esportalo come tracciati."
        }
        throw "Nell'SVG non ci sono forme vettoriali utilizzabili."
    }
    $warning = ''
    if ([regex]::IsMatch($svg, '<text\b', 'IgnoreCase')) {
        $warning = "`n`nAttenzione: l'SVG contiene testo non convertito in tracciati, che verra' ignorato. In Inkscape: Tracciato > Da oggetto a tracciato; in Illustrator: Crea contorni."
    }

    # stili e classi CSS non sono letti da PrusaSlicer: si tolgono e si forza il riempimento pieno
    $svg = [regex]::Replace($svg, '<style\b[\s\S]*?</style>', '', 'IgnoreCase')
    $svg = [regex]::Replace($svg, '<defs>\s*</defs>', '', 'IgnoreCase')
    $svg = [regex]::Replace($svg, '\sclass\s*=\s*("[^"]*"|''[^'']*'')', '', 'IgnoreCase')
    $svg = [regex]::Replace($svg, '\s(fill|stroke)\s*=\s*("none"|''none'')', '', 'IgnoreCase')

    $open = [regex]::Match($svg, '<svg\b[^>]*>', 'IgnoreCase')
    if (-not $open.Success) { throw "Il file non contiene un tag <svg> valido." }
    $tag = $open.Value

    $viewBox = Get-Attr $tag 'viewBox'
    if ($viewBox) {
        $parts = $viewBox.Trim() -split '[\s,]+'
        $vbW = [double]::Parse($parts[2], [Globalization.CultureInfo]::InvariantCulture)
        $vbH = [double]::Parse($parts[3], [Globalization.CultureInfo]::InvariantCulture)
    } else {
        $vbW = Convert-SvgLength (Get-Attr $tag 'width')
        $vbH = Convert-SvgLength (Get-Attr $tag 'height')
        if (-not $vbW -or -not $vbH) {
            throw "L'SVG non ha ne' viewBox ne' larghezza/altezza: riesportalo dal programma di grafica."
        }
        $viewBox = "0 0 $($vbW.ToString([Globalization.CultureInfo]::InvariantCulture)) $($vbH.ToString([Globalization.CultureInfo]::InvariantCulture))"
    }
    if ($vbW -le 0 -or $vbH -le 0) { throw "Dimensioni dell'SVG non valide ($viewBox)." }
    $aspect = $vbH / $vbW

    $cleanTag = [regex]::Replace($tag, '\s(width|height|viewBox|fill)\s*=\s*("[^"]*"|''[^'']*'')', '', 'IgnoreCase')
    $name = Get-SafeName ([IO.Path]::GetFileNameWithoutExtension($Path))
    $inv = [Globalization.CultureInfo]::InvariantCulture
    $widths = 2..40 | ForEach-Object { $_ * 5 }
    $utf8 = New-Object System.Text.UTF8Encoding $false

    # plugin installato in PrusaSlicer: se non c'e', lo si installa ora
    $installed = Find-SliceSealInstalledBundle
    if (-not $installed) {
        Write-SliceSealLog "plugin non trovato: installazione automatica"
        & (Join-Path $PSScriptRoot 'installa.ps1') -NoShortcuts | Out-Null
        $installed = Find-SliceSealInstalledBundle
        if (-not $installed) {
            throw "Non trovo PrusaSlicer 3 su questo PC.`nApri PrusaSlicer 3 almeno una volta, poi riprova."
        }
    }
    Write-SliceSealLog "plugin installato: $installed"
    $targets = @((Join-Path $script:BundleDir 'loghi'), (Join-Path $installed 'loghi'))

    foreach ($loghi in $targets) {
        $dir = Join-Path $loghi $name
        if (Test-Path $dir) { Remove-Item -Recurse -Force $dir }
        New-Item -ItemType Directory -Force $dir | Out-Null
        foreach ($w in $widths) {
            $h = [math]::Round($w * $aspect, 3).ToString($inv)
            $newTag = $cleanTag -replace '^<svg\b', "<svg width=""$($w)mm"" height=""$($h)mm"" viewBox=""$viewBox"" fill=""#000000"""
            $content = $svg.Substring(0, $open.Index) + $newTag + $svg.Substring($open.Index + $open.Length)
            [IO.File]::WriteAllText((Join-Path $dir ('w{0:000}.svg' -f $w)), $content, $utf8)
        }
        $index = @(
            '-- Generato da scripts/trascina.ps1: NON modificare a mano.',
            'return {',
            "    source = ""$name.svg"",",
            "    aspect = $($aspect.ToString('0.00000', $inv)),",
            "    widths = { $($widths -join ', ') },",
            '}',
            ''
        ) -join "`n"
        [IO.File]::WriteAllText((Join-Path $dir 'indice.lua'), $index, $utf8)
        $default = "-- Logo usato quando nel campo Logo c'e' ""auto"" (scripts/trascina.ps1).`nreturn { name = ""$name"" }`n"
        [IO.File]::WriteAllText((Join-Path $loghi 'predefinito.lua'), $default, $utf8)
    }

    # copia dell'SVG originale, per poterlo ripreparare in futuro
    $sources = Join-Path $script:RepoRoot 'loghi'
    New-Item -ItemType Directory -Force $sources | Out-Null
    $copy = Join-Path $sources "$name.svg"
    if ((Resolve-Path -LiteralPath $Path).Path -ne $copy) { Copy-Item -LiteralPath $Path $copy -Force }

    Write-SliceSealLog "logo pronto: $name"
    return @{ Name = $name; Aspect = $aspect; Warning = $warning }
}
