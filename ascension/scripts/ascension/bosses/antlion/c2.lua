-- Four native sand fans, five real source beds per fan. No terrain edits.
local G = rawget(_G, "GLOBAL") or _G
local M = {}
local SLOTS = { -2, -1, 0, 1, 2 }
local START, OUTER = 3.4, 9
local function width(t)
    return 1.1 + 0.7 * t
end
local function turn(group, u, v)
    local a = (group - 1) * 90 * G.DEGREES
    local x, z = math.cos(a), math.sin(a)
    return x * u - z * v, z * u + x * v
end
local function valid(e)
    return e and e:IsValid()
end
local function living(e)
    return valid(e) and e.components.health and not e.components.health:IsDead()
end
local function done(waves)
    for _, e in ipairs(waves) do
        if valid(e) and not e._asc_al_closed and not e._asc_al_wave_done then
            return false
        end
    end
    return true
end
local function radius(t, returning)
    return returning and 0.70 - 0.50 * t or 0.50 + 0.35 * t
end
local function shape(e, bed, r)
    local scale = r / 1.1
    if valid(e) then
        e.AnimState:SetScale(0.8 * scale, 0.8 * scale)
    end
    if valid(bed) and not bed._asc_al_closed then
        bed.AnimState:SetScale(0.38 * scale, 0.38 * scale)
    end
end
local function ground(c)
    for group = 1, 4 do
        for _, slot in ipairs(SLOTS) do
            for step = 0, 32 do
                local t = step / 32
                local u = START + (OUTER - START) * t
                local lu, lv = turn(group, u, slot * width(t))
                local x, z = c:At(lu, lv)
                if not c:Ground(x, z, radius(t, false), false, true) then
                    return false
                end
            end
        end
    end
    return true
end
function M.try(c, target)
    local i = c.inst
    target = target or (i.components.combat and i.components.combat.target)
    if
        c.active
        or G.GetTime() < c.ready
        or not living(i)
        or not living(target)
        or not target:HasTag("player")
        or target:HasTag("playerghost")
        or not i.components.combat
        or not i.components.combat:CanTarget(target)
        or i:IsAsleep()
        or not i.sg
        or i.sg.sg.name ~= "antlion_angry"
        or i.sg:HasStateTag("busy")
    then
        return false
    end
    local x, _, z = i.Transform:GetWorldPosition()
    local tx, _, tz = target.Transform:GetWorldPosition()
    local d = math.sqrt((tx - x) ^ 2 + (tz - z) ^ 2)
    if d < 4 or d > 9 then
        return false
    end
    c.x, c.z, c.ux, c.uz = x, z, (tx - x) / d, (tz - z) / d
    if not ground(c) then
        c:Trace("root-rejected", { reason = "four-fan-ground-or-route-blocked" })
        return false
    end
    c.cast = c.cast + 1
    c.chain = "C2"
    c.target = target
    c.active = true
    c.phase = "M3"
    c.phase_at = G.GetTime()
    c.banks = {}
    c.objects = {}
    c.tasks = {}
    c.hits = {}
    c.loop = false
    c.c2 = { waves = {}, gaps = {} }
    c.brain_owned = i.brain and not i.brain.stopped
    if c.brain_owned then
        i.brain:Stop("asc_al")
    end
    i:ClearBufferedAction()
    i.Physics:Stop()
    i:ForceFacePoint(tx, 0, tz)
    i.sg:GoToState("asc_al_cast")
    i.components.combat:StartAttack()
    c:Body("cast_pre")
    i.SoundEmitter:PlaySound("dontstarve/creatures/together/antlion/cast_pre")
    c:Trace("begin", {
        target = target.GUID,
        origin = { x = x, z = z },
        axis = { x = c.ux, z = c.uz },
        distance = d,
        natural = "native-doattack",
        fans = 4,
        slots = 5,
        direction = "outward",
    })
    for group = 1, 4 do
        for slot, lateral in ipairs(SLOTS) do
            local su, sv = turn(group, START, lateral * width(0))
            local eu, ev = turn(group, OUTER, lateral * width(1))
            local bx, bz = c:At(su, sv)
            local bed = c:FX("bed", bx, bz)
            if bed then
                bed._asc_al_group = group
                bed._asc_al_slot = slot
                bed._asc_al_inner_u, bed._asc_al_inner_v = turn(group, 2.5, lateral * 0.9)
                bed._asc_al_broken = function(e)
                    c:SourceBroken(e)
                end
                c.banks[#c.banks + 1] = bed
                shape(nil, bed, radius(0, false))
                c:Trace("M3-bed-created", {
                    entity = bed.GUID,
                    x = bx,
                    z = bz,
                    group = group,
                    slot = slot,
                    angle = (group - 1) * 90,
                    physics = false,
                    radius = radius(0, false),
                })
                local wave = c:Wave(bed, su, sv, eu, ev, "M3-front", 100, {
                    fx = "ridge",
                    duration = 2.5,
                    warning = 1.5,
                    move_source = true,
                    radius_fn = function(t)
                        return radius(t, false)
                    end,
                    visual_update = function(e, t)
                        shape(e, bed, radius(t, false))
                    end,
                    arrival = function()
                        if not c:Source(bed) then
                            return
                        end
                        local ax, _, az = bed.Transform:GetWorldPosition()
                        bed._asc_al_arrived = true
                        bed.AnimState:OverrideSymbol("cracks1", "antlion_sinkhole", "cracks_pre1")
                        c:Trace(
                            "M3-bed-arrived",
                            { source = bed.GUID, group = group, slot = slot, x = ax, z = az, actual = true }
                        )
                    end,
                })
                if wave then
                    shape(wave, bed, radius(0, false))
                    c.c2.waves[#c.c2.waves + 1] = wave
                end
            end
        end
    end
    return true
end
local function returnwave(c)
    local retained, ids = {}, {}
    local available, budget, used = { 0, 0, 0, 0 }, {}, { 0, 0, 0, 0 }
    -- Draw once for each fan, even if its chosen source was already broken.
    -- Missing sources only subtract danger; never reroll or replace them.
    for group = 1, 4 do
        c.c2.gaps[group] = math.random(5)
    end
    for _, bed in ipairs(c.banks) do
        if c:Source(bed) and bed._asc_al_arrived then
            local group = bed._asc_al_group
            available[group] = available[group] + 1
        end
    end
    -- A broken bed can coincide with the random gap. Retain that exact gap,
    -- and still subtract one return head per missing source. Never reroll or
    -- recreate material to fill four attacks after a real source loss.
    for group = 1, 4 do
        budget[group] = math.max(0, available[group] - 1)
    end
    for _, bed in ipairs(c.banks) do
        if c:Source(bed) and bed._asc_al_arrived then
            local group, slot = bed._asc_al_group, bed._asc_al_slot
            if slot == c.c2.gaps[group] then
                bed:Close()
                c:Trace("M5-gap-open", { source = bed.GUID, group = group, slot = slot, real = true })
            elseif used[group] < budget[group] then
                retained[#retained + 1] = bed
                ids[#ids + 1] = bed.GUID
                used[group] = used[group] + 1
            else
                bed:Close()
                c:Trace("M5-source-loss-clean", {
                    source = bed.GUID,
                    group = group,
                    slot = slot,
                    reason = "missing-source-also-subtracts-when-random-gap-coincides",
                    real = true,
                })
            end
        end
    end
    if #retained == 0 then
        c:Recovery("no-arrived-return-material")
        return
    end
    c.phase = "M5"
    c.phase_at = G.GetTime()
    c.loop = false
    c.c2.waves = {}
    c:Body("cast_sandcastle")
    c:Trace("E02", {
        sources = ids,
        gaps = c.c2.gaps,
        return_budget = budget,
        locked = true,
        fans = 4,
        slots = 5,
        actual_arrival_required = true,
        hole_min_clear_width = 2 * 0.9 - 2 * radius(1, true),
    })
    for _, bed in ipairs(retained) do
        local x, _, z = bed.Transform:GetWorldPosition()
        local u = (x - c.x) * c.ux + (z - c.z) * c.uz
        local v = -(x - c.x) * c.uz + (z - c.z) * c.ux
        local wave = c:Wave(bed, u, v, bed._asc_al_inner_u, bed._asc_al_inner_v, "M5-return", 110, {
            fx = "short",
            duration = 2.5,
            warning = 1.3,
            move_source = true,
            radius_fn = function(t)
                return radius(t, true)
            end,
            visual_update = function(e, t)
                shape(e, bed, radius(t, true))
            end,
            arrival = function()
                if valid(bed) then
                    bed:Close()
                end
                c:Trace("M5-bed-consumed", {
                    source = bed.GUID,
                    group = bed._asc_al_group,
                    slot = bed._asc_al_slot,
                    actual_head_arrival = true,
                })
            end,
        })
        if wave then
            shape(wave, bed, radius(0, true))
            c.c2.waves[#c.c2.waves + 1] = wave
        end
    end
end
function M.update(c)
    local elapsed = G.GetTime() - c.phase_at
    if c.phase == "M3" then
        if elapsed >= 37 * G.FRAMES and not c.loop then
            c.loop = true
            c:Body("cast_loop_active")
        end
        if elapsed >= 4.2 and done(c.c2.waves) then
            returnwave(c)
        end
        return true
    elseif c.phase == "M5" then
        if elapsed >= 66 * G.FRAMES and not c.loop then
            c.loop = true
            c:Body("cast_loop_idle", true)
        end
        if done(c.c2.waves) then
            c:Recovery("actual-M5-fronts-finished")
        end
        return true
    end
    return false
end
return M
