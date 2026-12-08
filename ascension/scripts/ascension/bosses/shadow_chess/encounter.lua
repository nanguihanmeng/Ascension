-- Server-side ledger for the three statue slots. Weapon attribution belongs to consumers.
local M = {}
local VERSION = 1
local SAVE_KEY = "ascension_encounter_serial_v1"
local ROLES = { "rook", "knight", "bishop" }
local WORLD = setmetatable({}, { __mode = "k" })
local DAMAGE = setmetatable({}, { __mode = "k" })

local function valid_number(n)
    return type(n) == "number" and n >= 0 and n < math.huge
end

local function hp_scale(inst, part)
    return inst.components.health.maxhealth / part.reference_max
end

function M.GetEncounter(inst)
    if TheWorld == nil or not TheWorld.ismastersim or not inst or not inst._asc_chess_role then
        return
    end
    local role, group = inst._asc_chess_role, inst._asc_chess_group
    local row = {
        version = VERSION,
        kind = "shadow_chess",
        role = role,
        managed = true,
        status = "unconfirmed",
        scoreable = false,
    }
    if not group or not group.ready or group.members[role] ~= inst then
        return row
    end
    local ledger = group.encounter
    row.phase = group.reign and group.phase == "reign" and group.reign.phase or group.phase
    if not ledger then
        row.status = group.disabled and "ended" or "unavailable"
        return row
    end
    row.encounter_id, row.total_budget = ledger.id, ledger.total
    local terminal = ledger.terminal or group.disabled
    local part = ledger.parts[role]
    local in_reign = group.phase == "reign"
    if
        part
        and (in_reign == (part.stage == "reign"))
        and (not in_reign or (group.reign.recalled[role] or group.reign.summoner == role))
    then
        row.part_id = part.id
        row.part_budget, row.part_added_budget = part.budget, part.added
        row.health_multiplier = hp_scale(inst, part)
        local health = inst.components.health
        row.scoreable = not terminal
            and health.currenthealth > 0
            and not health:IsInvincible()
            and row.health_multiplier > 0
    end
    row.status = terminal and "ended" or (row.scoreable and "scoreable" or "protected")
    return row
end

function M.Install(world)
    if not world.ismastersim then
        return
    end
    if WORLD[world] then
        return WORLD[world]
    end
    local clock = { high = 0 }
    WORLD[world] = clock
    local save, load = world.OnSave, world.OnLoad
    world.OnSave = function(self, data, ...)
        local refs = save and save(self, data, ...)
        data[SAVE_KEY] = clock.high
        return refs
    end
    world.OnLoad = function(self, data, ...)
        local result = load and load(self, data, ...)
        local high = data and data[SAVE_KEY]
        if valid_number(high) then
            clock.high = math.max(clock.high, math.floor(high))
        end
        return result
    end
    local globals = rawget(_G, "GLOBAL") or _G
    rawset(globals, "ASCENSION_ENCOUNTER_API", { version = VERSION, GetEncounter = M.GetEncounter })
    return clock
end

local function create()
    local clock = M.Install(TheWorld)
    if not clock then
        return
    end
    local meta = TheWorld.meta
    local sid = meta and meta.session_identifier
    if not sid then
        return
    end
    clock.high = clock.high + 1
    local shard_api = rawget(_G, "TheShard")
    local shard = shard_api and shard_api:GetShardId() or "1"
    return {
        id = "ascension:shadow_chess:" .. sid .. ":" .. shard .. ":" .. clock.high,
        serial = clock.high,
        total = 0,
        parts = {},
    }
end

local function open(ledger, role, stage, reference, budget, added)
    if reference <= 0 then
        return
    end
    ledger.parts[role] =
        { id = stage .. ":" .. role, stage = stage, reference_max = reference, budget = budget, added = added }
    ledger.total = ledger.total + added
end

function M.Confirm(group)
    if group.encounter then
        return
    end
    local ledger = create()
    if not ledger then
        return
    end
    for _, role in ipairs(ROLES) do
        local inst = group.members[role]
        local health = inst.components.health
        local comp = inst.components.ascension_boss
        local contribution = comp and comp.contrib
        local reference = health.maxhealth
        if
            contribution
            and contribution.applied_max == reference
            and valid_number(contribution.base_max)
            and contribution.base_max > 0
        then
            reference = contribution.base_max
        end
        open(ledger, role, "original_1", reference, reference, reference)
    end
    group.encounter = ledger
end

function M.Remaining(group, inst)
    local part = group and group.encounter and group.encounter.parts[inst._asc_chess_role]
    if part then
        return inst.components.health.currenthealth / hp_scale(inst, part)
    end
end

function M.Upgrade(group, inst, before)
    if before == nil or not group or not group.encounter or group.encounter.terminal then
        return
    end
    local health = inst.components.health
    local budget = health.currenthealth
    open(
        group.encounter,
        inst._asc_chess_role,
        "original_" .. inst.level,
        health.maxhealth,
        budget,
        math.max(0, budget - before)
    )
end

function M.LockReign(group, state)
    local ledger = group.encounter
    if not ledger then
        return
    end
    local part = ledger.parts[state.summoner]
    if part then
        state.encounter_share = state.share / hp_scale(state.host, part)
    end
end

function M.OpenReign(group, state)
    local ledger, share = group.encounter, state.encounter_share
    if not ledger or not share then
        return
    end
    for _, role in ipairs(ROLES) do
        open(ledger, role, "reign", share, share, share)
    end
end

function M.Save(group)
    local ledger = group.encounter
    if not ledger or ledger.terminal then
        return
    end
    local parts = {}
    for role, part in pairs(ledger.parts) do
        parts[role] = part
    end
    return { id = ledger.id, serial = ledger.serial, total = ledger.total, parts = parts }
end

function M.Same(a, b, reign)
    if a == nil or b == nil then
        return a == b
    end
    if
        type(a) ~= "table"
        or type(b) ~= "table"
        or type(a.id) ~= "string"
        or not valid_number(a.serial)
        or not valid_number(a.total)
        or a.id ~= b.id
        or a.serial ~= b.serial
        or a.total ~= b.total
        or type(a.parts) ~= "table"
        or type(b.parts) ~= "table"
    then
        return false
    end
    for _, role in ipairs(ROLES) do
        local p, q = a.parts[role], b.parts[role]
        local stage = reign and "reign" or "original_1"
        if
            type(p) ~= "table"
            or type(q) ~= "table"
            or p.stage ~= stage
            or p.id ~= stage .. ":" .. role
            or not valid_number(p.reference_max)
            or p.reference_max == 0
            or not valid_number(p.budget)
            or not valid_number(p.added)
            or p.added > p.budget
        then
            return false
        end
        for _, key in ipairs({ "id", "stage", "reference_max", "budget", "added" }) do
            if p[key] ~= q[key] then
                return false
            end
        end
    end
    return true
end

function M.Restore(group, ledger, reign)
    if ledger then
        local clock = M.Install(TheWorld)
        if not clock then
            return
        end
        clock.high = math.max(clock.high, ledger.serial)
        group.encounter = { id = ledger.id, serial = ledger.serial, total = ledger.total, parts = ledger.parts }
    elseif not reign then
        M.Confirm(group)
    end
end

function M.End(group, result, reason)
    local ledger = group.encounter
    if not ledger or ledger.terminal then
        return
    end
    ledger.terminal = true
    local world = TheWorld
    -- SetVal can dispatch death before the enclosing DoDelta has published its hit.
    world:DoTaskInTime(0, function()
        world:PushEvent("ascension_encounter_ended", {
            version = VERSION,
            encounter_id = ledger.id,
            kind = "shadow_chess",
            result = result,
            reason = reason,
            total_budget = ledger.total,
        })
    end)
end

function M.Attach(inst)
    local health = inst.components.health
    local native = health.DoDelta
    if not native then
        return
    end
    health.DoDelta = function(self, amount, ...)
        local old = DAMAGE[self]
        local packet = amount < 0 and M.GetEncounter(inst)
        local hit = packet
                and packet.scoreable
                and {
                    packet = packet,
                    reference = self.maxhealth / packet.health_multiplier,
                }
            or nil
        if not hit and not old then
            return native(self, amount, ...)
        end
        DAMAGE[self] = hit
        local ok, result = pcall(native, self, amount, ...)
        DAMAGE[self] = old
        if not ok then
            error(result, 0)
        end
        if hit and hit.packet.hp and hit.packet.hp > 0 then
            TheWorld:PushEvent("ascension_encounter_damage", hit.packet)
        end
        return result
    end
    inst:ListenForEvent("pre_health_setval", function(_, data)
        local hit = DAMAGE[health]
        if not hit or not hit.writing or hit.packet.hp ~= nil then
            return
        end
        local value = math.max(hit.min, math.min(hit.max, data.val))
        local packet = hit.packet
        packet.hp = math.max(0, data.old_health - value)
        packet.base_hp = packet.hp / packet.health_multiplier
    end)
end

function M.Write(inst, native, health, value, cause, afflicter)
    local hit = DAMAGE[health]
    if not hit or hit.packet.hp ~= nil then
        return native(health, value, cause, afflicter)
    end
    if hit.writing then
        DAMAGE[health] = nil
        local result = native(health, value, cause, afflicter)
        DAMAGE[health] = hit
        return result
    end
    hit.writing = true
    hit.max = health:GetMaxWithPenalty()
    hit.min = math.min(health.minhealth or 0, hit.max)
    local packet = hit.packet
    packet.health_multiplier = health.maxhealth / hit.reference
    packet.target, packet.afflicter, packet.cause = inst, afflicter, cause
    local result = native(health, value, cause, afflicter)
    hit.writing = false
    return result
end

return M
