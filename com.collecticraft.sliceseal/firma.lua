info = {
    id = "firma",
    type = "project.plugin",
    title = "SliceSeal - Firma modello STL",
    menu = "SliceSeal/Firma modello STL",
    params = {
        { name = "file",        label = "Modello (auto = ultimo trascinato)", type = "string", default = "auto" },
        { name = "text",        label = "Testo (| = nuova riga)",        type = "string", default = "by Your Name" },
        { name = "logo",        label = "Logo (auto = il tuo logo, vuoto = nessuno)", type = "string", default = "auto" },
        { name = "logo_width",  label = "Larghezza logo [mm]",           type = "float",  default = 60 },
        { name = "line_height", label = "Altezza carattere [mm]",        type = "float",  default = 15 },
    }
}

-- Profilo sezioni del modello: modelli/<nome>_profilo.lua (creato quando trascini il modello sull'icona SliceSeal).
local function load_profile(tn, stl_file)
    local module = "modelli/" .. stl_file:gsub("%.[Ss][Tt][Ll]$", "") .. "_profilo"
    local ok, profile = pcall(require, module)
    if ok then
        profile = tn.check_profile(profile, stl_file)
        if profile ~= nil then
            return profile
        end
    else
            tn.log("nessun profilo sezioni per " .. stl_file .. ": trascina il modello sull'icona SliceSeal")
    end
    tn.log("uso un margine prudente: firma centrata, al massimo il 60% dell'ingombro")
    return nil
end

-- Modelli disponibili (modelli/elenco.lua, aggiornato da tools/aggiungi_modello.js), per i messaggi di errore.
local function available_models()
    local ok, list = pcall(require, "modelli/elenco")
    if ok and type(list) == "table" and #list > 0 then
        return table.concat(list, ", ")
    end
    return nil
end

-- Campo Modello: "auto" = ultimo modello trascinato sull'icona (modelli/attivo.lua), altrimenti un nome di file.
local function resolve_model(tn, value)
    local file = tn.trim(value)
    if file == "" or file:lower() == "auto" then
        local ok, active = pcall(require, "modelli/attivo")
        if not ok or type(active) ~= "table" or type(active.file) ~= "string" or active.file == "" then
            error("Nessun modello: trascina il file STL (o il progetto .3mf salvato da PrusaSlicer) sull'icona 'SliceSeal - trascina qui' sul desktop", 0)
        end
        tn.log("modello automatico: " .. active.file)
        return active.file
    end
    if not file:lower():match("%.stl$") then
        file = file .. ".stl"
    end
    return file
end

local function sign(opts)
    local tn = require("sliceseal")

    local file = resolve_model(tn, opts.file)

    -- Tutto cio' che puo' fallire avviene prima di toccare il progetto (l'esecuzione non e' transazionale).
    local ok, model = pcall(api.load_stl, "modelli/" .. file)
    if not ok then
        local list = available_models()
        error("Modello '" .. file .. "' non trovato. Trascinalo sull'icona 'SliceSeal - trascina qui' e lascia auto"
            .. (list and (". Disponibili: " .. list) or ""), 0)
    end
    local b = model:bounds()
    local height = b.max_z - b.min_z
    local profile = load_profile(tn, file)

    -- Il modello viene appoggiato sul piano (Z da 0 a height). I volumi negativi usano le
    -- coordinate dell'oggetto: X/Y restano quelle dell'STL, Z parte da 0.
    local volumes = tn.build {
        text = opts.text,
        line_height = tn.number(opts.line_height, "Altezza carattere", 1),
        logo = opts.logo,
        logo_width = tn.number(opts.logo_width, "Larghezza logo", 5),
        center = { x = (b.min_x + b.max_x) / 2, y = (b.min_y + b.max_y) / 2 },
        origin = { x = b.min_x, y = b.min_y },
        band_min = tn.WALL,
        band_max = height - tn.WALL,
        wall = tn.WALL,
        profile = profile,
        max_w = profile == nil and (b.max_x - b.min_x) * 0.6 or nil,
        max_h = profile == nil and (b.max_y - b.min_y) * 0.6 or nil,
    }

    api.project:add_object {
        mesh = model,
        translate = { z = -b.min_z },
        other_volumes = volumes,
    }
end

function execute(opts)
    require("sliceseal").run(sign, opts)
end
