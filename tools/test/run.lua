local TOOLS, PLUGIN, CMD, OVERRIDES = ...
loadfile(TOOLS.."/mock.lua")(PLUGIN)
dofile(PLUGIN.."/"..CMD..".lua")
local opts = {}
for _, p in ipairs(info.params) do opts[p.name] = p.default end
for k, v in string.gmatch(OVERRIDES or "", "([%w_]+)=([^;]*)") do
  if v == "true" then opts[k] = true elseif v == "false" then opts[k] = false else opts[k] = tonumber(v) or v end
end
LAST = nil
local ok, err = pcall(execute, opts)
if not ok then print("ERROR: " .. tostring(err)); return end
if LAST == nil then print(CMD .. ": no object added")
elseif LAST.other_volumes == nil then print(CMD .. ": added an ERROR OBJECT (text on the bed)")
else print(CMD .. ": " .. #LAST.other_volumes .. " negative volumes") end
