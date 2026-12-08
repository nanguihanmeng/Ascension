local encounter = require("ascension.bosses.shadow_chess.encounter")
local M = {}
local ROLES = { "rook", "knight", "bishop" }
local DUOS = {
    bishop = { phase = "pair", first = "rook", second = "knight", broadcast = 20 },
    knight = { phase = "shore", first = "rook", second = "bishop", broadcast = 12 },
    rook = { phase = "return", first = "knight", second = "bishop", broadcast = 10 },
}
local MOON = { "chess_moonevent" }
local SOURCE_WINDOW = 8
local SAVE_KEY = "asc_shadow_chess_c1"
local WORLDS = setmetatable({}, { __mode = "k" })
local spawn_scope, roar_scope

local function world()
    local state = WORLDS[TheWorld]
    if not state then
        state = { high = 0 }
        WORLDS[TheWorld] = state
    end
    return state
end

function M.ReserveId(id)
    local state = world()
    state.high = math.max(state.high, id)
end

function M.Trace(inst, event, round, row)
    if not M.trace then
        return
    end
    row = row or {}
    local group = inst._asc_chess_group
    row.event, row.group, row.guid = event, group and group.id or 0, inst.GUID
    row.round, row.role, row.time = round and round.id or 0, inst._asc_chess_role, GetTime()
    row.generation = round and round.generation or group and group.generation or 0
    row.phase = round and round.phase or group and group.phase
    inst:PushEvent("asc_shadow_chess_trace", row)
end

local function new_group()
    local state = world()
    state.high = state.high + 1
    return {
        id = state.high,
        generation = 1,
        phase = "trio",
        members = {},
        sources = {},
        deaths = {},
        credits = {},
        transformed = {},
        sequence = 0,
        expires = GetTime() + SOURCE_WINDOW,
    }
end

function M.Alive(inst)
    return inst ~= nil
        and inst:IsValid()
        and not inst:IsInLimbo()
        and inst.components.health ~= nil
        and not inst.components.health:IsDead()
end

function M.Member(group, role, inst)
    return group ~= nil and inst ~= nil and group.members[role] == inst and inst._asc_chess_group == group
end

function M.Complete(group)
    return group ~= nil and group.ready and not group.disabled
end

local function end_group(group, reason)
    if group.disabled == nil then
        group.disabled = reason
    end
end

local function transition(inst, group, phase, reason)
    local old = group.generation
    group.generation, group.phase = old + 1, phase
    M.Trace(inst, "transition", nil, { old_generation = old, reason = reason })
    if M.OnTransition ~= nil then
        M.OnTransition(group)
    end
end

local function close(inst, group, reason)
    if group.phase == "closed" then
        if M.OnTransition ~= nil then
            M.OnTransition(group)
        end
        return
    end
    end_group(group, reason)
    transition(inst, group, "closed", reason)
    encounter.End(group, "cancelled", reason)
end

function M.Duo(group)
    return group and DUOS[group.lost_role]
end

function M.Peer(duo, role)
    if duo and role == duo.first then
        return duo.second
    end
    if duo and role == duo.second then
        return duo.first
    end
end

local function first_credit(group, role, inst)
    local lost = group.lost_role
    local death = lost and group.deaths[lost]
    return death ~= nil
        and death.level == 1
        and M.Member(group, role, inst)
        and inst.level == 2
        and not inst:WantsToLevelUp()
        and group.credits[role] == death.guid
        and group.transformed[role]
        and #inst.levelupsource == 1
        and inst.levelupsource[1] == "shadow_" .. lost
end

local function solo_loss(group)
    local loss = group.solo_loss
    local first = group.deaths[group.lost_role]
    local owner = loss and M.Peer(M.Duo(group), loss.role)
    if
        loss == nil
        or first == nil
        or first.level ~= 1
        or loss.level ~= 2
        or first.generation == nil
        or loss ~= group.deaths[loss.role]
        or loss.generation ~= group.generation
        or first.generation + 1 ~= loss.generation
        or owner == nil
    then
        return
    end
    return loss, first, owner
end

function M.SoloPending(group, role)
    role = role or "rook"
    if not M.Complete(group) or group.phase ~= role .. "-transition" or group.solo_credit ~= nil then
        return
    end
    local loss, _, owner = solo_loss(group)
    local inst = group.members[role]
    if
        loss ~= nil
        and owner == role
        and M.Alive(inst)
        and first_credit(group, role, inst)
        and GetTime() - loss.time < (loss.broadcast + 4) * FRAMES
    then
        return loss
    end
end

local function neutral(inst)
    local sg = inst.sg
    return not inst:IsAsleep()
        and not sg:HasStateTag("busy")
        and not sg:HasStateTag("attack")
        and not sg:HasStateTag("taunt")
        and not sg:HasStateTag("levelup")
        and (sg:HasStateTag("idle") or sg:HasStateTag("moving"))
end

function M.MaybePair(group)
    if group == nil or group.disabled or group.round ~= nil then
        return
    end
    local loss, first, owner = solo_loss(group)
    if loss ~= nil and group.phase == owner .. "-transition" then
        local inst = group.members[owner]
        if
            not M.Alive(inst)
            or not M.Member(group, owner, inst)
            or inst.level ~= 3
            or inst:WantsToLevelUp()
            or not neutral(inst)
            or group.credits[owner] ~= first.guid
            or not group.transformed[owner]
            or group.solo_credit ~= loss.guid
            or not group.solo_applied
            or not group.solo_transformed
            or #inst.levelupsource ~= 2
            or inst.levelupsource[1] ~= "shadow_" .. group.lost_role
            or inst.levelupsource[2] ~= "shadow_" .. loss.role
            or M.Alive(group.members[group.lost_role])
            or M.Alive(group.members[loss.role])
        then
            return
        end
        group.phase = owner .. "-solo"
        M.Trace(inst, "solo-ready", nil, {
            source_guid = loss.guid,
            lost_role = loss.role,
            first_role = group.lost_role,
            first_guid = first.guid,
            level = inst.level,
        })
        return
    end
    local lost, duo = group.lost_role, M.Duo(group)
    if group.phase ~= "transition" or duo == nil then
        return
    end
    local death = group.deaths[lost]
    if death == nil or death.generation ~= group.generation then
        return
    end
    for _, role in ipairs({ duo.first, duo.second }) do
        local inst = group.members[role]
        if
            not M.Alive(inst)
            or inst.level ~= 2
            or inst:WantsToLevelUp()
            or group.credits[role] ~= death.guid
            or not group.transformed[role]
            or #inst.levelupsource ~= 1
            or inst.levelupsource[1] ~= "shadow_" .. lost
        then
            return
        end
        if not neutral(inst) then
            return
        end
    end
    group.phase = duo.phase
    M.Trace(group.members[duo.first], "pair-ready", nil, { death_guid = death.guid, lost_role = lost })
end

local function claim(group, source, position)
    local role = source._asc_chess_source_role
    local previous = source._asc_chess_claim
    if
        (previous ~= nil and previous ~= group)
        or (group.sources[role] ~= nil and group.sources[role].guid ~= source.GUID)
    then
        end_group(group, "ambiguous-source")
        if previous ~= nil and not previous.ready then
            end_group(previous, "competing-source")
        end
        return false
    end
    if position == nil then
        local x, _, z = source.Transform:GetWorldPosition()
        position = { x = x, z = z }
    end
    group.sources[role] = { guid = source.GUID, prefab = source.prefab, x = position.x, z = position.z }
    source._asc_chess_claim = group
    return true
end

local function confirm(group)
    if group.disabled or group.ready or GetTime() > group.expires then
        return
    end
    for _, role in ipairs(ROLES) do
        if not M.Alive(group.members[role]) then
            return
        end
    end
    group.ready = true
    encounter.Confirm(group)
    for _, role in ipairs(ROLES) do
        local source = group.sources[role]
        M.Trace(
            group.members[role],
            "identity",
            nil,
            { source_guid = source.guid, source_prefab = source.prefab, source_x = source.x, source_z = source.z }
        )
    end
end

local function craft_candidates(source, scope)
    local x, y, z = source.Transform:GetWorldPosition()
    local ents = TheSim:FindEntities(x, y, z, 12, MOON)
    if #ents > 24 then
        scope.ambiguous = true
        return {}
    end
    local result = {}
    for _, other in ipairs(ents) do
        if other ~= source and other._asc_chess_crafted and other._task ~= nil then
            result[#result + 1] = { source = other, old = other.forcebreak }
        end
    end
    return result
end

local function birth(source, original, crafted, ...)
    local role = source._asc_chess_source_role
    local group = source._asc_chess_claim
    if group == nil and roar_scope ~= nil then
        group = roar_scope.group
    end
    if group == nil then
        group = new_group()
    end
    local scope = { role = role, births = {} }
    local sx, _, sz = source.Transform:GetWorldPosition()
    local candidates = crafted and craft_candidates(source, scope) or {}
    local previous = spawn_scope
    spawn_scope = scope
    local ok, a, b, c = pcall(original, source, ...)
    spawn_scope = previous
    if not ok then
        error(a, 0)
    end

    if #scope.births ~= 1 then
        if #scope.births > 1 or source._asc_chess_claim == group then
            end_group(group, "missing-or-duplicate-birth")
        end
        return a, b, c
    end
    local inst = scope.births[1]
    local x, _, z = inst.Transform:GetWorldPosition()
    if
        scope.ambiguous
        or (x - sx) ^ 2 + (z - sz) ^ 2 > 0.0625
        or inst.level ~= 1
        or GetTime() > group.expires
        or group.members[role] ~= nil
        or not claim(group, source, { x = sx, z = sz })
    then
        end_group(group, "unverified-birth")
        return a, b, c
    end
    inst._asc_chess_group, group.members[role] = group, inst

    -- Only a flag change made by this synchronous native finish is evidence.
    -- Pre-existing flags cannot be borrowed from a nearby previous activation.
    for _, candidate in ipairs(candidates) do
        local other = candidate.source
        if other:IsValid() and other.forcebreak ~= candidate.old and other.forcebreak ~= nil then
            if candidate.old ~= nil and other._asc_chess_claim ~= group then
                end_group(group, "preexisting-forcebreak")
            else
                claim(group, other)
            end
        end
    end
    if roar_scope == nil then
        confirm(group)
    end
    return a, b, c
end

function M.AttachSculpture(inst, role)
    if inst.Reanimate == nil then
        return
    end
    inst._asc_chess_source_role = role
    local original = inst.Reanimate
    inst.Reanimate = function(source, ...)
        if source._reanimatetask ~= nil then
            return original(source, ...)
        end
        return birth(source, original, false, ...)
    end
end

function M.AttachChesspiece(inst, role)
    local workable = inst.components.workable
    if not inst:HasTag("chess_moonevent") or workable == nil or workable.onfinish == nil then
        return
    end
    inst._asc_chess_source_role, inst._asc_chess_crafted = role, true
    local finish, push = workable.onfinish, inst.PushEvent
    workable:SetOnFinishCallback(function(source, ...)
        return birth(source, finish, true, ...)
    end)
    inst.PushEvent = function(source, event, data)
        if event ~= "shadowchessroar" or not source:HasTag("chess_moonevent") then
            return push(source, event, data)
        end
        local old = source.forcebreak
        local result = push(source, event, data)
        local group = roar_scope and roar_scope.group
        if group ~= nil and source._task ~= nil and source.forcebreak == "shadow" then
            if old == nil or source._asc_chess_claim == group then
                claim(group, source)
            else
                end_group(group, "unattributed-roar")
            end
        end
        return result
    end
end

-- This wraps the public stategraph's installed taunt timeline, so native
-- PushEvent still reaches exactly the native set of statues in native order.
function M.WrapRoar(sg, frame)
    local taunt = sg.states.taunt
    if taunt == nil then
        return
    end
    for _, entry in ipairs(taunt.timeline or {}) do
        if math.abs(entry.time - frame * FRAMES) < 0.001 then
            local original = entry.fn
            entry.fn = function(inst)
                local group = inst._asc_chess_group
                if group == nil or group.ready or group.disabled or GetTime() > group.expires then
                    return original(inst)
                end
                local previous = roar_scope
                roar_scope = { group = group }
                local ok, result = pcall(original, inst)
                roar_scope = previous
                if not ok then
                    error(result, 0)
                end
                confirm(group)
                return result
            end
            return
        end
    end
end

local function restore(inst, map)
    local record = inst._asc_chess_saved
    if record == nil or inst._asc_chess_group ~= nil or inst.level ~= 1 or inst:WantsToLevelUp() then
        return
    end
    local group = {
        id = record.id,
        generation = record.generation + 1,
        sequence = record.sequence,
        members = {},
        sources = {},
        deaths = {},
        credits = {},
        transformed = {},
        phase = "trio",
        ready = true,
    }
    local ledger_matches = true
    for _, role in ipairs(ROLES) do
        local old = record.slots[role]
        local member = old and map[old] and map[old].entity
        local peer = member and member._asc_chess_saved
        if
            not M.Alive(member)
            or member._asc_chess_role ~= role
            or member.level ~= 1
            or member:WantsToLevelUp()
            or member._asc_chess_group ~= nil
            or peer == nil
            or peer.id ~= record.id
            or peer.generation ~= record.generation
            or peer.sequence ~= record.sequence
        then
            return
        end
        ledger_matches = ledger_matches and encounter.Same(record.encounter, peer.encounter, false)
        for _, slot in ipairs(ROLES) do
            if peer.slots[slot] ~= record.slots[slot] then
                return
            end
        end
        group.members[role], group.sources[role] = member, peer.source
    end
    if group.members[inst._asc_chess_role] ~= inst then
        return
    end
    for _, member in pairs(group.members) do
        member._asc_chess_group = group
    end
    if ledger_matches then
        encounter.Restore(group, record.encounter, false)
    end
end

local function persistence(inst, role)
    local save, preload, postpass = inst.OnSave, inst.OnPreLoad, inst.OnLoadPostPass
    inst.OnSave = function(self, data)
        local refs = save ~= nil and save(self, data) or nil
        local group = self._asc_chess_group
        if not M.Complete(group) or group.phase ~= "trio" then
            return refs
        end
        local slots = {}
        for _, slot in ipairs(ROLES) do
            local member = group.members[slot]
            if not M.Alive(member) or member.level ~= 1 or member:WantsToLevelUp() then
                return refs
            end
            slots[slot] = member.GUID
        end
        data[SAVE_KEY] = {
            id = group.id,
            generation = group.generation,
            sequence = group.sequence,
            slots = slots,
            source = group.sources[role],
            encounter = encounter.Save(group),
        }
        refs = refs or {}
        for _, slot in ipairs(ROLES) do
            refs[#refs + 1] = slots[slot]
        end
        return refs
    end
    inst.OnPreLoad = function(self, data)
        if preload ~= nil then
            preload(self, data)
        end
        local saved = data and data[SAVE_KEY]
        if
            type(saved) == "table"
            and type(saved.id) == "number"
            and type(saved.generation) == "number"
            and type(saved.sequence) == "number"
            and type(saved.slots) == "table"
            and type(saved.source) == "table"
        then
            self._asc_chess_saved = saved
            local state = world()
            state.high = math.max(state.high, saved.id)
        end
    end
    inst.OnLoadPostPass = function(self, map, data)
        if postpass ~= nil then
            postpass(self, map, data)
        end
        restore(self, map)
    end
end

function M.AttachMember(inst, role)
    inst._asc_chess_role = role
    if spawn_scope ~= nil and spawn_scope.role == role then
        table.insert(spawn_scope.births, inst)
    end
    persistence(inst, role)
    inst:ListenForEvent("death", function(self, data)
        local group = self._asc_chess_group
        if M.OnReignDeath and M.OnReignDeath(self, group, role, data) then
            return
        end
        if
            group == nil
            or not M.Member(group, role, self)
            or group.deaths[role] ~= nil
            or not self.components.health:IsDead()
        then
            return
        end
        local killer = data and (data.afflicter or data.attacker)
        group.deaths[role] = {
            guid = self.GUID,
            time = GetTime(),
            killer = killer and killer.GUID,
            level = self.level,
            generation = group.generation + 1,
        }
        local duo = DUOS[role]
        local survivor = M.Peer(M.Duo(group), role)
        if
            duo ~= nil
            and M.Complete(group)
            and group.phase == "trio"
            and self.level == 1
            and M.Alive(group.members[duo.first])
            and M.Alive(group.members[duo.second])
        then
            group.lost_role = role
            transition(self, group, "transition", role .. "-death")
            M.Trace(self, role .. "-death", nil, {
                source_guid = self.GUID,
                killer = killer and killer.GUID,
                state = self.sg.currentstate and self.sg.currentstate.name,
            })
        elseif
            M.Complete(group)
            and survivor ~= nil
            and group.phase == M.Duo(group).phase
            and group.lost_role ~= nil
            and group.deaths[group.lost_role] ~= nil
            and group.deaths[group.lost_role].generation == group.generation
            and not M.Alive(group.members[group.lost_role])
            and M.Alive(group.members[survivor])
            and first_credit(group, survivor, group.members[survivor])
            and first_credit(group, role, self)
        then
            local loss = group.deaths[role]
            loss.role, loss.broadcast = role, role == "rook" and 38 or role == "knight" and 30 or 25
            group.solo_loss = loss
            transition(self, group, survivor .. "-transition", role .. "-death")
            M.Trace(self, "solo-loss", nil, {
                source_guid = self.GUID,
                lost_role = role,
                first_role = group.lost_role,
                first_guid = group.deaths[group.lost_role].guid,
                killer = killer and killer.GUID,
                state = self.sg.currentstate and self.sg.currentstate.name,
            })
        else
            close(self, group, "member-death")
        end
    end)
    inst:ListenForEvent("onremove", function(self)
        local group = self._asc_chess_group
        if M.OnReignRemoved and M.OnReignRemoved(self, group, role) then
            return
        end
        if group ~= nil then
            local loss = group.solo_loss
            local expected = group.deaths[role] ~= nil
                and (role == group.lost_role or loss ~= nil and role == loss.role and self.GUID == loss.guid)
            if not expected then
                close(self, group, "member-removed")
            end
            if group.members[role] == self then
                group.members[role] = nil
            end
        end
    end)
    inst._asc_chess_queue_size = #inst.levelupsource
    inst:ListenForEvent("levelup", function(self, data)
        local group, source = self._asc_chess_group, data and data.source
        if source == nil then
            return
        end
        local source_group = source._asc_chess_group
        local count = #self.levelupsource
        local previous = self._asc_chess_queue_size or 0
        self._asc_chess_queue_size = count
        local queued, accepted = self:WantsToLevelUp(), false
        if group ~= nil and count ~= previous then
            local lost = group.lost_role
            local death = lost and group.deaths[lost]
            local loss, first, owner = solo_loss(group)
            if
                group.phase == "transition"
                and role ~= lost
                and M.Member(group, role, self)
                and source_group == group
                and death ~= nil
                and source.GUID == death.guid
                and source._asc_chess_role == lost
                and source == group.members[lost]
                and source.components.health:IsDead()
                and source.level == 1
                and self.level == 1
                and source.prefab == "shadow_" .. lost
                and previous == 0
                and count == 1
                and self.levelupsource[1] == source.prefab
            then
                group.credits[role], accepted = death.guid, true
            elseif
                loss ~= nil
                and group.phase == owner .. "-transition"
                and role == owner
                and M.Member(group, role, self)
                and source_group == group
                and source.GUID == loss.guid
                and source._asc_chess_role == loss.role
                and source == group.members[loss.role]
                and source.components.health:IsDead()
                and source.level == 2
                and self.level == 2
                and source.prefab == "shadow_" .. loss.role
                and previous == 1
                and count == 2
                and group.credits[owner] == first.guid
                and group.transformed[owner]
                and group.credits[loss.role] == first.guid
                and group.transformed[loss.role]
                and #source.levelupsource == 1
                and source.levelupsource[1] == "shadow_" .. lost
                and self.levelupsource[1] == "shadow_" .. lost
                and self.levelupsource[2] == source.prefab
            then
                group.solo_credit, accepted = loss.guid, true
            else
                close(self, group, source_group == group and "unexpected-upgrade" or "foreign-upgrade")
            end
        end
        M.Trace(self, "upgrade", nil, {
            source_guid = source.GUID,
            source_role = source._asc_chess_role,
            source_group = source_group and source_group.id or 0,
            queued = queued,
            accepted = accepted,
            queue_size = count,
            previous_queue_size = previous,
        })
    end)
    local native_levelup = inst.LevelUp
    inst.LevelUp = function(self, ...)
        local before = self.level
        local remaining = encounter.Remaining(self._asc_chess_group, self)
        local result = native_levelup(self, ...)
        local group = self._asc_chess_group
        if group ~= nil and self.level ~= before then
            local loss, _, owner = solo_loss(group)
            M.Trace(self, "transform-apply", nil, { from_level = before, level = self.level })
            if self.level == 2 and group.phase == "transition" and group.credits[role] ~= nil then
                encounter.Upgrade(group, self, remaining)
                if M.OnTransform ~= nil then
                    M.OnTransform(self, group, role)
                end
            end
            if
                before == 2
                and self.level == 3
                and loss ~= nil
                and group.phase == owner .. "-transition"
                and role == owner
                and group.solo_credit == loss.guid
                and self.sg.currentstate.name == "levelup"
                and self._asc_chess_transforming
                and self._asc_chess_transform_generation == group.generation
            then
                group.solo_applied = true
                encounter.Upgrade(group, self, remaining)
                if M.OnTransform ~= nil then
                    M.OnTransform(self, group, role)
                end
            end
        end
        return result
    end
    inst:ListenForEvent("newstate", function(self)
        local group = self._asc_chess_group
        local state = self.sg.currentstate
        if group == nil or state == nil then
            return
        end
        if state.name == "levelup" then
            if not self._asc_chess_transforming then
                self._asc_chess_transforming = true
                self._asc_chess_transform_generation = group.generation
                M.Trace(self, "transform-start", nil, { level = self.level })
            end
        elseif self._asc_chess_transforming then
            self._asc_chess_transforming = nil
            M.Trace(self, "transform-complete", nil, { level = self.level, next_state = state.name })
            if group.credits[role] ~= nil and self.level == 2 and M.Alive(self) then
                group.transformed[role] = true
            end
            local loss, _, owner = solo_loss(group)
            if
                loss ~= nil
                and role == owner
                and group.phase == owner .. "-transition"
                and group.solo_applied
                and self.level == 3
                and M.Alive(self)
                and self._asc_chess_transform_generation == group.generation
            then
                group.solo_transformed = true
            end
            self._asc_chess_transform_generation = nil
        end
        if group.phase == "transition" or group.phase == role .. "-transition" then
            M.MaybePair(group)
        end
    end)
end

return M
