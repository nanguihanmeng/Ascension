-- Independent idle opportunity. Ordinary roots and cooldowns are read only.
local G = rawget(_G, "GLOBAL") or _G
local M = {}
local function state(c)
    if not c.catastrophe then
        c.catastrophe = { ready = 0 }
    end
    return c.catastrophe
end
function M.OrdinaryComplete(c)
    local s = state(c)
    s.ordinary_complete = G.GetTime()
end
function M.Complete(c)
    local s = state(c)
    s.ready = math.max(s.ready, G.GetTime() + 75)
    c:Trace("M7-independent-settled", {
        ready = s.ready,
        ordinary_cursor_advanced = false,
        ordinary_cooldowns_preserved = true,
        quiet_until = G.GetTime() + 4,
    })
end
function M.Try(c, target)
    local b = c.inst
    local s = state(c)
    local n = c.normal
    if
        b._asc_md_m7_enabled == false
        or not s.ordinary_complete
        or G.GetTime() < s.ready
        or G.GetTime() < s.ordinary_complete + 4
        or G.GetTime() < c.ready
        or not n
        or n.running
        or n.native_owed
        or c.active
        or c.shot
        or c.m7
        or c.edge_hazards and #c.edge_hazards > 0
        or c.c3_shots and #c.c3_shots > 0
        or c.walk_settling
        or b.components.health:GetPercent() > 0.6
        or b.components.combat:InCooldown()
        or require("ascension.bosses.mutateddeerclops.normal").PhaseBlocked(c)
    then
        return false
    end
    local current = b.sg.currentstate.name
    if current == "walk" or current == "walk_start" then
        c:Trace("M7-independent-settle-intent", { lock_sampled = false })
        b.sg:GoToState("walk_stop")
        return true
    end
    if current ~= "idle" then
        return false
    end
    if require("ascension.bosses.mutateddeerclops.m7_terminal").Try(c, target) then
        s.ready = G.GetTime() + 75
        c:Trace("M7-independent-root", {
            previous_ordinary_complete = s.ordinary_complete,
            ordinary_quiet_actual = G.GetTime() - s.ordinary_complete,
            ready = s.ready,
            ordinary_cursor_advanced = false,
            ordinary_cooldowns_preserved = true,
        })
        return true
    end
    return false
end
return M
