-- Ascension pure-Lua module: configuration normalisation.
-- Lua 5.1 compatible. No engine dependency. Pure functions only.
--
-- Pipeline: preset defaults -> explicit overrides -> validation -> ONE
-- immutable effective config with a reproducible signature. Invalid overrides
-- are rejected with a note, never silently coerced into a different meaning.
-- 1.0 supports restart-to-apply only; nothing here mutates live state.
--

--   * the three documented presets are the ONLY growth control (`growth_amplitude`
--     is 0.5 / 1.0 / 2.00). There is deliberately NO free numeric input, so no
--     user value can raise entity counts, damage or regeneration ("safe
--     whitelist growth controls only").
--   * `enabled` is the master kill switch: false makes the whole config inert.
--   * `boss_skills` gates the NEW boss skills only; it NEVER disables boss
--     STATS (`boss_growth`) and never disables the independent world growth.
--     Per-family skill-group toggles likewise govern skills only.
--   * `multiplayer_scaling` (the participant boss-health coefficient) is an
--     INDEPENDENT contribution: it stays active whenever the master switch is
--     on, even when `world_growth`, `boss_growth`, `ordinary_growth` and
--     `boss_skills` are all off. It collapses to 1 only when the master switch
--     is off or `multiplayer_scaling` itself is off.
--   * a modinfo toggle that inherits the preset uses the sentinel string
--     `M.INHERIT` ("preset"); it normalises to "no override", never to false.

local C = require("ascension.constants")
local progression = require("ascension.progression")
local catalog = require("ascension.catalog")

local M = {}
local clamp = progression.clamp

-- modinfo dropdown sentinel: "preset" => inherit the selected preset default.
M.INHERIT = "preset"

-- Exact verified catalog families, derived from the runtime catalog so the
-- config can never drift from the `family` values the registry dispatches on.
M.FAMILIES = {}
local FAMILY_SET = {}
do
    for _, b in ipairs(catalog.BOSSES) do
        if not FAMILY_SET[b.family] then
            FAMILY_SET[b.family] = true
            table.insert(M.FAMILIES, b.family)
        end
    end
    table.sort(M.FAMILIES)
end
M.FAMILY_SET = FAMILY_SET

-- modinfo family-toggle option prefix: `skills_<family>`.
M.FAMILY_OPTION_PREFIX = "skills_"

--------------------------------------------------------------------------
-- Documented presets
--------------------------------------------------------------------------
-- `growth_amplitude` is the ONLY growth knob:
--   standard  = 1.00 (product-definition first-pass values)
--   light     = 0.50 growth AND the first skill tier only (NOT tier 4)
--   challenge = 2.00 growth and invasions ON
-- Bonus rewards are on in each preset. Glow, extra health and full moon are off.
-- Tree-family special skills stay OFF in standard/light and ON in challenge.
M.PRESETS = {
    standard = {
        enabled = true,
        world_growth = true,
        ordinary_growth = true,
        player_growth = true,
        multiplayer_scaling = true,
        boss_growth = true,
        boss_skills = true,
        invasions = false,
        fullmoon = false,
        bonus_rewards = true,
        glow = false,
        extra_health = false,
        language = "zh",
        onboarding_days = C.ADOPTION_DAYS,
        skill_tier_cap = nil, -- nil = full 7/4 schedule
        skill_groups = { tree = false }, -- tree special skills off
        growth_roles_include = {},
        growth_amplitude = 1.00,
    },
    light = {
        enabled = true,
        world_growth = true,
        ordinary_growth = true,
        player_growth = true,
        multiplayer_scaling = true,
        boss_growth = true,
        boss_skills = true,
        invasions = false,
        fullmoon = false,
        bonus_rewards = true,
        glow = false,
        extra_health = false,
        language = "zh",
        onboarding_days = C.ADOPTION_DAYS,
        skill_tier_cap = 1, -- basic skills only: tier 1
        skill_groups = { tree = false },
        growth_roles_include = {},
        growth_amplitude = 0.50,
    },
    challenge = {
        enabled = true,
        world_growth = true,
        ordinary_growth = true,
        player_growth = true,
        multiplayer_scaling = true,
        boss_growth = true,
        boss_skills = true,
        invasions = true, -- challenge enables invasions
        fullmoon = false,
        bonus_rewards = true,
        glow = false,
        extra_health = false,
        language = "zh",
        onboarding_days = C.ADOPTION_DAYS,
        skill_tier_cap = nil,
        skill_groups = { tree = true }, -- tree special skills on
        growth_roles_include = {},
        growth_amplitude = 2.00,
    },
}
M.DEFAULT_PRESET = "standard"

-- The documented amplitude per preset (derived, never user-set).
M.AMPLITUDES = { standard = 1.00, light = 0.50, challenge = 2.00 }

-- Roles that never receive Mod growth unless explicitly added by an admin.
-- Mod characters are excluded by default; exclusion is not a compatibility claim.
M.DEFAULT_EXCLUDED_ROLES = { "modcharacter" }

-- Every boolean gameplay field. modinfo exposes one option per key (plus the
-- per-family `skills_<family>` options that map into `skill_groups`).
M.BOOL_FIELDS = {
    enabled = true,
    world_growth = true,
    ordinary_growth = true,
    player_growth = true,
    multiplayer_scaling = true,
    boss_growth = true,
    boss_skills = true,
    invasions = true,
    fullmoon = true,
    bonus_rewards = true,
    glow = true,
    extra_health = true,
}

local function copy(t)
    local r = {}
    for k, v in pairs(t or {}) do
        if type(v) == "table" then
            local inner = {}
            for k2, v2 in pairs(v) do
                inner[k2] = v2
            end
            r[k] = inner
        else
            r[k] = v
        end
    end
    return r
end
M.copy = copy

local function note(notes, msg)
    table.insert(notes, msg)
end

--------------------------------------------------------------------------
-- Signature
--------------------------------------------------------------------------
-- Deterministic Lua 5.1-safe 32-bit hash (djb2: h = h * 33 + byte, mod 2^32).
-- Every intermediate stays < 2^53 (h < 2^32, so h*33 + 255 < 1.5e11), which is
-- exact in IEEE-754 doubles. It is NOT FNV-1a: the previous FNV form multiplied
-- by 16777619 inside the 32-bit modulo, exceeding 2^53 and losing determinism.
-- No bit library is assumed.
function M.hash(text)
    local h = 5381
    for i = 1, #text do
        h = (h * 33 + string.byte(text, i)) % 4294967296
    end
    return h
end

--- Reproducible signature over every gameplay-affecting field (nested
--- `skill_groups` / `growth_roles_include` included, order-independent). The
--- preset label is folded in too, so two presets never share a signature.
function M.signature(cfg)
    local items = {}
    local function emit(k, v)
        if type(v) == "table" then
            local keys = {}
            for kk in pairs(v) do
                table.insert(keys, tostring(kk))
            end
            table.sort(keys)
            for _, kk in ipairs(keys) do
                emit(k .. "." .. kk, v[kk])
            end
        elseif type(v) == "boolean" then
            table.insert(items, k .. "=" .. (v and "1" or "0"))
        else
            table.insert(items, k .. "=" .. tostring(v))
        end
    end
    local keys = {}
    for k in pairs(cfg or {}) do
        table.insert(keys, k)
    end
    table.sort(keys)
    for _, k in ipairs(keys) do
        emit(k, cfg[k])
    end
    return string.format("%08x", M.hash(table.concat(items, "\1")))
end

--------------------------------------------------------------------------
-- Normalisation
--------------------------------------------------------------------------

--- Expand a sparse skill-group map into a complete per-family map. A family
--- with no explicit entry defaults to ON (nil is NEVER read as false).
function M.expand_groups(groups)
    local out = {}
    for k, v in pairs(groups or {}) do
        out[k] = v
    end
    for _, fam in ipairs(M.FAMILIES) do
        if out[fam] == nil then
            out[fam] = true
        end
    end
    return out
end

--- Validate + normalise an override table. Returns (config, notes).
-- An override with an invalid type/range is dropped and recorded in notes.
-- The `M.INHERIT` sentinel is accepted everywhere and means "keep the preset".
function M.normalize(preset_name, overrides)
    local notes = {}
    local requested = preset_name or M.DEFAULT_PRESET
    local preset = M.PRESETS[requested]
    if preset == nil then
        note(notes, "unknown preset '" .. tostring(requested) .. "', using " .. M.DEFAULT_PRESET)
        requested = M.DEFAULT_PRESET
        preset = M.PRESETS[requested]
    end

    local cfg = copy(preset)
    cfg.preset = requested

    local group_overrides = nil

    for k, v in pairs(overrides or {}) do
        if M.BOOL_FIELDS[k] then
            if v == M.INHERIT then
                -- explicit inherit: keep the preset default (no note)
            elseif type(v) == "boolean" then
                cfg[k] = v
            else
                note(notes, "override '" .. k .. "' must be boolean or '" .. M.INHERIT .. "', ignored")
            end
        elseif k == "language" then
            if v == M.INHERIT then
                -- inherit
            elseif v == "zh" or v == "en" then
                cfg.language = v
            else
                note(notes, "language must be 'zh' or 'en', ignored")
            end
        elseif k == "onboarding_days" then
            if v == M.INHERIT then
                -- inherit
            elseif v == 0 or v == 5 then
                cfg.onboarding_days = v
            else
                note(notes, "onboarding_days must be 0 or 5, ignored")
            end
        elseif k == "skill_tier_cap" then
            -- `M.INHERIT` (the "Preset" option) keeps the chosen preset's cap,
            -- e.g. Light stays at tier 1. Only the explicit value 0 -- the
            -- modinfo "Full" option -- removes the cap (nil = the full 7/4
            -- schedule). The sentinel is NEVER conflated with 0.
            if v == M.INHERIT or v == nil then
                -- inherit / absent: keep the preset default
            elseif v == 0 then
                cfg.skill_tier_cap = nil -- 0 (the modinfo "Full" option) = no cap
            elseif type(v) == "number" and v >= 1 and v <= C.STAGE_COUNT then
                cfg.skill_tier_cap = math.floor(v)
            else
                note(notes, "skill_tier_cap must be nil or integer in [1," .. C.STAGE_COUNT .. "], ignored")
            end
        elseif k == "skill_groups" then
            if type(v) == "table" then
                group_overrides = {}
                for gk, gv in pairs(v) do
                    local key = tostring(gk)
                    if key ~= "all" and not FAMILY_SET[key] then
                        note(notes, "skill_groups." .. key .. " is not a catalog family, ignored")
                    elseif type(gv) == "boolean" then
                        group_overrides[key] = gv
                    else
                        note(notes, "skill_groups." .. key .. " must be boolean, ignored")
                    end
                end
            else
                note(notes, "skill_groups must be a table, ignored")
            end
        elseif k == "growth_roles_include" then
            if type(v) == "table" then
                local list = {}
                for _, role in ipairs(v) do
                    if type(role) == "string" and role ~= "" then
                        table.insert(list, role)
                    else
                        note(notes, "growth_roles_include entry must be a non-empty string, ignored")
                    end
                end
                cfg.growth_roles_include = list
            else
                note(notes, "growth_roles_include must be a list, ignored")
            end
        elseif k == "growth_amplitude" then
            note(notes, "growth_amplitude is derived from the preset, ignored")
        elseif k ~= "preset" then
            note(notes, "unknown option '" .. tostring(k) .. "', ignored")
        end
    end

    -- Merge overrides onto the preset's skill groups, then expand per family.
    local merged = {}
    for gk, gv in pairs(cfg.skill_groups or {}) do
        merged[gk] = gv
    end
    for gk, gv in pairs(group_overrides or {}) do
        merged[gk] = gv
    end
    cfg.skill_groups = M.expand_groups(merged)

    -- Derived, read-only fields.
    cfg.excluded_roles = copy(M.DEFAULT_EXCLUDED_ROLES)
    cfg.skill_tier_cap_effective = cfg.skill_tier_cap
    cfg.signature = M.signature({
        preset = cfg.preset,
        enabled = cfg.enabled,
        world_growth = cfg.world_growth,
        ordinary_growth = cfg.ordinary_growth,
        player_growth = cfg.player_growth,
        multiplayer_scaling = cfg.multiplayer_scaling,
        boss_growth = cfg.boss_growth,
        boss_skills = cfg.boss_skills,
        invasions = cfg.invasions,
        fullmoon = cfg.fullmoon,
        bonus_rewards = cfg.bonus_rewards,
        glow = cfg.glow,
        extra_health = cfg.extra_health,
        language = cfg.language,
        onboarding_days = cfg.onboarding_days,
        skill_tier_cap = cfg.skill_tier_cap or 0,
        growth_amplitude = cfg.growth_amplitude,
        skill_groups = cfg.skill_groups,
        growth_roles_include = cfg.growth_roles_include,
    })
    return cfg, notes
end

--------------------------------------------------------------------------
-- modinfo <-> override bridge
--------------------------------------------------------------------------

--- Map raw modinfo values (GetModConfigData by option name) to a
--- (preset_name, overrides) pair.
--   * nil entries and the `M.INHERIT` sentinel mean "no override" (never false);
--   * `skills_<family>` family toggles are folded into `skill_groups`;
--   * an unknown/missing preset returns nil so `normalize` uses the default.
function M.options_from_values(values)
    values = values or {}

    local preset = values.preset
    if type(preset) ~= "string" or preset == "" or preset == M.INHERIT then
        preset = nil
    end

    local overrides = {}

    for key in pairs(M.BOOL_FIELDS) do
        local v = values[key]
        if v ~= nil and v ~= M.INHERIT and type(v) == "boolean" then
            overrides[key] = v
        end
    end

    if type(values.language) == "string" and values.language ~= M.INHERIT then
        overrides.language = values.language
    end

    if values.onboarding_days ~= nil and values.onboarding_days ~= M.INHERIT then
        overrides.onboarding_days = values.onboarding_days
    end

    if values.skill_tier_cap ~= nil and values.skill_tier_cap ~= M.INHERIT then
        overrides.skill_tier_cap = values.skill_tier_cap
    end

    local groups = nil
    for _, family in ipairs(M.FAMILIES) do
        local v = values[M.FAMILY_OPTION_PREFIX .. family]
        if v ~= nil and v ~= M.INHERIT and type(v) == "boolean" then
            groups = groups or {}
            groups[family] = v
        end
    end
    if groups ~= nil then
        overrides.skill_groups = groups
    end

    return preset, overrides
end

--- Convenience: normalise straight from raw modinfo values.
function M.from_values(values)
    local preset, overrides = M.options_from_values(values)
    return M.normalize(preset, overrides)
end

--------------------------------------------------------------------------
-- Predicates
--------------------------------------------------------------------------

--- Whether a skill tier is available under this config (nil cap = all).
function M.tier_allowed(cfg, tier)
    local cap = cfg and cfg.skill_tier_cap
    if cap == nil then
        return true
    end
    return tier <= cap
end

--- Whether any boss skill group is active (master switch + `all` honoured).
function M.skills_active(cfg)
    if cfg == nil then
        return true
    end
    if cfg.enabled == false then
        return false
    end
    if cfg.boss_skills == false then
        return false
    end
    local g = cfg.skill_groups or {}
    if g.all == false then
        return false
    end
    return true
end

--- Whether a boss-family skill group is enabled. This governs NEW SKILLS only;
--- it never implies anything about boss stat growth.
function M.group_enabled(cfg, group)
    if cfg == nil then
        return true
    end
    if cfg.enabled == false then
        return false
    end
    if cfg.boss_skills == false then
        return false
    end
    local g = cfg.skill_groups or {}
    if g.all == false then
        return false
    end
    if group ~= nil and g[group] ~= nil then
        return g[group]
    end
    return true
end

--- The amplitude the world curve should use for a class under this config.
-- `class` is "enemy" or "boss". 0 collapses the contribution to 1 (none).
function M.growth_amplitude_for(cfg, class)
    if cfg == nil or cfg.enabled == false or cfg.world_growth == false then
        return 0
    end
    if class == "boss" and cfg.boss_growth == false then
        return 0
    end
    if class == "enemy" and cfg.ordinary_growth == false then
        return 0
    end
    return cfg.growth_amplitude or 1
end

--- Whether a character role receives Mod growth (default: all except excluded).
function M.role_gets_growth(cfg, role)
    if role == nil then
        return false
    end
    local excluded = (cfg and cfg.excluded_roles) or M.DEFAULT_EXCLUDED_ROLES
    for _, r in ipairs(excluded) do
        if r == role then
            for _, inc in ipairs((cfg and cfg.growth_roles_include) or {}) do
                if inc == role then
                    return true
                end
            end
            return false
        end
    end
    return true
end

--- Whether the Mod contributes any gameplay behaviour under this config.
-- Inert means: master off, OR no growth AND no participant scaling AND no
-- skills AND no events/rewards/glow/extra-health. A nil tier cap alone is NOT
-- inert (it means the full schedule, i.e. skills are active). Participant
-- scaling (`multiplayer_scaling`) is an INDEPENDENT contribution, so it alone
-- keeps the config non-inert even with every growth and skill toggle off.
function M.is_inert(cfg)
    if cfg == nil then
        return true
    end
    if cfg.enabled == false then
        return true
    end
    if cfg.world_growth and (cfg.ordinary_growth or cfg.boss_growth) then
        return false
    end
    if cfg.player_growth then
        return false
    end
    if cfg.multiplayer_scaling then
        return false
    end
    if M.skills_active(cfg) then
        return false
    end
    if cfg.invasions or cfg.fullmoon or cfg.bonus_rewards or cfg.glow or cfg.extra_health then
        return false
    end
    return true
end

--- Normalised scope description for the client-facing config screen.
function M.describe(cfg)
    return {
        signature = cfg and cfg.signature,
        preset = cfg and cfg.preset,
        enabled = cfg and cfg.enabled,
        world_growth = cfg and cfg.world_growth,
        ordinary_growth = cfg and cfg.ordinary_growth,
        player_growth = cfg and cfg.player_growth,
        multiplayer_scaling = cfg and cfg.multiplayer_scaling,
        boss_growth = cfg and cfg.boss_growth,
        boss_skills = cfg and cfg.boss_skills,
        invasions = cfg and cfg.invasions,
        fullmoon = cfg and cfg.fullmoon,
        bonus_rewards = cfg and cfg.bonus_rewards,
        glow = cfg and cfg.glow,
        extra_health = cfg and cfg.extra_health,
        language = cfg and cfg.language,
        onboarding_days = cfg and cfg.onboarding_days,
        skill_tier_cap = cfg and cfg.skill_tier_cap,
        growth_amplitude = cfg and cfg.growth_amplitude,
        skill_groups = cfg and cfg.skill_groups,
        excluded_roles = cfg and cfg.excluded_roles,
        growth_roles_include = cfg and cfg.growth_roles_include,
    }
end

-- Public configuration options.
local CONFIG_KEYS = {
    "preset",
    "enabled",
    "world_growth",
    "ordinary_growth",
    "player_growth",
    "multiplayer_scaling",
    "boss_growth",
    "boss_skills",
    "invasions",
    "fullmoon",
    "bonus_rewards",
    "glow",
    "extra_health",
    "language",
    "onboarding_days",
}

--- Read ALL modinfo options (no limited subset). Returns a values table whose
--- keys match `Config.options_from_values` (nil = absent/inherit).
function M.read_values(get_option)
    if type(get_option) ~= "function" then
        return {}
    end
    local values = {}
    local function get(name)
        local ok, v = pcall(get_option, name)
        if ok then
            return v
        end
        return nil
    end
    for _, key in ipairs(CONFIG_KEYS) do
        values[key] = get(key)
    end
    return values
end

-- Which effective-config fields a disabled compat MODULE switches off.
local MODULE_FIELDS = {
    growth = { "world_growth", "ordinary_growth" },
    players = { "player_growth", "extra_health" },
    bosses = { "boss_skills" },
    boss_stats = { "boss_growth" },
    boss_mp_scaling = { "multiplayer_scaling" },
    boss_announcements = {},
    events = { "invasions", "fullmoon" },
    rewards = { "bonus_rewards" },
    glow = { "glow" },
}

--- Recompute the reproducible signature from the gameplay-affecting fields.
function M.effective_signature(cfg)
    return M.signature({
        preset = cfg.preset,
        enabled = cfg.enabled,
        world_growth = cfg.world_growth,
        ordinary_growth = cfg.ordinary_growth,
        player_growth = cfg.player_growth,
        multiplayer_scaling = cfg.multiplayer_scaling,
        boss_growth = cfg.boss_growth,
        boss_skills = cfg.boss_skills,
        invasions = cfg.invasions,
        fullmoon = cfg.fullmoon,
        bonus_rewards = cfg.bonus_rewards,
        glow = cfg.glow,
        extra_health = cfg.extra_health,
        language = cfg.language,
        onboarding_days = cfg.onboarding_days,
        skill_tier_cap = cfg.skill_tier_cap or 0,
        growth_amplitude = cfg.growth_amplitude,
        skill_groups = cfg.skill_groups,
        growth_roles_include = cfg.growth_roles_include,
        boss_announcements = cfg.boss_announcements,
        compat_disabled = cfg.compat_disabled,
    })
end

--- Derive the EFFECTIVE config: switch off the actual module flags a compat
--- resolution disabled, record them in a shape every module understands, and
--- (only when the whole gameplay surface is disabled) force the master switch
--- off so `is_inert` is unambiguous and nothing mounts.
function M.apply_compatibility(cfg, res)
    local derived = M.copy(cfg)
    local disabled = {}
    for _, m in ipairs((res and res.disabled) or {}) do
        disabled[m] = true
        local fields = MODULE_FIELDS[m]
        if fields ~= nil then
            for _, f in ipairs(fields) do
                derived[f] = false
            end
        end
    end
    -- No dedicated cfg field exists for boss announcements: record it explicitly.
    derived.boss_announcements = (disabled.boss_announcements ~= true)
    -- Machine-readable list in the shape the modules accept (`{disabled={...}}`).
    derived.compat_disabled = (res and res.disabled) or {}

    local all_off = true
    for m in pairs(MODULE_FIELDS) do
        if not disabled[m] then
            all_off = false
            break
        end
    end
    if all_off then
        derived.enabled = false
    end

    derived.signature = M.effective_signature(derived)
    return derived
end

return M
