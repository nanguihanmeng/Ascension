local peek = require("ascension.bosses.stalker_atrium.m7_peek")
local assets = {
    Asset("ANIM", "anim/stalker_atrium/asc_stalker_m7_slice.zip"),
    Asset("ANIM", "anim/alterguardian_laser_hit_sparks_fx.zip"),
    Asset("ANIM", "anim/fossil_spike2.zip"),
    Asset("ANIM", "anim/cavein_dust_fx.zip"),
    Asset("ANIM", "anim/shadow_bishop_fx.zip"),
    Asset("ANIM", "anim/nightmare_crack_ruins_fx.zip"),
    Asset("ANIM", "anim/shadow_thrall_projectile_fx.zip"),
    Asset("ANIM", "anim/archive_runes.zip"),
    Asset("ANIM", "anim/shadow_pillar_fx.zip"),
    Asset("ANIM", "anim/pillar_archive_broken.zip"),
    Asset("ANIM", "anim/shadowrift_portal.zip"),
    Asset("ANIM", "anim/shadow_fire_fx.zip"),
    Asset("ANIM", "anim/shadow_oceanhorror.zip"),
    Asset("ANIM", "anim/shadowhand_fx.zip"),
    Asset("ANIM", "anim/brightmare_gestalt_head.zip"),
    Asset("ANIM", "anim/deer_fire_circle.zip"),
    Asset("ANIM", "anim/moonstorm_groundlight.zip"),
    Asset("ANIM", "anim/moon_altar_break.zip"),
    Asset("ANIM", "anim/eyeofterror_portal.zip"),
    Asset("ANIM", "anim/statue_ruins_fx.zip"),
    Asset("ANIM", "anim/pillar_atrium.zip"),
    Asset("ANIM", "anim/pillar_ruins.zip"),
    Asset("ANIM", "anim/archive_switch_ground.zip"),
    Asset("ANIM", "anim/atrium_fence.zip"),
    Asset("ANIM", "anim/atrium_rubble.zip"),
    Asset("ANIM", "anim/cavein_debris_fx.zip"),
    Asset("ANIM", "anim/shadow_knight.zip"),
    Asset("ANIM", "anim/shadow_bishop.zip"),
    Asset("ANIM", "anim/nightmare_crack_ruins.zip"),
    Asset("ANIM", "anim/horrorfuel.zip"),
    Asset("ANIM", "anim/ink_over.zip"),
    Asset("ANIM", "anim/shadow_thrall_parasite_transition_fx.zip"),
    Asset("ANIM", "anim/charliearena_spike.zip"),
}

local function effect(name, bank, build, animation, scale, light, loop, ground, override)
    local function fn()
        local inst = CreateEntity()
        inst.entity:AddTransform()
        inst.entity:AddAnimState()
        inst.entity:AddNetwork()
        inst.AnimState:SetBank(bank)
        inst.AnimState:SetBuild(build)
        if override then
            inst.AnimState:AddOverrideBuild(override)
        end
        inst.AnimState:PlayAnimation(animation, loop)
        inst.AnimState:SetScale(scale, scale)
        inst.AnimState:SetLightOverride(light)
        if ground then
            inst.AnimState:SetLayer(LAYER_BACKGROUND)
            inst.AnimState:SetSortOrder(3)
        end
        inst:AddTag("FX")
        inst:AddTag("NOCLICK")
        inst:AddTag("asc_stalker_m7_slice_fx")
        inst.entity:SetPristine()
        if TheWorld.ismastersim then
            inst.persists = false
        end
        return inst
    end
    return Prefab("asc_stalker_m7_" .. name, fn, assets)
end

local function beacon()
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddNetwork()
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst:AddTag("asc_stalker_m7_slice_fx")
    peek.InitNetwork(inst)
    inst.entity:SetPristine()
    peek.StartClient(inst)
    if TheWorld.ismastersim then
        inst.persists = false
    end
    return inst
end

local function foot_shade()
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddAnimState()
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst.persists = false
    inst.AnimState:SetBank("oceanhorror")
    inst.AnimState:SetBuild("shadow_oceanhorror")
    inst.AnimState:AddOverrideBuild("shadowhand_fx")
    inst.AnimState:AddOverrideBuild("shadow_pillar_fx")
    inst.AnimState:PlayAnimation("asc_stalker_m7_foot_shade", true)
    inst.AnimState:SetScale(1.14, 1.14)
    inst.AnimState:SetLayer(LAYER_BACKGROUND)
    inst.AnimState:SetSortOrder(3)
    return inst
end

return effect("contact", "fossil_spike2", "fossil_spike2", "empty", 1, 0, false),
    effect("warp", "fossil_spike2", "fossil_spike2", "asc_stalker_m7_warp", 0.93, 0.74, false),
    effect("obelisk", "pillar_atrium", "pillar_atrium", "asc_stalker_m7_obelisk_rise", 1, 0.55, false),
    effect(
        "archive_stamp",
        "archive_switch_ground",
        "archive_switch_ground",
        "asc_stalker_m7_archive_stamp",
        0.75,
        0.91,
        false,
        true
    ),
    effect("shuttle", "pillar_archive_broken", "pillar_archive_broken", "asc_stalker_m7_shuttle", 1, 0.92, true),
    effect(
        "full_shuttle",
        "pillar_archive_broken",
        "pillar_archive_broken",
        "asc_stalker_m7_full_shuttle",
        1,
        0.92,
        true
    ),
    effect("shuttle_core", "shadow_thrall_projectile_fx", "shadow_thrall_projectile_fx", "idle_loop", 0.9, 0.94, true),
    effect("shuttle_shadow", "shadow_pillar_fx", "shadow_pillar_fx", "idle", 1.2, 0.68, true, true),
    effect("seam", "fossil_spike2", "fossil_spike2", "asc_stalker_m7_seam", 1.13, 0.86, false),
    effect("impact", "cavein_dust_fx", "cavein_dust_fx", "dust_low", 1.54, 0.36, false, true),
    effect("feather", "shadow_bishop_fx", "shadow_bishop_fx", "feather_loop", 1.27, 0.48, false),
    effect("tear", "nightmare_crack_ruins_fx", "nightmare_crack_ruins_fx", "open_1", 0.78, 0.78, false),
    effect("sparks", "alterguardian_laser_hits_sparks", "alterguardian_laser_hit_sparks_fx", "hit_1", 0.92, 1, false),
    effect("sigil", "archive_rune", "archive_runes", "idle2", 0.74, 0.97, false, true),
    effect("lip_l", "shadowrift_portal", "shadowrift_portal", "asc_stalker_m7_lip_l", 0.82, 0.74, false),
    effect("lip_r", "shadowrift_portal", "shadowrift_portal", "asc_stalker_m7_lip_r", 0.82, 0.74, false),
    effect("full_lip_l", "shadowrift_portal", "shadowrift_portal", "asc_stalker_m7_full_lip_l", 0.82, 0.74, false),
    effect("full_lip_r", "shadowrift_portal", "shadowrift_portal", "asc_stalker_m7_full_lip_r", 0.82, 0.74, false),
    effect("afterfire", "shadow_fire_fx", "shadow_fire_fx", "anim2", 0.8, 0.42, false),
    effect("hinge", "fossil_spike2", "fossil_spike2", "asc_stalker_m7_warp", 1.2, 1, false),
    effect("curtain_edge", "fossil_spike2", "fossil_spike2", "asc_stalker_m7_seam", 1.54, 0.96, true),
    effect("bowed_shade", "oceanhorror", "shadow_oceanhorror", "atk_pre", 0.83, 0.43, false),
    effect("shadow_court_knight", "shadow_knight", "shadow_knight", "taunt", 0.75, 0.52, false),
    effect("shadow_court_bishop", "shadow_bishop", "shadow_bishop", "taunt", 0.75, 0.52, false),
    effect("cold_star", "alterguardian_laser_hits_sparks", "alterguardian_laser_hit_sparks_fx", "hit_2", 0.42, 1, false),
    effect("crown", "deer_fire_circle", "deer_fire_circle", "asc_stalker_m7_crown", 0.94, 0.68, false),
    effect("crown_break", "moon_altar_break", "moon_altar_break", "break", 1.3, 0.89, false),
    effect("groundlight", "moonstorm_groundlight", "moonstorm_groundlight", "strike2", 1, 0.86, false, true),
    effect(
        "wings_l",
        "shadow_bishop_fx",
        "shadow_bishop_fx",
        "asc_stalker_m7_wings_l",
        1.03,
        0.48,
        false,
        false,
        "fossil_spike2"
    ),
    effect(
        "wings_r",
        "shadow_bishop_fx",
        "shadow_bishop_fx",
        "asc_stalker_m7_wings_r",
        1.03,
        0.48,
        false,
        false,
        "fossil_spike2"
    ),
    effect("rift_dust", "shadowrift_portal", "shadowrift_portal", "particle_1_loop", 1, 0.40, true),
    effect("portal_lip", "eyeofterror_portal", "eyeofterror_portal", "asc_stalker_m7_portal_lip", 0.85, 0.65, false),
    effect("sail_l", "shadowrift_portal", "shadowrift_portal", "asc_stalker_m7_sail_l", 0.94, 0.63, false),
    effect("sail_r", "shadowrift_portal", "shadowrift_portal", "asc_stalker_m7_sail_r", 0.94, 0.63, false),
    effect("seam_guide", "nightmare_crack_ruins", "nightmare_crack_ruins", "open_1", 0.55, 0.93, false, true),
    effect("stone_plinth", "pillar_ruins", "pillar_ruins", "asc_stalker_m7_plinth", 1, 0.64, false),
    effect("vault_ribs", "atrium_fence", "atrium_fence", "asc_stalker_m7_vault", 1, 0.76, false),
    effect("bedrock_break", "atrium_rubble", "atrium_rubble", "asc_stalker_m7_bedrock_break", 1.45, 0.83, false),
    effect(
        "bedrock_mark",
        "nightmare_crack_ruins",
        "nightmare_crack_ruins",
        "asc_stalker_m7_bedrock_mark",
        0.88,
        0.87,
        false,
        true
    ),
    effect("cave_fall", "cavein_debris_fx", "cavein_debris_fx", "anim", 1.24, 0.58, false),
    effect("high_dust", "cavein_dust_fx", "cavein_dust_fx", "dust_high", 1, 0.42, false),
    effect("ichor_fan", "horrorfuel", "horrorfuel", "asc_stalker_m7_ichor_fan", 1, 0.70, false),
    effect("ichor_burst", "horrorfuel", "horrorfuel", "asc_stalker_m7_ichor_burst", 1.6, 0.74, false),
    effect("ink_stain", "ink_over", "ink_over", "asc_stalker_m7_ink_stain", 1, 0.44, false, true),
    effect(
        "nightmare_burst",
        "shadow_thrall_parasite_transition_fx",
        "shadow_thrall_parasite_transition_fx",
        "asc_stalker_m7_nightmare_burst",
        1,
        0.74,
        false
    ),
    effect(
        "shadow_thorns_1",
        "charliearena_spike",
        "charliearena_spike",
        "asc_stalker_m7_shadow_thorns_1",
        1,
        0.77,
        false
    ),
    effect(
        "shadow_thorns_2",
        "charliearena_spike",
        "charliearena_spike",
        "asc_stalker_m7_shadow_thorns_2",
        1,
        0.77,
        false
    ),
    effect(
        "shadow_thorns_3",
        "charliearena_spike",
        "charliearena_spike",
        "asc_stalker_m7_shadow_thorns_3",
        1,
        0.77,
        false
    ),
    effect("border", "archive_rune", "archive_runes", "idle3", 0.86, 0.88, false, true),
    effect("peak_marker", "archive_rune", "archive_runes", "idle3", 0.75, 0.95, false, true),
    effect("return", "archive_rune", "archive_runes", "idle", 0.68, 0.91, false, true),
    effect("shards", "statue_ruins_fx", "statue_ruins_fx", "transform_nightmare", 1.28, 0.72, false),
    Prefab("asc_stalker_m7_peek_beacon", beacon, assets),
    Prefab("asc_stalker_m7_foot_shade", foot_shade, assets)
