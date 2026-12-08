-- Main-selected native visual vocabulary. Only ANIM presentation is reused.
-- No source prefab, AI, weather, teleport, freezing, light or damage component.
local M = {}
M.assets = {
    "deer_ice_circle",
    "deer_ice_charge",
    "deer_ice_burst",
    "deer_ice_flakes",
    "deer_ice_fx",
    "deerclops_icespike",
    "frozen_shatter",
    "fx_ice_crackleandpop",
    "gridicecrack",
    "groundcrystal_growth",
    "crystalblast_fx",
    "lunar_rift_crystals",
    "moon_fissure_fx",
    "moonstorm_groundlight",
    "moonstorm_lightningstrike",
    "moonglass_charged_tile",
    "brightmare_gestalt_trail",
    "lunar_flame",
    "lunar_transformation",
    "lunarhaildrop",
    "mining_crystal_fx",
    "mining_ice_fx",
    "mining_fx",
    "moon_altar_link_fx",
    "mooneyes",
    "moonglass_charged",
    "wagboss_lunar_blast",
    "brightmare_gestalt_evolved",
    "moonbase_fx",
    "coldfire_fire",
    "moon_geyser",
    "merm_lunar_spike_fx",
    "halloween_embers_cold",
    "star_cold",
}
-- build, bank, animation, scale, alpha, ground, lifetime, native bloom
M.ground = {
    { "gridicecrack", "gridplacer", "left", 1.3, 0.65, true, 0, false },
    { "gridicecrack", "gridplacer", "right", 1.3, 0.65, true, 0, false },
    { "groundcrystal_growth", "groundcrystal_growth", "grow_idle_horizontal", 0.55, 0.8, true, 0, false },
    { "groundcrystal_growth", "groundcrystal_growth", "grow_idle_diagonal", 0.6, 0.75, true, 0, false },
    { "moon_fissure_fx", "moon_fissure_fx", "crack_idle", 0.7, 0.65, true, 0, true },
    { "moonglass_charged_tile", "moonglass_charged", "centre_idle2", 0.65, 0.75, true, 0, true },
    { "deer_ice_circle", "deer_ice_circle", "loop", 0.85, 0.45, true, 0, false },
}
M.erupt = {
    { "deerclops_icespike", "deerclops_icespike", "spike_big1", 1.5, 1, false, 1.2, false },
    { "deerclops_icespike", "deerclops_icespike", "spike_big2", 1.7, 1, false, 1.2, false },
    { "deerclops_icespike", "deerclops_icespike", "spike_big3", 1.8, 1, false, 1.2, false },
    { "deerclops_icespike", "deerclops_icespike", "spike_big4", 1.6, 1, false, 1.2, false },
    { "groundcrystal_growth", "groundcrystal_growth", "grow_horizontal", 0.9, 1, true, 1.1, true },
    { "groundcrystal_growth", "groundcrystal_growth", "grow_diagonal", 1.1, 1, true, 1.1, true },
    { "crystalblast_fx", "crystalblast", "blast", 0.6, 0.9, false, 1.0, true },
    { "moonglass_charged_tile", "moonglass_charged", "explosion", 0.5, 0.8, false, 0.9, true },
    { "moonstorm_groundlight", "moonstorm_groundlight", "strike", 0.8, 0.85, true, 1.2, true },
    { "moonstorm_lightningstrike", "Moonstorm_LightningStrike", "strike", 0.42, 0.75, false, 0.45, true },
    { "wagboss_lunar_blast", "wagboss_lunar_blast", "supernova_hit_large", 0.9, 0.85, false, 0.9, true },
    { "wagboss_lunar_blast", "wagboss_lunar_blast", "fissure_hit_large", 0.9, 0.85, false, 0.9, true },
    { "moon_geyser", "moon_altar_geyser", "explode", 0.48, 0.8, false, 1.35, true },
    {
        "brightmare_gestalt_evolved",
        "brightmare_gestalt_evolved",
        "asc_md_m7fx_gestalt_explode",
        0.8,
        0.65,
        false,
        0.9,
        true,
    },
    { "merm_lunar_spike_fx", "merm_lunar_spike_fx", "idle", 0.55, 0.85, false, 0.7, true },
    { "deer_ice_charge", "deer_ice_charge", "asc_md_m7fx_charge_blast", 1.2, 0.9, true, 0.8, true },
}
M.shards = {
    { "frozen_shatter", "frozen_shatter", "large", 0.6, 0.95, false, 0.75, false },
    { "fx_ice_crackleandpop", "fx_ice_crackleandpop", "pop", 1.25, 0.9, false, 0.85, true },
    { "mining_crystal_fx", "mining_crystal_fx", "anim", 1.8, 1, false, 0.9, false },
    { "mining_ice_fx", "mining_fx", "anim", 1.5, 1, false, 0.8, false },
    { "deer_ice_burst", "deer_ice_burst", "asc_md_m7fx_ice_burst", 0.85, 0.65, false, 1.0, true },
    { "lunar_transformation", "lunar_transformation", "transform", 0.85, 0.65, false, 1.65, true },
    { "moon_altar_link_fx", "moon_altar_link_fx", "fx2", 1.3, 0.8, true, 1.1, true },
    { "halloween_embers_cold", "halloween_embers_cold", "asc_md_m7fx_cold_sparks", 0.8, 0.75, false, 1.5, true },
}
M.ambient = {
    { "deer_ice_flakes", "deer_ice_flakes", "loop", 1, 0.45, false, 0, true },
    { "deer_ice_fx", "deer_ice_fx", "asc_md_m7fx_ice_swirl", 0.6, 0.35, false, 0, false },
    { "lunarhaildrop", "lunarhaildrop", "anim", 1.5, 0.8, false, 0.7, true },
    { "brightmare_gestalt_trail", "brightmare_gestalt_trail", "trail3", 3.5, 0.8, false, 1.3, true },
    { "mooneyes", "mooneyes", "greengem_sparkle", 1.6, 0.7, false, 0, true },
    { "moonglass_charged", "moonglass_charged", "f2", 1.4, 0.65, false, 0, true },
}
M.source = { "moonbase_fx", "lunar_fx", "lunar_front_loop", 0.12, 0.8, false, 0, true }
M.eye = { "lunar_flame", "lunar_flame", "flameanim", 0.55, 0.75, false, 0, true }
M.charge = { "deer_ice_charge", "deer_ice_charge", "loop", 1.7, 0.75, true, 0, true }
M.coldflame = { "coldfire_fire", "coldfire_fire", "level3_redux", 0.8, 0.55, false, 0, true }
M.star = { "star_cold", "star_cold", "idle_loop", 0.2, 0.55, false, 0, true }
return M
