-- Ascension engine module: GENERIC PLAYER OPTIONS (pure policy).
-- Lua 5.1 compatible. No engine global read or written.
--
-- This module is the single authority for "does the Mod apply X to this player
-- right now", split out so the player component stays a thin DST adapter and the

--   * age-based attack growth  (+0.20 at age 140 days, world/preset independent)
--   * optional extra health    (+10% base HP, fractional preservation)
--   * optional fixed glow      (warm, radius <= 2.5, intensity 0.6)
--
-- Every gate is deliberate:
--   * `enabled` is the master switch;
--   * attack growth additionally needs `player_growth`;
--   * extra health is INDEPENDENT of attack growth (it only needs `extra_health`);
--   * glow needs `glow`;
--   * the compat resolution may disable the "players" (attack + extra health) or
--     "glow" module for a known conflict;
--   * mod characters are excluded by default via config.role_gets_growth; every
--     OFFICIAL role (including wolfgang / wx78) is eligible unless explicitly
--     excluded.
--
-- The numeric curve lives in ascension.scaling (player_attack); this module only
-- resolves policy. `extra_health` does NOT multiply attack and attack does NOT
-- depend on `extra_health`.

local scaling = require("ascension.scaling")
local config = require("ascension.config")

local M = {}

-- +20% at 140 days lives in ascension.scaling; echoed here for documentation.
M.ATTACK_AGE_CAP = 140
M.EXTRA_HEALTH_FACTOR = 1.10

-- Fixed warm light. `radius` is the value used by the prefab and is asserted to
-- be <= MAX_GLOW_RADIUS; `intensity` is fixed at 0.6.
M.MAX_GLOW_RADIUS = 2.5
M.GLOW = {
    radius = 2.0,
    falloff = 0.9,
    intensity = 0.6,
    r = 1.0,
    g = 0.80,
    b = 0.55,
}

--- Whether a compat resolution / set / predicate says `name` is disabled.
-- Accepts: nil, function(name)->bool, {name=true}, {disabled={...}}.
-- Anything else is "not disabled" (absence of a KNOWN conflict, not a claim).
function M.module_disabled(compat, name)
    if compat == nil then
        return false
    end
    if type(compat) == "function" then
        return compat(name) == true
    end
    if type(compat) ~= "table" then
        return false
    end
    if compat.disabled ~= nil then
        for _, m in ipairs(compat.disabled) do
            if m == name then
                return true
            end
        end
        return false
    end
    return compat[name] == true
end

--- Whether `role` receives Mod growth under this config (default exclusions).
function M.role_eligible(cfg, role)
    if role == nil then
        return false
    end
    return config.role_gets_growth(cfg, role)
end

-- Installed Build 756039 constants.lua. A missing registry must not grant
-- growth to an arbitrary third-party player prefab.
local official_fallback = {
    "wilson",
    "willow",
    "wolfgang",
    "wendy",
    "wx78",
    "wickerbottom",
    "woodie",
    "wes",
    "waxwell",
    "wathgrithr",
    "webber",
    "winona",
    "warly",
    "wortox",
    "wormwood",
    "wurt",
    "walter",
    "wanda",
    "wonkey",
}
local function listed(list, name)
    if type(list) ~= "table" then
        return false
    end
    if list[name] == true then
        return true
    end
    for _, value in ipairs(list) do
        if value == name then
            return true
        end
    end
    return false
end

function M.classify_role(cfg, prefab, official, custom, tagged_custom)
    if type(prefab) ~= "string" or prefab == "" then
        return nil
    end
    if listed(cfg and cfg.growth_roles_include, prefab) then
        return prefab
    end
    if tagged_custom or listed(custom, prefab) then
        return "modcharacter"
    end
    if listed(type(official) == "table" and official or official_fallback, prefab) then
        return prefab
    end
    return "modcharacter"
end

--- Age-based attack growth is active for this player.
function M.attack_enabled(cfg, compat, role)
    if cfg == nil or cfg.enabled == false then
        return false
    end
    if cfg.player_growth == false then
        return false
    end
    if M.module_disabled(compat, "players") then
        return false
    end
    return M.role_eligible(cfg, role)
end

--- Attack multiplier from character age in DAYS (independent of world/amplitude).
function M.attack_multiplier(age_days)
    return scaling.player_attack(age_days)
end

--- Optional extra health is active for this player (independent of attack).
function M.extra_health_enabled(cfg, compat, role)
    if cfg == nil or cfg.enabled == false then
        return false
    end
    if cfg.extra_health ~= true then
        return false
    end
    if M.module_disabled(compat, "players") then
        return false
    end
    return M.role_eligible(cfg, role)
end

--- Health multiplier for the optional extra health (+10% base HP) or 1.
function M.extra_health_multiplier(cfg)
    if cfg ~= nil and cfg.extra_health == true then
        return M.EXTRA_HEALTH_FACTOR
    end
    return 1
end

--- Optional fixed glow is active for this player.
function M.glow_enabled(cfg, compat, role)
    if cfg == nil or cfg.enabled == false then
        return false
    end
    if cfg.glow ~= true then
        return false
    end
    if M.module_disabled(compat, "glow") then
        return false
    end
    return M.role_eligible(cfg, role)
end

return M
