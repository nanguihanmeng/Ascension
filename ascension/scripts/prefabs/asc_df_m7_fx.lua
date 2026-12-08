local function make(name, bank, build, animation, scale, ground, bloom, loop)
    return Prefab("asc_df_m7_" .. name, function()
        local inst = CreateEntity()
        inst.entity:AddTransform()
        inst.entity:AddAnimState()
        inst.entity:AddNetwork()
        inst:AddTag("FX")
        inst:AddTag("NOCLICK")
        inst:AddTag("asc_df_slice_fx")
        inst.AnimState:SetBank(bank)
        inst.AnimState:SetBuild(build)
        inst.AnimState:PlayAnimation(animation, loop == true)
        inst.AnimState:SetScale(scale, scale)
        if ground then
            inst.AnimState:SetOrientation(ANIM_ORIENTATION.OnGround)
            inst.AnimState:SetLayer(LAYER_BACKGROUND)
            inst.AnimState:SetSortOrder(4)
        end
        if bloom then
            inst.AnimState:SetBloomEffectHandle("shaders/anim.ksh")
        end
        inst.entity:SetPristine()
        if TheWorld.ismastersim then
            inst.persists = false
        end
        return inst
    end, { Asset("ANIM", "anim/" .. build .. ".zip") })
end

return make("shadow", "warning_shadow", "warning_shadow", "idle", 3.1, true, false, true),
    make("head", "fire_geyser", "fire_geyser_fx", "loop", 0.68, false, true, true),
    make("tail", "fire", "fire", "level3", 1.12, false, true, true),
    make("lava", "lava_tile", "lava_tile", "bubble_lava", 0.67, true, true, true),
    make("wake", "lava_trail_fx", "lavae_move_fx", "trail2", 1.08, true, true, false),
    make("rupture", "lavaarena_fire_fx", "lavaarena_fire_fx", "firefissure_erupt", 0.78, false, true, false),
    make("sparks", "sparks", "sparks", "sparks_1", 1.45, false, true, false),
    make("dust", "small_puff", "smoke_puff_small", "puff", 1.35, false, false, false),
    make("debris", "cavein_debris_fx", "cavein_debris_fx", "anim", 0.74, false, false, false),
    make("crack", "lavaarena_fire_fx", "lavaarena_fire_fx", "firefissure_warning", 1.1, true, false, true),
    make("furnace", "dragonfly_fx", "dragonfly_fx", "taunt", 1.65, false, true, false),
    make("cinders", "ember_particles", "lavaarena_ember_particles_fx", "loop", 1.75, false, true, true),
    make("scorch", "scorched_ground", "scorched_ground", "idle2", 1.15, true, false, true),
    make("stone", "scorched_rock", "scorched_rock", "idle2", 1.4, true, false, true)
