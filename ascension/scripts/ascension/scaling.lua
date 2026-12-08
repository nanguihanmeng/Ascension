-- Ascension pure-Lua module: numeric scaling contract.
-- Lua 5.1 compatible. No engine dependency. Pure functions only.
--
-- Single calculation entry. Inputs: confirmed world day / growth, object class,
-- effective config, confirmed participant count, character age. Output: this
-- Mod's multiplicative contribution only. Never reads an already-amplified
-- value back in, never writes to the engine, never touches global TUNING.
--
-- AMPLITUDE (preset growth knob). Every world-curve function takes an OPTIONAL
-- trailing `amplitude` argument that multiplies the GROWTH TERM only:
--     boss_health(g, amplitude) = 1 + 0.75 * g * amplitude      (NOT (1+0.75g)*a)
-- so amplitude 2.00 raises only the amount added by growth, exactly as the
-- presets document ("1 + 2.00 x 增长项"). Calling without `amplitude` keeps the
-- documented STANDARD values, so all existing call sites are unchanged.
-- Character-age growth is independent of world growth and takes no amplitude.
--
-- MULTIPLAYER. The participant coefficient (`multiplayer_health`) is an
-- INDEPENDENT boss-health factor: it multiplies boss health whenever the master
-- switch is on and multiplayer scaling is enabled, even when world / ordinary /
-- boss growth and boss skills are all off. It never scales damage.
-- The four B01 bodies (deerclops / bearger / dragonfly / minotaur) use the v5
-- six-player curve instead; every other boss keeps the legacy four-player cap.
-- `effects` selects it from its optional `boss_id` argument (or `cfg.b01_id`),
-- so the runtime adapter must pass the id to receive the B01 curve.

local C = require("ascension.constants")
local progression = require("ascension.progression")

local M = {}
local clamp = progression.clamp

--- Clamp a growth value into [0, 1] and make it finite.
-- non-number / NaN -> 0 ; +inf -> 1 ; -inf -> 0.
function M.safe_growth(g)
    if type(g) ~= "number" or g ~= g then
        return 0
    end
    if g >= 1 then
        return 1
    end
    if g <= 0 then
        return 0
    end
    return g
end

--- Guard a preset amplitude: finite non-negative number, default 1.
-- non-number / NaN / +inf -> 1 ; <= 0 -> 0 (contribution collapses to 1).
function M.safe_amplitude(a)
    if type(a) ~= "number" or a ~= a then
        return 1
    end
    if a == math.huge then
        return 1
    end
    if a <= 0 then
        return 0
    end
    return a
end

--- Normal enemy (non-boss) health multiplier: 1 + 0.50 * g * amplitude.
function M.enemy_health(g, amplitude)
    return 1 + C.COEF.enemy_hp * M.safe_growth(g) * M.safe_amplitude(amplitude)
end

--- Normal enemy damage multiplier: 1 + 0.50 * g * amplitude.
function M.enemy_damage(g, amplitude)
    return 1 + C.COEF.enemy_damage * M.safe_growth(g) * M.safe_amplitude(amplitude)
end

--- Boss health multiplier: 1 + 0.75 * g * amplitude.
function M.boss_health(g, amplitude)
    return 1 + C.COEF.boss_hp * M.safe_growth(g) * M.safe_amplitude(amplitude)
end

--- Boss damage multiplier: 1 + 0.50 * g * amplitude.
function M.boss_damage(g, amplitude)
    return 1 + C.COEF.boss_damage * M.safe_growth(g) * M.safe_amplitude(amplitude)
end

--- Participant health coefficient: 1 + 0.35 * (min(n,4) - 1), n >= 1.
-- Only health is scaled by participants; never damage, speed or control.
-- This is the LEGACY curve retained for every non-B01 boss.
function M.multiplayer_health(n)
    local players = math.max(1, math.floor(n or 1))
    local capped = math.min(players, C.COEF.mp_cap_players)
    return 1 + C.COEF.mp_per_extra * (capped - 1)
end

--- Whether an id is one of the four B01 bodies.
function M.is_b01_boss(boss_id)
    return boss_id ~= nil and C.B01_BOSS_IDS[boss_id] == true
end

--- B01 v5 participant curve: {1.00, 1.35, 1.60, 1.80, 1.97, 2.12} for n=1..6.
-- Integer counts produce the exact anchors. A fractional count (a bounded,
-- continuous engineering aid) is linearly interpolated between neighbours;
-- n < 1 clamps to 1 and n >= 6 clamps to the 2.12 cap.
function M.multiplayer_health_b01(n)
    local players = n
    if type(players) ~= "number" or players ~= players then
        players = 1
    end
    local curve = C.B01_MP_HEALTH
    local cap = C.B01_MP_CAP_PLAYERS
    if players < 1 then
        players = 1
    elseif players > cap then
        players = cap
    end
    local lower = math.floor(players)
    if lower >= cap then
        return curve[cap]
    end
    if lower < 1 then
        lower = 1
    end
    local frac = players - lower
    return curve[lower] + (curve[lower + 1] - curve[lower]) * frac
end

--- Participant coefficient for a specific boss: B01 uses the v5 curve, every
-- other boss (and a nil id) keeps the legacy four-player-capped curve.
function M.multiplayer_health_for(n, boss_id)
    if M.is_b01_boss(boss_id) then
        return M.multiplayer_health_b01(n)
    end
    return M.multiplayer_health(n)
end

--- Synthesised boss health multiplier: growth contribution x participant
--- coefficient. Applied ONCE (never re-enters enemy scaling).
function M.boss_health_total(g, n, amplitude)
    return M.boss_health(g, amplitude) * M.multiplayer_health(n)
end

--- Ceiling of the synthesised boss health multiplier at g=1 and the player cap.
-- amplitude defaults to 1 -> the documented 3.5875 standard ceiling.
function M.boss_health_ceiling(amplitude)
    return M.boss_health(1, amplitude) * M.multiplayer_health(C.COEF.mp_cap_players)
end

--- Player normal-attack growth: 1 + 0.20 * clamp(age / 140, 0, 1).
-- Capped at character age day 140 and independent of world day / amplitude.
function M.player_attack(age_days)
    local a = clamp((age_days or 0) / C.COEF.player_age_cap, 0, 1)
    return 1 + C.COEF.player_attack * a
end

--- Resolve a class-keyed health multiplier from a growth value.
-- class is one of "enemy" | "boss" (mutually exclusive classification).
function M.for_class(class, g, amplitude)
    if class == "boss" then
        return M.boss_health(g, amplitude)
    end
    if class == "enemy" then
        return M.enemy_health(g, amplitude)
    end
    return nil
end

--- Damage multiplier for a class.
function M.damage_for_class(class, g, amplitude)
    if class == "boss" then
        return M.boss_damage(g, amplitude)
    end
    if class == "enemy" then
        return M.enemy_damage(g, amplitude)
    end
    return nil
end

--- Config-driven effects for one class. Pure; reads only the passed config, so
--- future runtime integration can call it directly.
--   * growth contribution collapses to 1 (amplitude -> 0) when the master or
--     world switch is off, or when the class-specific growth toggle is off;
--   * participant scaling applies to BOSS HEALTH ONLY. It is INDEPENDENT of
--     world / ordinary / boss growth and of boss skills: it stays active while
--     the master switch is on and `multiplayer_scaling` is not off, regardless
--     of every growth toggle. It collapses to 1 only when the master switch is
--     off or `multiplayer_scaling` is explicitly off;
--   * `class` is "enemy" or "boss";
--   * `boss_id` (optional 5th argument) selects the participant curve. The four
--     B01 ids use the v5 six-player curve; every other id keeps the legacy
--     four-player cap. For callers that cannot pass it yet, a dedicated
--     `cfg.b01_id` field is read as the fallback. An explicit argument always
--     wins over the config field.
function M.effects(cfg, g, class, n, boss_id)
    local amp = (cfg ~= nil and cfg.growth_amplitude) or 1
    local master_off = (cfg ~= nil) and (cfg.enabled == false)
    local world_off = master_off or ((cfg ~= nil) and cfg.world_growth == false)
    local class_off = false
    if cfg ~= nil then
        if class == "boss" and cfg.boss_growth == false then
            class_off = true
        end
        if class == "enemy" and cfg.ordinary_growth == false then
            class_off = true
        end
    end
    local growth_on = not (world_off or class_off)
    local a = growth_on and amp or 0

    local health, dmg
    if class == "boss" then
        health, dmg = M.boss_health(g, a), M.boss_damage(g, a)
    elseif class == "enemy" then
        health, dmg = M.enemy_health(g, a), M.enemy_damage(g, a)
    end

    -- Participant scaling is an INDEPENDENT boss-health modifier: it applies
    -- whenever the master switch is on and multiplayer scaling is not disabled,
    -- regardless of the world / ordinary / boss growth and skill toggles.
    local mp = 1
    local id = boss_id
    if id == nil and cfg ~= nil then
        id = cfg.b01_id
    end
    local b01 = (class == "boss") and M.is_b01_boss(id)
    if class == "boss" and not master_off and not (cfg ~= nil and cfg.multiplayer_scaling == false) then
        mp = M.multiplayer_health_for(n, id)
    end

    return {
        class = class,
        growth = M.safe_growth(g),
        amplitude = a,
        health = health,
        damage = dmg,
        multiplayer_health = mp,
        health_total = (health ~= nil) and (health * mp) or nil,
        b01 = b01,
    }
end

--- Convenience: everything the runtime needs for one encounter, pure.
-- world_growth should already be the *effective* growth from progression.
-- `amplitude` is optional and defaults to the standard 1.0.
function M.encounter(world_growth, participants, player_age_days, amplitude)
    return {
        amplitude = M.safe_amplitude(amplitude),
        enemy_health = M.enemy_health(world_growth, amplitude),
        enemy_damage = M.enemy_damage(world_growth, amplitude),
        boss_health = M.boss_health(world_growth, amplitude),
        boss_damage = M.boss_damage(world_growth, amplitude),
        multiplayer_health = M.multiplayer_health(participants),
        boss_health_total = M.boss_health_total(world_growth, participants, amplitude),
        player_attack = M.player_attack(player_age_days),
    }
end

return M
