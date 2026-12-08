local assets = { Asset("ANIM", "anim/deerclops/asc_deer_combo.zip"), Asset("ANIM", "anim/deerclops_icespike.zip") }
local function make(loop)
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddAnimState()
    inst.entity:AddNetwork()
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst.persists = false
    inst.AnimState:SetBank("deerclops_icespike")
    inst.AnimState:SetBuild("deerclops_icespike")
    inst.AnimState:PlayAnimation(loop and "asc_deer_fissure" or "asc_deer_fracture", loop)
    if loop then
        inst.Transform:SetScale(0.8, 0.8, 0.8)
        inst.AnimState:SetMultColour(0.35, 0.8, 1, 0.85)
        inst.AnimState:SetLightOverride(0.18)
    else
        inst.Transform:SetScale(0.5, 0.5, 0.5)
    end
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end
    if loop then
        inst:DoTaskInTime(8, inst.Remove)
    else
        inst:ListenForEvent("animover", inst.Remove)
        inst:DoTaskInTime(1, inst.Remove)
    end
    return inst
end
return Prefab("asc_deer_fissure", function()
    return make(true)
end, assets),
    Prefab("asc_deer_fracture", function()
        return make(false)
    end, assets)
