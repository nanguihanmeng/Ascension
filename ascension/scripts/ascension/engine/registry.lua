-- Official Boss prefab registration and noncombat exclusions.
local catalog = require("ascension.catalog")
local M = {}

local by_prefab = nil
local function ensure()
    if by_prefab ~= nil then
        return
    end
    by_prefab = {}
    for _, b in ipairs(catalog.BOSSES) do
        by_prefab[b.prefab] = b
    end
end

function M.entry_for_prefab(prefab)
    ensure()
    return by_prefab[prefab]
end

--- Every official prefab the Mod attaches a boss component to.
function M.boss_prefabs()
    ensure()
    local out = {}
    for prefab in pairs(by_prefab) do
        table.insert(out, prefab)
    end
    table.sort(out)
    return out
end

function M.activation(prefab)
    if prefab == "stalker_forest" then
        return "nonattacking"
    end
    return "always"
end

function M.is_noncombat_body(prefab)
    return prefab == "sharkboi_water"
end

return M
