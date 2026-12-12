-- Dedicated presentation objects: no Physics, AI, workable, drops or damage.
local assets = { Asset("ANIM", "anim/deerclops_icespike.zip") }
local function ice()
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddAnimState()
    inst.entity:AddNetwork()
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst.persists = false
    inst.AnimState:SetBank("deerclops_icespike")
    inst.AnimState:SetBuild("deerclops_icespike")
    inst.AnimState:PlayAnimation("spike1")
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end
    inst:DoTaskInTime(1.5, inst.Remove)
    return inst
end
return Prefab("asc_deer_c3_ice", ice, assets)
