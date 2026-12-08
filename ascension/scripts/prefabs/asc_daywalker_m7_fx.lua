local function effect(name, build, animation, lifetime, tint, ground, bank, glow)
    return Prefab("asc_dw_m7_" .. name, function()
        local inst = CreateEntity()
        inst.entity:AddTransform()
        inst.entity:AddAnimState()
        inst.entity:AddNetwork()
        inst:AddTag("FX")
        inst:AddTag("NOCLICK")
        inst:AddTag("asc_daywalker_m7_resource")
        inst.AnimState:SetBank(bank or build)
        inst.AnimState:SetBuild(build)
        inst.AnimState:PlayAnimation(animation)
        inst.AnimState:SetMultColour(unpack(tint))
        if glow then
            inst.AnimState:SetAddColour(unpack(glow))
        end
        if ground then
            inst.AnimState:SetOrientation(ANIM_ORIENTATION.OnGround)
            inst.AnimState:SetLayer(LAYER_WORLD_BACKGROUND)
            inst.AnimState:SetSortOrder(3)
            inst.AnimState:SetLightOverride(glow and 1 or 0.8)
            if glow then
                inst.AnimState:SetBloomEffectHandle("shaders/anim.ksh")
            end
        end
        if build == "daywalker_swipe_fx" or build == "rook_rhino_blood_big_fx" then
            inst.Transform:SetFourFaced()
        end
        if build == "rook_rhino_blood_fx" or build == "rook_rhino_blood_big_fx" then
            inst.AnimState:SetFinalOffset(4)
        end
        inst.entity:SetPristine()
        if TheWorld.ismastersim then
            inst.persists = false
            inst:DoTaskInTime(lifetime, inst.Remove)
        end
        return inst
    end, { Asset("ANIM", "anim/" .. build .. ".zip") })
end

return effect(
    "plow_dust",
    "cavein_dust_fx",
    "dust_low",
    0.94,
    { 1, 0.50, 0.35, 0.91 },
    false,
    nil,
    { 0.29, 0.03, 0.01, 0 }
),
    effect(
        "elbow_dust",
        "cavein_dust_fx",
        "dust_low",
        0.66,
        { 0.94, 0.42, 0.78, 0.93 },
        false,
        nil,
        { 0.15, 0.02, 0.28, 0 }
    ),
    effect(
        "landing_shadow",
        "daywalker_hole",
        "ground_1",
        1.96,
        { 0.92, 0.67, 0.84, 0.93 },
        true,
        nil,
        { 0.16, 0, 0.14, 0 }
    ),
    effect("impact", "bearger_ring_fx", "idle", 0.48, { 1, 0.42, 0.24, 0.76 }, true),
    effect("dirt", "shovel_dirt", "anim", 0.49, { 0.88, 0.60, 0.44, 0.95 }),
    effect("dust", "cavein_dust_fx", "dust_low", 0.67, { 0.86, 0.57, 0.40, 0.72 }),
    effect("blood", "rook_rhino_blood_fx", "asc_dw_burst", 0.73, { 1, 0.65, 0.62, 0.96 }),
    effect("shear", "daywalker_swipe_fx", "asc_dw_sweep_a", 0.18, { 1, 0.31, 0.23, 0.93 }, true),
    effect("elbow_shear", "daywalker_swipe_fx", "asc_dw_sweep_b", 0.18, { 1, 0.42, 0.29, 0.96 }, true),
    effect("blood_drop", "rook_rhino_blood_big_fx", "blood_drop", 2.17, { 0.89, 0.49, 0.46, 0.84 }),
    effect("buckling", "bearger_ground_fx", "idle", 1.17, { 0.91, 0.64, 0.46, 0.86 }, true),
    effect("chunks", "ground_chunks_breaking", "idle", 0.47, { 0.98, 0.76, 0.57, 0.94 }, false, "ground_breaking"),
    effect("debris", "cavein_debris_fx", "anim", 1.44, { 0.82, 0.63, 0.53, 0.80 }),
    effect("scar", "daywalker_hole", "fadeout", 0.40, { 0.74, 0.52, 0.46, 0.63 }, true),
    effect("fissure", "nightmare_crack_ruins", "open_1", 0.60, { 0.89, 0.65, 0.51, 0.88 }, true),
    effect("fissure_glow", "nightmare_crack_ruins_fx", "open_1", 0.43, { 0.82, 0.47, 0.58, 0.77 }),
    effect("shadow_flare", "shadow_fire_fx", "anim2", 1.04, { 0.94, 0.56, 0.65, 0.68 }),
    effect("shadow_ripples", "shadow_pillar_fx", "pre", 0.8, { 0.91, 0.51, 0.57, 0.64 }, true),
    effect("grit", "sinkhole_spawn_fx", "idle2", 1.17, { 0.96, 0.77, 0.61, 0.87 }),
    effect("dust_high", "cavein_dust_fx", "dust_high", 1.64, { 0.76, 0.55, 0.45, 0.43 })
