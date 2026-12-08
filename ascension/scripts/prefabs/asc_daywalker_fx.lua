local function effect(name, bank, animation, lifetime, ground, tint, archive)
    local assets = { Asset("ANIM", "anim/" .. (archive or bank) .. ".zip") }
    return Prefab("asc_dw_" .. name, function()
        local inst = CreateEntity()
        inst.entity:AddTransform()
        inst.entity:AddAnimState()
        inst.entity:AddNetwork()
        inst:AddTag("asc_daywalker_resource")
        inst:AddTag("FX")
        inst:AddTag("NOCLICK")
        inst.AnimState:SetBank(bank)
        inst.AnimState:SetBuild(bank)
        inst.AnimState:PlayAnimation(animation, ground and name ~= "impact" and bank ~= "daywalker_swipe_fx")
        inst.AnimState:SetMultColour(unpack(tint))
        if bank == "daywalker_swipe_fx" then
            inst.Transform:SetFourFaced()
        end
        if bank == "rook_rhino_blood_fx" then
            inst.AnimState:SetFinalOffset(4)
            inst.AnimState:SetAddColour(0.21, 0.018, 0.024, 0)
        end
        if bank == "hits_sparks" then
            inst.AnimState:SetFinalOffset(5)
            inst.AnimState:SetAddColour(0.43, 0.014, 0.029, 0)
        end
        if ground then
            inst.AnimState:SetOrientation(ANIM_ORIENTATION.OnGround)
            inst.AnimState:SetLayer(LAYER_WORLD_BACKGROUND)
            inst.AnimState:SetSortOrder(3)
            inst.AnimState:SetLightOverride(0.85)
            inst.AnimState:SetAddColour(0.18, 0.07, 0.04, 0)
        end
        inst.entity:SetPristine()
        if not TheWorld.ismastersim then
            return inst
        end
        inst.persists = false
        inst:DoTaskInTime(lifetime, inst.Remove)
        return inst
    end, assets)
end

local function leech()
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddAnimState()
    inst.entity:AddSoundEmitter()
    inst.entity:AddNetwork()
    MakeCharacterPhysics(inst, 10, 0.43)
    inst.Physics:SetCollisionGroup(COLLISION.SANITY)
    inst.Physics:SetCollisionMask(COLLISION.WORLD)
    inst.Transform:SetSixFaced()
    inst:AddTag("monster")
    inst:AddTag("hostile")
    inst:AddTag("asc_daywalker_resource")
    inst.AnimState:SetBank("shadow_leech")
    inst.AnimState:SetBuild("shadow_leech")
    inst.AnimState:PlayAnimation("flail_loop", true)
    inst.AnimState:SetMultColour(0.96, 0.81, 0.86, 0.97)
    inst.AnimState:SetAddColour(0.23, 0.024, 0.064, 0)
    inst.AnimState:SetFinalOffset(2)
    inst.AnimState:SetScale(1.59, 1.59)
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end
    inst.persists = false
    inst:AddComponent("combat")
    inst:AddComponent("health")
    inst.components.health:SetMaxHealth(30)
    inst.components.health.nofadeout = true
    inst:ListenForEvent("death", function()
        inst.AnimState:PlayAnimation("disappear")
        inst.SoundEmitter:PlaySound("daywalker/leech/fall_off")
        inst:DoTaskInTime(0.53, inst.Remove)
    end)
    return inst
end

return effect("shadow", "reticuleaoe", "idle_small", 0.72, true, { 1, 0.46, 0.32, 0.88 }),
    effect("track", "reticuleline2", "idle", 0.78, true, { 1, 0.63, 0.38, 0.87 }),
    effect("dirt", "shovel_dirt", "anim", 0.49, false, { 0.94, 0.72, 0.51, 0.96 }),
    effect("dust", "cavein_dust_fx", "dust_low", 0.84, false, { 0.76, 0.54, 0.41, 0.78 }),
    effect("impact", "bearger_ring_fx", "idle", 0.56, true, { 0.96, 0.66, 0.46, 0.73 }),
    effect("blood_impact", "rook_rhino_blood_fx", "asc_dw_burst", 0.73, false, { 1, 0.79, 0.77, 0.94 }),
    effect("blood_drag", "rook_rhino_blood_fx", "asc_dw_spatter", 0.46, false, { 0.94, 0.73, 0.7, 0.81 }),
    effect("swipe_a", "daywalker_swipe_fx", "asc_dw_sweep_a", 0.19, true, { 1, 0.28, 0.2, 0.8 }),
    effect("swipe_b", "daywalker_swipe_fx", "asc_dw_sweep_b", 0.19, true, { 1, 0.39, 0.24, 0.78 }),
    effect("spark", "hits_sparks", "hit_3", 0.37, false, { 1, 0.27, 0.22, 0.91 }, "lavaarena_hit_sparks_fx"),
    effect("leech_mark", "reticuleaoe", "idle_small", 3.13, true, { 0.68, 0.32, 0.69, 0.84 }),
    effect("stomp_fan", "reticulearc", "idle", 0.81, true, { 1, 0.48, 0.25, 0.86 }),
    Prefab("asc_dw_leech", leech, { Asset("ANIM", "anim/shadow_leech.zip") })
