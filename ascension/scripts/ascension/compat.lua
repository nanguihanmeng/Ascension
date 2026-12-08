-- Ascension pure-Lua module: known-conflict detection.
-- Lua 5.1 compatible. No engine dependency. No globals read or written.
--
-- This module answers ONE question: given the set of ids that are ACTUALLY
-- ENABLED for the current world, which of our own gameplay modules must step
-- aside, and why. It does NOT look at installed-but-disabled mods, it does NOT
-- depend on any engine global (no KnownModIndex), and it never tears down a
-- module because of an unknown mod name.
--

--   * strongers (1557167881 original / 3740248232 fixed): disable ALL of our
--     gameplay modules, keep diagnostics.
--   * wrath of the giants (945303682): disable bosses / boss stats / boss
--     multiplayer scaling / boss announcements / rewards / events; KEEP
--     ordinary creature growth and the generic player options.
-- Overlap is the UNION of every matched policy. There is no load-order
-- override: whichever known mods are enabled, their policies simply combine.

local M = {}

M.IDS = {
    STRONGER_ORIGINAL = "1557167881",
    STRONGER_FIXED = "3740248232",
    WRATH_OF_GIANTS = "945303682",
}

-- Every module this Mod can enable. `diagnostics` is intentionally always kept.
M.MODULES = {
    "growth", -- world-day creature/boss growth
    "players", -- player attack growth + generic player options
    "bosses", -- per-boss skill kits
    "boss_stats", -- boss world health/damage values
    "boss_mp_scaling", -- boss multiplayer health scaling
    "boss_announcements", -- boss kill / afflicter announcements
    "events", -- optional invasion / full-moon events
    "rewards", -- optional bonus rewards
    "glow", -- optional fixed-colour glow
    "diagnostics", -- state / conflict reporting (never disabled)
}

M.DIAGNOSTICS = "diagnostics"

local ALL_GAMEPLAY = {
    "growth",
    "players",
    "bosses",
    "boss_stats",
    "boss_mp_scaling",
    "boss_announcements",
    "events",
    "rewards",
    "glow",
}

M.POLICIES = {
    stronger_original = {
        id = "1557167881",
        disable = ALL_GAMEPLAY,
        retain = { "diagnostics" },
    },
    stronger_fixed = {
        id = "3740248232",
        disable = ALL_GAMEPLAY,
        retain = { "diagnostics" },
    },
    wrath_of_giants = {
        id = "945303682",
        disable = {
            "bosses",
            "boss_stats",
            "boss_mp_scaling",
            "boss_announcements",
            "rewards",
            "events",
        },
        retain = { "growth", "players", "glow", "diagnostics" },
    },
}

M.KNOWN_BY_ID = {
    ["1557167881"] = "stronger_original",
    ["3740248232"] = "stronger_fixed",
    ["945303682"] = "wrath_of_giants",
}

--- Trim leading/trailing ASCII whitespace.
local function trim(s)
    return (string.gsub(s, "^%s*(.-)%s*$", "%1"))
end

--- Normalise an incoming id: lowercase and strip a workshop folder prefix so
--- "workshop-1557167881", "Workshop_1557167881" and "1557167881" all agree.
function M.normalize_id(id)
    if type(id) ~= "string" then
        return nil
    end
    local s = string.lower(trim(id))
    if s == "" then
        return nil
    end
    s = string.gsub(s, "^workshop[-_ ]+", "")
    s = trim(s)
    if s == "" then
        return nil
    end
    return s
end

--- Build the set of ENABLED, normalised ids from either a map or a list.
-- map  : { ["1557167881"] = true, ["945303682"] = false }  (false = not enabled)
-- list : { "1557167881", "workshop-945303682" }
function M.enabled_set(enabled_ids)
    local set = {}
    if type(enabled_ids) ~= "table" then
        return set
    end
    local function add(id)
        local n = M.normalize_id(id)
        if n ~= nil then
            set[n] = true
        end
    end
    for k, v in pairs(enabled_ids) do
        if type(k) == "number" then
            -- list form: the value is the id
            if type(v) == "string" then
                add(v)
            end
        else
            -- map form: the key is the id, the value is the enable flag
            local enabled
            if v == true then
                enabled = true
            elseif v == false or v == nil then
                enabled = false
            elseif type(v) == "string" then
                enabled = (string.lower(v) ~= "false" and v ~= "")
            elseif type(v) == "number" then
                enabled = (v ~= 0)
            else
                enabled = false
            end
            if enabled then
                add(k)
            end
        end
    end
    return set
end

--- Resolve the enabled id set into a disable plan.
-- Returns { disabled = {}, notes = {}, matched = {} } — all arrays SORTED so the
-- output is a stable, reproducible signature for saves / reports.
--   disabled : module ids this Mod must not run
--   notes    : one deterministic string per decision
--   matched  : { key =, id =, policy = } per matched known mod
function M.resolve(enabled_ids)
    local enabled = M.enabled_set(enabled_ids)
    local matched = {}
    local disabled = {}
    local disabled_seen = {}
    local notes = {}

    -- Deterministic iteration over the known ids.
    local ids = {}
    for id in pairs(enabled) do
        ids[#ids + 1] = id
    end
    table.sort(ids)

    local unknown = {}
    for _, id in ipairs(ids) do
        local key = M.KNOWN_BY_ID[id]
        if key == nil then
            unknown[#unknown + 1] = id
        else
            local policy = M.POLICIES[key]
            matched[#matched + 1] = { key = key, id = id, policy = "known" }
            for _, mod in ipairs(policy.disable) do
                if not disabled_seen[mod] then
                    disabled_seen[mod] = true
                    disabled[#disabled + 1] = mod
                end
            end
        end
    end

    table.sort(matched, function(a, b)
        return a.id < b.id
    end)
    table.sort(disabled)

    if #matched == 1 then
        notes[#notes + 1] = "known:" .. matched[1].id .. ":policy=" .. matched[1].key
    elseif #matched > 1 then
        local keys = {}
        for i = 1, #matched do
            keys[i] = matched[i].key
        end
        notes[#notes + 1] = "union:" .. table.concat(keys, "+")
    end

    for _, id in ipairs(unknown) do
        -- Unknown mods are reported but NEVER used to disable anything and never
        -- treated as certified-compatible.
        notes[#notes + 1] = "unknown:" .. id .. ":no-claim"
    end

    table.sort(notes)

    return { disabled = disabled, notes = notes, matched = matched }
end

--- Modules NOT disabled by a resolution (sorted). Always includes diagnostics.
function M.retained(res)
    local off = {}
    for _, m in ipairs((res and res.disabled) or {}) do
        off[m] = true
    end
    local out = {}
    for _, m in ipairs(M.MODULES) do
        if not off[m] then
            out[#out + 1] = m
        end
    end
    table.sort(out)
    return out
end

--- Whether a single module is disabled by a resolution.
function M.is_disabled(res, module_id)
    for _, m in ipairs((res and res.disabled) or {}) do
        if m == module_id then
            return true
        end
    end
    return false
end

--- Whether an id is one of the known conflicters.
function M.is_known(id)
    local n = M.normalize_id(id)
    return n ~= nil and M.KNOWN_BY_ID[n] ~= nil
end

--- Stable fingerprint of a resolution, for save/report signatures.
function M.fingerprint(res)
    local parts = {}
    for _, m in ipairs((res and res.disabled) or {}) do
        parts[#parts + 1] = "d:" .. m
    end
    for _, e in ipairs((res and res.matched) or {}) do
        parts[#parts + 1] = "m:" .. e.id
    end
    for _, n in ipairs((res and res.notes) or {}) do
        parts[#parts + 1] = "n:" .. n
    end
    return table.concat(parts, "|")
end

return M
