-- Dedicated presentation objects: no Physics, AI, workable, drops or damage.
local assets = { Asset("ANIM", "anim/deerclops/asc_deer_c3_ground.zip"), Asset("ANIM", "anim/deerclops_icespike.zip") }
local function make(kind)
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddAnimState()
    inst.entity:AddNetwork()
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst.persists = false
    if kind == "ice" then
        inst.AnimState:SetBank("deerclops_icespike")
        inst.AnimState:SetBuild("deerclops_icespike")
        inst.AnimState:PlayAnimation("spike1")
    else
        inst.AnimState:SetBank("asc_deer_c3_ground")
        inst.AnimState:SetBuild("asc_deer_c3_ground")
        inst.AnimState:PlayAnimation("asc_deer_c3_ground_step", true)
        inst.AnimState:SetOrientation(ANIM_ORIENTATION.OnGround)
        inst.AnimState:SetLayer(LAYER_WORLD_BACKGROUND)
        inst.AnimState:SetSortOrder(3)
        inst.AnimState:SetLightOverride(0.7)
        inst.AnimState:SetMultColour(0.15, 0.75, 1, 1)
        inst.AnimState:SetAddColour(0, 0.15, 0.55, 0)
    end
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end
    inst:DoTaskInTime(kind == "warning" and 4 or (kind == "ice" and 1.5 or 0.25), inst.Remove)
    return inst
end
return Prefab("asc_deer_c3_warning", function()
    return make("warning")
end, assets),
    Prefab("asc_deer_c3_release", function()
        return make("release")
    end, assets),
    Prefab("asc_deer_c3_ice", function()
        return make("ice")
    end, assets)
