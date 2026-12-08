local heavy_assets = { Asset("ANIM", "anim/daywalker_phase3.zip") }

local function heavy_model(inst)
    inst.AnimState:SetBank("daywalker")
    inst.AnimState:SetBuild("daywalker_phase3")
    inst.AnimState:PlayAnimation("object_break")
    inst.AnimState:SetFrame(0)
    inst.AnimState:Pause()
end

local function heavy()
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddAnimState()
    inst.entity:AddDynamicShadow()
    inst.entity:AddNetwork()
    MakeInventoryPhysics(inst)
    inst.entity:SetCanSleep(false)
    inst:AddTag("NOCLICK")
    inst:AddTag("FX")
    inst:AddTag("asc_dw2_m7_resource")
    heavy_model(inst)
    inst.DynamicShadow:SetSize(2.1, 1.1)
    inst.entity:SetPristine()
    if TheWorld.ismastersim then
        inst.persists = false
        inst:AddComponent("inventoryitem")
        inst.components.inventoryitem.canbepickedup = false
        inst.components.inventoryitem.islockedinslot = true
    end
    return inst
end

local function raised()
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddAnimState()
    inst.entity:AddFollower()
    inst.entity:AddNetwork()
    inst:AddTag("NOCLICK")
    inst:AddTag("FX")
    inst:AddTag("asc_dw2_m7_resource")
    heavy_model(inst)
    inst.entity:SetPristine()
    if TheWorld.ismastersim then
        inst.persists = false
    end
    return inst
end

local function marker()
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddAnimState()
    inst.entity:AddNetwork()
    inst:AddTag("NOCLICK")
    inst:AddTag("FX")
    inst:AddTag("asc_dw2_m7_resource")
    inst.AnimState:SetBank("reticuleaoe")
    inst.AnimState:SetBuild("reticuleaoe")
    inst.AnimState:PlayAnimation("idle_small_target", true)
    inst.AnimState:SetOrientation(ANIM_ORIENTATION.OnGround)
    inst.AnimState:SetLayer(LAYER_BACKGROUND)
    inst.AnimState:SetSortOrder(3)
    inst.AnimState:SetLightOverride(0.3)
    inst.AnimState:SetMultColour(0.99, 0.65, 0.25, 0.95)
    inst.AnimState:SetAddColour(0.24, 0.13, 0.04, 0)
    inst.entity:SetPristine()
    if TheWorld.ismastersim then
        inst.persists = false
    end
    return inst
end

local function ground_art(bank, build, clip, alpha, expires, ground, height)
    return function()
        local inst = CreateEntity()
        inst.entity:AddTransform()
        inst.entity:AddAnimState()
        inst.entity:AddNetwork()
        inst:AddTag("NOCLICK")
        inst:AddTag("FX")
        inst:AddTag("asc_dw2_m7_resource")
        inst.AnimState:SetBank(bank)
        inst.AnimState:SetBuild(build)
        inst.AnimState:PlayAnimation(clip)
        inst.AnimState:SetMultColour(1, 0.94, 0.83, alpha)
        inst.AnimState:SetLightOverride(0.17)
        if height then
            inst.AnimState:SetScale(1, height)
        end
        if ground then
            inst.AnimState:SetOrientation(ANIM_ORIENTATION.OnGround)
            inst.AnimState:SetLayer(LAYER_BACKGROUND)
            inst.AnimState:SetSortOrder(1)
        end
        inst.entity:SetPristine()
        if TheWorld.ismastersim then
            inst.persists = false
            if expires then
                inst:DoTaskInTime(expires, inst.Remove)
            end
        end
        return inst
    end
end

local function peak()
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddNetwork()
    inst:AddTag("NOCLICK")
    inst:AddTag("FX")
    inst:AddTag("asc_dw2_m7_resource")
    inst.entity:SetPristine()
    if TheWorld.ismastersim then
        inst.persists = false
        inst:DoTaskInTime(0.55, inst.Remove)
    end
    return inst
end

return Prefab("asc_dw2_m7_heavy", heavy, heavy_assets),
    Prefab("asc_dw2_m7_raised", raised, heavy_assets),
    Prefab("asc_dw2_m7_mark", marker, { Asset("ANIM", "anim/reticuleaoe.zip") }),
    Prefab(
        "asc_dw2_m7_pile",
        ground_art("scrappile", "scrappile", "side_idle1", 0.88),
        { Asset("ANIM", "anim/scrappile.zip") }
    ),
    Prefab(
        "asc_dw2_m7_lean",
        ground_art("scrappile", "scrappile", "loopside2", 0.86, nil, false, 0.48),
        { Asset("ANIM", "anim/scrappile.zip") }
    ),
    Prefab("asc_dw2_m7_rim", marker, { Asset("ANIM", "anim/reticuleaoe.zip") }),
    Prefab(
        "asc_dw2_m7_dust",
        ground_art("collapse", "structure_collapse_fx", "collapse_small", 0.62, 0.78, false, 0.48),
        { Asset("ANIM", "anim/structure_collapse_fx.zip") }
    ),
    Prefab(
        "asc_dw2_m7_scrap",
        ground_art("scrapball", "scrapball", "scrap_destruction_2", 0.9, 0.7, false, 0.68),
        { Asset("ANIM", "anim/scrapball.zip") }
    ),
    Prefab(
        "asc_dw2_m7_sparks",
        ground_art("sparks", "sparks", "sparks_2", 0.8, 0.49, false, 0.65),
        { Asset("ANIM", "anim/sparks.zip") }
    ),
    Prefab(
        "asc_dw2_m7_cavein",
        ground_art("cavein_dust_fx", "cavein_dust_fx", "dust_high", 0.67, 0.95),
        { Asset("ANIM", "anim/cavein_dust_fx.zip") }
    ),
    Prefab(
        "asc_dw2_m7_scar",
        ground_art("burntground", "burntground", "idle", 0.37, 1.8, true),
        { Asset("ANIM", "anim/burntground.zip") }
    ),
    Prefab(
        "asc_dw2_m7_shadow",
        ground_art("scrapball", "scrapball", "shadow1", 0.71, nil, true),
        { Asset("ANIM", "anim/scrapball.zip") }
    ),
    Prefab("asc_dw2_m7_peak", peak)
