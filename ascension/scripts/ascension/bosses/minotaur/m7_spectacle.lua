-- tracking, secondary damage, hidden routes or environmental destruction.
local G = rawget(_G, "GLOBAL") or _G
local Geo = require("ascension.bosses.minotaur.m7_geometry")
local M = {}
local function spawn(c, x, z, kind, scale)
    local v = c:FX(x, z, "asc_mino_m7_" .. kind .. "_fx")
    if not v then
        c:Abort("missing-cataclysm-fx:" .. kind)
        return
    end
    if scale then
        v.Transform:SetScale(scale, scale, scale)
    end
    return v
end
local function relief_margin(c, x, z, margin)
    if c.phase == 1 and x > 0.5 - margin and x < 3.5 + margin and z > 3.5 - margin and z < 7 + margin then
        return false
    end
    if c.phase == 2 and x > 0.5 - margin and x < 3.5 + margin and z > -7 - margin and z < 7 + margin then
        return false
    end
    if c.phase >= 3 and (x - 6) ^ 2 + (z + 12) ^ 2 < (1.5 + margin) ^ 2 then
        return false
    end
    return true
end
M.safe_visual = relief_margin
local function scatter(c, pulse, count, radius, kind, cx, margin)
    local emitted = 0
    cx = cx or 0
    margin = margin or 2
    -- Golden-angle scatter breaks the former regular spike lattice.
    for n = 1, count * 2 do
        local r = radius * math.sqrt(((n * 37) % count + 0.5) / count)
        local a = n * 2.3999632297287 + c.phase * 0.37
        local x, z = cx + r * math.cos(a), r * math.sin(a)
        if Geo.danger(c, Geo.world(c, x, z), 0, pulse) and relief_margin(c, x, z, margin) then
            spawn(c, x, z, kind)
            emitted = emitted + 1
            if emitted >= count then
                break
            end
        end
    end
    return emitted
end
function M.phase(c)
    c.spectacle_trail = -1
    if c.phase == 1 then
        -- The horn awakens buried supports: large dark slabs, mineral seams,
        -- pale dust and two local energy vortices around the planted body.
        scatter(c, "p1a", 10, 16, "slab", 0, 4)
        scatter(c, "p1a", 18, 17, "fissure", 0, 2)
        spawn(c, -2, -3, "summon", 1.25)
        spawn(c, -3, 2, "dust", 3)
    elseif c.phase == 2 then
        spawn(c, 0, -2.8, "collapse", 1.3)
        spawn(c, 0, 2.8, "dust", 2.5)
    elseif c.phase == 3 then
        spawn(c, 6, 0, "summon", 1.7)
        scatter(c, "p31", 8, 4, "debris", 6, 3)
    else
        -- Wide mineral fractures begin charging before the visible skyfall.
        scatter(c, "p4a", 30, 32, "fissure", 0, 4)
        spawn(c, 6, 0, "summon", 2.2)
    end
end
function M.tick(c, t)
    if c.phase == 2 then
        local u = t - 4.8
        if u >= 1 and u < 3 then
            local n = math.floor((u - 1) / 0.28)
            if n ~= c.spectacle_trail then
                c.spectacle_trail = n
                local wx, _, wz = c.inst.Transform:GetWorldPosition()
                local x = Geo.localpoint(c, { x = wx, z = wz })
                spawn(c, x, 2.8, "dust", 2)
                spawn(c, x, -2.8, "rubble", 0.45)
            end
        end
    elseif c.phase == 4 then
        local u = t - 16.4
        for n, at in ipairs({ 0.25, 4.5 }) do
            local id = "skyfall" .. n
            if u >= at and not c.fired[id] then
                c.fired[id] = true
                scatter(c, "p4a", 18, 31, "meteor", 0, 5)
                scatter(c, "p4a", 26, 32, "debris", 0, 4)
            end
        end
    end
end
function M.pulse(c, id)
    local phase = c.phase
    if phase == 1 then
        scatter(c, id, 10, 17, "slab", 0, 4)
        scatter(c, id, 22, 18, "dust", 0, 3)
        spawn(c, 0, 0, "ring", 1.44)
    elseif phase == 2 then
        scatter(c, id, 18, 18, "crystal", 0, 3)
        scatter(c, id, 16, 18, "collapse", 0, 3)
        scatter(c, id, 18, 18, "fissure", 0, 2)
    elseif phase == 3 then
        local n = tonumber(id:sub(-1))
        local r = ({ 4, 9, 11 })[n]
        scatter(c, id, 8 + n * 3, r, "boulder", 6, 3)
        scatter(c, id, 12 + n * 3, r, "collapse", 6, 3)
        spawn(c, 6, 0, "ring", r / 12.5)
    else
        scatter(c, id, 24, 32, "slab", 0, 5)
        scatter(c, id, 30, 33, "blast", 0, 4)
        scatter(c, id, 24, 33, "collapse", 0, 4)
        scatter(c, id, 32, 33, "dust", 0, 4)
        scatter(c, id, 28, 33, "fissure", 0, 3)
        spawn(c, 0, 0, "ring", 2.72)
        spawn(c, 6, 0, "summon", 2.5)
    end
    c.inst.SoundEmitter:PlaySound("ancientguardian_rework/environment/pillar_break")
    local shake, modes = G.rawget(G, "ShakeAllCameras"), G.rawget(G, "CAMERASHAKE")
    if phase >= 3 and shake and modes then
        shake(modes.VERTICAL, 0.5, 0.05, phase == 4 and 0.22 or 0.1, c.inst, 40)
    end
    c:Trace("cataclysm-layer", { pulse = id, resources = #c.fx, phase = phase })
end
return M
