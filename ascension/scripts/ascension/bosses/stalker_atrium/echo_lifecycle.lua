local G = rawget(_G, "GLOBAL") or _G
local M = {}
local kinds = { "forest", "cave" }
local thresholds = { 0.90, 0.75, 0.55, 0.35, 0.10 }
local growth_interval = 15
local modifier = "asc_stalker_echo_damage"

local function valid(inst)
    return inst ~= nil and inst.IsValid ~= nil and inst:IsValid()
end

local function living(inst)
    return valid(inst)
        and inst.components.health ~= nil
        and not inst.components.health:IsDead()
        and not (inst.IsInLimbo ~= nil and inst:IsInLimbo())
end

function M.CanPlayerDamage(player)
    if not living(player) or not player:HasTag("player") or player:HasTag("playerghost") then
        return false
    end
    local sanity = player.components.sanity
    if sanity == nil or type(sanity.current) ~= "number" or type(sanity.max) ~= "number" or sanity.max <= 0 then
        return false
    end
    if sanity.current < sanity.max * 0.2 then
        return true
    end

    -- These two native items can set effective sanity to zero without changing the stored value.
    local inventory = player.components.inventory
    if inventory == nil or not sanity:IsInsane() or sanity:GetPercent() ~= 0 then
        return false
    end
    local head = inventory:GetEquippedItem(G.EQUIPSLOTS.HEAD)
    local body = inventory:GetEquippedItem(G.EQUIPSLOTS.BODY)
    return (head ~= nil and head.prefab == "skeletonhat") or (body ~= nil and body.prefab == "purpleamulet")
end

function M.ResolveAttacker(source)
    local seen = {}
    -- Only documented projectile, inventory and follower ownership; never infer from lastattacker.
    for _ = 1, 8 do
        if not valid(source) or seen[source] then
            return nil
        end
        if source:HasTag("player") then
            return source
        end
        seen[source] = true
        local c = source.components
        if c.projectile ~= nil then
            source = c.projectile.owner
        elseif c.complexprojectile ~= nil then
            source = c.complexprojectile.attacker
        elseif c.inventoryitem ~= nil then
            source = c.inventoryitem:GetGrandOwner()
        elseif c.follower ~= nil then
            source = c.follower:GetLeader()
        else
            return nil
        end
    end
end

function M.Count(owner)
    local state = owner ~= nil and owner._asc_stalker_echo_state
    if state == nil or not living(owner) then
        return 0
    end
    local count = 0
    for _, kind in ipairs(kinds) do
        local clone = state.clones[kind]
        if living(clone) and clone._asc_stalker_echo_owner == owner then
            count = count + 1
        end
    end
    return count
end

function M.Pair(owner)
    return owner._asc_stalker_echo_state.clones
end

function M.Pending(owner)
    local state = owner._asc_stalker_echo_state
    local threshold = state and thresholds[state.stage]
    if threshold and state.lowest <= threshold then
        return state.stage
    end
end

function M.MarkStage(owner, stage)
    if M.Pending(owner) ~= stage or M.Count(owner) ~= 2 then
        return false
    end
    owner._asc_stalker_echo_state.stage = stage + 1
    return true
end

function M.Scale(owner)
    return 1 + 0.5 * M.Count(owner)
end

local function elapsed(state)
    return state.since and math.max(0, GetTime() - state.since) or 0
end

local function ticks(state)
    return math.floor((elapsed(state) + 1e-7) / growth_interval)
end

function M.DamageScale(actor)
    local owner = actor._asc_stalker_echo_owner or actor
    local state = owner._asc_stalker_echo_state
    local growth = state and 0.2 * ticks(state) or 0
    return (actor == owner and M.Scale(owner) or 1) + growth
end

function M.PlayerDamage(actor, damage)
    return damage * M.DamageScale(actor) * (actor._asc_stalker_echo_owner and 0.25 or 1)
end

local function sync_damage(owner)
    local function sync(actor)
        if not valid(actor) then
            return
        end
        local combat = actor.components.combat
        if combat and combat.externaldamagemultipliers then
            combat.externaldamagemultipliers:SetModifier(owner, M.DamageScale(actor), modifier)
        end
    end
    sync(owner)
    for _, clone in pairs(M.Pair(owner)) do
        sync(clone)
    end
end

local function schedule_growth(owner, state)
    local since = state.since
    local due = since + (ticks(state) + 1) * growth_interval
    state.growth = owner:DoTaskInTime(due - GetTime(), function()
        if state.since ~= since then
            return
        end
        sync_damage(owner)
        schedule_growth(owner, state)
    end)
end

local function notify(owner, reason, clone)
    local state = owner._asc_stalker_echo_state
    local count = M.Count(owner)
    if count == 0 then
        if state.growth then
            state.growth:Cancel()
        end
        state.since, state.growth = nil, nil
    elseif not state.since then
        state.since = GetTime()
        schedule_growth(owner, state)
    end
    sync_damage(owner)
    if state.lastcount == count then
        return
    end
    state.lastcount = count
    if state.on_count_changed ~= nil then
        state.on_count_changed(owner, count, 1 + 0.5 * count, reason, clone)
    end
end

local function drop_terror(clone)
    if math.random() >= 0.5 then
        return
    end
    local loot = SpawnPrefab("horrorfuel")
    if loot then
        loot.Transform:SetPosition(clone.Transform:GetWorldPosition())
        loot.components.stackable:SetStackSize(10)
    end
end

local function detach(owner, clone, reason)
    local record = clone._asc_stalker_echo_record
    if record == nil or record.owner ~= owner then
        return
    end
    clone._asc_stalker_echo_record = nil
    local state = owner._asc_stalker_echo_state
    if state.clones[record.kind] == clone then
        state.clones[record.kind] = nil
    end
    for event, callback in pairs(record.callbacks) do
        clone:RemoveEventCallback(event, callback)
    end
    if valid(clone) then
        if reason == "clone_death" then
            drop_terror(clone)
        end
        clone:Remove()
    end
    notify(owner, reason, clone)
end

function M.Cleanup(owner, reason)
    local state = owner ~= nil and owner._asc_stalker_echo_state
    if state == nil then
        return
    end
    for _, kind in ipairs(kinds) do
        local clone = state.clones[kind]
        if clone ~= nil then
            detach(owner, clone, reason or "cleanup")
        end
    end
    notify(owner, reason or "cleanup")
end

function M.Install(owner, options)
    if not living(owner) or owner._asc_stalker_echo_owner ~= nil then
        return nil, "invalid_owner"
    end
    if owner._asc_stalker_echo_state ~= nil then
        return owner._asc_stalker_echo_state
    end
    options = options or {}
    local health = owner.components.health
    local state = { clones = {}, lowest = health:GetPercent(), stage = 1, on_count_changed = options.on_count_changed }
    owner._asc_stalker_echo_state = state
    for _, name in ipairs({ "death", "onremove" }) do
        local reason = name
        owner:ListenForEvent(name, function()
            M.Cleanup(owner, "owner_" .. reason)
        end)
    end
    owner:ListenForEvent("healthdelta", function(_, data)
        state.lowest = math.min(state.lowest, data.newpercent)
        if options.offer and living(owner) and M.Pending(owner) then
            options.offer()
        end
    end)
    if options.restore then
        local save, load = owner.OnSave, owner.OnLoad
        owner.OnSave = function(inst, data)
            local refs
            if save then
                refs = save(inst, data)
            end
            local saved = { stage = state.stage, lowest = state.lowest, elapsed = elapsed(state), clones = {} }
            for kind, clone in pairs(state.clones) do
                if living(clone) then
                    local x, _, z = clone.Transform:GetWorldPosition()
                    saved.clones[kind] = { x = x, z = z, health = clone.components.health:GetPercent() }
                end
            end
            if state.restore then
                saved.clones, saved.elapsed = state.restore.clones, state.restore.elapsed
            end
            data.asc_stalker_echoes = saved
            return refs
        end
        owner.OnLoad = function(inst, data)
            if load then
                load(inst, data)
            end
            local saved = data and data.asc_stalker_echoes
            if saved then
                state.stage, state.lowest, state.restore =
                    saved.stage, math.min(saved.lowest, health:GetPercent()), saved
                inst:DoTaskInTime(0, function()
                    if not living(inst) then
                        return
                    end
                    if options.restore(saved.clones) then
                        state.restore = nil
                        if M.Count(inst) > 0 then
                            state.growth:Cancel()
                            state.since = GetTime() - saved.elapsed
                            sync_damage(inst)
                            schedule_growth(inst, state)
                        end
                    end
                    if options.offer and M.Pending(inst) then
                        options.offer()
                    end
                end)
            end
        end
    end
    notify(owner, "install")
    return state
end

function M.AttachClone(owner, clone, kind)
    local state = owner ~= nil and owner._asc_stalker_echo_state
    if
        state == nil
        or not living(owner)
        or owner._asc_stalker_echo_owner ~= nil
        or not living(clone)
        or clone == owner
        or (kind ~= "forest" and kind ~= "cave")
        or state.clones[kind] ~= nil
        or clone._asc_stalker_echo_owner ~= nil
        or clone._asc_stalker_echo_state ~= nil
        or clone.components.combat == nil
    then
        return nil, "invalid_clone"
    end
    local combat, health = clone.components.combat, clone.components.health
    local record = { owner = owner, kind = kind, callbacks = {} }
    clone._asc_stalker_echo_owner, clone._asc_stalker_echo_kind = owner, kind
    clone._asc_stalker_echo_record = record
    clone.persists, health.nofadeout = false, true
    state.clones[kind] = clone

    local canbeattacked = combat.CanBeAttacked
    combat.CanBeAttacked = function(self, attacker)
        return M.CanPlayerDamage(M.ResolveAttacker(attacker))
            and (canbeattacked == nil or canbeattacked(self, attacker))
    end
    local recoil = combat.shouldrecoilfn
    -- Native DoAttack calls GetAttacked_Internal directly; its public recoil hook covers both routes.
    combat:SetShouldRecoilFn(function(inst, attacker, weapon, damage)
        if not M.CanPlayerDamage(M.ResolveAttacker(attacker)) then
            return true, 0
        end
        if recoil ~= nil then
            return recoil(inst, attacker, weapon, damage)
        end
    end)
    local redirect = health.redirect
    health.redirect = function(inst, amount, overtime, cause, ignore_invincible, afflicter, ignore_absorb)
        if amount < 0 and not M.CanPlayerDamage(M.ResolveAttacker(afflicter)) then
            return true
        end
        if redirect ~= nil then
            return redirect(inst, amount, overtime, cause, ignore_invincible, afflicter, ignore_absorb)
        end
    end

    for _, name in ipairs({ "death", "onremove" }) do
        local reason = name
        local callback = function()
            detach(owner, clone, "clone_" .. reason)
        end
        record.callbacks[name] = callback
        clone:ListenForEvent(name, callback)
    end
    notify(owner, "spawn", clone)
    return clone
end

function M.SpawnPair(owner, spawnfn, wanted)
    local state = owner ~= nil and owner._asc_stalker_echo_state
    if state == nil or not living(owner) or owner._asc_stalker_echo_owner ~= nil then
        return nil, "invalid_owner"
    end
    if state.spawning then
        return nil, "active_pair"
    end
    state.spawning = true
    local pending = {}
    local function failed(reason)
        for _, clone in pairs(pending) do
            if clone._asc_stalker_echo_owner == owner then
                detach(owner, clone, reason)
            elseif valid(clone) then
                clone:Remove()
            end
        end
        state.spawning = nil
        return nil, reason
    end
    for index, kind in ipairs(kinds) do
        if state.clones[kind] == nil and (wanted == nil or wanted[kind]) then
            local ok, clone = pcall(spawnfn, kind, index)
            if
                not ok
                or not living(owner)
                or not living(clone)
                or clone == owner
                or clone == pending.forest
                or clone._asc_stalker_echo_owner ~= nil
                or clone._asc_stalker_echo_state ~= nil
                or clone.components.combat == nil
            then
                if
                    ok
                    and valid(clone)
                    and clone ~= owner
                    and clone ~= pending.forest
                    and clone._asc_stalker_echo_owner == nil
                    and clone._asc_stalker_echo_state == nil
                then
                    clone:Remove()
                end
                return failed(ok and "spawn_failed" or "spawn_error")
            end
            pending[kind] = clone
        end
    end
    for _, kind in ipairs(kinds) do
        if pending[kind] and not M.AttachClone(owner, pending[kind], kind) then
            return failed("attach_failed")
        end
    end
    state.spawning = nil
    return state.clones
end

return M
