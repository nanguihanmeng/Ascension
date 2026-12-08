-- Geometry is built from Plan into original mesh data, with a thin boundary.
local assets = { Asset("ANIM", "anim/deerclops/asc_deer_ground.zip") }
local function make(released)
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddAnimState()
    inst.entity:AddNetwork()
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst.persists = false
    inst.AnimState:SetBank("asc_deer_ground")
    inst.AnimState:SetBuild("asc_deer_ground")
    inst.AnimState:PlayAnimation("asc_deer_ground_opening", true)
    -- Match the native directional reticule projection; local +X is forward.
    inst.AnimState:SetOrientation(ANIM_ORIENTATION.OnGround)
    inst.AnimState:SetLayer(LAYER_WORLD_BACKGROUND)
    inst.AnimState:SetSortOrder(3)
    inst.AnimState:SetLightOverride(0.7)
    if released then
        inst.AnimState:SetMultColour(0.75, 0.95, 1, 0.95)
    else
        inst.AnimState:SetMultColour(0.22, 0.7, 1, 0.9)
    end
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end
    inst:DoTaskInTime(released and 0.22 or 8, inst.Remove)
    return inst
end
return Prefab("asc_deer_ground_warning", function()
    return make(false)
end, assets),
    Prefab("asc_deer_ground_release", function()
        return make(true)
    end, assets)
