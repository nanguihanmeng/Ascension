-- Main-owned native-art composition for the fixed catastrophe footprint.
local G = rawget(_G, "GLOBAL") or _G
local Field = require("ascension.bosses.mutateddeerclops.m7_field")
local Palette = require("ascension.bosses.mutateddeerclops.m7_palette")
local M = {}
local function valid(v)
    return v and v:IsValid()
end
local function remove(v)
    if valid(v) then
        v:Remove()
    end
end
local function noise(x, z)
    return (math.sin(x * 127.1 + z * 311.7) * 43758.5453) % 1
end
local function effect(spec, x, z, loop)
    local v = G.CreateEntity()
    v.entity:AddTransform()
    v.entity:AddAnimState()
    v:AddTag("FX")
    v:AddTag("NOCLICK")
    v:AddTag("asc_md_m7_visual")
    v.persists = false
    v.AnimState:SetBank(spec[2])
    v.AnimState:SetBuild(spec[1])
    v.AnimState:PlayAnimation(spec[3], loop or false)
    v.AnimState:SetScale(spec[4], spec[4])
    v.AnimState:SetMultColour(0.86, 0.96, 1, spec[5])
    if spec[6] then
        v.AnimState:SetOrientation(G.ANIM_ORIENTATION.OnGround)
        v.AnimState:SetLayer(G.LAYER_WORLD_BACKGROUND)
        v.AnimState:SetSortOrder(2)
    end
    if spec[8] then
        v.AnimState:SetBloomEffectHandle("shaders/anim.ksh")
    end
    v.Transform:SetPosition(x, 0, z)
    if spec[7] > 0 then
        v:DoTaskInTime(spec[7], v.Remove)
    end
    return v
end
local function points(inst)
    local cx, _, cz = inst.Transform:GetWorldPosition()
    local px, _, pz = G.ThePlayer.Transform:GetWorldPosition()
    local bx, bz = math.floor(px / 5), math.floor(pz / 5)
    local output = {}
    for ix = bx - 5, bx + 5 do
        for iz = bz - 5, bz + 5 do
            local x, z = ix * 5 + (noise(ix, iz) - 0.5) * 2.6, iz * 5 + (noise(iz, ix) - 0.5) * 2.6
            if Field.Contains(x, z, cx, cz, inst._radius:value(), inst._angle:value(), inst._mask:value()) then
                output[#output + 1] = {
                    x = x,
                    z = z,
                    key = ix .. ":" .. iz,
                    id = math.floor(noise(ix + 13, iz - 7) * 100000),
                    near = (x - px) ^ 2 + (z - pz) ^ 2 < 2.5 ^ 2,
                }
            end
        end
    end
    return output, cx, cz
end
function M.Render(inst)
    if not valid(G.ThePlayer) then
        return
    end
    local s = inst._md_visual
    local list, cx, cz = points(inst)
    local keep = {}
    for _, p in ipairs(list) do
        keep[p.key] = true
        if not valid(s.ground[p.key]) then
            s.ground[p.key] = effect(Palette.ground[p.id % #Palette.ground + 1], p.x, p.z, true)
        end
        if p.id % 9 == 0 and not p.near and not valid(s.ambient[p.key]) then
            s.ambient[p.key] = effect(Palette.ambient[p.id % #Palette.ambient + 1], p.x, p.z, true)
        end
    end
    for _, table in ipairs({ s.ground, s.ambient }) do
        for key, v in pairs(table) do
            if not keep[key] then
                remove(v)
                table[key] = nil
            end
        end
    end
    for q = 0, 3 do
        if Field.Bit(inst._mask:value(), q) then
            if not valid(s.sources[q]) then
                local a = inst._angle:value() + math.pi / 4 + q * math.pi / 2
                s.sources[q] = effect(Palette.source, cx + math.cos(a) * 6, cz + math.sin(a) * 6, true)
            end
        else
            remove(s.sources[q])
            s.sources[q] = nil
        end
    end
    local b = inst._boss:value()
    if valid(b) then
        if not valid(s.eye) then
            s.eye = effect(Palette.eye, 0, 0, true)
            s.eye.entity:SetParent(b.entity)
            s.eye.Transform:SetPosition(0, 4.2, 0)
        end
        if not valid(s.charge) then
            s.charge = effect(Palette.charge, 0, 0, true)
            s.charge.entity:SetParent(b.entity)
            s.charge.Transform:SetPosition(0, 0, 0)
        end
        if not valid(s.star) then
            s.star = effect(Palette.star, 0, 0, true)
            s.star.entity:SetParent(b.entity)
            s.star.Transform:SetPosition(0, 5, 0)
        end
    end
end
function M.Pulse(inst)
    if not valid(G.ThePlayer) then
        return
    end
    M.Render(inst)
    local s = inst._md_visual
    local n = inst._pulse:value()
    if n == 0 or n == s.shown then
        return
    end
    s.shown = n
    local list = points(inst)
    for _, p in ipairs(list) do
        local index = (p.id + n * 7)
        if not p.near then
            s.bursts[#s.bursts + 1] = effect(Palette.erupt[index % #Palette.erupt + 1], p.x, p.z, false)
        end
        if index % 2 == 0 or p.near then
            s.bursts[#s.bursts + 1] =
                effect(p.near and Palette.shards[3] or Palette.shards[index % #Palette.shards + 1], p.x, p.z, false)
        end
        if index % 17 == 0 and not p.near then
            local flame = effect(Palette.coldflame, p.x, p.z, true)
            flame:DoTaskInTime(0.9, flame.Remove)
            s.bursts[#s.bursts + 1] = flame
        end
    end
    local live = {}
    for _, v in ipairs(s.bursts) do
        if valid(v) then
            live[#live + 1] = v
        end
    end
    s.bursts = live
end
function M.Attach(inst)
    inst._md_visual = { ground = {}, ambient = {}, sources = {}, bursts = {}, shown = 0 }
    inst:ListenForEvent("mdfielddirty", M.Render)
    inst:ListenForEvent("mdpulsedirty", M.Pulse)
    inst:DoPeriodicTask(0.3, function()
        M.Render(inst)
    end)
    inst:ListenForEvent("onremove", function()
        local s = inst._md_visual
        for _, t in ipairs({ s.ground, s.ambient, s.sources, s.bursts }) do
            for _, v in pairs(t) do
                remove(v)
            end
        end
        remove(s.eye)
        remove(s.charge)
        remove(s.star)
    end)
end
return M
