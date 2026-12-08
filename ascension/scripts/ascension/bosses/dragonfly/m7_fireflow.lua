local ground = require("ascension.bosses.dragonfly.flight")
local finale = require("ascension.bosses.dragonfly.m7_finale")
local M = {}

local STATE = "asc_df_m7_slice"
local SOUND = "dontstarve_DLC001/creatures/dragonfly/"
local SEEDS = { { -7.2, -1 }, { 7.2, -1 }, { -6.4, 3.5 } }
local FEEDS = { { -12, 2 }, { 12, 2 }, { -11, 9 } }
local FLIGHT_TIME = 15 * FRAMES
local THROW_TIME = 27 * FRAMES
local FIRST_DELAY, COOLDOWN = 16, 36
local MAX_EFFECTS = 128

local function valid(e)
    return e ~= nil and e:IsValid()
end
local function remove(e)
    if valid(e) then
        e:Remove()
    end
end

local function report(inst, cast, event, row)
    row = row or {}
    row.event, row.round, row.phase = event, cast.round, cast.phase
    inst:PushEvent("asc_df_m7_event", row)
end

local function nativePending(inst)
    local mem = inst.sg.mem
    return inst.reset
        or mem.flyover
        or mem.flyoverphysics
        or mem.wantstospawn
        or inst.components.rampingspawner:GetCurrentWave() > 0
end

local function targetAlive(target)
    return valid(target)
        and target:HasTag("player")
        and not target:HasTag("playerghost")
        and target.components.health
        and not target.components.health:IsDead()
end

local function active(inst, cast)
    return inst._asc_df_m7 == cast
        and not inst.components.health:IsDead()
        and not nativePending(inst)
        and (targetAlive(cast.target) or cast.phase == "finale" and cast.plan.peak)
        and (inst.enraged == true) == cast.enraged
end

local function effect(cast, name, x, y, z)
    local effects, slot = cast.effects, nil
    for i = 1, #effects do
        if not valid(effects[i]) then
            slot = i
            break
        end
    end
    if not slot and #effects >= MAX_EFFECTS then
        return
    end
    local e = SpawnPrefab("asc_df_" .. name)
    if e then
        e.Transform:SetPosition(x, y, z)
        effects[slot or #effects + 1] = e
    end
    return e
end

local function clearHazards(cast)
    for _, e in ipairs(cast.effects) do
        remove(e)
    end
    cast.effects = {}
end

local function stopVomit(inst, cast)
    if cast.vomiting then
        cast.vomiting = nil
        inst.SoundEmitter:KillSound("asc_df_m7_vomit")
        inst.Transform:SetSixFaced()
    end
end

local function stopMotion(inst)
    inst.Physics:ClearMotorVelOverride()
    inst.Physics:Stop()
end

function M.Clear(inst)
    local cast = inst._asc_df_m7
    if not cast then
        return
    end
    inst._asc_df_m7 = nil
    stopMotion(inst)
    stopVomit(inst, cast)
    clearHazards(cast)
end

local function recover(inst, cast, now, reason)
    stopMotion(inst)
    stopVomit(inst, cast)
    clearHazards(cast)
    cast.phase, cast.since, cast.reason = "recovery", now, reason
    cast.recovery = reason == "complete" and finale.RECOVERY or 1.3
    if reason == "complete" then
        inst.AnimState:PlayAnimation("land")
        for _ = 1, 3 do
            inst.AnimState:PushAnimation("land_idle", false)
        end
        inst.AnimState:PushAnimation("takeoff", false)
        inst.AnimState:PushAnimation("idle", true)
        inst.SoundEmitter:PlaySound(SOUND .. "land")
    else
        inst.AnimState:PlayAnimation("walk_angry_pst")
        inst.AnimState:PushAnimation("idle", true)
    end
    report(inst, cast, "recovery", {
        reason = reason,
        resources = #cast.effects,
        attackable = inst.components.combat:CanBeAttacked() and not inst.components.health:IsInvincible(),
    })
end

local function lineHit(inst, cast, hits, ax, az, bx, bz, radius, raw, source)
    local dx, dz = bx - ax, bz - az
    local len = dx * dx + dz * dz
    for _, p in ipairs(AllPlayers) do
        if targetAlive(p) and not hits[p] and p.components.combat:CanBeAttacked(inst) then
            local x, _, z = p.Transform:GetWorldPosition()
            local u = len > 0 and math.max(0, math.min(1, ((x - ax) * dx + (z - az) * dz) / len)) or 0
            if distsq(x, z, ax + dx * u, az + dz * u) <= radius * radius then
                hits[p] = true
                local before = p.components.health.currenthealth
                p.components.combat:GetAttacked(inst, raw)
                report(inst, cast, "hit", {
                    player = p.GUID,
                    source = source,
                    raw = raw,
                    before = before,
                    after = p.components.health.currenthealth,
                })
            end
        end
    end
end

local function move(inst, x, z, speed)
    local bx, _, bz = inst.Transform:GetWorldPosition()
    local d = math.sqrt(distsq(x, z, bx, bz))
    if d <= 0.48 then
        return true
    end
    inst.Transform:SetRotation(inst:GetAngleToPoint(x, 0, z))
    inst.Physics:SetMotorVelOverride(math.min(speed, d / FRAMES), 0, 0)
    return false
end

local function flow(cast, x, z, ex, ez, now, wide)
    local head = effect(cast, "m7_head", x, 0, z)
    if not head then
        return
    end
    if wide then
        head.AnimState:SetScale(1.25, 1.25)
    end
    local tail = effect(cast, "m7_lava", x, 0, z)
    if not tail then
        return
    end
    if wide then
        tail.AnimState:SetScale(1.35, 1.35)
    end
    return { head = head, tail = tail, x = x, z = z, ex = ex, ez = ez, now = now, hits = {} }
end

local function advance(inst, cast, f, now, duration, width, raw, source)
    if not valid(f.head) or not valid(f.tail) then
        return "lost"
    end
    local t = math.min(1, (now - f.now) / duration)
    local x, z = f.x + (f.ex - f.x) * t, f.z + (f.ez - f.z) * t
    if not ground.Ground(x, z) then
        return "lost"
    end
    local ax, _, az = f.head.Transform:GetWorldPosition()
    f.head.Transform:SetPosition(x, 0, z)
    f.tail.Transform:SetPosition(x, 0, z)
    local bx, by, bz = f.head.Transform:GetWorldPosition()
    if math.abs(by) > 0.05 or distsq(x, z, bx, bz) > 0.05 ^ 2 then
        return "lost"
    end
    lineHit(inst, cast, f.hits, ax, az, bx, bz, width, raw, source)
    if t == 1 then
        return "arrived"
    end
end

local function spit(inst, cast, slot, now)
    cast.phase, cast.since, cast.slot = "spit", now, slot
    local node = cast.nodes[slot]
    if not node then
        return
    end
    local x, _, z = inst.Transform:GetWorldPosition()
    local dx, dz = node.x - x, node.z - z
    local d = math.sqrt(dx * dx + dz * dz)
    node.mx, node.mz = x + dx / math.max(1, d), z + dz / math.max(1, d)
    inst.Transform:SetRotation(inst:GetAngleToPoint(node.x, 0, node.z))
    inst.Transform:SetTwoFaced()
    inst.AnimState:PlayAnimation("vomit")
    inst.AnimState:SetFrame(28)
    inst.SoundEmitter:PlaySound(SOUND .. "vomitrumble", "asc_df_m7_vomit")
    cast.vomiting = true
    node.shadow = effect(cast, "m7_shadow", node.x, 0, node.z)
    report(inst, cast, "spit-start", { source = slot, x = node.x, z = node.z })
end

local function plant(inst, cast, node, now)
    local seed = node.seed
    remove(node.shadow)
    stopVomit(inst, cast)
    seed:RemoveTag("NOCLICK")
    seed.components.workable:SetWorkable(true)
    node.planted = now
    seed.OnBroken = function(entity, worker)
        if inst._asc_df_m7 ~= cast or node.seed ~= entity then
            return
        end
        node.broken = true
        remove(node.ember)
        remove(node.bed)
        report(inst, cast, "seed-broken", {
            guid = entity.GUID,
            worker = worker and worker.GUID,
            source = node.index,
            flow_released = node.flow ~= nil,
            branch_arrived = node.arrived == true,
        })
    end
    report(inst, cast, "seed-planted", { guid = seed.GUID, source = node.index, x = node.x, z = node.z })
end

local function updateSeeds(inst, cast, now)
    for i = 1, #SEEDS do
        local node = cast.nodes[i]
        if node and node.planted then
            if not node.flow and not node.broken and valid(node.seed) and now - node.planted >= 1.10 then
                local dx, dz = node.ex - node.x, node.ez - node.z
                local d = math.sqrt(dx * dx + dz * dz)
                local x, z = node.x + 1.35 * dx / d, node.z + 1.35 * dz / d
                node.ember = effect(cast, "m7_wake", node.x, 0, node.z)
                node.flow = flow(cast, x, z, node.ex, node.ez, now)
                if node.flow then
                    report(
                        inst,
                        cast,
                        "branch-release",
                        { source = i, guid = node.seed.GUID, head = node.flow.head.GUID }
                    )
                else
                    node.broken = true
                end
            end
            if node.flow and not node.ended then
                local state = advance(inst, cast, node.flow, now, 0.95, 0.82, 85, "branch-" .. i)
                if state then
                    node.ended, node.arrived = true, state == "arrived"
                    if node.arrived then
                        report(
                            inst,
                            cast,
                            "branch-arrived",
                            { source = i, head = node.flow.head.GUID, x = node.ex, z = node.ez }
                        )
                        if not node.broken then
                            node.bed = effect(cast, "m7_scorch", node.ex, 0, node.ez)
                        end
                    end
                    remove(node.flow.head)
                    remove(node.flow.tail)
                end
            end
        end
    end
end

local function nextSeed(inst, cast, now)
    local slot = cast.slot + 1
    while slot <= #SEEDS and not cast.nodes[slot] do
        slot = slot + 1
    end
    if slot <= #SEEDS then
        spit(inst, cast, slot, now)
    else
        cast.phase, cast.since = "gather", now
        inst.AnimState:PlayAnimation("walk_angry_pre")
        inst.AnimState:PushAnimation("walk_angry", true)
        finale.Warn(cast.plan, function(...)
            return effect(cast, ...)
        end)
        report(inst, cast, "phase3", { x = cast.plan.jx, z = cast.plan.jz })
    end
end

local function clearBanks(cast)
    for _, patch in ipairs(cast.banks) do
        remove(patch.fx)
        remove(patch.scorch)
    end
    cast.banks = {}
end

M.state = State({
    name = STATE,
    tags = { "busy", "attack", "longattack" },
    onenter = function(inst, cast)
        inst.sg.statemem.cast = cast
        inst.components.locomotor:Stop()
        stopMotion(inst)
        inst.AnimState:PlayAnimation("walk_angry_pre")
        inst.AnimState:PushAnimation("walk_angry", true)
        inst.SoundEmitter:PlaySound(SOUND .. "angry")
        report(inst, cast, "start", { due = cast.due, x = cast.plan.x, z = cast.plan.z })
    end,
    onupdate = function(inst)
        local cast, now = inst.sg.statemem.cast, GetTime()
        if not cast or not active(inst, cast) then
            return inst.sg:GoToState("idle")
        end
        local elapsed = now - cast.since
        if cast.phase == "bank" then
            local x, _, z = inst.Transform:GetWorldPosition()
            if not ground.Ground(x, z) or elapsed > 4.4 then
                return recover(inst, cast, now, "bank-obstructed")
            end
            local goal = cast.path[cast.way]
            if elapsed >= 16 * FRAMES and move(inst, goal[1], goal[2], 9.4) then
                report(inst, cast, "bank-waypoint", { step = cast.way, x = x, z = z })
                cast.way = cast.way + 1
                if cast.way > #cast.path then
                    stopMotion(inst)
                    cast.slot = 0
                    return nextSeed(inst, cast, now)
                elseif cast.way == 4 then
                    inst.SoundEmitter:PlaySound(SOUND .. "swipe")
                end
            end
            if
                elapsed >= 16 * FRAMES
                and #cast.banks < 24
                and (not cast.bx or distsq(x, z, cast.bx, cast.bz) >= 1.25 ^ 2)
            then
                local fx = effect(cast, "m7_scorch", x, 0, z)
                local ember = effect(cast, "m7_tail", x, 0, z)
                if fx and ember then
                    ember.AnimState:SetScale(0.61, 0.61)
                    cast.banks[#cast.banks + 1] = { x = x, z = z, fx = ember, scorch = fx, hits = cast.bank_hits }
                    cast.bx, cast.bz = x, z
                end
            end
        elseif cast.phase == "spit" then
            updateSeeds(inst, cast, now)
            local node = cast.nodes[cast.slot]
            if not valid(node.shadow) then
                return recover(inst, cast, now, "seed-warning-lost")
            end
            if elapsed >= THROW_TIME then
                if not node.seed then
                    node.seed = effect(cast, "seed", node.mx, 2.2, node.mz)
                    if not node.seed then
                        return recover(inst, cast, now, "seed-unavailable")
                    end
                    inst.SoundEmitter:KillSound("asc_df_m7_vomit")
                    inst.SoundEmitter:PlaySound(SOUND .. "vomit")
                end
                if not valid(node.seed) then
                    return recover(inst, cast, now, "seed-lost")
                end
                local t = math.min(1, (elapsed - THROW_TIME) / FLIGHT_TIME)
                node.seed.Transform:SetPosition(
                    node.mx + (node.x - node.mx) * t,
                    (1 - t) * (2.2 + 3.2 * t),
                    node.mz + (node.z - node.mz) * t
                )
                if t == 1 then
                    local x, y, z = node.seed.Transform:GetWorldPosition()
                    if math.abs(y) > 0.05 or distsq(x, z, node.x, node.z) > 0.05 ^ 2 or not ground.Ground(x, z) then
                        return recover(inst, cast, now, "seed-did-not-land")
                    end
                    plant(inst, cast, node, now)
                    return nextSeed(inst, cast, now)
                end
            end
        elseif cast.phase == "gather" then
            updateSeeds(inst, cast, now)
            if not cast.wound then
                if elapsed > 2.1 then
                    return recover(inst, cast, now, "gather-obstructed")
                end
                if move(inst, cast.gx, cast.gz, 9.1) then
                    stopMotion(inst)
                    inst.Transform:SetRotation(inst:GetAngleToPoint(cast.plan.jx, 0, cast.plan.jz))
                    inst.AnimState:PlayAnimation("taunt_pre")
                    inst.SoundEmitter:PlaySound(SOUND .. "angry")
                    cast.wound = now
                    clearBanks(cast)
                end
            elseif now - cast.wound >= 18 * FRAMES then
                local x, z = finale.Point(cast.plan, 3, -4)
                cast.main = flow(cast, x, z, cast.plan.jx, cast.plan.jz, now, true)
                if not cast.main then
                    return recover(inst, cast, now, "main-unavailable")
                end
                cast.phase, cast.since = "main", now
                inst.AnimState:PlayAnimation("walk_angry", true)
                inst.SoundEmitter:PlaySound(SOUND .. "swipe")
                report(inst, cast, "flow-released", { head = cast.main.head.GUID, x = x, z = z })
            end
        elseif cast.phase == "main" then
            updateSeeds(inst, cast, now)
            local status = advance(inst, cast, cast.main, now, 1.20, 1.30, 120, "main")
            if status == "lost" then
                return recover(inst, cast, now, "main-did-not-arrive")
            end
            if status == "arrived" then
                local sources = {}
                for i, node in pairs(cast.nodes) do
                    if node.arrived and not node.broken and valid(node.seed) then
                        sources[i] = node.seed
                    end
                end
                report(inst, cast, "flow-arrived", { head = cast.main.head.GUID, x = cast.plan.jx, z = cast.plan.jz })
                local ready = finale.Start(inst, cast.plan, cast.main.head, sources, now, function(...)
                    return effect(cast, ...)
                end, function(event, row)
                    report(inst, cast, event, row)
                end)
                if not ready then
                    return recover(inst, cast, now, "main-did-not-arrive")
                end
                remove(cast.main.head)
                remove(cast.main.tail)
                cast.phase, cast.since = "finale", now
            end
        elseif cast.phase == "finale" then
            local reason = finale.Update(inst, cast.plan, now)
            if reason then
                return recover(inst, cast, now, reason)
            end
        elseif elapsed >= cast.recovery then
            return inst.sg:GoToState("idle")
        end

        -- Recheck the bounded retained wake every four frames. Moving fire uses swept segments.
        if now >= cast.next_wake and active(inst, cast) then
            cast.next_wake = now + 4 * FRAMES
            for _, patch in ipairs(cast.banks) do
                if valid(patch.fx) then
                    lineHit(inst, cast, patch.hits, patch.x, patch.z, patch.x, patch.z, 0.83, 65, "wake")
                end
            end
        end
    end,
    onexit = function(inst, nextstate)
        local cast = inst.sg.statemem.cast
        if not cast or inst._asc_df_m7 ~= cast then
            return
        end
        M.Clear(inst)
        report(inst, cast, "native", { state = nextstate, reason = cast.reason or "native-takeover" })
    end,
})

local function layout(inst, bx, bz, tx, tz, dx, dz, dist)
    -- A second orientation is only considered before committing any cue or damage.
    for _, angle in ipairs({ 0, 0.72, -0.72 }) do
        local fx = (dx * math.cos(angle) - dz * math.sin(angle)) / dist
        local fz = (dx * math.sin(angle) + dz * math.cos(angle)) / dist
        local plan = finale.Plan(inst, tx, tz, fx, fz)
        if plan then
            local path, nodes, accepted = {}, {}, true
            local px, pz = bx, bz
            for _, pair in ipairs({
                { -4, -4.4 },
                { -6.3, -1.5 },
                { -3.8, 1 },
                { 0, -3 },
                { 3.8, -3.8 },
                { 6.2, -1.2 },
                { 3.5, -5.2 },
            }) do
                local x, z = finale.Point(plan, pair[1], pair[2])
                if not ground.Corridor(inst, px, pz, x, z, 1.05) then
                    accepted = false
                    break
                end
                path[#path + 1] = { x, z }
                px, pz = x, z
            end
            local gx, gz = finale.Point(plan, -7.2, -5.5)
            local mx, mz = finale.Point(plan, 3, -4)
            if
                accepted
                and ground.Corridor(inst, px, pz, gx, gz, 1.05)
                and ground.Corridor(inst, mx, mz, plan.jx, plan.jz, 1.0)
            then
                for i, pair in ipairs(SEEDS) do
                    local x, z = finale.Point(plan, pair[1], pair[2])
                    local ex, ez = finale.Point(plan, FEEDS[i][1], FEEDS[i][2])
                    if ground.Corridor(inst, x, z, ex, ez, 0.83) then
                        nodes[i] = { index = i, x = x, z = z, ex = ex, ez = ez }
                    end
                end
                if next(nodes) then
                    return plan, path, nodes, gx, gz
                end
            end
        end
    end
end

function M.TryStart(inst, target)
    local now = GetTime()
    if
        inst._asc_df_m7
        or inst._asc_df_normal
        or inst.sg:HasAnyStateTag("busy", "grounded", "flight")
        or inst.components.health:IsDead()
        or nativePending(inst)
        or not targetAlive(target)
        or inst.components.combat.target ~= target
        or (inst.enraged and inst.can_ground_pound)
    then
        return false
    end
    local prior = inst._asc_df_cast
    if prior and (prior.phase ~= "native" or prior.fan_task or prior.heat_task or valid(prior.impact)) then
        return false
    end
    if not inst._asc_df_m7_next then
        inst._asc_df_m7_next = now + FIRST_DELAY
    end
    local due = inst._asc_df_m7_next
    if now < due then
        return false
    end

    local bx, _, bz = inst.Transform:GetWorldPosition()
    local tx, _, tz = target.Transform:GetWorldPosition()
    local dx, dz = tx - bx, tz - bz
    local dist = math.sqrt(dx * dx + dz * dz)
    if dist < 1.15 or dist > 5.8 then
        return false
    end
    local plan, path, nodes, gx, gz = layout(inst, bx, bz, tx, tz, dx, dz, dist)
    if not plan then
        return false
    end
    local round = (inst._asc_df_m7_round or 0) + 1
    local cast = {
        round = round,
        target = target,
        enraged = inst.enraged == true,
        plan = plan,
        path = path,
        nodes = nodes,
        gx = gx,
        gz = gz,
        due = due,
        way = 1,
        phase = "bank",
        since = now,
        effects = {},
        banks = {},
        bank_hits = {},
        next_wake = now,
    }
    inst._asc_df_m7, inst._asc_df_m7_round, inst._asc_df_m7_next = cast, round, now + COOLDOWN
    inst.components.combat:StartAttack()
    inst.sg:GoToState(STATE, cast)
    return true
end

return M
