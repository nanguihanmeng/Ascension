-- Ascension (升格) pure-Lua module: versioned constants and single data source.
-- Lua 5.1 compatible. No engine dependency. No globals written.
--
-- This file is the ONE source of truth for the seven-stage world curve, the
-- unlock schedule and the classification threshold. Everything else derives
-- from here. Do not duplicate these numbers elsewhere.

local M = {}

M.NAMESPACE = "ascension"
M.SAVE_VERSION = 1

-- Float tolerance used at exact anchor / boundary values.
M.EPS = 1e-9

-- Seven-stage world curve anchors: { world day, growth progress g }.
-- g(D<=20)=0, g(D>=1000)=1, piecewise linear between anchors.
M.ANCHORS = {
    { 20, 0.00 },
    { 70, 0.15 },
    { 150, 0.30 },
    { 270, 0.45 },
    { 450, 0.60 },
    { 700, 0.80 },
    { 1000, 1.00 },
}

-- World stages. Ranges are inclusive of first and last day.
-- last = 1000 documents the documented upper day; days > 1000 stay in W7.
M.STAGES = {
    { index = 1, id = "W1", first = 1, last = 20, span = 20, growth = 0.00 },
    { index = 2, id = "W2", first = 21, last = 70, span = 50, growth = 0.15 },
    { index = 3, id = "W3", first = 71, last = 150, span = 80, growth = 0.30 },
    { index = 4, id = "W4", first = 151, last = 270, span = 120, growth = 0.45 },
    { index = 5, id = "W5", first = 271, last = 450, span = 180, growth = 0.60 },
    { index = 6, id = "W6", first = 451, last = 700, span = 250, growth = 0.80 },
    { index = 7, id = "W7", first = 701, last = 1000, span = 300, growth = 1.00 },
}
M.STAGE_COUNT = 7
M.WORLD_MAX_DAY = 1000

-- v1.1 real kits use full day-one availability; these are not runtime gates.
-- Old-world adoption window (in world days).
M.ADOPTION_DAYS = 5

-- Classification reference (native Build 756039 tuning, un-scaled by the Mod).
M.REF_HEALTH = {
    DEERCLOPS = 4000, -- TUNING.DEERCLOPS_HEALTH
    MOOSE = 6000, -- TUNING.MOOSE_HEALTH
}
-- Broad large threshold: native maximum combat health > min(deerclops, moose).
M.LARGE_THRESHOLD = math.min(M.REF_HEALTH.DEERCLOPS, M.REF_HEALTH.MOOSE)

-- Standard multiplayer health coefficient cap.
M.MP_LARGE_CAP = 1.75 * 2.05 -- 3.5875 documented standard ceiling (single synthesis)

-- B01 v5 multiplayer health curve. ONLY the four B01 bodies use this; every
-- other boss keeps the legacy 1 + 0.35 * (min(n,4) - 1) curve. Values are the
-- engineering candidate from the 2026-10-20 reconciliation contract (marginal
-- increments .35/.25/.20/.17/.15), NOT balance-frozen before live validation.
M.B01_BOSS_IDS = { deerclops = true, bearger = true, dragonfly = true, minotaur = true }
M.B01_MP_HEALTH = { 1.00, 1.35, 1.60, 1.80, 1.97, 2.12 } -- n = 1..6, >=6 capped
M.B01_MP_CAP_PLAYERS = 6

-- Growth coefficients (first-pass balance values from the product definition).
M.COEF = {
    enemy_hp = 0.50,
    enemy_damage = 0.50,
    boss_hp = 0.75,
    boss_damage = 0.50,
    player_attack = 0.20,
    player_age_cap = 140,
    mp_per_extra = 0.35,
    mp_cap_players = 4,
}

-- Terrain ids.
M.TERRAIN = { LAND = "land", OCEAN = "ocean", FLYING = "flying" }

return M
