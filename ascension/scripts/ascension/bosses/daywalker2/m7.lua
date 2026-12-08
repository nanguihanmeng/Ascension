local M = {}
local field = require("ascension.bosses.daywalker2.m7_field")
local PICK, LIFT, PRESS = "asc_dw2_m7_pick", "asc_dw2_m7_lift", "asc_dw2_m7_press"
local RUN, BRAKE, AIM = "asc_dw2_m7_run", "asc_dw2_m7_brake", "asc_dw2_m7_aim"
local TOSS, CRUSH, REST = "asc_dw2_m7_toss", "asc_dw2_m7_crush", "asc_dw2_m7_rest"
local OUTER = "asc_dw2_m7_outer"
local SLOT, STOP, RADIUS, LAND_TOLERANCE = 2, 4.6, 4.3, 1.15
local CAPS = { ignorewalls = false, ignorecreep = true }
local ACTIVE = { "busy", "attack", "nointerrupt", "nosleep", "noelectrocute", "overridelocomote", "jumping" }

local function valid(entity)
    return entity ~= nil and entity:IsValid()
end

local function ground(x, z)
    return TheWorld.Map:IsPassableAtPoint(x, 0, z) and not TheWorld.Map:IsPointNearHole(Vector3(x, 0, z))
end

local function clear(x, z, tx, tz)
    return ground(x, z) and ground(tx, tz) and TheWorld.Pathfinder:IsClear(x, 0, z, tx, 0, tz, CAPS)
end

local function band(x, z, tx, tz, nx, nz, width)
    for _, offset in ipairs({ -width, 0, width }) do
        local a, b = offset * nx, offset * nz
        if not clear(x + a, z + b, tx + a, tz + b) then
            return false
        end
        for t = 0.125, 0.875, 0.125 do
            if not ground(x + (tx - x) * t + a, z + (tz - z) * t + b) then
                return false
            end
        end
    end
    return true
end

local function emit(inst, cast, stage, row)
    if not M.trace then
        return
    end
    row = row or {}
    row.stage, row.boss, row.cast, row.item = stage, inst.GUID, cast.id, cast.item.GUID
    row.at = GetTime()
    row.x, row.y, row.z = inst.Transform:GetWorldPosition()
    inst:PushEvent("asc_dw2_m7_trace", row)
end

local function play(inst, clip, loop)
    inst.AnimState:PlayAnimation(clip, loop)
end

local function stop(inst)
    inst.Physics:ClearMotorVelOverride()
    inst.components.locomotor:Stop()
    inst.Physics:Stop()
end

local function fx(cast, prefab, x, z, scale)
    local item = SpawnPrefab(prefab)
    if valid(item) then
        item.Transform:SetPosition(x, 0, z)
        item.Transform:SetScale(scale, scale, scale)
        cast.effects[#cast.effects + 1] = item
    end
    return item
end

local function active(inst, cast)
    return cast ~= nil and valid(inst) and inst._asc_dw2_m7 == cast and cast.danger
end

local function held(inst, cast)
    return active(inst, cast)
        and valid(cast.item)
        and cast.item._asc_dw2_owner == cast
        and inst.components.inventory:GetItemInSlot(SLOT) == cast.item
        and cast.item.components.inventoryitem.owner == inst
        and inst.equipswing == "object"
end

local function clear_resources(inst, cast)
    if cast.expiry then
        cast.expiry:Cancel()
        cast.expiry = nil
    end
    if valid(cast.item) then
        local projectile = cast.item.components.complexprojectile
        if projectile then
            projectile:Cancel()
        end
        cast.item:Remove()
    end
    if cast.grip then
        inst._asc_dw2_m7_equip(inst, "swing", nil)
        cast.grip = nil
    end
    inst.AnimState:ShowSymbol("scrap_debris")
    inst.AnimState:ShowSymbol("swap_object")
    for _, entity in ipairs(cast.effects) do
        if valid(entity) then
            entity:Remove()
        end
    end
    cast.effects = {}
end

local function end_danger(inst, reason)
    local cast = inst._asc_dw2_m7
    if cast == nil or not cast.danger then
        return
    end
    cast.danger = false
    stop(inst)
    clear_resources(inst, cast)
    emit(inst, cast, "danger_end", { reason = reason })
    if cast.death or cast.defeat then
        inst._asc_dw2_m7 = nil
        inst.entity:SetCanSleep(true)
        local pending = cast.death or cast.defeat
        emit(inst, cast, "pending_handoff", { kind = cast.death and "death" or "defeat" })
        if cast.death then
            inst._asc_dw2_m7_replay_death = true
            inst.components.health:SetMinHealth(0)
            inst.components.health:SetVal(0, pending.cause, pending.afflicter)
            inst._asc_dw2_m7_replay_death = nil
        else
            inst:MakeDefeated(pending.force)
            if inst.defeated then
                inst:PushEvent("minhealth", { cause = pending.cause, afflicter = pending.afflicter })
            end
        end
    else
        inst.sg:GoToState(REST, reason)
    end
end

local function strike(inst, cast, phase, x, z, radius, damage, footprint)
    local seen = cast.hits[phase] or {}
    cast.hits[phase] = seen
    for _, player in ipairs(AllPlayers) do
        if not active(inst, cast) then
            break
        end
        if
            valid(player)
            and not seen[player]
            and not player:HasTag("playerghost")
            and player.components.health
            and not player.components.health:IsDead()
            and player.components.combat
            and player.components.combat:CanBeAttacked(inst)
        then
            local px, _, pz = player.Transform:GetWorldPosition()
            if
                (px - x) ^ 2 + (pz - z) ^ 2 <= radius ^ 2
                and ground(px, pz)
                and (not footprint or footprint(px, pz))
            then
                seen[player] = true
                emit(inst, cast, "attack", { phase = phase, target = player.GUID, damage = damage, px = px, pz = pz })
                player.components.combat:GetAttacked(inst, damage)
            end
        end
    end
end

function M.OnLanding(inst, cast, item)
    if
        not active(inst, cast)
        or cast.item ~= item
        or not valid(item)
        or item._asc_dw2_owner ~= cast
        or not cast.flying
        or cast.landed
    then
        return false
    end
    cast.flying = false
    if cast.expiry then
        cast.expiry:Cancel()
        cast.expiry = nil
    end
    local x, y, z = item.Transform:GetWorldPosition()
    if math.abs(y) > 0.18 or not ground(x, z) or (x - cast.tx) ^ 2 + (z - cast.tz) ^ 2 > LAND_TOLERANCE ^ 2 then
        emit(inst, cast, "miss", { px = x, py = y, pz = z })
        end_danger(inst, "land_outside")
        return false
    end
    cast.landed = true
    inst.SoundEmitter:PlaySound("qol1/daywalker_scrappy/pile_throw_land")
    emit(inst, cast, "land", { px = x, py = y, pz = z })
    if inst.sg.currentstate.name == TOSS and inst.sg.statemem.finished then
        inst.sg:GoToState(CRUSH)
    end
    return true
end

local function launch(inst)
    local cast = inst._asc_dw2_m7
    if not held(inst, cast) or not cast.stopped or not ground(cast.tx, cast.tz) then
        end_danger(inst, "throw_unavailable")
        return
    end
    local item = cast.item
    if
        inst.components.inventory:RemoveItemBySlot(SLOT) ~= item
        or not valid(item)
        or item.components.inventoryitem.owner
    then
        end_danger(inst, "hand_detach_failed")
        return
    end
    inst._asc_dw2_m7_equip(inst, "swing", nil)
    cast.grip = nil
    if valid(cast.raised) then
        cast.raised:Remove()
    end
    local x, _, z = inst.Transform:GetWorldPosition()
    local length = math.sqrt((cast.tx - x) ^ 2 + (cast.tz - z) ^ 2)
    local dx, dz = (cast.tx - x) / length, (cast.tz - z) / length
    item.Physics:Teleport(x + 0.8 * dx, 2.45, z + 0.8 * dz)
    item:AddComponent("complexprojectile")
    local projectile = item.components.complexprojectile
    projectile.usehigharc = false
    projectile:SetKeepOnDeflect(true)
    projectile:SetHorizontalSpeedForDistance(length - 0.8, 15)
    projectile:SetOnHit(function()
        M.OnLanding(inst, cast, item)
    end)
    projectile:Launch(Vector3(cast.tx, 0, cast.tz), inst)
    projectile.velocity.x = projectile.velocity.x * 1.08
    cast.flying = true
    cast.expiry = inst:DoTaskInTime(2.5, function()
        if active(inst, cast) and cast.flying then
            end_danger(inst, "flight_timeout")
        end
    end)
    emit(inst, cast, "launch", { tx = cast.tx, tz = cast.tz })
end

local function done(fn)
    return EventHandler("animover", function(inst)
        if inst.AnimState:AnimDone() then
            fn(inst, inst._asc_dw2_m7)
        end
    end)
end

local function brake(inst, cast, blocked)
    stop(inst)
    cast.stopped = not blocked
    cast.blocked = blocked
    inst.sg:GoToState(BRAKE)
end

M.states = {
    State({
        name = PICK,
        tags = ACTIVE,
        onenter = function(inst)
            inst:SetStalking(nil)
            stop(inst)
            local cast = inst._asc_dw2_m7
            inst.Transform:SetRotation(cast.rot)
            play(inst, "rummage_pre")
            inst.AnimState:PushAnimation("rummage_loop", true)
            inst.SoundEmitter:PlaySound("qol1/daywalker_scrappy/rummage_lp", "asc_dw2_m7_rummage")
            fx(cast, "asc_dw2_m7_mark", cast.hx, cast.hz, 0.85)
            field.warn(cast, fx)
            inst.sg:SetTimeout(1.05)
        end,
        ontimeout = function(inst)
            inst.sg:GoToState(LIFT)
        end,
        onexit = function(inst)
            inst.SoundEmitter:KillSound("asc_dw2_m7_rummage")
        end,
    }),
    State({
        name = LIFT,
        tags = ACTIVE,
        onenter = function(inst)
            local cast = inst._asc_dw2_m7
            inst.Transform:SetNoFaced()
            play(inst, "lift_object_pre")
            inst.AnimState:PushAnimation("lift_object_loop", true)
            emit(inst, cast, "lift")
        end,
        timeline = {
            FrameEvent(2, function(inst)
                local cast = inst._asc_dw2_m7
                local inv = inst.components.inventory
                if
                    not valid(cast.item)
                    or cast.item._asc_dw2_owner ~= cast
                    or inv:GetItemInSlot(SLOT)
                    or cast.item.components.inventoryitem.owner
                    or not inst:IsNear(cast.item, 1.4)
                    or not ground(cast.hx, cast.hz)
                then
                    end_danger(inst, "pickup_unavailable")
                    return
                end
                inv:GiveItem(cast.item, SLOT)
                if inv:GetItemInSlot(SLOT) ~= cast.item then
                    end_danger(inst, "pickup_unavailable")
                    return
                end
                inst._asc_dw2_m7_equip(inst, "swing", "object")
                cast.grip = true
                emit(inst, cast, "held", { slot = SLOT, owner = cast.item.components.inventoryitem.owner == inst })
            end),
            FrameEvent(25, function(inst)
                play(inst, "lift_object_pst")
            end),
        },
        events = {
            done(function(inst, cast)
                if inst.sg:GetTimeInState() < 25 * FRAMES then
                    return
                end
                if not held(inst, cast) then
                    end_danger(inst, "grip_lost")
                    return
                end
                inst.sg:GoToState(PRESS)
            end),
        },
        onexit = function(inst)
            inst.Transform:SetFourFaced()
        end,
    }),
    State({
        name = PRESS,
        tags = ACTIVE,
        onenter = function(inst)
            local cast = inst._asc_dw2_m7
            inst.Transform:SetRotation(cast.rot)
            play(inst, "tackle_pre")
            inst.SoundEmitter:PlaySound("daywalker/voice/speak_short")
            emit(inst, cast, "press", { sx = cast.sx, sz = cast.sz, rotation = cast.rot })
            field.first(inst, cast, fx, strike, emit)
        end,
        events = {
            done(function(inst, cast)
                if not held(inst, cast) then
                    end_danger(inst, "grip_lost")
                    return
                end
                inst.sg:GoToState(RUN)
            end),
        },
    }),
    State({
        name = RUN,
        tags = ACTIVE,
        onenter = function(inst)
            play(inst, "tackle", true)
            inst.SoundEmitter:PlaySound(inst.footstep)
            inst.sg:SetTimeout(0.83)
            emit(inst, inst._asc_dw2_m7, "run")
        end,
        onupdate = function(inst)
            local cast = inst._asc_dw2_m7
            if not held(inst, cast) then
                end_danger(inst, "grip_lost")
                return
            end
            local x, _, z = inst.Transform:GetWorldPosition()
            local q = (x - cast.x) * cast.fx + (z - cast.z) * cast.fz
            local lateral = math.abs((x - cast.x) * cast.nx + (z - cast.z) * cast.nz)
            if lateral > 0.55 then
                brake(inst, cast, true)
                return
            end
            if field.contact(inst, cast, q, lateral, fx, strike, emit) == false then
                end_danger(inst, "pile_invalid")
                return
            end
            if q >= STOP - 0.28 then
                brake(inst, cast, false)
                return
            end
            local step = math.min(STOP - q, 1.4)
            if not clear(x, z, x + cast.fx * step, z + cast.fz * step) then
                brake(inst, cast, true)
                return
            end
            inst.Physics:SetMotorVelOverride(9, 0, 0)
        end,
        timeline = {
            FrameEvent(6, function(inst)
                local x, _, z = inst.Transform:GetWorldPosition()
                fx(inst._asc_dw2_m7, "collapse_small", x, z, 0.95)
            end),
        },
        ontimeout = function(inst)
            brake(inst, inst._asc_dw2_m7, true)
        end,
        onexit = stop,
    }),
    State({
        name = BRAKE,
        tags = ACTIVE,
        onenter = function(inst)
            local cast = inst._asc_dw2_m7
            play(inst, cast.blocked and "tackle_hit" or "tackle_pst")
            if cast.blocked then
                inst.AnimState:PushAnimation("hit", false)
            end
            local x, _, z = inst.Transform:GetWorldPosition()
            fx(cast, "collapse_small", x, z, 1.1)
            emit(inst, cast, "brake", { blocked = cast.blocked, rotation = inst.Transform:GetRotation() })
        end,
        events = {
            done(function(inst, cast)
                if cast.blocked then
                    end_danger(inst, "blocked")
                    return
                end
                if not held(inst, cast) then
                    end_danger(inst, "grip_lost")
                    return
                end
                local vx, _, vz = inst.Physics:GetVelocity()
                local x, _, z = inst.Transform:GetWorldPosition()
                if vx ^ 2 + vz ^ 2 > 0.16 or (x - cast.sx) ^ 2 + (z - cast.sz) ^ 2 > 0.9 ^ 2 then
                    end_danger(inst, "not_stopped")
                    return
                end
                inst.sg:GoToState(AIM)
            end),
        },
    }),
    State({
        name = AIM,
        tags = ACTIVE,
        onenter = function(inst)
            local cast = inst._asc_dw2_m7
            inst:ForceFacePoint(cast.tx, 0, cast.tz)
            play(inst, "throw_pre")
            inst.SoundEmitter:PlaySound("daywalker/voice/speak_short")
            cast.landing_cue = fx(cast, "asc_dw2_m7_mark", cast.tx, cast.tz, 2.5)
            cast.landing_shadow = fx(cast, "asc_dw2_m7_shadow", cast.tx, cast.tz, 1.35)
            emit(inst, cast, "throw_lock", { tx = cast.tx, tz = cast.tz })
        end,
        timeline = {
            FrameEvent(5, function(inst)
                local cast = inst._asc_dw2_m7
                if not held(inst, cast) then
                    end_danger(inst, "grip_lost")
                    return
                end
                local raised = SpawnPrefab("asc_dw2_m7_raised")
                if valid(raised) then
                    inst.AnimState:HideSymbol("scrap_debris")
                    inst.AnimState:HideSymbol("swap_object")
                    raised.Follower:FollowSymbol(inst.GUID, "scrap_debris", 0, 0, 0, true)
                    cast.raised = raised
                    cast.effects[#cast.effects + 1] = raised
                end
            end),
        },
        events = {
            done(function(inst, cast)
                if not held(inst, cast) then
                    end_danger(inst, "grip_lost")
                    return
                end
                inst.sg:GoToState(TOSS)
            end),
        },
    }),
    State({
        name = TOSS,
        tags = ACTIVE,
        onenter = function(inst)
            play(inst, "throw")
            inst.SoundEmitter:PlaySound("daywalker/voice/attack_big")
        end,
        timeline = { FrameEvent(21, launch) },
        events = {
            done(function(inst, cast)
                inst.sg.statemem.finished = true
                if cast.landed then
                    inst.sg:GoToState(CRUSH)
                end
            end),
        },
    }),
    State({
        name = CRUSH,
        tags = ACTIVE,
        onenter = function(inst)
            local cast = inst._asc_dw2_m7
            if not cast.landed then
                end_danger(inst, "land_missing")
                return
            end
            play(inst, "throw_pst")
            fx(cast, "groundpoundring_fx", cast.tx, cast.tz, 1.4)
            fx(cast, "asc_dw2_m7_scrap", cast.tx - cast.nx * cast.side, cast.tz - cast.nz * cast.side, 1.32)
            local x, z = field.point(cast, 8.2, -2.75)
            fx(cast, "asc_dw2_m7_dust", x, z, 0.93)
            x, z = field.point(cast, 7.2, -3.75)
            fx(cast, "asc_dw2_m7_dust", x, z, 0.75)
            emit(inst, cast, "collapse", { tx = cast.tx, tz = cast.tz, radius = RADIUS })
            strike(inst, cast, "local", cast.tx, cast.tz, RADIUS, 380)
            inst.sg:SetTimeout(0.55)
        end,
        ontimeout = function(inst)
            local cast = inst._asc_dw2_m7
            if valid(cast.landing_cue) then
                cast.landing_cue:Remove()
            end
            if valid(cast.landing_shadow) then
                cast.landing_shadow:Remove()
            end
            inst.sg:GoToState(OUTER)
        end,
    }),
    State({
        name = OUTER,
        tags = ACTIVE,
        onenter = function(inst)
            local cast = inst._asc_dw2_m7
            stop(inst)
            inst.Transform:SetRotation(cast.rot)
            play(inst, "atk_slam_pre")
            inst.SoundEmitter:PlaySound("daywalker/action/attack_slam_whoosh")
            field.outer_warning(inst, cast, fx, emit)
            inst.sg:SetTimeout(4.35)
        end,
        timeline = {
            FrameEvent(21, function(inst)
                play(inst, "atk_slam")
            end),
            FrameEvent(47, function(inst)
                field.pulse(inst, inst._asc_dw2_m7, 1, fx, strike, emit)
            end),
            FrameEvent(73, function(inst)
                field.pulse(inst, inst._asc_dw2_m7, 2, fx, strike, emit)
            end),
            FrameEvent(99, function(inst)
                field.pulse(inst, inst._asc_dw2_m7, 3, fx, strike, emit)
            end),
        },
        ontimeout = function(inst)
            end_danger(inst, "complete")
        end,
    }),
    State({
        name = REST,
        tags = { "busy" },
        onenter = function(inst, reason)
            play(inst, "idle", true)
            emit(inst, inst._asc_dw2_m7, "recover", { reason = reason, window = 4 })
            inst.sg:SetTimeout(4)
        end,
        ontimeout = function(inst)
            inst:StartAttackCooldown()
            inst.sg:GoToState("idle")
        end,
        onexit = function(inst)
            local cast = inst._asc_dw2_m7
            if cast then
                inst._asc_dw2_m7 = nil
                inst.entity:SetCanSleep(true)
                emit(inst, cast, "release")
            end
        end,
    }),
}

function M.TryStart(inst, data)
    if
        inst._asc_dw2_m7_spent
        or inst._asc_dw2_m7
        or inst._asc_dw2_cast
        or inst.buried
        or inst.defeated
        or not inst.hostile
        or inst.canswing
        or inst.cantackle
        or inst.cancannon
        or inst.sg:HasStateTag("busy")
        or not data
        or not valid(data.junk)
        or not data.loot
    then
        return false
    end
    local cmp = inst.components
    local target = cmp.combat.target
    if
        cmp.entitytracker:GetEntity("junk") ~= data.junk
        or not valid(target)
        or not target:HasTag("player")
        or not cmp.combat:CanTarget(target)
        or cmp.health:IsDead()
        or cmp.health:GetPercent() > 0.55
        or cmp.inventory:GetItemInSlot(1)
        or cmp.inventory:GetItemInSlot(SLOT)
    then
        return false
    end
    local x, y, z = inst.Transform:GetWorldPosition()
    local tx, _, tz = target.Transform:GetWorldPosition()
    local dx, dz = tx - x, tz - z
    local distance = math.sqrt(dx ^ 2 + dz ^ 2)
    if math.abs(y) > 0.2 or distance < 4 or distance > 8 then
        return false
    end
    local px, pz = dx / distance, dz / distance
    local nx, nz = -pz, px
    local hx, hz, sx, sz = x + 0.9 * px, z + 0.9 * pz, x + STOP * px, z + STOP * pz
    if not clear(x, z, hx, hz) or not band(x, z, sx, sz, nx, nz, 0.65) then
        return false
    end
    local side
    for _, s in ipairs({ 1, -1 }) do
        local ox, oz = x + field.lane * nx * s, z + field.lane * nz * s
        local ex, ez = ox + 38 * px, oz + 38 * pz
        local lx, lz = x + 7.8 * px - 1.1 * nx * s, z + 7.8 * pz - 1.1 * nz * s
        if band(ox, oz, ex, ez, nx, nz, field.halfwidth) and clear(sx, sz, lx, lz) then
            side, tx, tz = s, lx, lz
            break
        end
    end
    if not side then
        return false
    end
    local object = SpawnPrefab("asc_dw2_m7_heavy")
    if not valid(object) then
        return false
    end
    object.Physics:Teleport(hx, 0, hz)
    local cast = {
        id = inst.GUID,
        danger = true,
        item = object,
        effects = {},
        hits = {},
        x = x,
        z = z,
        fx = px,
        fz = pz,
        nx = nx,
        nz = nz,
        rot = math.atan2(-pz, px) / DEGREES,
        hx = hx,
        hz = hz,
        sx = sx,
        sz = sz,
        tx = tx,
        tz = tz,
        side = side,
    }
    if not field.seed(cast, fx) then
        clear_resources(inst, cast)
        return false
    end
    object._asc_dw2_owner = cast
    inst._asc_dw2_m7, inst._asc_dw2_m7_spent = cast, true
    inst.entity:SetCanSleep(false)
    emit(inst, cast, "start", { tx = tx, tz = tz, side = side })
    inst.sg:GoToState(PICK)
    return true
end

function M.Install(sg)
    local rummage = sg.events.rummage.fn
    sg.events.rummage.fn = function(inst, data)
        if not M.TryStart(inst, data) then
            rummage(inst, data)
        end
    end
    for _, name in ipairs({ "freeze", "gotosleep", "electrocute", "attacked", "teleported", "minhealth" }) do
        local handler = sg.events[name]
        local native = handler.fn
        handler.fn = function(inst, data)
            local cast = inst._asc_dw2_m7
            if not cast or not cast.danger then
                native(inst, data)
            end
        end
    end
end

function M.Attach(inst)
    inst._asc_dw2_m7_equip = inst.SetEquip
    inst.SetEquip = function(self, ...)
        if not (self._asc_dw2_m7 and self._asc_dw2_m7.danger) then
            self._asc_dw2_m7_equip(self, ...)
        end
    end
    local defeat = inst.MakeDefeated
    inst.MakeDefeated = function(self, force)
        if self._asc_dw2_m7_replay_death then
            return
        end
        local cast = self._asc_dw2_m7
        if cast and cast.danger then
            if not cast.defeat then
                cast.defeat = cast.minhealth_request or {}
                emit(self, cast, "defer_defeat")
            end
            cast.defeat.force = force or cast.defeat.force
        else
            return defeat(self, force)
        end
    end
    local health = inst.components.health
    local setval = health.SetVal
    health.SetVal = function(self, value, cause, afflicter)
        local cast = inst._asc_dw2_m7
        if cast and cast.danger then
            local floor = self.minhealth or 0
            if value <= 0 and floor <= 0 then
                if not cast.death then
                    cast.death = { cause = cause, afflicter = afflicter }
                    emit(inst, cast, "defer_death")
                end
                value = 1
            elseif value <= floor then
                cast.minhealth_request = { cause = cause, afflicter = afflicter }
            end
        end
        setval(self, value, cause, afflicter)
        if cast then
            cast.minhealth_request = nil
        end
    end
    for cmp, methods in pairs({ freezable = { "AddColdness", "Freeze" }, sleeper = { "AddSleepiness", "GoToSleep" } }) do
        local component = inst.components[cmp]
        if component then
            for _, method in ipairs(methods) do
                local original = component[method]
                component[method] = function(self, ...)
                    local cast = inst._asc_dw2_m7
                    if not cast or not cast.danger then
                        return original(self, ...)
                    end
                end
            end
        end
    end
    local save, load = inst.OnSave, inst.OnLoad
    inst.OnSave = function(self, data)
        if save then
            save(self, data)
        end
        data.asc_dw2_m7_spent = self._asc_dw2_m7_spent
        local cast = self._asc_dw2_m7
        if cast and cast.grip then
            data.equipswing, data.numswings = nil, nil
        end
    end
    inst.OnLoad = function(self, data, newents)
        if load then
            load(self, data, newents)
        end
        self._asc_dw2_m7_spent = data and data.asc_dw2_m7_spent
        local object = self.components.inventory:GetItemInSlot(SLOT)
        if valid(object) and object.prefab == "asc_dw2_m7_heavy" then
            object:Remove()
        end
    end
    inst:ListenForEvent("onremove", function(self)
        local cast = self._asc_dw2_m7
        if not cast then
            return
        end
        self._asc_dw2_m7, cast.danger = nil, false
        clear_resources(self, cast)
        emit(self, cast, "removed")
    end)
end

return M
