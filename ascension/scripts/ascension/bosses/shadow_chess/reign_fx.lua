local origin = require("ascension.bosses.shadow_chess.origin")
local geo = require("ascension.bosses.shadow_chess.geometry")

local M = {}
local POSE, WATCH = "asc_reign_pose", "asc_reign_watch"
local ROLES = { "rook", "knight", "bishop" }
local TRACE = origin.Trace
local WALK_SPEED = { rook = 2.9, knight = 4.5, bishop = 3.45 }
local REACTION = { rook = 0.26, knight = 0.12, bishop = 0.38 }
local HARD_STATE =
    { death = true, evolved_death = true, despawn = true, sink = true, washed_ashore = true, wash_ashore = true }

local function shown(state)
    if not state.show then
        state.show = { effects = {}, tasks = {}, shields = {} }
    end
    return state.show
end

local function stop(inst)
    inst.Physics:ClearMotorVelOverride()
    inst.components.locomotor:Stop()
end

local function face(inst, dx, dz)
    inst.Transform:SetRotation(-math.atan2(dz, dx) * RADIANS)
end

local function role_actor(group, role)
    local inst = group.members[role]
    return origin.Alive(inst) and inst or nil
end

local function sound(inst, key, volume)
    if inst then
        inst.SoundEmitter:PlaySound(key, nil, volume or 1)
    end
end

local function shape(group, state, name, point, scale, tint, lift)
    local effects = shown(state).effects
    if #effects >= 72 then
        for i = #effects, 1, -1 do
            if not effects[i]:IsValid() then
                table.remove(effects, i)
            end
        end
        if #effects >= 72 then
            return
        end
    end
    local fx = SpawnPrefab(name == "thunder" and "lightning" or "asc_reign_" .. name)
    if not fx then
        return
    end
    effects[#effects + 1] = fx
    fx:AddTag("asc_shadow_chess_fx")
    fx._asc_chess_fx_group = group.id
    local crest = shown(state).crest
    if crest then
        crest[#crest + 1] = fx
    end
    fx.Transform:SetPosition(point.x, lift or 0, point.z)
    if scale then
        fx.Transform:SetScale(scale, scale, scale)
    end
    if tint then
        fx.AnimState:SetMultColour(unpack(tint))
    end
    return fx
end

local function shield(group, state, inst, enable)
    local shields = shown(state).shields
    local old = shields[inst]
    if enable and (not old or not old:IsValid()) then
        local fx = SpawnPrefab("forcefieldfx")
        if not fx then
            return
        end
        fx:AddTag("asc_shadow_chess_fx")
        fx._asc_chess_fx_group = group.id
        fx.entity:SetParent(inst.entity)
        fx.Transform:SetPosition(0, 0.2, 0)
        fx.Transform:SetScale(1.15, 1.15, 1.15)
        fx.persists = false
        shields[inst] = fx
    elseif not enable and old then
        shields[inst] = nil
        if old:IsValid() then
            old:Remove()
        end
    end
end

function M.Guard(group, state, inst, enable)
    if inst and inst:IsValid() then
        shield(group, state, inst, enable)
    end
end

local function pose(inst, group, state, clip, path, step, lead)
    inst.sg:GoToState(POSE, { group = group, state = state, clip = clip, path = path, step = step, lead = lead })
end

local function hold(inst, group, state, clip)
    pose(inst, group, state, clip)
    local dx, dz = geo.Axis(geo.Point(inst), state.center)
    if geo.DistSq(geo.Point(inst), state.center) > 0.06 then
        face(inst, dx, dz)
    end
end

function M.Allows(inst, name, reign)
    if name == POSE or name == WATCH or HARD_STATE[name] then
        return true
    end
    if name == "attack" then
        return reign.CanAttack(inst)
    end
    return reign.CanHit(inst) == true
end

local function safe_step(inst, from, to, group)
    local radius = inst:GetPhysicsRadius(0)
    if not geo.Clear(from, to, math.max(0.4, radius), geo.Blockers(from, 5, inst)) then
        return false
    end
    for _, actor in pairs(group.members) do
        if
            actor ~= inst
            and origin.Alive(actor)
            and geo.DistSq(to, geo.Point(actor)) < (radius + actor:GetPhysicsRadius(0) + 0.26) ^ 2
        then
            return false
        end
    end
    for _, player in ipairs(AllPlayers) do
        if origin.Alive(player) and geo.DistSq(to, geo.Point(player)) < (radius + 0.77) ^ 2 then
            return false
        end
    end
    return true
end

local function advance(inst, group, point, speed, step)
    -- At most one local ground probe per motor update. Bounded pose paths hold two waypoints.
    local here = geo.Point(inst)
    local dx, dz, distance = geo.Axis(here, point)
    local arrival, probe = step and 0.10 or 0.24, step and 0.35 or 0.75
    if
        distance < arrival
        or not (step or safe_step)(inst, here, geo.Offset(here, dx, dz, math.min(probe, distance)), group)
    then
        stop(inst)
        return false
    end
    face(inst, dx, dz)
    inst.Physics:SetMotorVelOverride(math.min(speed, distance / (2.4 * FRAMES)) / inst.Transform:GetScale(), 0, 0)
    return true
end

local function watch_goal(inst, data)
    local active = role_actor(data.group, data.state.active)
    if not active or active == inst then
        return
    end
    local at = geo.Point(active)
    local combat = active.components.combat
    local target = origin.Alive(combat.target) and geo.Point(combat.target) or data.state.center
    local dx, dz, length = geo.Axis(at, target)
    if length < 0.8 then
        local ang = -active.Transform:GetRotation() / RADIANS
        dx, dz = math.cos(ang), math.sin(ang)
    end
    local role = inst._asc_chess_role
    local slot = 0
    for _, key in ipairs(ROLES) do
        if key ~= data.state.active then
            slot = slot + 1
            if key == role then
                break
            end
        end
    end
    local side = slot == 1 and -1 or 1
    local theta = (role == "rook" and 1.97 or role == "knight" and 1.26 or 1.58) * side
    local ax, az = geo.Ray({ dx = dx, dz = dz }, theta)
    return geo.Offset(at, ax, az, 5.5), at
end

function M.Install(states)
    for _, role in ipairs(ROLES) do
        local prefix = "asc_reign_" .. role .. "_"
        local s = states[role]
        s[#s + 1] = State({
            name = POSE,
            tags = { "busy", "noattack" },
            onenter = function(inst, data)
                inst.sg.statemem.reign_visual = data
                stop(inst)
                if data.clip then
                    inst.AnimState:PlayAnimation(prefix .. data.clip)
                    inst.AnimState:PushAnimation("idle_loop", true)
                else
                    inst.AnimState:PlayAnimation("idle_loop", true)
                end
            end,
            onupdate = function(inst)
                local data = inst.sg.statemem.reign_visual
                if data.lead and inst.sg:GetTimeInState() < data.lead then
                    return
                end
                local path = data.path
                if path and not advance(inst, data.group, path[1], WALK_SPEED[role], data.step) then
                    table.remove(path, 1)
                end
                if path and #path == 0 then
                    data.path = nil
                end
            end,
            onexit = stop,
        })
        s[#s + 1] = State({
            name = WATCH,
            tags = { "busy", "noattack" },
            onenter = function(inst, data)
                inst.sg.statemem.reign_visual = data
                data.next = GetTime() + REACTION[role]
                stop(inst)
                inst.AnimState:PlayAnimation("idle_loop", true)
            end,
            -- At most about 8 path probes/s per watcher. Three fixed actor slots and online players only.
            onupdate = function(inst)
                local data = inst.sg.statemem.reign_visual
                if GetTime() < data.next then
                    return
                end
                data.next = GetTime() + REACTION[role]
                local goal, active = watch_goal(inst, data)
                local distance = goal and math.sqrt(geo.DistSq(geo.Point(inst), goal)) or 0
                local prior = data.speed or 0
                local top = WALK_SPEED[role]
                data.speed = math.min(top, distance * 0.9, prior + top * (role == "rook" and 0.25 or 0.55))
                local moving = distance > 0.7 and advance(inst, data.group, goal, data.speed)
                if moving then
                    if not data.moving then
                        inst.AnimState:PlayAnimation("walk_pre")
                        inst.AnimState:PushAnimation("walk_loop", true)
                    end
                else
                    stop(inst)
                    if data.moving then
                        inst.AnimState:PlayAnimation("walk_pst")
                        inst.AnimState:PushAnimation("idle_loop", true)
                    end
                    if active then
                        face(inst, geo.Axis(geo.Point(inst), active))
                    end
                end
                data.moving = moving
            end,
            onexit = stop,
        })
    end
end

local function defer(state, time, fn)
    local tasks = shown(state).tasks
    local token = state.token
    local task
    task = TheWorld:DoTaskInTime(time, function()
        tasks[task] = nil
        if not state.ended and state.token == token then
            fn()
        end
    end)
    tasks[task] = true
end

function M.Begin(group, state)
    local caster = role_actor(group, state.summoner)
    if not caster then
        return
    end
    shield(group, state, caster, true)
    hold(caster, group, state, "call")
    sound(caster, caster.sounds.taunt)
    for _, at in pairs(state.landing or {}) do
        shape(group, state, "ink", at, 0.82, { 0.47, 0.24, 0.70, 0.96 }, 0.12)
        shape(group, state, "fall", at, 0.6, { 0.38, 0.30, 0.49, 0.85 })
    end
    defer(state, 1.1, function()
        for _, at in pairs(state.landing) do
            shape(group, state, "ink", at, 1.2, { 0.50, 0.25, 0.72, 1 }, 0.18)
        end
    end)
end

function M.RecallPoint(group, state, role, point)
    shape(group, state, "thunder", point, 2.7, { 0.87, 0.90, 1, 1 })
    shape(group, state, "fall", point, 1.45, { 0.61, 0.47, 0.72, 0.85 })
    shape(group, state, "riftcrack", point, 0.66, { 0.54, 0.29, 0.78, 1 })
end

function M.Revive(group, state, role, point)
    local debris = shape(group, state, "debris", point, role == "rook" and 1.85 or 1.3)
    sound(debris, "dontstarve/common/chesspile_ressurect")
    shape(group, state, "rock", point, 1.35, { 0.54, 0.41, 0.65, 0.88 })
    shape(group, state, "rift", point, 1.35, { 0.52, 0.34, 0.77, 0.95 })
end

function M.Recalled(group, state, inst, role)
    shield(group, state, inst, true)
    hold(inst, group, state, "rise")
end

local function spokes(group, state, point, count, radius, name, scale, tint, lift)
    for i = 1, count do
        local a = i * TWOPI / count
        local at = geo.Offset(point, math.cos(a), math.sin(a), radius)
        shape(group, state, name, at, scale, tint, lift and (i % 3) * lift or nil)
    end
end

function M.Phase(group, state, stage)
    local center = state.center
    local actor = role_actor(group, stage)
    if stage == "assembly" then
        for _, role in ipairs(ROLES) do
            local inst = role_actor(group, role)
            if inst then
                shield(group, state, inst, false)
                hold(inst, group, state, "brace")
            end
        end
    elseif stage == "rook" and actor then
        hold(actor, group, state, "strike")
        local at = geo.Point(actor)
        shape(group, state, "sink", at, 1.85, { 0.44, 0.32, 0.53, 1 })
        shape(group, state, "fall", at, 1.9)
        sound(actor, "dontstarve/creatures/together/antlion/sfx/ground_break")
        spokes(group, state, at, 3, 2.75, "rock", 1.3, { 0.51, 0.40, 0.63, 0.93 })
    elseif stage == "knight" and actor then
        local at = geo.Point(actor)
        local dx, dz = geo.Axis(at, center)
        local to = geo.Offset(at, dx, dz, 1.45)
        pose(actor, group, state, "strike", safe_step(actor, at, to, group) and { to } or nil)
        local swipe = shape(group, state, "swipe", geo.Offset(at, dx, dz, 0.66), 1.42, { 0.69, 0.31, 1, 0.95 })
        if swipe then
            face(swipe, dx, dz)
        end
        shape(group, state, "ink", at, 1.66, { 0.57, 0.26, 0.85, 0.9 }, 0.7)
        sound(actor, actor.sounds.attack)
    elseif stage == "bishop" and actor then
        hold(actor, group, state, "brace")
        local at = geo.Point(actor)
        shape(group, state, "feathers", at, 1.85, { 0.60, 0.43, 1, 0.94 })
        shape(group, state, "pillar", at, 1.55, { 0.38, 0.20, 0.64, 1 })
        sound(actor, actor.sounds.taunt)
    elseif stage == "peak" then
        for _, role in ipairs(ROLES) do
            local inst = role_actor(group, role)
            if inst then
                hold(inst, group, state, "strike")
            end
        end
        local crest, visual = {}, shown(state)
        visual.crest = crest
        local burst = shape(group, state, "rift", center, 2.55, { 0.43, 0.17, 0.70, 1 })
        sound(burst, "dontstarve/creatures/together/stalker/fossil_spike")
        spokes(group, state, center, 6, 4.1, "feathers", 2.05, { 0.38, 0.26, 0.65, 1 }, 0.62)
        spokes(group, state, center, 6, 7, "flame", 2.35, { 0.44, 0.21, 0.69, 0.97 }, 0.44)
        spokes(group, state, center, 6, 9.6, "riftcrack", 2.15, { 0.45, 0.28, 0.67, 0.95 })
        spokes(group, state, center, 6, 5.65, "ink", 2.0, { 0.56, 0.28, 0.82, 0.94 }, 0.98)
        spokes(group, state, center, 4, 3.35, "rock", 1.5, { 0.48, 0.35, 0.72, 0.94 }, 0.44)
        visual.crest = nil
        defer(state, 0.78, function()
            for _, fx in ipairs(crest) do
                if fx:IsValid() then
                    fx.AnimState:SetMultColour(0.25, 0.14, 0.36, 0.33)
                end
            end
        end)
        defer(state, 1.03, function()
            for _, fx in ipairs(crest) do
                if fx:IsValid() then
                    fx:Remove()
                end
            end
        end)
    end
end

function M.PeakFeedback(group, state, player)
    local p = geo.Point(player)
    local fog = shape(group, state, "veil", p)
    if fog then
        fog:SetOwner(player)
    end
    local hit = shape(group, state, "impact", p, 1.35, { 0.61, 0.28, 0.85, 1 }, 0.7)
    sound(hit, "dontstarve/creatures/together/stalker/hit")
    player:ShakeCamera(CAMERASHAKE.FULL, 0.4, 0.018, 0.45)
end

local function braid(inst, group, next_point, side, step, bend)
    local p = geo.Point(inst)
    local dx, dz, length = geo.Axis(p, next_point)
    local mid = geo.Offset(geo.Offset(p, dx, dz, length * 0.55), -dz * side, dx * side, bend or 0.40)
    step = step or safe_step
    if step(inst, p, mid, group) and step(inst, mid, next_point, group) then
        return { mid, next_point }
    end
end

local function keeps_clear(from, to, other, radius)
    local dx, dz, length = geo.Axis(from, to)
    local along = (other.x - from.x) * dx + (other.z - from.z) * dz
    if geo.DistSq(from, other) < radius * radius then
        return along <= 0
    end
    local closest = geo.Offset(from, dx, dz, math.max(0, math.min(length, along)))
    return geo.DistSq(closest, other) >= radius * radius
end

local function exchange_step(inst, from, to, group)
    local radius = inst:GetPhysicsRadius(0)
    if not geo.Clear(from, to, math.max(0.4, radius), geo.Blockers(from, 5, inst)) then
        return false
    end
    for _, actor in pairs(group.members) do
        if
            actor ~= inst
            and origin.Alive(actor)
            and not keeps_clear(from, to, geo.Point(actor), radius + actor:GetPhysicsRadius(0) + 0.26)
        then
            return false
        end
    end
    for _, player in ipairs(AllPlayers) do
        if origin.Alive(player) and not keeps_clear(from, to, geo.Point(player), radius + 0.77) then
            return false
        end
    end
    return true
end

local function exchange_path(inst, group, dx, dz, reach, angle)
    local at = geo.Point(inst)
    -- Up to six short alternatives per actor, each with at most two local probes.
    for _, fraction in ipairs({ 1, 0.65, 0.42 }) do
        for _, side in ipairs({ 1, -1 }) do
            local ax, az = geo.Ray({ dx = dx, dz = dz }, angle * side)
            local to = geo.Offset(at, ax, az, reach * fraction)
            local path = braid(inst, group, to, side, exchange_step, 0.22 * fraction)
            if path then
                return path
            end
        end
    end
end

local function rook_exchange(group, state, rook, knight)
    local anchor = geo.Point(rook)
    local dx, dz = geo.Axis(geo.Point(knight), anchor)
    local retreat = exchange_path(rook, group, dx, dz, 1.35, 0.55)
    if retreat then
        face(rook, geo.Axis(anchor, retreat[1]))
    end
    pose(rook, group, state, "yield", retreat, exchange_step, 0.10)
    pose(knight, group, state)
    defer(state, 0.20, function()
        if not origin.Alive(knight) then
            return
        end
        local ax, az, distance = geo.Axis(geo.Point(knight), anchor)
        local approach = distance > 0.5 and exchange_path(knight, group, ax, az, math.min(1.10, distance - 0.25), 0.27)
        if approach then
            face(knight, geo.Axis(geo.Point(knight), approach[1]))
        end
        pose(knight, group, state, "press", approach, exchange_step, 0.06)
    end)
end

local function handoff(group, state, inst, role)
    local old = role_actor(group, state.previous)
    if old and state.previous == "rook" and role == "knight" then
        rook_exchange(group, state, old, inst)
        return
    end
    if old and old ~= inst then
        local a = geo.Point(old)
        local dx, dz = geo.Axis(geo.Point(inst), a)
        local to = geo.Offset(a, dx, dz, 1.60)
        pose(old, group, state, "swap", braid(old, group, to, 1))
    end
    local a = geo.Point(inst)
    local dx, dz = geo.Axis(a, old and geo.Point(old) or state.center)
    pose(inst, group, state, "swap", braid(inst, group, geo.Offset(a, dx, dz, 1.48), -1))
end

function M.Grant(group, state, inst, role, done)
    local function enter()
        if not origin.Alive(inst) or not done() then
            return
        end
        for _, key in ipairs(ROLES) do
            local actor = role_actor(group, key)
            if actor then
                shield(group, state, actor, key ~= role)
                if key == role then
                    if origin.Alive(actor.components.combat.target) then
                        face(actor, geo.Axis(geo.Point(actor), geo.Point(actor.components.combat.target)))
                    end
                    actor.sg:GoToState("idle")
                else
                    actor.sg:GoToState(WATCH, { group = group, state = state })
                end
            end
        end
    end
    if state.previous and state.previous ~= role then
        handoff(group, state, inst, role)
        defer(state, 0.8, enter)
    else
        enter()
    end
end

function M.Grow(group, state, alive, done)
    local started = GetTime()
    local token = state.token
    local initial = {}
    if state.last_death then
        shape(group, state, "pillar", state.last_death, #alive == 1 and 1.85 or 1.4, { 0.47, 0.21, 0.70, 1 })
    end
    for _, role in ipairs(ROLES) do
        local inst = role_actor(group, role)
        if inst then
            initial[role] = inst.Transform:GetScale()
            hold(inst, group, state, "grow")
            shield(group, state, inst, true)
            shape(group, state, "pillar", geo.Point(inst), 1.05, { 0.42, 0.16, 0.61, 0.94 })
            if state.last_death then
                local deathpoint = state.last_death
                local toward_x, toward_z, distance = geo.Axis(deathpoint, geo.Point(inst))
                for i = 1, 4 do
                    local a = geo.Offset(deathpoint, toward_x, toward_z, distance * i / 5)
                    defer(state, 0.075 * i, function()
                        shape(group, state, "ink", a, #alive == 1 and 1.35 or 1, { 0.54, 0.23, 0.83, 0.94 }, 0.23 * i)
                    end)
                end
            end
        end
    end
    local tasks = shown(state).tasks
    local task
    task = TheWorld:DoPeriodicTask(FRAMES, function()
        if state.ended or state.token ~= token then
            task:Cancel()
            tasks[task] = nil
            return
        end
        local t = math.min(1, (GetTime() - started) / 0.9)
        local eased = t * t * (3 - 2 * t)
        for role, scale in pairs(initial) do
            local inst = role_actor(group, role)
            if inst then
                local final = state.base[role].scale * state.growth_scale
                local value = scale + (final - scale) * eased
                inst.Transform:SetScale(value, value, value)
                if t >= 1 then
                    sound(inst, "dontstarve/creatures/together/antlion/sfx/ground_break", 0.67)
                    shape(group, state, "fall", geo.Point(inst), 1.2)
                end
            end
        end
        if t >= 1 then
            task:Cancel()
            tasks[task] = nil
            done()
        end
    end)
    tasks[task] = true
end

function M.End(group, state, reason)
    local visual = shown(state)
    for task in pairs(visual.tasks) do
        task:Cancel()
    end
    for _, fx in ipairs(visual.effects) do
        if fx:IsValid() then
            fx:Remove()
        end
    end
    for _, fx in pairs(visual.shields) do
        if fx:IsValid() then
            fx:Remove()
        end
    end
    state.show = nil
    for _, role in ipairs(ROLES) do
        local inst = role_actor(group, role)
        if inst and (inst.sg.currentstate.name == POSE or inst.sg.currentstate.name == WATCH) then
            inst.sg:GoToState("idle")
        end
    end
end

-- Native animations and callbacks stay in the original StateGraph. Only register visual impact at their contacts.
function M.WrapNative(sg, role)
    if role == "bishop" then
        local state = sg.states.attack_loop
        local enter, exit = state.onenter, state.onexit
        state.onenter = function(inst, ...)
            enter(inst, ...)
            local group = inst._asc_chess_group
            local live = group and group.phase == "reign" and group.reign
            if live and live.growth_scale > 1 then
                inst.sg.statemem.reign_echo = inst:DoPeriodicTask(TUNING.SHADOW_BISHOP.ATTACK_TICK, function()
                    shape(
                        group,
                        live,
                        "feathers",
                        geo.Point(inst),
                        0.52 * inst.components.combat.hitrange,
                        { 0.49, 0.33, 0.76, 0.82 }
                    )
                end, TUNING.SHADOW_BISHOP.ATTACK_START_TICK)
            end
        end
        state.onexit = function(inst, ...)
            local task = inst.sg.statemem.reign_echo
            if task then
                task:Cancel()
            end
            return exit(inst, ...)
        end
        return
    end
    local names = role == "rook" and { attack_teleport = 17 } or { attack_short = 3, attack_long = 5 }
    for name, frame in pairs(names) do
        local state = sg.states[name]
        for _, entry in ipairs(state.timeline) do
            if math.abs(entry.time - frame * FRAMES) < 0.001 then
                local original = entry.fn
                entry.fn = function(inst, ...)
                    local group = inst._asc_chess_group
                    local live = group and group.phase == "reign" and group.reign
                    if live and live.base and live.base[role] and (live.growth_scale or 1) > 1 then
                        local range = inst.components.combat.hitrange
                        local at = geo.Point(inst)
                        shape(
                            group,
                            live,
                            role == "rook" and "fall" or "swipe",
                            at,
                            range / live.base[role].hitrange,
                            { 0.56, 0.37, 0.81, 0.84 }
                        )
                    end
                    return original(inst, ...)
                end
                break
            end
        end
    end
end

return M
