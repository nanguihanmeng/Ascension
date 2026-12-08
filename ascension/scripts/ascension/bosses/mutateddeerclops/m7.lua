-- Main-owned independent catastrophe. The first build is deliberately only
-- the physical fulcrum/committed throw gate; later phases cannot run as stubs.
local Terminal = require("ascension.bosses.mutateddeerclops.m7_terminal")
local M = { SourceBroken = Terminal.SourceBroken, Update = Terminal.Update, Detached = Terminal.Detached }
local function valid(v)
    return v and v:IsValid()
end

function M.End(c, reason, clear)
    local p = c.m7
    if not p then
        return
    end
    if Terminal.Stop(c, reason, clear) then
        return
    end
    for _, entry in ipairs(c.objects) do
        local v = entry.entity
        if valid(v) and v._asc_md_m7 and v._asc_md_cast == p.cast then
            v:Remove()
        end
    end
    c:Trace("M7-release-control", { reason = reason, ordinary_cursor_advanced = false })
    c.m7 = nil
end

return M
