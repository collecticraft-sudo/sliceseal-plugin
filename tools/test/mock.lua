-- API PrusaSlicer simulata per testare la logica del plugin senza PrusaSlicer.
local PLUGIN = ...
package.path = PLUGIN .. "/?.lua"
VolumeType = { Solid = 1, Negative = 2, Modifier = 3 }

local function mesh(minx, miny, minz, maxx, maxy, maxz, kind)
  local m = { b = { min_x = minx, min_y = miny, min_z = minz, max_x = maxx, max_y = maxy, max_z = maxz }, kind = kind }
  function m:bounds() return self.b end
  function m:translate(x, y, z)
    local b = self.b
    b.min_x, b.max_x = b.min_x + x, b.max_x + x
    b.min_y, b.max_y = b.min_y + y, b.max_y + y
    b.min_z, b.max_z = b.min_z + z, b.max_z + z
  end
  return m
end

-- Font.name in alpha11 e' di sola scrittura: leggerlo genera un errore.
local function font() return setmetatable({}, { __index = function() error("sol: cannot read from a writeonly property") end }) end

api = {
  get_default_font = font,
  get_font = font,
  emboss_text = function(o)
    local lh = o.line_height or 10
    return mesh(3, -2, 0, 3 + 0.62 * lh * #o.text, -2 + lh * 1.1, 1.0, "text")
  end,
  emboss_svg = function(path, depth)
    local name, w = path:match("^loghi/([^/]+)/w(%d+)%.svg$")
    assert(name, "percorso logo inatteso: " .. path)
    local index = dofile(PLUGIN .. "/loghi/" .. name .. "/indice.lua")
    w = tonumber(w)
    return mesh(0, 0, -depth, w, w * index.aspect, 0, "svg")
  end,
  make_cube = function(x, y, z) return mesh(0, 0, 0, x, y, z, "cube") end,
  load_stl = function(p)
    local name = p:match("^modelli/(.+)%.[Ss][Tt][Ll]$")
    if not name then error("Cannot safely load file: " .. p) end
    local _, err = loadfile(PLUGIN .. "/" .. p)
    if err and err:find("cannot open") then error("Cannot load file: " .. p) end
    local ok, prof = pcall(dofile, PLUGIN .. "/modelli/" .. name .. "_profilo.lua")
    local s = (ok and prof.size) or { 200, 128.09, 180.48 }
    return mesh(0, 0, 0, s[1], s[2], s[3], "stl")
  end,
  project = { add_object = function(self, def) LAST = def end },
}
