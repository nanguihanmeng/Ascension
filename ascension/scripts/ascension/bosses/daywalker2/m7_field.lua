local M = { lane = 3.8, halfwidth = 1.45, radius = 29, rears = { 7.1, 11, 15 } }
local PILES = { 1.3, 2.4, 3.45, 4.4 }
local DAMAGE = { 900, 950, 1000 }
local DEBRIS_Q, DEBRIS_R = 4.85, 2.45

function M.point(cast, q, w)
    return cast.x + q * cast.fx + w * cast.nx * cast.side, cast.z + q * cast.fz + w * cast.nz * cast.side
end

function M.contains(cast, rear, x, z)
    local dx, dz = x - cast.x, z - cast.z
    local q = dx * cast.fx + dz * cast.fz
    local w = (dx * cast.nx + dz * cast.nz) * cast.side
    return (x - cast.tx) ^ 2 + (z - cast.tz) ^ 2 <= M.radius ^ 2 and (q < rear or math.abs(w - M.lane) > M.halfwidth)
end

function M.seed(cast, spawn)
    cast.debris = {}
    for i, q in ipairs(PILES) do
        local x, z = M.point(cast, q, 0)
        local pile = spawn(cast, "asc_dw2_m7_pile", x, z, 0.52 + i * 0.06)
        if not pile then
            return false
        end
        pile.Transform:SetRotation(cast.rot)
        cast.debris[i] = pile
    end
    cast.nextpile = 1
    return true
end

function M.warn(cast, spawn)
    local x, z = M.point(cast, DEBRIS_Q, 0)
    cast.debris_cue = spawn(cast, "asc_dw2_m7_rim", x, z, 1.43)
    cast.lean = {}
    for _, q in ipairs({ 3.3, 5.5, 7.3 }) do
        x, z = M.point(cast, q, -2.25)
        cast.lean[#cast.lean + 1] = spawn(cast, "asc_dw2_m7_lean", x, z, 0.8)
    end
end

local function at(cast, spawn, prefab, q, w, scale)
    local x, z = M.point(cast, q, w)
    return spawn(cast, "asc_dw2_m7_" .. prefab, x, z, scale)
end

function M.first(inst, cast, spawn, hit, emit)
    local x, z = M.point(cast, DEBRIS_Q, 0)
    at(cast, spawn, "dust", DEBRIS_Q - 1.0, -1.25, 0.8)
    at(cast, spawn, "scrap", DEBRIS_Q - 0.6, -1.65, 0.85)
    at(cast, spawn, "sparks", DEBRIS_Q + 0.7, 1.2, 0.85)
    inst.SoundEmitter:PlaySound("dontstarve/common/destroy_metal")
    emit(inst, cast, "debris", { tx = x, tz = z, radius = DEBRIS_R })
    hit(inst, cast, "debris", x, z, DEBRIS_R, 180)
    if cast.debris_cue and cast.debris_cue:IsValid() then
        cast.debris_cue:Remove()
    end
    for _, pile in ipairs(cast.lean) do
        if pile:IsValid() then
            pile:Remove()
        end
    end
end

function M.contact(inst, cast, q, lateral, spawn, hit, emit)
    local index = cast.nextpile
    local p = PILES[index]
    if not p or p - q > 0.65 or lateral > 0.55 then
        return
    end
    local pile = cast.debris[index]
    if not pile:IsValid() then
        return false
    end
    cast.nextpile = index + 1
    pile:Remove()
    at(cast, spawn, "scrap", p, -0.55, 0.96)
    at(cast, spawn, "sparks", p + 0.3, 0.7, 0.86)
    at(cast, spawn, "scar", p + 1.15, 0.9, 1.1)
    local x, z = M.point(cast, p + 1.15, 0.9)
    local ring = spawn(cast, "groundpoundring_fx", x, z, 0.69)
    if ring then
        ring.Transform:SetRotation(cast.rot)
    end
    emit(inst, cast, "pile_fall", { ordinal = index, guid = pile.GUID, contact = q, tx = x, tz = z, radius = 2.45 })
    hit(inst, cast, "trample", x, z, 2.45, 270)
end

function M.outer_warning(inst, cast, spawn, emit)
    cast.banks = {}
    for q = 7.2, 25.2, 3 do
        local bank = { q = q }
        for _, side in ipairs({ -1, 1 }) do
            local row = #cast.banks + (side > 0 and 1 or 0)
            bank[#bank + 1] = at(cast, spawn, "lean", q, M.lane + side * 2.25, 0.57 + (row % 3) * 0.06)
        end
        cast.banks[#cast.banks + 1] = bank
    end
    emit(inst, cast, "outer_warning", { lane = M.lane, halfwidth = M.halfwidth })
end

function M.pulse(inst, cast, ordinal, spawn, hit, emit)
    local rear = M.rears[ordinal]
    spawn(cast, "asc_dw2_m7_peak", cast.tx, cast.tz, 1)
    at(cast, spawn, "dust", rear - 1.1, M.lane, 0.72)
    for _, bank in ipairs(cast.banks) do
        if bank.q <= rear + 4 and not bank.fallen then
            bank.fallen = true
            for n, pile in ipairs(bank) do
                if pile:IsValid() then
                    pile:Remove()
                end
                at(cast, spawn, "scrap", bank.q, M.lane + (2 * n - 3) * 2.25, 0.94)
            end
        end
    end
    for _, w in ipairs({ -12, -7, -2, 1.1, 6.7, 11.5 }) do
        for _, q in ipairs({ rear - 11, rear - 4, rear + 2, rear + 9 }) do
            local x, z = M.point(cast, q, w)
            if M.contains(cast, rear, x, z) then
                spawn(cast, "asc_dw2_m7_scar", x, z, 1.55)
                spawn(cast, math.abs(w) >= 7 and "asc_dw2_m7_cavein" or "asc_dw2_m7_dust", x, z, 1)
                if q == rear + 2 or q == rear + 9 then
                    at(cast, spawn, "sparks", q + 0.6, w, 1.25)
                end
            end
        end
    end
    inst.SoundEmitter:PlaySound("qol1/daywalker_scrappy/pile_destroy")
    inst.SoundEmitter:PlaySound("daywalker/action/attack_slam_down")
    ShakeAllCameras(CAMERASHAKE.VERTICAL, 0.39, 0.06, 0.17, inst, 25)
    emit(inst, cast, "outer_pulse", {
        ordinal = ordinal,
        rear = rear,
        lane = M.lane,
        halfwidth = M.halfwidth,
        radius = M.radius,
        tx = cast.tx,
        tz = cast.tz,
        ox = cast.x,
        oz = cast.z,
        fx = cast.fx,
        fz = cast.fz,
        side = cast.side,
    })
    hit(inst, cast, "outer-" .. ordinal, cast.tx, cast.tz, M.radius, DAMAGE[ordinal], function(x, z)
        return M.contains(cast, rear, x, z)
    end)
end

return M
