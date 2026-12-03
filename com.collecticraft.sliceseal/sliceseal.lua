-- SliceSeal: modulo comune.
-- Costruisce i volumi negativi della firma (logo SVG + righe di testo) completamente
-- chiusi dentro un solido. Ogni elemento sta a un'altezza diversa: il logo in alto,
-- poi le righe di testo. Da fuori il pezzo e' pieno; la firma si vede solo nello slice.
--
-- Nessuna chiamata ad `api` al livello principale: PrusaSlicer valuta questo file anche
-- durante la scansione dei plugin, quando `api` non esiste.

local M = {}

-- Valori automatici (non esposti nella finestra del plugin).
-- Se cambiano, vanno cambiati anche in tools/profilo_stl.js e i profili rigenerati.
M.DEPTH = 3.0          -- spessore di ogni elemento scavato [mm]
M.WALL = 3.0           -- materiale minimo attorno alla firma [mm]
local MIN_GAP = 1.0    -- materiale minimo tra due elementi sovrapposti [mm]
local WIDE_BAND = 0.8  -- la firma si distribuisce dove il modello e' largo almeno l'80% del massimo
local MAX_FIT_ITERATIONS = 8
local PROFILE_FORMAT = 2

local function log(msg)
    print("[SliceSeal] " .. msg)
end
M.log = log

-- Valida un parametro numerico del dialogo.
function M.number(value, label, min_value)
    local n = tonumber(value)
    if n == nil then
        error(label .. ": valore non numerico", 0)
    end
    if min_value ~= nil and n < min_value then
        error(label .. ": deve essere almeno " .. min_value, 0)
    end
    return n
end

function M.trim(s)
    return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

-- "RIGA 1|RIGA 2" -> { "RIGA 1", "RIGA 2" }
local function split_lines(text)
    local lines = {}
    for part in (tostring(text or "") .. "|"):gmatch("(.-)|") do
        part = M.trim(part)
        if part ~= "" then
            lines[#lines + 1] = part
        end
    end
    return lines
end

local function measure(mesh)
    local b = mesh:bounds()
    return { mesh = mesh, b = b, w = b.max_x - b.min_x, h = b.max_y - b.min_y, t = b.max_z - b.min_z }
end

---------------------------------------------------------------------------
-- Errori visibili
-- In PrusaSlicer 3.0.0-alpha11 gli errori dei plugin finiscono solo nel log: premendo Run
-- sembrerebbe non succedere nulla. SliceSeal mette invece sul piano una scritta 3D con il
-- messaggio (da cancellare dopo averla letta).

local function wrap(text, width)
    local out, line = {}, ""
    for word in text:gmatch("%S+") do
        if #line > 0 and #line + 1 + #word > width then
            out[#out + 1] = line
            line = word
        else
            line = (#line > 0) and (line .. " " .. word) or word
        end
    end
    if #line > 0 then out[#out + 1] = line end
    return table.concat(out, "\n")
end

local function show_error(message)
    local ok = pcall(function()
        local mesh = api.emboss_text {
            font = api.get_default_font(),
            text = "SliceSeal - ERRORE\n" .. wrap(message, 36),
            line_height = 6,
        }
        -- appoggiata sul piano: il testo di PrusaSlicer nasce sotto Z 0
        api.project:add_object { mesh = mesh, translate = { z = -mesh:bounds().min_z } }
    end)
    if not ok then
        log("impossibile mostrare l'errore nella scena")
    end
end

-- Esegue un comando: in caso di errore lo scrive nel log e lo mostra sul piano.
function M.run(fn, opts)
    local ok, err = pcall(fn, opts)
    if ok then
        return
    end
    local message = tostring(err):gsub("^.-%.lua:%d+: ", "")
    log("ERRORE: " .. message)
    show_error(message)
end

---------------------------------------------------------------------------
-- Spazio disponibile nel modello

-- Profilo sezioni (tools/profilo_stl.js, formato 2): per ogni quota e altezza di elemento
-- contiene la larghezza utile e il centro XY, con spessore e parete gia' considerati.
function M.check_profile(profile, name)
    if type(profile) ~= "table" or profile.widths == nil then
        return nil
    end
    if profile.format ~= PROFILE_FORMAT or profile.cx == nil
        or profile.depth ~= M.DEPTH or profile.wall ~= M.WALL then
        log("profilo sezioni di " .. name .. " non aggiornato: ritrascina il modello sull'icona SliceSeal")
        return nil
    end
    return profile
end

local function profile_column(p, h)
    for k, ph in ipairs(p.heights) do
        if ph + 1e-6 >= h then
            return k
        end
    end
    return nil
end

local function profile_row(p, z)
    local r = math.floor(z / p.z_step + 0.5) + 1
    if r < 1 or r > #p.widths then
        return nil
    end
    return r
end

-- Un elemento w x h centrato alla quota z sta nel solido? Restituisce anche il centro XY.
local function fits(o, w, h, z)
    local p = o.profile
    if p ~= nil then
        local j, r = profile_column(p, h), profile_row(p, z)
        if j == nil or r == nil or p.widths[r][j] + 1e-6 < w then
            return false
        end
        return true, { x = o.origin.x + p.cx[r][j], y = o.origin.y + p.cy[r][j] }
    end
    if (o.max_w ~= nil and w > o.max_w) or (o.max_h ~= nil and h > o.max_h) then
        return false
    end
    return true, o.center
end

-- Fattore (<= 1) per cui scalare w x h perche' stia nel solido alla quota z.
local function fit_factor(o, w, h, z)
    if fits(o, w, h, z) then
        return 1.0
    end
    local lo, hi = 0.0, 1.0
    for _ = 1, 20 do
        local mid = (lo + hi) / 2
        if fits(o, w * mid, h * mid, z) then lo = mid else hi = mid end
    end
    return lo
end

-- Fascia Z in cui distribuire la firma: la zona piu' larga del modello per l'elemento piu' alto.
local function signature_band(o, depth, item_h)
    local lo_limit = o.band_min + depth / 2
    local hi_limit = o.band_max - depth / 2
    if hi_limit < lo_limit then
        error(string.format("Modello troppo basso: servono almeno %.0f mm di altezza", depth + 2 * o.wall), 0)
    end
    local p = o.profile
    if p == nil then
        local span = hi_limit - lo_limit
        return lo_limit + 0.2 * span, hi_limit - 0.2 * span, (lo_limit + hi_limit) / 2
    end

    local function row_z(r) return (r - 1) * p.z_step end
    local function best_row(j)
        local best, best_w = nil, 0
        for r = 1, #p.widths do
            local z = row_z(r)
            if z >= lo_limit and z <= hi_limit and p.widths[r][j] > best_w then
                best, best_w = r, p.widths[r][j]
            end
        end
        return best, best_w
    end

    -- colonna per l'elemento piu' alto; se in quella colonna non c'e' spazio, la piu' bassa
    local j = profile_column(p, item_h) or #p.heights
    local best, best_w = best_row(j)
    if best == nil then
        j = 1
        best, best_w = best_row(j)
    end
    if best == nil then
        error("Il modello non ha spazio per una firma: servono almeno 3 mm di materiale pieno intorno (modello cavo o troppo sottile?)", 0)
    end
    local r0, r1 = best, best
    while r0 > 1 and p.widths[r0 - 1][j] >= WIDE_BAND * best_w and row_z(r0 - 1) >= lo_limit do r0 = r0 - 1 end
    while r1 < #p.widths and p.widths[r1 + 1][j] >= WIDE_BAND * best_w and row_z(r1 + 1) <= hi_limit do r1 = r1 + 1 end
    return row_z(r0), row_z(r1), row_z(best)
end

-- Quote Z (centri) degli elementi, dal primo (in alto) all'ultimo.
local function item_centers(count, depth, item_h, o)
    local lo, hi, best = signature_band(o, depth, item_h)
    local lo_limit, hi_limit = o.band_min + depth / 2, o.band_max - depth / 2
    local p = o.profile
    -- con il profilo le quote coincidono con le sue righe (passo 1 mm) e restano nella zona utilizzabile
    local s = p and p.z_step or 0
    if p ~= nil then
        local first, last
        for r = 1, #p.widths do
            if p.widths[r][1] > 0 then
                first = first or r
                last = r
            end
        end
        if first ~= nil then
            lo_limit = math.max(lo_limit, (first - 1) * s)
            hi_limit = math.min(hi_limit, (last - 1) * s)
        end
        lo_limit = math.ceil(lo_limit / s - 1e-9) * s
        hi_limit = math.floor(hi_limit / s + 1e-9) * s
        lo = math.min(math.max(math.ceil(lo / s - 1e-9) * s, lo_limit), hi_limit)
        hi = math.max(math.min(math.floor(hi / s + 1e-9) * s, hi_limit), lo_limit)
        best = math.min(math.max(math.floor(best / s + 0.5) * s, lo_limit), hi_limit)
    end
    if count == 1 then
        return { best }
    end

    local gap = depth + MIN_GAP
    if p ~= nil then
        gap = math.ceil(gap / s - 1e-9) * s
    end
    local needed = (count - 1) * gap
    if hi - lo < needed then
        if hi_limit - lo_limit < needed then
            error(string.format("%d elementi (logo + righe di testo) non entrano in altezza in questo modello: usa meno righe o togli il logo", count), 0)
        end
        local mid = (lo + hi) / 2
        lo = math.max(lo_limit, math.min(mid - needed / 2, hi_limit - needed))
        if p ~= nil then
            lo = math.ceil(lo / s - 1e-9) * s
            if lo + needed > hi_limit then lo = hi_limit - needed end
        end
        hi = lo + needed
    end
    local step = (hi - lo) / (count - 1)
    if p ~= nil then
        step = math.floor(step / s + 1e-9) * s
    end
    local centers = {}
    for i = 0, count - 1 do
        centers[#centers + 1] = hi - i * step
    end
    return centers
end

---------------------------------------------------------------------------
-- Logo SVG

-- Il plugin non puo' scalare le mesh: scripts/logo.ps1 salva il logo in piu' larghezze.
local function load_logo_index(name)
    local ok, index = pcall(require, "loghi/" .. name .. "/indice")
    if not ok or type(index) ~= "table" or index.widths == nil then
        error("Logo '" .. name .. "' non trovato: trascina il suo SVG sull'icona 'SliceSeal - trascina qui' oppure scrivi auto", 0)
    end
    return index
end

-- Campo Logo: "auto" = ultimo logo trascinato sull'icona (loghi/predefinito.lua), vuoto = nessun logo.
function M.resolve_logo(value)
    local logo = M.trim(value)
    if logo:lower() ~= "auto" then
        return logo
    end
    local ok, default = pcall(require, "loghi/predefinito")
    if not ok or type(default) ~= "table" or type(default.name) ~= "string" or default.name == "" then
        error("Nessun logo personale: trascina il file SVG del tuo logo sull'icona 'SliceSeal - trascina qui' sul desktop, oppure lascia vuoto il campo Logo", 0)
    end
    log("logo automatico: " .. default.name)
    return default.name
end

local function logo_mesh(name, nominal)
    local mesh = api.emboss_svg(string.format("loghi/%s/w%03d.svg", name, nominal), M.DEPTH)
    local m = measure(mesh)
    if m.w <= 0 or m.h <= 0 or m.t <= 0 then
        error("Impossibile leggere il logo '" .. name .. "': l'SVG deve avere forme piene", 0)
    end
    return m
end

-- La larghezza piu' grande <= richiesta che sta nel solido alla quota z.
local function build_logo(name, requested, z, o)
    local index = load_logo_index(name)
    local widths = index.widths
    local tried_any = false
    for i = #widths, 1, -1 do
        local nominal = widths[i]
        -- scarta subito le misure che non possono entrare (senza caricare l'SVG)
        if nominal <= requested + 1e-6 and fits(o, nominal, nominal * index.aspect, z) then
            tried_any = true
            local m = logo_mesh(name, nominal)
            local ok, center = fits(o, m.w, m.h, z)
            if ok then
                if nominal < requested then
                    log(string.format("logo ridotto da %.0f a %d mm per stare nel modello", requested, nominal))
                end
                return m, center
            end
        end
    end
    error(string.format("Il logo non entra in questo modello nemmeno alla misura minima (%d mm): il modello e' troppo piccolo o sottile. Lascia vuoto il campo Logo per firmare solo con il testo", widths[1]), 0)
end

---------------------------------------------------------------------------
-- Volumi

local function centered(m)
    m.mesh:translate(
        -(m.b.min_x + m.b.max_x) / 2,
        -(m.b.min_y + m.b.max_y) / 2,
        -(m.b.min_z + m.b.max_z) / 2
    )
    return m.mesh
end

-- Un elemento spesso M.DEPTH. Il testo di PrusaSlicer e' sempre ~1 mm (alpha11 ignora
-- `depth`): si impilano copie che si sovrappongono (mai facce complanari, che rendono
-- fragile la sottrazione booleana dell'export STL).
local function add_item(volumes, m, center, z)
    local mesh = centered(m)
    local copies = 1
    if M.DEPTH > m.t + 1e-6 then
        copies = math.ceil(M.DEPTH / m.t) + 1
    end
    local step = copies > 1 and (M.DEPTH - m.t) / (copies - 1) or 0
    local first_z = z - M.DEPTH / 2 + m.t / 2
    for c = 0, copies - 1 do
        volumes[#volumes + 1] = {
            mesh = mesh,
            type = VolumeType.Negative,
            translate = { x = center.x, y = center.y, z = first_z + c * step },
        }
    end
    return copies
end

--[[
Costruisce i volumi negativi della firma.

o = {
    text        = string?, righe separate da "|"
    line_height = number,  altezza del carattere [mm]
    logo        = string?, nome del logo preparato (vuoto = nessun logo)
    logo_width  = number,  larghezza desiderata del logo [mm]
    center      = {x, y},  centro XY (solidi semplici / modelli senza profilo)
    origin      = {x, y},  minimo dell'ingombro XY del modello (riferimento del profilo)
    band_min, band_max = number, limiti Z assoluti gia' al netto della parete
    wall        = number,
    max_w, max_h = number?, ingombro XY massimo (solidi semplici / modelli senza profilo)
    profile     = table?,  profilo sezioni del modello STL (formato 2)
}
]]
function M.build(o)
    local lines = split_lines(o.text)
    local logo = M.resolve_logo(o.logo)
    local count = #lines + (logo ~= "" and 1 or 0)
    if count == 0 then
        error("Niente da inserire: scrivi un testo o indica un logo", 0)
    end

    -- altezza (in Y) dell'elemento piu' alto, per scegliere la zona del modello abbastanza larga
    local item_h = #lines > 0 and o.line_height * 1.2 or 0
    if logo ~= "" then
        item_h = math.max(item_h, o.logo_width * load_logo_index(logo).aspect)
    end

    local centers = item_centers(count, M.DEPTH, item_h, o)
    local volumes = {}
    local k = 1

    if logo ~= "" then
        local m, center = build_logo(logo, o.logo_width, centers[k], o)
        add_item(volumes, m, center, centers[k])
        log(string.format("logo '%s': %.1f x %.1f mm a Z %.1f mm", logo, m.w, m.h, centers[k]))
        k = k + 1
    end

    if #lines > 0 then
        local font = api.get_default_font()
        local line_height = o.line_height
        local function emboss_all(lh)
            local out = {}
            for i, line in ipairs(lines) do
                local m = measure(api.emboss_text { font = font, text = line, line_height = lh })
                if m.w <= 0 or m.h <= 0 or m.t <= 0 then
                    error("Impossibile generare la riga '" .. line .. "'", 0)
                end
                out[i] = m
            end
            return out
        end
        local function worst(meshes)
            local f = 1.0
            for i, m in ipairs(meshes) do
                f = math.min(f, fit_factor(o, m.w, m.h, centers[k + i - 1]))
            end
            return f
        end

        -- stessa altezza carattere per tutte le righe, ridotta finche' ognuna sta alla sua quota
        local meshes = emboss_all(line_height)
        local f = worst(meshes)
        local iterations = 0
        while f < 0.999 and f > 0.02 and iterations < MAX_FIT_ITERATIONS do
            line_height = line_height * f * 0.98
            meshes = emboss_all(line_height)
            f = worst(meshes)
            iterations = iterations + 1
        end
        if f < 0.999 then
            error("Il testo non entra nel modello: accorcia le righe, usa meno righe o riduci l'altezza del carattere", 0)
        end
        if line_height < o.line_height then
            log(string.format("altezza carattere ridotta da %.1f a %.1f mm", o.line_height, line_height))
        end
        for i, m in ipairs(meshes) do
            local z = centers[k + i - 1]
            local _, center = fits(o, m.w, m.h, z)
            local copies = add_item(volumes, m, center, z)
            log(string.format("riga %d '%s': %.1f x %.1f mm a Z %.1f mm (%d strati)", i, lines[i], m.w, m.h, z, copies))
        end
    end

    log(string.format("firma pronta: %d elementi, %d volumi negativi", count, #volumes))
    return volumes
end

return M
