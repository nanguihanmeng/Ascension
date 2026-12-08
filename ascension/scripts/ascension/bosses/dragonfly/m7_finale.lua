local ground = require("ascension.bosses.dragonfly.flight")
local M = {}

local SOUND = "dontstarve_DLC001/creatures/dragonfly/"
local WAY = { { 0, 0 }, { 2.4, 4 }, { -2.4, 9 }, { 2.4, 14 }, { 2.4, 19 } }
local ROWS = { -6, -2, 0, 2.8, 5.2, 7.8, 10.2, 12.8, 15.2, 18 }
local WAVE_START = { 0.60 + 2 * FRAMES, 0.90, 1.58, 2.86 }
local WAVE_DAMAGE = { 365, 580, 1510 }
local STOMP_FRAMES = { 2, 9, 20 }
-- The final wave follows the native crown's four-second absorption window after the second wave.
local CREST_CUE, CREST, FINISH = 6.58, 7.12, 7.86
M.RECOVERY = 185 * FRAMES

local function valid(e)
    return e ~= nil and e:IsValid()
end
local function remove(e)
    if valid(e) then
        e:Remove()
    end
end

function M.Point(plan, u, v)
    return plan.x + plan.ux * u + plan.fx * v, plan.z + plan.uz * u + plan.fz * v
end

local function lateral(v)
    if v <= 0 then
        return 0
    end
    for i = 2, #WAY do
        local a, b = WAY[i - 1], WAY[i]
        if v <= b[2] then
            return a[1] + (b[1] - a[1]) * (v - a[2]) / (b[2] - a[2])
        end
    end
    return WAY[#WAY][1]
end

function M.Plan(inst, x, z, fx, fz)
    local p = { x = x, z = z, ux = -fz, uz = fx, fx = fx, fz = fz, waves = {}, cells = {}, cues = {} }
    p.jx, p.jz = M.Point(p, -4.5, -4)
    if not ground.Ground(p.jx, p.jz) then
        return
    end
    for i = 2, #WAY do
        local ax, az = M.Point(p, WAY[i - 1][1], WAY[i - 1][2])
        local bx, bz = M.Point(p, WAY[i][1], WAY[i][2])
        if not ground.Corridor(inst, ax, az, bx, bz, 0.8) then
            return
        end
    end

    local function strip(lo, hi, near, far, source, closes)
        if hi - lo < 0.05 then
            return
        end
        -- Wide fire beds share their bounds with damage. Split only to keep the native lava texture readable.
        local count = math.ceil((hi - lo) / 5.4)
        for i = 1, count do
            local l, r = lo + (hi - lo) * (i - 1) / count, lo + (hi - lo) * i / count
            local tx, tz = M.Point(p, (l + r) / 2, (near + far) / 2)
            if ground.Ground(tx, tz) then
                p.cells[#p.cells + 1] = {
                    lo = l,
                    hi = r,
                    near = near,
                    far = far,
                    x = tx,
                    z = tz,
                    source = source,
                    arrival = closes and far or near,
                    closes = closes,
                }
            end
        end
    end

    for i = 2, #ROWS do
        local a, b = ROWS[i - 1], ROWS[i]
        local center = lateral((a + b) / 2)
        local left, right = center - 1.6, center + 1.6
        -- Source 0 is the main flow. The two banks and outer apron have separate eggs.
        if a >= 10.2 then
            strip(-16, left, a, b, 3)
            strip(right, 16, a, b, 3)
        else
            strip(-16, -8, a, b, 1)
            strip(-8, left, a, b, 0)
            strip(right, 8, a, b, 0)
            strip(8, 16, a, b, 2)
        end
        if b <= 15.2 then
            strip(left, right, a, b, a >= 10.2 and 3 or 0, true)
        end
    end
    return p
end

local function place(plan, effect, name, u, v, sx, sy)
    local x, z = M.Point(plan, u, v)
    local e = effect(name, x, 0, z)
    if e and sx then
        e.AnimState:SetScale(sx, sy or sx)
    end
    return e
end

function M.Warn(plan, effect)
    for i = 2, #WAY do
        local u, v = WAY[i][1], WAY[i][2]
        for _, side in ipairs({ -1, 1 }) do
            local e = place(plan, effect, "m7_crack", u + side * 2.8, v - 0.75, 1.30)
            if e then
                plan.cues[#plan.cues + 1] = e
            end
        end
    end
end

function M.Start(inst, plan, head, sources, now, effect, emit)
    if not valid(head) then
        return false
    end
    local x, y, z = head.Transform:GetWorldPosition()
    if math.abs(y) > 0.05 or distsq(x, z, plan.jx, plan.jz) > 0.05 ^ 2 or not ground.Ground(x, z) then
        return false
    end
    plan.started, plan.sources = now, sources
    plan.effect, plan.emit = effect, emit
    plan.hit, plan.next_hit, plan.stomp = {}, now, 0
    inst.Transform:SetRotation(inst:GetAngleToPoint(x, 0, z))
    inst.AnimState:PlayAnimation("taunt_pre")
    inst.AnimState:PushAnimation("taunt", false)
    inst.AnimState:PushAnimation("taunt_pst", false)
    inst.AnimState:PushAnimation("walk_angry", true)
    inst.SoundEmitter:PlaySound(SOUND .. "angry")
    emit("finale-start", { x = x, z = z, head = head.GUID, cells = #plan.cells })
    return true
end

local function front(plan, source, t)
    local node = plan.waves[source]
    local first = source == 3 and 10.2 or -6
    local goal = source == 3 and 18 or 10.2
    local starts = WAVE_START[source + 1]
    if not node and t >= starts then
        node = { heads = {}, v = first }
        plan.waves[source] = node
        local seed = plan.sources[source]
        if source ~= 0 and not valid(seed) then
            node.cancelled = true
            plan.emit("bank-cancelled", { source = source })
            return true
        end
        local sides = source == 0 and { -5.5, 5.5 }
            or source == 1 and { -13, -10 }
            or source == 2 and { 10, 13 }
            or { -13, -7, 7, 13 }
        for _, u in ipairs(sides) do
            local e = place(plan, plan.effect, "m7_head", u, first, source == 3 and 1.50 or 1.10)
            if not e then
                return false
            end
            node.heads[#node.heads + 1] = { fx = e, u = u }
        end
        plan.emit("bank-release", { source = source, guid = seed and seed.GUID, heads = #node.heads })
    end
    if not node or node.cancelled or node.done then
        return true
    end
    local length = source == 0 and 2.24 or source == 3 and 1.88 or 3.16
    local v = first + (goal - first) * math.min(1, (t - starts) / length)
    for _, h in ipairs(node.heads) do
        if not valid(h.fx) then
            return false
        end
        local x, z = M.Point(plan, h.u, v)
        h.fx.Transform:SetPosition(x, 0, z)
        local ax, ay, az = h.fx.Transform:GetWorldPosition()
        if math.abs(ay) > 0.05 or distsq(x, z, ax, az) > 0.05 ^ 2 then
            return false
        end
    end
    node.v = v
    if v == goal then
        node.done = true
        for _, h in ipairs(node.heads) do
            remove(h.fx)
        end
        plan.emit("bank-arrived", { source = source, v = v })
    end
    return true
end

local function heat(plan, t)
    local peak = t >= CREST_CUE and not plan.peak
    for _, cell in ipairs(plan.cells) do
        local wave = plan.waves[cell.source]
        local warned = not cell.closes or t >= (cell.far <= 5.2 and 1.4 or cell.far <= 10.2 and 2.9 or 4.4)
        if warned and not cell.hot and wave and not wave.cancelled and wave.v >= cell.arrival then
            local seed = plan.sources[cell.source]
            if cell.source == 0 or valid(seed) then
                local e = plan.effect("m7_lava", cell.x, 0, cell.z)
                if not e then
                    return false
                end
                e.AnimState:SetScale(0.59 * (cell.hi - cell.lo), 0.65 * (cell.far - cell.near))
                e.Transform:SetRotation(math.atan2(-plan.uz, plan.ux) * RADIANS)
                local glow = cell.source == 0 and 0.95 or cell.source == 3 and 1 or 0.86
                e.AnimState:SetMultColour(glow, glow * 0.88, glow * 0.78, 1)
                cell.hot, cell.fx = true, e
            end
        end
    end
    if peak then
        plan.peak = true
        local area, hot = 0, 0
        for _, cell in ipairs(plan.cells) do
            if cell.hot then
                area = area + (cell.hi - cell.lo) * (cell.far - cell.near)
                hot = hot + 1
            end
        end
        for _, pos in ipairs({ { -12, 7 }, { -7, 4 }, { 9, 3 }, { 13, 9 }, { -12, 14 }, { 11, 15 } }) do
            local u, v = pos[1], pos[2]
            for _, cell in ipairs(plan.cells) do
                if cell.hot and u >= cell.lo and u < cell.hi and v >= cell.near and v < cell.far then
                    place(plan, plan.effect, "m7_rupture", u, v, math.abs(u) > 10 and 2.65 or 1.7)
                    place(plan, plan.effect, "m7_sparks", u, v, 1.7)
                    if math.abs(u) > 10 then
                        place(plan, plan.effect, "m7_cinders", u, v, 2.1)
                        place(plan, plan.effect, "m7_head", u, v, 1.7)
                    end
                    break
                end
            end
        end
        plan.emit("finale-peak", { hot_cells = hot, area_m2 = area, nominal_m2 = 768 })
    end
    return true
end

function M.Update(inst, plan, now)
    local t = now - plan.started
    if t >= FINISH then
        return "complete"
    end
    -- One update per SG frame: at most ten front sprites and the bounded tile set.
    for source = 0, 3 do
        if not front(plan, source, t) then
            return "front-lost"
        end
    end
    if not heat(plan, t) then
        return "floor-fx-lost"
    end
    if not plan.plumes and t >= 3.35 then
        plan.plumes = true
        for _, cell in ipairs(plan.cells) do
            if cell.hot and math.abs(cell.lo + cell.hi) > 23 and cell.near >= 0 and cell.near < 3 then
                local e = plan.effect("m7_head", cell.x, 0, cell.z)
                if e then
                    e.AnimState:SetScale(1.65, 1.65)
                end
            end
        end
    end
    if plan.stomp < 3 and t >= 0.60 + STOMP_FRAMES[plan.stomp + 1] * FRAMES then
        plan.stomp = plan.stomp + 1
        inst.SoundEmitter:PlaySound(SOUND .. "buttstomp")
        inst.SoundEmitter:PlaySound(SOUND .. "buttstomp_voice")
        if plan.stomp == 1 then
            place(plan, plan.effect, "m7_furnace", -4.5, -4, 1.7)
            ShakeAllCameras(CAMERASHAKE.FULL, 0.24, 0.02, 0.18, inst, 24)
        elseif plan.stomp == 3 then
            place(plan, plan.effect, "impact", -4.5, -4)
            place(plan, plan.effect, "m7_rupture", -4.5, -4, 2.15)
            place(plan, plan.effect, "m7_debris", -7, -4, 1.65)
            place(plan, plan.effect, "m7_dust", -9, -5, 1.9)
            place(plan, plan.effect, "m7_stone", -7, -4, 1.4)
        end
    end
    if t >= CREST_CUE and not plan.crest_sound then
        plan.crest_sound = true
        inst.SoundEmitter:PlaySound(SOUND .. "buttstomp")
        ShakeAllCameras(CAMERASHAKE.FULL, 0.36, 0.02, 0.27, inst, 27)
    end

    if now < plan.next_hit then
        return
    end
    plan.next_hit = now + 2 * FRAMES
    local beat = t >= CREST and 3 or t >= 2.9 and 2 or t >= 1.4 and 1 or 0
    if beat == 0 then
        return
    end
    for _, player in ipairs(AllPlayers) do
        local combat = valid(player) and player.components.combat
        if combat and plan.hit[player] ~= beat and combat:CanBeAttacked(inst) then
            local x, _, z = player.Transform:GetWorldPosition()
            local dx, dz = x - plan.x, z - plan.z
            local u, v = dx * plan.ux + dz * plan.uz, dx * plan.fx + dz * plan.fz
            for _, cell in ipairs(plan.cells) do
                if
                    cell.hot
                    and valid(cell.fx)
                    and u >= cell.lo
                    and u < cell.hi
                    and v >= cell.near
                    and v < cell.far
                    and ground.Ground(x, z)
                then
                    plan.hit[player] = beat
                    local before = player.components.health.currenthealth
                    combat:GetAttacked(inst, WAVE_DAMAGE[beat])
                    plan.emit("finale-hit", {
                        player = player.GUID,
                        beat = beat,
                        raw = WAVE_DAMAGE[beat],
                        before = before,
                        after = player.components.health.currenthealth,
                        u = u,
                        v = v,
                    })
                    break
                end
            end
        end
    end
end

return M
