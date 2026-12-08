local origin = require("ascension.bosses.shadow_chess.origin")
local geo = require("ascension.bosses.shadow_chess.geometry")
local fx = require("ascension.bosses.shadow_chess.reign_fx")
local encounter = require("ascension.bosses.shadow_chess.encounter")
local M = {}
local ROLES = { "rook", "knight", "bishop" }
local SAVE_KEY = "asc_shadow_chess_reign_v1"
local ABSORB_KEY = "asc_shadow_chess_reign"
local RADIUS, TURN_TIME = 32, 15
local finish, grant, grow, watch

local function owned(state)
    return state ~= nil
        and not state.ended
        and state.group.reign == state
        and state.group.phase == "reign"
        and state.group.generation == state.generation
end

function M.State(inst)
    local group = inst and inst._asc_chess_group
    local state = group and group.reign
    return owned(state) and group.members[inst._asc_chess_role] == inst and state or nil
end

function M.Owns(inst)
    return M.State(inst) ~= nil
end
M.Bypass = M.Owns

function M.Active(inst)
    local state = M.State(inst)
    return state ~= nil and state.active == inst._asc_chess_role
end

function M.CanAttack(inst)
    local state = M.State(inst)
    return state ~= nil and state.phase == "combat" and state.active == inst._asc_chess_role and origin.Alive(inst)
end

function M.CanHit(inst)
    local state = M.State(inst)
    return state ~= nil
        and state.active == inst._asc_chess_role
        and origin.Alive(inst)
        and (state.phase == "combat" or state.phase == "drain" or state.phase == "handoff")
end

function M.Protected(inst)
    return M.Owns(inst) and not M.CanHit(inst)
end

local function trace(state, event, row, inst)
    origin.Trace(inst or state.group.members[state.summoner] or state.host, event, nil, row)
end

local function later(state, delay, fn)
    local task
    task = TheWorld:DoTaskInTime(delay, function()
        state.tasks[task] = nil
        if owned(state) then
            fn()
        end
    end)
    state.tasks[task] = true
    return task
end

local function live(state)
    local list = {}
    for _, role in ipairs(ROLES) do
        local inst = state.group.members[role]
        if origin.Alive(inst) and not state.dead[role] then
            list[#list + 1] = inst
        end
    end
    return list
end

local function next_role(state, after)
    local index = 0
    for i, role in ipairs(ROLES) do
        if role == after then
            index = i
        end
    end
    for offset = 1, 3 do
        local role = ROLES[(index + offset - 1) % 3 + 1]
        if not state.dead[role] and origin.Alive(state.group.members[role]) then
            return role
        end
    end
end

local function protect(inst, shield)
    local health = inst.components.health
    health._asc_reign_invincible(health, health._asc_reign_native_invincible or shield)
    if shield and not inst:HasTag("noattack") then
        inst:AddTag("noattack")
        inst._asc_reign_target_lock = true
    elseif not shield and inst._asc_reign_target_lock then
        inst:RemoveTag("noattack")
        inst._asc_reign_target_lock = nil
    end
end

local function refresh(state)
    for _, inst in ipairs(live(state)) do
        protect(inst, M.Protected(inst))
    end
end

local function base(inst)
    local combat = inst.components.combat
    return {
        scale = inst.Transform:GetScale(),
        radius = inst:GetPhysicsRadius(0),
        damage = combat.defaultdamage,
        attackrange = combat.attackrange,
        hitrange = combat.hitrange,
        period = combat.min_attack_period,
        walkspeed = inst.components.locomotor.walkspeed,
    }
end

local function stats(state, count)
    local scale = count == 1 and 2 or count == 2 and 1.5 or 1
    local mult = count == 1 and 2.5 or count == 2 and 1.75 or 1
    local absorb = count == 1 and 0.4 or count == 2 and 0.2 or 0
    state.growth_scale, state.range_mult, state.damage_mult = scale, mult, mult
    for _, inst in ipairs(live(state)) do
        local b, combat, health = state.base[inst._asc_chess_role], inst.components.combat, inst.components.health
        combat:SetDefaultDamage(b.damage * mult)
        combat:SetRange(b.attackrange * mult, b.hitrange * mult)
        combat:SetAttackPeriod(b.period / mult)
        inst.Physics:SetCapsule(b.radius * scale, 1)
        inst.components.locomotor.walkspeed = b.walkspeed / scale
        health.externalabsorbmodifiers:SetModifier(inst, absorb, ABSORB_KEY)
    end
    trace(state, "reign-growth", { alive_count = count, damage_mult = mult, scale_mult = scale })
end

local function valid_player(player)
    return origin.Alive(player)
        and player:HasTag("player")
        and type(player.userid) == "string"
        and player.userid ~= ""
        and not player:HasTag("playerghost")
        and player.components.combat ~= nil
end

local function in_circle(state, player)
    return valid_player(player) and geo.DistSq(geo.Point(player), state.center) <= RADIUS * RADIUS
end

local function audience(state)
    for _, player in ipairs(AllPlayers) do
        if in_circle(state, player) then
            return true
        end
    end
    return false
end

local function hit_peak(state)
    if state.peak then
        return
    end
    state.peak = true
    for _, player in ipairs(AllPlayers) do
        if in_circle(state, player) and not state.hits[player.userid] then
            state.hits[player.userid] = true
            local before = player.components.health.currenthealth
            player.components.combat:GetAttacked(state.host, 900, nil, nil, { planar = 30 })
            trace(state, "reign-peak-hit", {
                target = player.GUID,
                userkey = player.userid,
                damage = 900,
                planar = 30,
                health_before = before,
                health_after = player.components.health.currenthealth,
            })
            fx.PeakFeedback(state.group, state, player)
        end
    end
end

local function neutral(inst)
    return not inst.sg:HasStateTag("attack")
end

local function handoff(state, role)
    if not owned(state) or role == nil then
        return
    end
    state.token = state.token + 1
    local token = state.token
    state.phase, state.previous, state.pending = "handoff", state.active, role
    trace(state, "reign-handoff", { from_role = state.previous, to_role = role })
    refresh(state)
    fx.Grant(state.group, state, state.group.members[role], role, function()
        if not owned(state) or state.token ~= token then
            return
        end
        grant(state, role)
        return owned(state) and state.phase == "combat" and state.active == role
    end)
end

grant = function(state, role)
    local inst = state.group.members[role]
    if not origin.Alive(inst) or state.dead[role] then
        return grow(state)
    end
    state.phase, state.active, state.pending = "combat", role, nil
    state.turn = state.turn + 1
    state.granted_at, state.until_time = GetTime(), GetTime() + TURN_TIME
    refresh(state)
    trace(state, "reign-grant", {
        active_role = role,
        turn = state.turn,
        until_time = state.until_time,
        alive_count = #live(state),
        currenthealth = inst.components.health.currenthealth,
    }, inst)
    local token = state.token
    later(state, TURN_TIME, function()
        if state.token ~= token or state.phase ~= "combat" or #live(state) < 2 then
            return
        end
        state.phase = "drain"
        trace(state, "reign-drain", { active_role = role, turn = state.turn }, inst)
        if neutral(inst) then
            handoff(state, next_role(state, role))
        end
    end)
end

grow = function(state)
    local alive = live(state)
    if #alive == 0 then
        return finish(state, "defeated")
    end
    state.token = state.token + 1
    local token = state.token
    state.phase, state.pending = "growth", nil
    state.growth_scale = #alive == 1 and 2 or 1.5
    refresh(state)
    fx.Grow(state.group, state, alive, function()
        if not owned(state) or state.token ~= token then
            return
        end
        local current = live(state)
        if #current ~= #alive then
            return grow(state)
        end
        stats(state, #current)
        local active = state.active
        if state.dead[active] or not origin.Alive(state.group.members[active]) then
            active = next_role(state, active)
        end
        handoff(state, active)
    end)
end

finish = function(state, reason)
    if state.ended then
        return
    end
    state.ended = true
    state.token = state.token + 1
    for task in pairs(state.tasks) do
        task:Cancel()
    end
    state.tasks = {}
    state.group.phase = "reign-spent"
    trace(state, "reign-end", { reason = reason })
    encounter.End(state.group, reason == "defeated" and "victory" or "cancelled", reason)
    fx.End(state.group, state, reason)
    for _, role in ipairs(ROLES) do
        local inst = state.group.members[role]
        if inst ~= nil and inst:IsValid() then
            local health = inst.components.health
            protect(inst, false)
            health.externalabsorbmodifiers:RemoveModifier(inst, ABSORB_KEY)
            local b = state.base[role]
            if b ~= nil and origin.Alive(inst) then
                inst.Transform:SetScale(b.scale, b.scale, b.scale)
                inst.components.combat:SetDefaultDamage(b.damage)
                inst.components.combat:SetRange(b.attackrange, b.hitrange)
                inst.components.combat:SetAttackPeriod(b.period)
                inst.Physics:SetCapsule(b.radius, 1)
                inst.components.locomotor.walkspeed = b.walkspeed
            end
            if reason ~= "defeated" and state.recalled[role] and origin.Alive(inst) then
                inst:Remove()
            end
        end
    end
end

watch = function(state)
    if not audience(state) then
        return finish(state, "no-participants")
    end
    if state.phase == "drain" then
        local inst = state.group.members[state.active]
        if not origin.Alive(inst) then
            return grow(state)
        end
        if neutral(inst) then
            handoff(state, next_role(state, state.active))
        end
    end
    -- Four checks per second, only the three owned members and native AllPlayers.
    later(state, 0.25, function()
        watch(state)
    end)
end

local function landing(state)
    local center = state.center
    local blockers = geo.Blockers(center, 13, state.host)
    if blockers == nil then
        return
    end
    local target = state.host.components.combat.target
    local target_point = origin.Alive(target) and geo.Point(target) or nil
    local facing = target_point and math.atan2(target_point.z - center.z, target_point.x - center.x) or 0
    local function open(point)
        if not geo.Clear(point, point, 2.65, blockers) then
            return false
        end
        for _, player in ipairs(AllPlayers) do
            if valid_player(player) and geo.DistSq(point, geo.Point(player)) < 3.4 ^ 2 then
                return false
            end
        end
        return true
    end
    for step = 0, 5 do
        local angle = facing + step * math.pi / 3 - math.pi / 3
        local a = geo.Offset(center, math.cos(angle), math.sin(angle), 6.2)
        local b = geo.Offset(center, math.cos(angle + 2 * math.pi / 3), math.sin(angle + 2 * math.pi / 3), 6.2)
        if open(a) and open(b) then
            local result, index = {}, 1
            for _, role in ipairs(ROLES) do
                if role ~= state.summoner then
                    result[role], index = index == 1 and a or b, index + 1
                end
            end
            return result
        end
    end
end

local function recall(state, role)
    if not owned(state) then
        return
    end
    local old = state.group.members[role]
    if origin.Alive(old) then
        return finish(state, "recall-slot-contested")
    end
    local p = state.landing[role]
    if not geo.Clear(p, p, 2.65, geo.Blockers(p, 4, state.host)) then
        return finish(state, "recall-land-changed")
    end
    local inst = SpawnPrefab("shadow_" .. role)
    if
        inst == nil
        or inst._asc_chess_role ~= role
        or inst._asc_chess_group ~= nil
        or inst.components.health._asc_reign_invincible == nil
    then
        if inst ~= nil and inst:IsValid() then
            inst:Remove()
        end
        return finish(state, "recall-failed")
    end
    state.group.members[role], inst._asc_chess_group = inst, state.group
    inst._asc_chess_reign_consumed, inst._asc_chess_reign_recalled = true, true
    state.recalled[role] = true
    inst.Transform:SetPosition(p.x, 0, p.z)
    inst:LevelUp(3)
    if inst.level ~= 3 or inst:WantsToLevelUp() then
        return finish(state, "recall-level-failed")
    end
    state.base[role] = base(inst)
    inst.components.health:SetMaxHealth(state.share)
    local target = state.host.components.combat.target
    if origin.Alive(target) then
        inst.components.combat:SetTarget(target)
    end
    refresh(state)
    fx.Recalled(state.group, state, inst, role)
    trace(state, "reign-recalled", {
        summon_role = role,
        source_guid = state.group.sources[role].guid,
        level = inst.level,
        maxhealth = inst.components.health.maxhealth,
        currenthealth = inst.components.health.currenthealth,
        x = p.x,
        z = p.z,
    }, inst)
end

local function phase(state, name)
    fx.Phase(state.group, state, name)
    trace(state, "reign-phase", { stage = name })
end

local function eligible(inst, group, role)
    if
        inst._asc_chess_reign_consumed
        or not origin.Complete(group)
        or group.reign ~= nil
        or not origin.Member(group, role, inst)
        or inst.level ~= 3
        or inst:WantsToLevelUp()
    then
        return false
    end
    local native_ready = group.phase == role .. "-solo" and group.solo_transformed
        or group.phase == role .. "-transition"
            and inst.sg.currentstate.name == "levelup"
            and inst._asc_chess_transforming
            and inst._asc_chess_transform_generation == group.generation
    if not native_ready then
        return false
    end
    local lost, loss = group.lost_role, group.solo_loss
    local first = lost and group.deaths[lost]
    if
        first == nil
        or loss == nil
        or loss ~= group.deaths[loss.role]
        or first.level ~= 1
        or loss.level ~= 2
        or first.generation == nil
        or first.generation + 1 ~= loss.generation
        or loss.generation ~= group.generation
        or origin.Peer(origin.Duo(group), loss.role) ~= role
        or lost == role
        or group.credits[role] ~= first.guid
        or group.credits[loss.role] ~= first.guid
        or not group.transformed[role]
        or not group.transformed[loss.role]
        or group.solo_credit ~= loss.guid
        or not group.solo_applied
        or #inst.levelupsource ~= 2
        or inst.levelupsource[1] ~= "shadow_" .. lost
        or inst.levelupsource[2] ~= "shadow_" .. loss.role
    then
        return false
    end
    for _, member_role in ipairs(ROLES) do
        local source = group.sources[member_role]
        if source == nil or type(source.guid) ~= "number" then
            return false
        end
        if member_role ~= role and origin.Alive(group.members[member_role]) then
            return false
        end
    end
    return first.guid ~= loss.guid
end

local function begin(inst, group, role)
    local center = geo.Point(inst)
    group.generation, group.phase = group.generation + 1, "reign"
    local H = inst.components.health.maxhealth
    local state = {
        group = group,
        generation = group.generation,
        host = inst,
        summoner = role,
        center = center,
        H = H,
        share = H / 3,
        phase = "recall",
        members = group.members,
        token = 1,
        turn = 0,
        base = { [role] = base(inst) },
        tasks = {},
        recalled = {},
        dead = {},
        hits = {},
        growth_scale = 1,
        range_mult = 1,
        damage_mult = 1,
    }
    group.reign, inst._asc_chess_reign_consumed = state, true
    encounter.LockReign(group, state)
    if origin.OnTransition ~= nil then
        origin.OnTransition(group)
    end
    state.landing = landing(state)
    fx.Begin(group, state)
    refresh(state)
    if state.landing == nil then
        finish(state, "invalid-recall-land")
        return state
    end
    trace(state, "reign-lock", {
        H = H,
        share = state.share,
        center_x = center.x,
        center_z = center.z,
        consumed = true,
        health_before = inst.components.health.currenthealth,
        invincible = inst.components.health.invincible == true,
        attackable = not M.Protected(inst),
    })
    local index = 0
    for _, summon_role in ipairs(ROLES) do
        if summon_role ~= role then
            index = index + 1
            local when, p, summoned = index == 1 and 2.2 or 3.55, state.landing[summon_role], summon_role
            later(state, when, function()
                fx.RecallPoint(group, state, summoned, p)
                trace(state, "reign-thunder", { summon_role = summoned, x = p.x, z = p.z })
            end)
            later(state, when + 0.133, function()
                fx.Revive(group, state, summoned, p)
                trace(state, "reign-revive-cue", { summon_role = summoned })
            end)
            later(state, when + 0.333, function()
                recall(state, summoned)
            end)
        end
    end
    later(state, 5, function()
        if #live(state) ~= 3 then
            return finish(state, "incomplete-recall")
        end
        inst.components.health:SetMaxHealth(state.share)
        encounter.OpenReign(group, state)
        state.phase = "assembly"
        refresh(state)
        phase(state, "assembly")
    end)
    for _, entry in ipairs({ { 6.2, "rook" }, { 7.15, "knight" }, { 8.2, "bishop" }, { 9.2, "peak" }, { 10.4, "tail" } }) do
        local when, name = entry[1], entry[2]
        later(state, when, function()
            if state.phase ~= "assembly" then
                return
            end
            phase(state, name)
            if name == "peak" then
                hit_peak(state)
            end
            if name == "tail" then
                handoff(state, state.summoner)
            end
        end)
    end
    later(state, 0.25, function()
        watch(state)
    end)
    return state
end

function M.Death(inst, group, role)
    local state = group and group.reign
    if state == nil then
        return false
    end
    if group.members[role] ~= inst then
        return true
    end
    if state.dead[role] then
        return true
    end
    if not owned(state) then
        return false
    end
    state.dead[role] = inst.GUID
    state.last_death = geo.Point(inst)
    inst._asc_chess_reign_reward = { state = state, eligible = #live(state) == 0 }
    if not inst._asc_chess_reign_reward.eligible then
        inst.persists = false
    end
    trace(state, "reign-death", { dead_role = role, alive_count = #live(state) }, inst)
    if state.phase == "recall" or state.phase == "assembly" then
        finish(state, "premature-member-death")
    else
        grow(state)
    end
    return true
end

function M.Removed(inst, group, role)
    local state = group and group.reign
    if state == nil then
        return false
    end
    if group.members[role] ~= inst then
        return true
    end
    if state.dead[role] or state.ended then
        return true
    end
    local original = group.deaths[role]
    -- The authenticated death is still the recall credit after its corpse fades.
    if role ~= state.summoner and not state.recalled[role] and original ~= nil and original.guid == inst.GUID then
        return true
    end
    trace(state, "reign-member-removed", { removed_role = role, removed_guid = inst.GUID })
    finish(state, "member-removed")
    return true
end

local function save_record(inst, state)
    local slots = {}
    for _, role in ipairs(ROLES) do
        local member = state.group.members[role]
        if origin.Alive(member) and not state.dead[role] then
            slots[role] = member.GUID
        end
    end
    return {
        consumed = true,
        role = inst._asc_chess_role,
        id = state.group.id,
        generation = state.generation,
        H = state.H,
        share = state.share,
        center = state.center,
        summoner = state.summoner,
        active = state.active,
        turn = state.turn,
        slots = slots,
        recalled = state.recalled,
        dead = state.dead,
        resume = not state.ended and state.phase ~= "recall" and state.phase ~= "assembly",
        reward_paid = state.reward_paid == true,
        encounter = encounter.Save(state.group),
    }
end

local function restore(inst, map)
    local record = inst._asc_chess_reign_saved
    if record == nil or inst._asc_chess_group ~= nil or not record.resume then
        return
    end
    local members = {}
    local ledger_matches = true
    for _, role in ipairs(ROLES) do
        local guid = record.slots[role]
        if guid ~= nil then
            local member = map[guid] and map[guid].entity
            local peer = member and member._asc_chess_reign_saved
            if
                not origin.Alive(member)
                or member._asc_chess_role ~= role
                or member.level ~= 3
                or peer == nil
                or member._asc_chess_group ~= nil
                or not peer.resume
                or peer.id ~= record.id
                or peer.generation ~= record.generation
                or peer.H ~= record.H
                or peer.share ~= record.share
                or peer.summoner ~= record.summoner
                or peer.active ~= record.active
                or peer.turn ~= record.turn
                or peer.center.x ~= record.center.x
                or peer.center.z ~= record.center.z
                or peer.reward_paid ~= record.reward_paid
            then
                return
            end
            ledger_matches = ledger_matches and encounter.Same(record.encounter, peer.encounter, true)
            for _, slot in ipairs(ROLES) do
                if
                    peer.slots[slot] ~= record.slots[slot]
                    or peer.dead[slot] ~= record.dead[slot]
                    or peer.recalled[slot] ~= record.recalled[slot]
                then
                    return
                end
            end
            members[role] = member
        end
    end
    if members[inst._asc_chess_role] ~= inst then
        return
    end
    local group = {
        id = record.id,
        generation = record.generation + 1,
        ready = true,
        phase = "reign",
        members = members,
        sources = {},
        deaths = {},
        credits = {},
        transformed = {},
        sequence = 0,
    }
    local state = {
        group = group,
        generation = group.generation,
        host = inst,
        summoner = record.summoner,
        center = record.center,
        H = record.H,
        share = record.share,
        phase = "growth",
        members = members,
        token = 1,
        turn = record.turn,
        active = record.active,
        base = {},
        tasks = {},
        recalled = record.recalled,
        dead = record.dead,
        hits = {},
        peak = true,
        reward_paid = record.reward_paid,
    }
    group.reign = state
    for role, member in pairs(members) do
        member._asc_chess_group = group
        state.base[role] = base(member)
        local current = member.components.health.currenthealth
        member.components.health:SetMaxHealth(state.share)
        member.components.health:SetCurrentHealth(math.min(current, state.share))
    end
    if ledger_matches then
        encounter.Restore(group, record.encounter, true)
    end
    refresh(state)
    later(state, 0, function()
        stats(state, #live(state))
        handoff(state, origin.Alive(members[state.active]) and state.active or next_role(state, state.active))
        watch(state)
    end)
end

local function persistence(inst)
    local save, preload, postpass = inst.OnSave, inst.OnPreLoad, inst.OnLoadPostPass
    inst.OnSave = function(self, data)
        local refs = save ~= nil and save(self, data) or nil
        local state = self._asc_chess_group and self._asc_chess_group.reign
        if state ~= nil then
            local record = save_record(self, state)
            data[SAVE_KEY] = record
            refs = refs or {}
            for _, guid in pairs(record.slots) do
                refs[#refs + 1] = guid
            end
        elseif self._asc_chess_reign_consumed then
            data[SAVE_KEY] = { consumed = true, role = self._asc_chess_role }
        end
        return refs
    end
    inst.OnPreLoad = function(self, data)
        if preload ~= nil then
            preload(self, data)
        end
        local saved = data and data[SAVE_KEY]
        if type(saved) ~= "table" or saved.consumed ~= true then
            return
        end
        self._asc_chess_reign_consumed = true
        self._asc_chess_reign_recalled = saved.role == self._asc_chess_role
            and type(saved.recalled) == "table"
            and saved.recalled[self._asc_chess_role] == true
        if
            saved.role ~= self._asc_chess_role
            or type(saved.id) ~= "number"
            or type(saved.generation) ~= "number"
            or type(saved.H) ~= "number"
            or saved.H <= 0
            or type(saved.share) ~= "number"
            or saved.share ~= saved.H / 3
            or type(saved.center) ~= "table"
            or type(saved.center.x) ~= "number"
            or type(saved.center.z) ~= "number"
            or type(saved.slots) ~= "table"
            or type(saved.dead) ~= "table"
            or type(saved.recalled) ~= "table"
            or type(saved.turn) ~= "number"
        then
            return
        end
        local count, summoner_valid, active_valid = 0, false, false
        for _, role in ipairs(ROLES) do
            summoner_valid = summoner_valid or saved.summoner == role
            active_valid = active_valid or saved.active == role
            local slot, dead = saved.slots[role], saved.dead[role]
            if slot ~= nil then
                if type(slot) ~= "number" or dead ~= nil then
                    return
                end
                count = count + 1
            elseif saved.resume and type(dead) ~= "number" then
                return
            end
        end
        if count == 0 or not summoner_valid or saved.resume and not active_valid then
            return
        end
        self._asc_chess_reign_saved = saved
        if origin.ReserveId ~= nil then
            origin.ReserveId(saved.id)
        end
    end
    inst.OnLoadPostPass = function(self, map, data)
        if postpass ~= nil then
            postpass(self, map, data)
        end
        restore(self, map)
        if self._asc_chess_group == nil and self._asc_chess_reign_recalled then
            self:DoTaskInTime(0, function()
                if self:IsValid() then
                    self:Remove()
                end
            end)
        end
    end
end

function M.Attach(inst, role)
    local health, combat = inst.components.health, inst.components.combat
    if health._asc_reign_invincible ~= nil then
        return
    end
    local setval, invincible = health.SetVal, health.SetInvincible
    health._asc_reign_invincible = invincible
    health._asc_reign_native_invincible = health.invincible or false
    health.SetInvincible = function(self, enabled)
        self._asc_reign_native_invincible = enabled
        return invincible(self, enabled or M.Protected(inst))
    end
    health.SetVal = function(self, value, cause, afflicter)
        local old, group = self.currenthealth, inst._asc_chess_group
        if value < old then
            if M.Protected(inst) then
                return
            end
            if old > self.maxhealth / 2 and value <= self.maxhealth / 2 and eligible(inst, group, role) then
                local state = begin(inst, group, role)
                encounter.Write(inst, setval, self, value > 0 and value or self.maxhealth / 2, cause, afflicter)
                if owned(state) then
                    refresh(state)
                end
                return
            end
        end
        return encounter.Write(inst, setval, self, value, cause, afflicter)
    end
    encounter.Attach(inst)
    for _, method in ipairs({ "DoAttack", "DoAreaAttack" }) do
        local native = combat[method]
        combat[method] = function(self, ...)
            if M.Owns(inst) and not M.CanHit(inst) then
                return
            end
            return native(self, ...)
        end
    end
    local drop = inst.components.lootdropper.DropLoot
    inst.components.lootdropper.DropLoot = function(self, ...)
        local reward = inst._asc_chess_reign_reward
        if reward ~= nil then
            if not reward.eligible or reward.state.reward_paid then
                return
            end
            reward.state.reward_paid = true
        end
        return drop(self, ...)
    end
    inst:ListenForEvent("newstate", function()
        local state = M.State(inst)
        if state ~= nil and state.phase == "drain" and state.active == role and neutral(inst) then
            handoff(state, next_role(state, role))
        end
    end)
    persistence(inst)
end

return M
