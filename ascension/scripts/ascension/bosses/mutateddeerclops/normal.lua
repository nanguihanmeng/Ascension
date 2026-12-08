-- Main-owned ordinary selection. No resource creation or player-input policy.
local G = rawget(_G, "GLOBAL") or _G
local M = {}
local cooldowns = { C1 = 12, C2 = 10, C3 = 8 }
local order = { C1 = 1, C2 = 2, C3 = 3 }
local function state(c)
    if not c.normal then
        c.normal = { cooldowns = {}, last = {}, source_last = {}, streak = 0, native_owed = false, next_poll = 0 }
    end
    c.normal.source_last = c.normal.source_last or {}
    return c.normal
end

function M.PhaseBlocked(c)
    local inst = c.inst
    local mem = inst.sg.mem
    local pending = inst.sg.statemem
    return mem.noice ~= nil
        or mem.noeyeice
        or mem.doicegrow
        or mem.dostagger
        or pending and pending.doicegrow
        or inst.components.burnable and inst.components.burnable:IsBurning()
        or inst.hasicelance and inst.hasiceaura and mem.circle == nil
end

function M.Try(c, target)
    local n = state(c)
    local inst = c.inst
    local now = G.GetTime()
    if n.native_owed or M.PhaseBlocked(c) or c.walk_settling or inst.components.combat:InCooldown() then
        return false
    end
    local current = inst.sg.currentstate.name
    if current ~= "idle" and current ~= "walk" and current ~= "walk_start" then
        return false
    end
    local choices, plans = {}, {}
    for _, chain in ipairs({ "C1", "C2", "C3" }) do
        if now >= (n.cooldowns[chain] or 0) then
            local p
            if chain == "C1" then
                p = c:Plan(target)
            elseif chain == "C2" then
                p = require("ascension.bosses.mutateddeerclops.c2").Plan(c, target)
            else
                p = require("ascension.bosses.mutateddeerclops.c3").Plan(c, target)
            end
            if p then
                choices[#choices + 1] = chain
                plans[chain] = p
            end
        end
    end
    if #choices == 0 then
        return false
    end
    table.sort(choices, function(a, b)
        local ar, br = plans[a].column ~= nil, plans[b].column ~= nil
        if ar ~= br then
            return ar
        end
        local history = ar and n.source_last or n.last
        local x, y = history[a] or -math.huge, history[b] or -math.huge
        return x == y and order[a] < order[b] or x < y
    end)
    if current == "walk" or current == "walk_start" then
        -- A visible stop precedes selection; no route, resource or cooldown
        -- survives this intent. The real root samples again after standing.
        c:Trace("normal-settle-intent", { candidate = choices[1], target = target.GUID })
        inst.sg:GoToState("walk_stop")
        return true
    end
    for _, chain in ipairs(choices) do
        local started
        if chain == "C1" then
            started = c:TryC1(target)
        elseif chain == "C2" then
            started = require("ascension.bosses.mutateddeerclops.c2").Try(c, target)
        else
            started = require("ascension.bosses.mutateddeerclops.c3").Try(c, target)
        end
        if started then
            n.last[chain] = now
            n.running = chain
            n.streak = n.streak + 1
            if plans[chain].column then
                n.source_last[chain] = now
            end
            c:Trace("normal-root", {
                selected = chain,
                target = target.GUID,
                streak = n.streak,
                has_source = c:ColumnValid(c.column, false),
                source = c.column and c.column.GUID or false,
            })
            return true
        end
    end
    return false
end

function M.End(c)
    local n = state(c)
    if not n.running then
        return
    end
    local chain = n.running
    n.running = nil
    n.cooldowns[chain] = G.GetTime() + cooldowns[chain]
    n.native_owed = n.streak >= 2
    c:Trace("normal-settled", { completed = chain, root_ready = n.cooldowns[chain], native_owed = n.native_owed })
end

function M.Native(c, name)
    local n = state(c)
    n.streak = 0
    n.native_owed = false
    n.native_count = (n.native_count or 0) + 1
    c:Trace("normal-native", { state = name, count = n.native_count })
end

function M.Tick(c)
    if c.active or c.walk_settling then
        return
    end
    local n = state(c)
    local now = G.GetTime()
    if now < n.next_poll then
        return
    end
    n.next_poll = now + 0.5
    c:Try(c.inst.components.combat.target)
end

return M
