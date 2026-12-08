-- Ordinary-Deer ice texture choreography only. No geometry, damage or new movement.
local G = rawget(_G, "GLOBAL") or _G
local M = {}
function M.layout(wave)
    local out = {}
    local function add(r, a, size, hero, index)
        out[#out + 1] = {
            x = math.cos(a) * r,
            z = math.sin(a) * r,
            r = r,
            angle = a,
            size = size,
            hero = hero,
            variation = index % 4 + 1,
        }
    end
    -- Low inner rim preserves the eye. Outer crystals form irregular clumps,
    -- not a stack of uniform circles or a screen-space overlay.
    for i = 0, 15 do
        add(6.5 + (i % 3) * 0.25, i * math.pi / 8, 0.85 + (i % 4) * 0.12, false, i)
    end
    for i = 0, 207 do
        local r = math.sqrt(9 * 9 + (35 * 35 - 9 * 9) * (i + 0.5) / 208)
        local a = i * 2.3999632297 + (wave - 1) * 0.37 + math.sin(i * 0.73) * 0.13
        local scale = 1.25 + (r - 9) / 26 * 1.35 + (i % 5) * 0.12
        add(r, a, scale, false, i)
    end
    for i = 0, 11 do
        local a = i * 2.3999632297 + 0.6
        local r = 15 + (i % 4) * 5.2
        add(r, a, 3.4 + (i % 3) * 0.45, true, i)
        add(r + 1.1, a + 0.045, 1.8, false, i + 1)
    end
    return out
end
local function spawn(c, name, x, z, size, rotation)
    local s = c.m7
    if not s then
        return nil
    end
    local e = G.SpawnPrefab(name)
    if e then
        e.Transform:SetPosition(s.o.x + x, 0, s.o.z + z)
        e.Transform:SetScale(size * 0.92, size * 1.08, size * 0.92)
        if rotation then
            e.Transform:SetRotation(rotation)
        end
        e._asc_deer_m7_owner = c.inst.GUID
        e._asc_deer_m7_cast = s.seq
        e._asc_deer_m7_phase = s.phase
        s.fx[#s.fx + 1] = e
    end
    return e
end
function M.warn(c)
    local s = c.m7
    s.final_warn = {}
    for i = 0, 47 do
        local r = math.sqrt(7 * 7 + (34 * 34 - 7 * 7) * (i + 0.5) / 48)
        local a = i * 2.3999632297
        local e = spawn(c, "asc_deer_m7_final_bud", math.cos(a) * r, math.sin(a) * r, 0.42 + (i % 3) * 0.10)
        if e then
            s.final_warn[#s.final_warn + 1] = e
        end
    end
    c:Trace("m7-final-visual-warning", { original_ice = true, count = 48, geometry_unchanged = true })
end
function M.strike(c, wave)
    local s = c.m7
    for _, e in ipairs(s.final_warn or {}) do
        if e:IsValid() then
            e:Remove()
        end
    end
    s.final_warn = nil
    local points = M.layout(wave)
    for _, p in ipairs(points) do
        spawn(c, "asc_deer_m7_final_ice" .. p.variation, p.x, p.z, p.size, -p.angle * 180 / math.pi)
    end
    -- Brief impact only; no persistent central blizzard obscuring the player.
    if G.ShakeAllCameras and G.CAMERASHAKE then
        G.ShakeAllCameras(G.CAMERASHAKE.VERTICAL, 0.4, 0.035, 0.65, c.inst, 40)
    end
    if c.inst.SoundEmitter then
        c.inst.SoundEmitter:PlaySound("dontstarve/creatures/deerclops/ice_small", nil, 0.8)
    end
    c:Trace(
        "m7-final-visual-peak",
        { wave = wave, count = #points, hero_peaks = 12, solid_original_ice = true, geometry_unchanged = true }
    )
end
return M
