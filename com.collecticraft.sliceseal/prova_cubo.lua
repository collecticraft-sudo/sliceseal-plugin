info = {
    id = "prova_cubo",
    type = "project.plugin",
    title = "SliceSeal - Prova su cubo",
    menu = "SliceSeal/Prova su cubo",
    params = {
        { name = "text",        label = "Testo (| = nuova riga)",  type = "string", default = "by Your Name" },
        { name = "logo",        label = "Logo (auto = il tuo logo, vuoto = nessuno)", type = "string", default = "auto" },
        { name = "logo_width",  label = "Larghezza logo [mm]",     type = "float",  default = 40 },
        { name = "line_height", label = "Altezza carattere [mm]",  type = "float",  default = 8 },
    }
}

-- Cubo di prova: abbastanza grande per logo + due righe, abbastanza piccolo da fare lo slice in pochi secondi.
local SIZE_XY = 80
local SIZE_Z = 40

local function test_cube(opts)
    local tn = require("sliceseal")

    -- make_cube va da (0,0,0) a (SIZE_XY, SIZE_XY, SIZE_Z)
    local volumes = tn.build {
        text = opts.text,
        line_height = tn.number(opts.line_height, "Altezza carattere", 1),
        logo = opts.logo,
        logo_width = tn.number(opts.logo_width, "Larghezza logo", 5),
        center = { x = SIZE_XY / 2, y = SIZE_XY / 2 },
        band_min = tn.WALL,
        band_max = SIZE_Z - tn.WALL,
        wall = tn.WALL,
        max_w = SIZE_XY - 2 * tn.WALL,
        max_h = SIZE_XY - 2 * tn.WALL,
    }

    api.project:add_object {
        mesh = api.make_cube(SIZE_XY, SIZE_XY, SIZE_Z),
        other_volumes = volumes,
    }
end

function execute(opts)
    require("sliceseal").run(test_cube, opts)
end
