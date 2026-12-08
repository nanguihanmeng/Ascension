local M = {}

local profiles = {
    gears = { build = "gears", symbol = "gears01", reach = 2.9 },
    wagpunk_bits = { build = "wagpunk_bits", symbol = "bits", reach = 3.6 },
}
local SLOT = 1
local PICKUP = 1.65
local SEEK = 7
local INNER = 1.25
local LIFT_LOWER_FRAME = 25
local THROW_RADIUS = 1.45
local ARC_COS = math.cos(82 * DEGREES)
local GROUND_MUST = { "_inventoryitem" }
local GROUND_CANT = { "INLIMBO", "locomotor", "FX" }
local TARGET_MUST = { "_combat" }
local TARGET_CANT = { "INLIMBO", "flight", "invisible", "notarget", "noattack", "playerghost", "junk_fence" }
local tackle_after_lift, clear_throw_art

local function valid(entity)
    return entity ~= nil and entity:IsValid()
end

local function log(inst, cast, stage, data)
    if not M.trace then
        return
    end
    data = data or {}
    data.boss, data.cast, data.stage, data.at = inst.GUID, cast.id, stage, GetTime()
    data.chain = cast.chain
    data.item = cast.item and cast.item.GUID or false
    data.prefab = cast.item and cast.item.prefab or false
    data.state = inst.sg.currentstate.name
    data.x, data.y, data.z = inst.Transform:GetWorldPosition()
    data.held = cast.item ~= nil and inst.components.inventory:GetItemInSlot(SLOT) == cast.item
    inst:PushEvent("asc_dw2_trace", data)
end

local function usable(inst)
    return not (inst.buried or inst.defeated or inst.components.health:IsDead())
end

local function targetable(inst, cast)
    local combat = inst.components.combat
    return usable(inst) and valid(cast.target) and combat.target == cast.target and combat:CanTarget(cast.target)
end

local function ground(item)
    if not valid(item) or profiles[item.prefab] == nil or item:IsInLimbo() then
        return false
    end
    local inventoryitem = item.components.inventoryitem
    if
        not inventoryitem
        or inventoryitem:IsHeld()
        or not inventoryitem.canbepickedup
        or (item.components.stackable and item.components.stackable:IsStack())
    then
        return false
    end
    local x, y, z = item.Transform:GetWorldPosition()
    return math.abs(y) <= 0.25
        and TheWorld.Map:IsPassableAtPoint(x, 0, z)
        and not TheWorld.Map:IsPointNearHole(Vector3(x, 0, z))
end

local function reachable(inst, item)
    local x, y, z = inst.Transform:GetWorldPosition()
    local tx, ty, tz = item.Transform:GetWorldPosition()
    return TheWorld.Pathfinder:IsClear(x, y, z, tx, ty, tz, { ignorewalls = false, ignorecreep = true })
end

local function find_item(inst)
    local x, y, z = inst.Transform:GetWorldPosition()
    local closest, best = nil, SEEK * SEEK
    local checks = M.trace and {} or nil
    for _, item in ipairs(TheSim:FindEntities(x, y, z, SEEK, GROUND_MUST, GROUND_CANT)) do
        if profiles[item.prefab] then
            local d = inst:GetDistanceSqToInst(item)
            local available = ground(item)
            local direct = available and reachable(inst, item)
            if checks then
                checks[#checks + 1] = { item = item.GUID, distance_sq = d, ground = available, direct = direct }
            end
            if direct and (d < best or (closest and d == best and item.GUID < closest.GUID)) then
                closest, best = item, d
            end
        end
    end
    return closest, checks
end

local function empty(inst)
    return not (inst.canswing or inst.cantackle or inst.cancannon or inst.components.inventory:GetItemInSlot(SLOT))
end

local function open_hand(inst, chain)
    if chain == "C1" and inst.canmultiwield and inst.cancannon and not inst.cantackle then
        return not inst.canswing and inst.components.inventory:GetItemInSlot(SLOT) == nil
    end
    return empty(inst)
end

local function held(inst, item)
    return valid(item)
        and inst._asc_dw2_item == item
        and inst.equipswing == "object"
        and inst.canswing
        and (inst.numswings or 0) > 0
        and inst.components.inventory:GetItemInSlot(SLOT) == item
        and item.components.inventoryitem ~= nil
        and item.components.inventoryitem.owner == inst
end

local function set_art(inst, profile)
    inst.AnimState:OverrideSymbol("swap_object", profile.build, profile.symbol)
end

local function finish(inst, reason)
    local cast = inst._asc_dw2_cast
    if cast == nil then
        return
    end
    inst._asc_dw2_cast = nil
    if cast.flight then
        cast.flight(false)
    end
    if valid(cast.cue) then
        cast.cue:Remove()
    end
    if valid(cast.grip) then
        clear_throw_art(inst, cast)
    end
    for _, fx in ipairs(cast.impacts or {}) do
        if valid(fx) then
            fx:Remove()
        end
    end
    log(inst, cast, "release", { reason = reason })
end

local function recover(inst, reason)
    local cast = inst._asc_dw2_cast
    if cast then
        cast.reason = reason
        inst.sg:GoToState("asc_dw2_recover")
    end
end

local function pickup(inst, cast)
    if
        inst._asc_dw2_cast ~= cast
        or not targetable(inst, cast)
        or not open_hand(inst, cast.chain)
        or not ground(cast.item)
        or not inst:IsNear(cast.item, PICKUP)
        or not reachable(inst, cast.item)
    then
        return false
    end
    local inventory, item = inst.components.inventory, cast.item
    inventory:GiveItem(item, SLOT)
    if not (valid(item) and inventory:GetItemInSlot(SLOT) == item and item.components.inventoryitem.owner == inst) then
        return false
    end
    inst:SetEquip("swing", "object")
    inst._asc_dw2_item = item
    set_art(inst, profiles[item.prefab])
    cast.picked = true
    if inst.components.timer then
        inst.components.timer:StopTimer("multiwield")
        inst.components.timer:StartTimer("multiwield", TUNING.DAYWALKER2_MULTIWIELD_CD)
    end
    log(inst, cast, "pickup", { uses = inst.numswings })
    return held(inst, item)
end

local function try_swing(inst)
    local cast = inst._asc_dw2_cast
    if
        cast
        and cast.picked
        and held(inst, cast.item)
        and targetable(inst, cast)
        and inst:IsNear(cast.target, profiles[cast.item.prefab].reach + 1)
    then
        inst:ForceFacePoint(cast.target.Transform:GetWorldPosition())
        cast.rotation = inst.Transform:GetRotation()
        cast.profile = profiles[cast.item.prefab]
        inst.sg:GoToState("asc_dw2_swing")
    else
        recover(inst, "swing_unavailable")
    end
end

local function aim(inst, cast)
    inst:ForceFacePoint(cast.target.Transform:GetWorldPosition())
    cast.rotation = inst.Transform:GetRotation()
end

local function forward(rotation)
    return math.cos(rotation * DEGREES), -math.sin(rotation * DEGREES)
end

local function ground_effect(cast, prefab, x, z, rotation, scale)
    local fx = SpawnPrefab(prefab)
    if fx then
        fx.Transform:SetPosition(x, 0, z)
        fx.Transform:SetRotation(rotation)
        fx.Transform:SetScale(scale, scale, scale)
        cast.impacts = cast.impacts or {}
        cast.impacts[#cast.impacts + 1] = fx
    end
end

local function on_ground(x, z)
    return TheWorld.Map:IsPassableAtPoint(x, 0, z) and not TheWorld.Map:IsPointNearHole(Vector3(x, 0, z))
end

local function direct(ax, az, bx, bz)
    return on_ground(bx, bz)
        and TheWorld.Pathfinder:IsClear(ax, 0, az, bx, 0, bz, {
            ignorewalls = false,
            ignorecreep = true,
        })
end

local function impact(inst, cast, skill, x, z, reach, damage, halfangle, hits)
    local fx, fz = forward(cast.rotation)
    local combat = inst.components.combat
    local original, originalrange = combat.defaultdamage, combat.ignorehitrange
    for _, victim in ipairs(TheSim:FindEntities(x, 0, z, reach, TARGET_MUST, TARGET_CANT)) do
        if inst._asc_dw2_cast ~= cast or not usable(inst) then
            break
        end
        if victim ~= inst and not hits[victim] and valid(victim) and combat:CanTarget(victim) then
            local vx, _, vz = victim.Transform:GetWorldPosition()
            local dx, dz = vx - x, vz - z
            local distance = math.sqrt(dx * dx + dz * dz)
            if distance <= reach and (not halfangle or dx * fx + dz * fz >= distance * halfangle) then
                hits[victim] = true
                combat.ignorehitrange = true
                combat:SetDefaultDamage(damage)
                combat:DoAttack(victim)
                combat:SetDefaultDamage(original)
                combat.ignorehitrange = originalrange
                log(inst, cast, "hit", { skill = skill, target = victim.GUID, px = vx, pz = vz })
            end
        end
    end
end

local function swing_contact(inst)
    local cast = inst._asc_dw2_cast
    if cast == nil or cast.released then
        return
    end
    if not held(inst, cast.item) or not targetable(inst, cast) then
        recover(inst, "lost_before_contact")
        return
    end
    cast.released = true
    local x, y, z = inst.Transform:GetWorldPosition()
    local fx, fz = math.cos(cast.rotation * DEGREES), -math.sin(cast.rotation * DEGREES)
    local reach = cast.profile.reach
    local combat = inst.components.combat
    local original, originalrange = combat.defaultdamage, combat.ignorehitrange
    local hit = {}
    log(inst, cast, "contact", { rotation = cast.rotation, reach = reach })
    for _, victim in ipairs(TheSim:FindEntities(x, y, z, reach, TARGET_MUST, TARGET_CANT)) do
        if inst._asc_dw2_cast ~= cast or not held(inst, cast.item) then
            break
        end
        if victim ~= inst and not hit[victim] and valid(victim) and combat:CanTarget(victim) then
            local vx, _, vz = victim.Transform:GetWorldPosition()
            local dx, dz = vx - x, vz - z
            local distance = math.sqrt(dx * dx + dz * dz)
            if distance >= INNER and distance <= reach and dx * fx + dz * fz >= distance * ARC_COS then
                hit[victim] = true
                combat.ignorehitrange = true
                combat:SetDefaultDamage(TUNING.DAYWALKER2_ATTACK_SWING_DAMAGE)
                combat:DoAttack(victim)
                combat:SetDefaultDamage(original)
                combat.ignorehitrange = originalrange
                log(inst, cast, "hit", { target = victim.GUID, px = vx, pz = vz, reach = reach })
            end
        end
    end
    if held(inst, cast.item) then
        cast.spent = not inst:OnItemUsed("swing")
        log(inst, cast, "use", { uses = inst.numswings })
    end
end

local function stop(inst)
    inst.components.locomotor:Stop()
    inst.Physics:Stop()
end

local function play(inst, clip, loop)
    inst.AnimState:PlayAnimation(clip, loop)
end

local function done(fn)
    return EventHandler("animover", function(inst)
        if inst.AnimState:AnimDone() then
            fn(inst)
        end
    end)
end

M.states = {
    State({
        name = "asc_dw2_walk",
        tags = { "busy", "caninterrupt", "overridelocomote" },
        onenter = function(inst)
            inst:SetStalking(nil)
            inst.components.locomotor:Clear()
            play(inst, "walk_loop", true)
            inst.sg:SetTimeout(3)
        end,
        onupdate = function(inst)
            local cast = inst._asc_dw2_cast
            if not targetable(inst, cast) or not ground(cast.item) or not open_hand(inst, cast.chain) then
                recover(inst, "approach_unavailable")
            elseif inst:IsNear(cast.item, PICKUP) then
                stop(inst)
                inst.sg:GoToState("rummage", { junk = cast.item, loot = "object", asc_dw2 = cast.id })
                log(inst, cast, "rummage")
            else
                inst:ForceFacePoint(cast.item.Transform:GetWorldPosition())
                inst.components.locomotor:WalkForward(true)
            end
        end,
        timeline = {
            FrameEvent(2, function(inst)
                inst.SoundEmitter:PlaySound(inst.footstep)
            end),
            FrameEvent(15, function(inst)
                inst.SoundEmitter:PlaySound(inst.footstep)
            end),
        },
        ontimeout = function(inst)
            recover(inst, "approach_timeout")
        end,
        onexit = stop,
    }),
    State({
        name = "asc_dw2_lift",
        tags = { "busy", "canrotate" },
        onenter = function(inst)
            inst.Transform:SetNoFaced()
            play(inst, "lift_object_pre")
            inst.AnimState:PushAnimation("lift_object_loop", true)
            log(inst, inst._asc_dw2_cast, "lift")
        end,
        timeline = {
            FrameEvent(17, function(inst)
                inst.sg:AddStateTag("caninterrupt")
            end),
            FrameEvent(LIFT_LOWER_FRAME, function(inst)
                play(inst, "lift_object_pst")
            end),
        },
        events = {
            done(function(inst)
                if inst.sg:GetTimeInState() < LIFT_LOWER_FRAME * FRAMES then
                    return
                end
                local cast = inst._asc_dw2_cast
                if cast.chain == "C3" then
                    tackle_after_lift(inst, cast)
                elseif cast.chain == "C4" then
                    recover(inst, held(inst, cast.item) and "complete" or "pickup_lost")
                else
                    try_swing(inst)
                end
            end),
        },
        onexit = function(inst)
            inst.Transform:SetFourFaced()
        end,
    }),
    State({
        name = "asc_dw2_swing",
        tags = { "attack", "busy", "notalksound" },
        onenter = function(inst)
            stop(inst)
            play(inst, "atk_object")
            inst.SoundEmitter:PlaySound("daywalker/voice/speak_short")
            inst.SoundEmitter:PlaySound("dontstarve/wilson/attack_whoosh")
            local cast = inst._asc_dw2_cast
            log(inst, cast, "lock", { rotation = cast.rotation, reach = cast.profile.reach })
        end,
        timeline = {
            FrameEvent(9, function(inst)
                inst.SoundEmitter:PlaySound("qol1/daywalker_scrappy/objectswing_f15")
            end),
            FrameEvent(12, function(inst)
                local cast = inst._asc_dw2_cast
                if not held(inst, cast.item) or not targetable(inst, cast) then
                    recover(inst, "lost_before_swing")
                    return
                end
                inst:StartAttackCooldown()
                cast.cooldown = true
                local fx = SpawnPrefab("daywalker2_swipe_fx")
                fx.entity:SetParent(inst.entity)
                fx.Transform:SetPosition(0.65, 0, 0)
                local scale = cast.profile.reach / 5.5
                fx.Transform:SetScale(scale, scale, scale)
                fx.AnimState:SetLightOverride(0.22)
                fx.AnimState:SetAddColour(0.14, 0.07, 0.02, 0)
                fx:Reverse()
                inst.sg.statemem.fx = fx
            end),
            FrameEvent(16, swing_contact),
        },
        events = { done(function(inst)
            inst.sg:GoToState("asc_dw2_swing_pst")
        end) },
        onexit = function(inst)
            local fx = inst.sg.statemem.fx
            if valid(fx) then
                fx:Remove()
            end
            local cast = inst._asc_dw2_cast
            if cast and cast.spent and inst._asc_dw2_item == cast.item then
                inst:DropItem("swing")
            end
        end,
    }),
    State({
        name = "asc_dw2_swing_pst",
        tags = { "attack", "busy", "caninterrupt" },
        onenter = function(inst)
            play(inst, "atk_object_pst")
        end,
        events = { done(function(inst)
            recover(inst, "complete")
        end) },
    }),
    State({
        name = "asc_dw2_recover",
        tags = { "busy", "caninterrupt" },
        onenter = function(inst)
            stop(inst)
            play(inst, "idle", true)
            local cast = inst._asc_dw2_cast
            if not cast.cooldown then
                inst:StartAttackCooldown()
            end
            log(inst, cast, "recover", { reason = cast.reason })
            inst.sg:SetTimeout(cast.reason == "tackle_blocked" and 1.5 or 1.1)
        end,
        ontimeout = function(inst)
            if inst._asc_dw2_cast.flight then
                inst.sg:SetTimeout(0.15)
                return
            end
            finish(inst, inst._asc_dw2_cast.reason)
            inst.sg:GoToState("idle")
        end,
    }),
}

local function start(inst, target, item, chain, state)
    inst._asc_dw2_serial = (inst._asc_dw2_serial or 0) + 1
    local cast = { id = inst._asc_dw2_serial, item = item, target = target, chain = chain }
    inst._asc_dw2_cast = cast
    log(inst, cast, "start")
    inst.sg:GoToState(state, target)
end

local function throw_after(inst, cast)
    if not held(inst, cast.item) or not targetable(inst, cast) then
        recover(inst, "throw_unavailable")
        return
    end
    local tx, _, tz = cast.target.Transform:GetWorldPosition()
    local x, _, z = inst.Transform:GetWorldPosition()
    local fx, fz = forward(cast.rotation)
    local dx, dz = tx - x, tz - z
    local lateral = -fz * dx + fx * dz
    local side = lateral < 0 and -1 or 1
    if cast.chain == "C2" then
        -- The beam gives away its axis. The next cue covers one of its two sides.
        local along = math.min(dx * fx + dz * fz, 7.3)
        local across = side * math.min(2.7, 1.25 + math.abs(lateral))
        tx, tz = x + along * fx - across * fz, z + along * fz + across * fx
    else
        tx, tz = tx - fz * side * 0.7, tz + fx * side * 0.7
    end
    local d = (tx - x) ^ 2 + (tz - z) ^ 2
    if d < 4 or d > 64 or not on_ground(tx, tz) then
        recover(inst, "throw_unavailable")
        return
    end
    cast.previous_rotation = cast.rotation
    inst:ForceFacePoint(tx, 0, tz)
    cast.rotation = inst.Transform:GetRotation()
    cast.landing = Vector3(tx, 0, tz)
    inst.sg:GoToState("asc_dw2_throw_pre")
end

clear_throw_art = function(inst, cast)
    if valid(cast.grip) then
        cast.grip:Remove()
    end
    cast.grip = nil
    inst.AnimState:ShowSymbol("scrap_debris")
end

local function launch_piece(inst)
    local cast = inst._asc_dw2_cast
    if not held(inst, cast.item) or not targetable(inst, cast) or not on_ground(cast.landing.x, cast.landing.z) then
        recover(inst, "throw_unavailable")
        return
    end
    local item = cast.item
    local invitem = item.components.inventoryitem
    -- Item removal releases the real slot without the normal ground-drop bounce.
    if inst.components.inventory:RemoveItemBySlot(SLOT) ~= item or not valid(item) or invitem.owner ~= nil then
        recover(inst, "throw_unavailable")
        return
    end
    clear_throw_art(inst, cast)
    local x, _, z = inst.Transform:GetWorldPosition()
    local fx, fz = forward(cast.rotation)
    item.Physics:Teleport(x + 0.65 * fx, 2.55, z + 0.65 * fz)
    invitem.canbepickedup = false
    item:AddComponent("complexprojectile")
    local projectile = item.components.complexprojectile
    projectile.usehigharc = false
    projectile:SetHorizontalSpeedForDistance(
        math.sqrt(item:GetDistanceSqToPoint(cast.landing.x, 2.55, cast.landing.z)),
        15
    )
    local expiry
    cast.flight = function(deal_damage)
        if not cast.flight then
            return
        end
        cast.flight = nil
        if expiry then
            expiry:Cancel()
        end
        if valid(cast.cue) then
            cast.cue:Remove()
        end
        cast.cue = nil
        if not valid(item) then
            return
        end
        projectile:Cancel()
        item:RemoveComponent("complexprojectile")
        invitem.canbepickedup = true
        local px, py, pz = item.Transform:GetWorldPosition()
        if py > 0.1 or not on_ground(px, pz) then
            px, pz = cast.landing.x, cast.landing.z
            item.Physics:Teleport(px, 0, pz)
        end
        if deal_damage then
            log(inst, cast, "throw_land", { px = px, pz = pz })
            inst.SoundEmitter:PlaySound("qol1/daywalker_scrappy/pile_throw_land")
            ground_effect(cast, "groundpoundring_fx", px, pz, cast.rotation, 0.55)
            impact(inst, cast, "M4", px, pz, THROW_RADIUS, TUNING.DAYWALKER_DAMAGE * 0.7, nil, {})
        end
        if cast.body_settled and inst._asc_dw2_cast == cast then
            recover(inst, deal_damage and "complete" or "throw_cancelled")
        end
    end
    projectile:SetOnHit(function()
        if cast.flight then
            cast.flight(true)
        end
    end)
    projectile:SetKeepOnDeflect(true)
    projectile:SetOnDeflect(function()
        if cast.flight then
            cast.flight(false)
        end
    end)
    projectile:Launch(cast.landing, inst)
    -- Inventory-item physics lands short of the native trajectory calculation.
    projectile.velocity.x = projectile.velocity.x * 1.08
    expiry = inst:DoTaskInTime(2.4, function()
        if cast.flight then
            cast.flight(false)
        end
    end)
    log(inst, cast, "throw_launch", { px = cast.landing.x, pz = cast.landing.z })
end

tackle_after_lift = function(inst, cast)
    if not held(inst, cast.item) or cast.item.prefab ~= "wagpunk_bits" or not targetable(inst, cast) then
        recover(inst, "tackle_unavailable")
        return
    end
    local x, _, z = inst.Transform:GetWorldPosition()
    local tx, _, tz = cast.target.Transform:GetWorldPosition()
    local d = math.sqrt((tx - x) ^ 2 + (tz - z) ^ 2)
    if d < 2.9 or d > 9 or not direct(x, z, tx, tz) or not inst:TestTackle(cast.target, nil) then
        recover(inst, "tackle_unavailable")
        return
    end
    aim(inst, cast)
    cast.charge = math.min(4.4, d - 1.7)
    inst.sg:GoToState("asc_dw2_tackle_pre")
end

local function tackle_stop(inst, cast, blocked)
    cast.blocked = blocked
    if blocked then
        if held(inst, cast.item) and not inst:OnItemUsed("swing") then
            inst:DropItem("swing")
        end
        log(inst, cast, "tackle_blocked", { uses = inst.numswings })
    end
    inst.sg:GoToState("asc_dw2_tackle_stop")
end

local ordinary = {
    State({
        name = "asc_dw2_slam_pre",
        tags = { "attack", "busy", "caninterrupt" },
        onenter = function(inst)
            inst:SetStalking(nil)
            stop(inst)
            local cast = inst._asc_dw2_cast
            aim(inst, cast)
            play(inst, "atk_slam_pre")
            inst.SoundEmitter:PlaySound("daywalker/voice/speak_short")
            log(inst, cast, "slam_lock", { rotation = cast.rotation })
        end,
        events = { done(function(inst)
            inst.sg:GoToState("asc_dw2_slam")
        end) },
    }),
    State({
        name = "asc_dw2_slam",
        tags = { "attack", "busy" },
        onenter = function(inst)
            play(inst, "atk_slam")
            inst.SoundEmitter:PlaySound("daywalker/action/attack_slam_whoosh")
        end,
        timeline = {
            FrameEvent(26, function(inst)
                local cast = inst._asc_dw2_cast
                if not targetable(inst, cast) or not empty(inst) then
                    recover(inst, "slam_unavailable")
                    return
                end
                local x, _, z = inst.Transform:GetWorldPosition()
                local fx, fz = forward(cast.rotation)
                inst.SoundEmitter:PlaySound("daywalker/action/attack_slam_down")
                ground_effect(cast, "groundpoundring_fx", x + fx * 0.85, z + fz * 0.85, cast.rotation, 0.85)
                inst.AnimState:SetDeltaTimeMultiplier(1.4)
                log(inst, cast, "slam")
                impact(inst, cast, "M1", x + fx * 0.85, z + fz * 0.85, 2.55, TUNING.DAYWALKER_DAMAGE, 0.5, {})
            end),
        },
        events = {
            done(function(inst)
                local cast = inst._asc_dw2_cast
                if
                    targetable(inst, cast)
                    and empty(inst)
                    and ground(cast.item)
                    and inst:IsNear(cast.item, SEEK)
                    and reachable(inst, cast.item)
                then
                    inst.sg:GoToState("asc_dw2_walk")
                else
                    recover(inst, "approach_unavailable")
                end
            end),
        },
        onexit = function(inst)
            inst.AnimState:SetDeltaTimeMultiplier(1)
        end,
    }),
    State({
        name = "asc_dw2_tackle_pre",
        tags = { "attack", "busy", "caninterrupt" },
        onenter = function(inst)
            stop(inst)
            play(inst, "tackle_pre")
            inst.SoundEmitter:PlaySound("daywalker/voice/speak_short")
            local cast = inst._asc_dw2_cast
            log(inst, cast, "tackle_lock", { rotation = cast.rotation, distance = cast.charge })
        end,
        events = {
            done(function(inst)
                local cast = inst._asc_dw2_cast
                if not held(inst, cast.item) or not targetable(inst, cast) then
                    recover(inst, "tackle_unavailable")
                    return
                end
                inst.sg:GoToState("asc_dw2_tackle")
            end),
        },
    }),
    State({
        name = "asc_dw2_tackle",
        tags = { "attack", "busy", "overridelocomote" },
        onenter = function(inst)
            play(inst, "tackle", true)
            inst.SoundEmitter:PlaySound(inst.footstep)
            local mem = inst.sg.statemem
            local x, _, z = inst.Transform:GetWorldPosition()
            mem.x, mem.z = x, z
            mem.hits = {}
            inst.sg:SetTimeout(0.53)
            log(inst, inst._asc_dw2_cast, "tackle_start")
        end,
        timeline = {
            FrameEvent(3, function(inst)
                local cast = inst._asc_dw2_cast
                local x, _, z = inst.Transform:GetWorldPosition()
                ground_effect(cast, "collapse_small", x, z, cast.rotation, 0.7)
            end),
            FrameEvent(10, function(inst)
                local cast = inst._asc_dw2_cast
                local x, _, z = inst.Transform:GetWorldPosition()
                ground_effect(cast, "collapse_small", x, z, cast.rotation, 0.8)
            end),
        },
        onupdate = function(inst)
            local cast, mem = inst._asc_dw2_cast, inst.sg.statemem
            if not held(inst, cast.item) then
                recover(inst, "tackle_lost")
                return
            end
            local x, _, z = inst.Transform:GetWorldPosition()
            if (x - mem.x) ^ 2 + (z - mem.z) ^ 2 >= cast.charge ^ 2 then
                tackle_stop(inst, cast, false)
                return
            end
            local fx, fz = forward(cast.rotation)
            if not direct(x, z, x + fx * 1.55, z + fz * 1.55) then
                tackle_stop(inst, cast, true)
                return
            end
            inst.Physics:SetMotorVelOverride(9, 0, 0)
            impact(inst, cast, "M6", x + fx * 0.75, z + fz * 0.75, 1.75, TUNING.DAYWALKER2_TACKLE_DAMAGE, nil, mem.hits)
        end,
        ontimeout = function(inst)
            local cast, mem = inst._asc_dw2_cast, inst.sg.statemem
            local x, _, z = inst.Transform:GetWorldPosition()
            tackle_stop(inst, cast, (x - mem.x) ^ 2 + (z - mem.z) ^ 2 < (cast.charge - 0.8) ^ 2)
        end,
        onexit = function(inst)
            inst.Physics:ClearMotorVelOverride()
            stop(inst)
        end,
    }),
    State({
        name = "asc_dw2_tackle_stop",
        tags = { "attack", "busy", "caninterrupt" },
        onenter = function(inst)
            local cast = inst._asc_dw2_cast
            play(inst, cast.blocked and "tackle_hit" or "tackle_pst")
            local x, _, z = inst.Transform:GetWorldPosition()
            ground_effect(cast, "collapse_small", x, z, cast.rotation, cast.blocked and 1.1 or 0.95)
            if cast.blocked then
                inst.AnimState:PushAnimation("hit", false)
                inst.SoundEmitter:PlaySound("daywalker/voice/hurt")
            end
            log(inst, cast, "tackle_stop", { blocked = cast.blocked })
        end,
        events = {
            done(function(inst)
                local cast = inst._asc_dw2_cast
                if cast.blocked then
                    recover(inst, "tackle_blocked")
                    return
                end
                throw_after(inst, cast)
            end),
        },
    }),
    State({
        name = "asc_dw2_throw_pre",
        tags = { "attack", "busy", "caninterrupt" },
        onenter = function(inst)
            local cast = inst._asc_dw2_cast
            stop(inst)
            play(inst, "throw_pre")
            inst.AnimState:SetDeltaTimeMultiplier(1.55)
            inst.SoundEmitter:PlaySound("daywalker/voice/speak_short")
            cast.cue = SpawnPrefab("asc_daywalker2_aim")
            cast.cue.Transform:SetPosition(cast.landing.x, 0, cast.landing.z)
            log(inst, cast, "throw_lock", {
                px = cast.landing.x,
                pz = cast.landing.z,
                rotation = cast.rotation,
                previous_rotation = cast.previous_rotation,
                reach = THROW_RADIUS,
            })
        end,
        timeline = {
            FrameEvent(5, function(inst)
                local cast = inst._asc_dw2_cast
                if not held(inst, cast.item) then
                    recover(inst, "throw_unavailable")
                    return
                end
                inst.AnimState:HideSymbol("scrap_debris")
                cast.grip = SpawnPrefab("asc_daywalker2_throw_grip")
                cast.grip:Attach(inst, profiles[cast.item.prefab].build)
            end),
        },
        events = { done(function(inst)
            inst.sg:GoToState("asc_dw2_throw")
        end) },
        onexit = function(inst)
            inst.AnimState:SetDeltaTimeMultiplier(1)
        end,
    }),
    State({
        name = "asc_dw2_throw",
        tags = { "attack", "busy" },
        onenter = function(inst)
            play(inst, "throw")
            inst.SoundEmitter:PlaySound("daywalker/voice/attack_big")
        end,
        timeline = { FrameEvent(21, launch_piece) },
        events = { done(function(inst)
            inst.sg:GoToState("asc_dw2_throw_pst")
        end) },
    }),
    State({
        name = "asc_dw2_throw_pst",
        tags = { "attack", "busy", "caninterrupt" },
        onenter = function(inst)
            play(inst, "throw_pst")
        end,
        events = {
            done(function(inst)
                local cast = inst._asc_dw2_cast
                if cast.flight then
                    cast.body_settled = true
                    play(inst, "idle", true)
                else
                    recover(inst, "complete")
                end
            end),
        },
    }),
}
for _, state in ipairs(ordinary) do
    M.states[#M.states + 1] = state
end

local function cannon_cast(inst)
    local cast = inst._asc_dw2_cast
    return cast and cast.chain == "C2" and cast
end

local function install_cannon(sg)
    local attack = sg.events.doattack.fn
    sg.events.doattack.fn = function(inst, data)
        local combat, target = inst.components.combat, inst.components.combat.target
        if inst._asc_dw2_cast then
            return
        end
        local item = inst._asc_dw2_item
        if
            not (inst.sg:HasStateTag("busy") or combat:InCooldown())
            and usable(inst)
            and inst.cancannon
            and inst.equipcannon == "cannon"
            and (inst.numcannons or 0) > 0
            and valid(target)
            and combat:CanTarget(target)
            and inst:IsNear(target, 8)
            and held(inst, item)
        then
            start(inst, target, item, "C2", "cannon_pre")
        else
            attack(inst, data)
        end
    end
    local pre, cannon, drop = sg.states.cannon_pre, sg.states.cannon, sg.states.dropitem
    local enter = pre.onenter
    pre.onenter = function(inst, target)
        enter(inst, target)
        local cast = cannon_cast(inst)
        if cast then
            inst.sg.statemem.target = nil
            cast.rotation = inst.Transform:GetRotation()
            log(inst, cast, "cannon_lock", { rotation = cast.rotation, uses = inst.numcannons })
        end
    end
    for _, state in ipairs({ pre, cannon }) do
        local update = state.onupdate
        state.onupdate = function(inst)
            local cast = cannon_cast(inst)
            if
                cast
                and not cast.fired
                and (
                    not targetable(inst, cast)
                    or not inst.cancannon
                    or inst.equipcannon ~= "cannon"
                    or (inst.numcannons or 0) <= 0
                )
            then
                recover(inst, "cannon_unavailable")
                return
            end
            update(inst)
        end
    end
    local release = cannon.timeline[1]
    assert(math.abs(release.time - 5 * FRAMES) < 0.00001)
    local fire = release.fn
    release.fn = function(inst)
        local cast = cannon_cast(inst)
        if cast then
            if
                not targetable(inst, cast)
                or not inst.cancannon
                or inst.equipcannon ~= "cannon"
                or (inst.numcannons or 0) <= 0
            then
                recover(inst, "cannon_unavailable")
                return
            end
            cast.fired, cast.cooldown = true, true
            log(inst, cast, "cannon_fire", { rotation = cast.rotation })
        end
        fire(inst)
    end
    for _, state in ipairs({ cannon, drop }) do
        local animover = state.events.animover.fn
        state.events.animover.fn = function(inst)
            local cast = cannon_cast(inst)
            if cast and cast.fired and inst.AnimState:AnimDone() then
                log(inst, cast, "cannon_settle", { uses = inst.numcannons or 0 })
                throw_after(inst, cast)
            else
                animover(inst)
            end
        end
    end
end

function M.Install(sg)
    local rummage = sg.events.rummage.fn
    sg.events.rummage.fn = function(inst, data)
        local combat = inst.components.combat
        if inst._asc_dw2_cast then
            return
        end
        if
            not inst.sg:HasStateTag("busy")
            and usable(inst)
            and inst.hostile
            and open_hand(inst, "C1")
            and valid(combat.target)
            and combat:CanTarget(combat.target)
        then
            local item, checks = find_item(inst)
            if checks then
                inst:PushEvent("asc_dw2_offer", {
                    source = "rummage",
                    candidates = checks,
                    selected = item and item.GUID or false,
                    cooldown = combat:GetCooldown(),
                })
            end
            if item then
                local chain = "C1"
                if empty(inst) and inst:IsNear(combat.target, 4.2) then
                    chain = "C4"
                elseif
                    empty(inst)
                    and item.prefab == "wagpunk_bits"
                    and not inst:IsNear(combat.target, 6.5)
                    and inst:IsNear(combat.target, 12)
                then
                    chain = "C3"
                end
                start(inst, combat.target, item, chain, chain == "C4" and "asc_dw2_slam_pre" or "asc_dw2_walk")
                return
            end
        end
        rummage(inst, data)
    end
    local state = sg.states.rummage
    local enter = state.onenter
    state.onenter = function(inst, data)
        enter(inst, data)
        local cast = inst._asc_dw2_cast
        if cast and data and data.asc_dw2 == cast.id then
            inst.sg:SetTimeout(1.12)
        end
    end
    local timeout = state.ontimeout
    state.ontimeout = function(inst)
        local data = inst.sg.statemem.data
        if data == nil or data.asc_dw2 == nil then
            timeout(inst)
            return
        end
        local cast = inst._asc_dw2_cast
        if cast and cast.id == data.asc_dw2 and cast.item == data.junk then
            if pickup(inst, cast) then
                inst.sg:GoToState("rummage_pst", { nextstate1 = "asc_dw2_lift", asc_dw2 = cast.id })
            else
                recover(inst, "pickup_failed")
            end
        else
            inst.sg:GoToState("rummage_pst")
        end
    end
    install_cannon(sg)
end

function M.Attach(inst)
    if inst.components.inventory == nil then
        inst:AddComponent("inventory")
    end
    local inventory = inst.components.inventory
    local equip = inst.SetEquip
    inst.SetEquip = function(owner, action, item, uses)
        local former = owner._asc_dw2_item
        if former and action == "swing" then
            owner._asc_dw2_item = nil
            owner.AnimState:ClearOverrideSymbol("swap_object")
            if inventory:GetItemInSlot(SLOT) == former and valid(former) then
                if item == nil and owner.numswings == 0 then
                    inventory:RemoveItemBySlot(SLOT):Remove()
                else
                    inventory:DropItem(former, true)
                end
            end
        end
        return equip(owner, action, item, uses)
    end
    inst:ListenForEvent("itemlose", function(owner, data)
        if data.slot == SLOT and owner._asc_dw2_item ~= nil then
            owner._asc_dw2_item = nil
            owner.AnimState:ClearOverrideSymbol("swap_object")
            equip(owner, "swing", nil)
        end
    end)
    local load = inst.OnLoad
    inst.OnLoad = function(owner, data, newents)
        load(owner, data, newents)
        local item = inventory:GetItemInSlot(SLOT)
        if
            item
            and profiles[item.prefab]
            and owner.equipswing == "object"
            and data.numswings
            and data.numswings > 0
            and usable(owner)
        then
            owner.numswings = data.numswings
            owner._asc_dw2_item = item
            set_art(owner, profiles[item.prefab])
        elseif item and profiles[item.prefab] then
            inventory:DropItem(item, true)
        end
    end
    inst:ListenForEvent("newstate", function(owner, data)
        local cast = owner._asc_dw2_cast
        if cast == nil then
            return
        end
        local state = data.statename
        local native = owner.sg.statemem.data
        local cannon = cast.chain == "C2"
            and (state == "cannon_pre" or state == "cannon" or (cast.fired and state == "dropitem"))
        if state ~= "asc_dw2_throw_pre" and state ~= "asc_dw2_throw" and valid(cast.grip) then
            clear_throw_art(owner, cast)
        end
        if
            not usable(owner)
            or (
                not state:match("^asc_dw2_")
                and not (
                    cannon or ((state == "rummage" or state == "rummage_pst") and native and native.asc_dw2 == cast.id)
                )
            )
        then
            finish(owner, "native_" .. state)
        end
    end)
    inst:ListenForEvent("onremove", function(owner)
        finish(owner, "removed")
        local item = owner._asc_dw2_item
        if valid(item) and inventory:GetItemInSlot(SLOT) == item then
            inventory:DropItem(item, true)
        end
    end)
end

return M
