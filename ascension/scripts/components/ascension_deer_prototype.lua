-- Ordinary engine component lifecycle; gameplay/presentation remains isolated.
local Adapter = require("ascension.bosses.deerclops.adapter")
local G = rawget(_G, "GLOBAL") or _G
local Component = G.Class(function(self, inst)
    Adapter.initialize(self, inst)
end)
for name, fn in pairs(Adapter.methods) do
    if name ~= "__index" then
        Component[name] = fn
    end
end
return Component
