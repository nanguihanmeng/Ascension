local assets = { Asset("ANIM", "anim/lavae_egg.zip") }

local function fn()
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddAnimState()
    inst.entity:AddNetwork()
    inst:AddTag("asc_df_seed")
    inst:AddTag("asc_df_slice_fx")
    inst:AddTag("NOCLICK")
    inst.AnimState:SetBank("lavae_egg")
    inst.AnimState:SetBuild("lavae_egg")
    inst.AnimState:PlayAnimation("idle", true)
    inst.AnimState:SetScale(0.88, 0.88)
    inst.AnimState:SetAddColour(0.18, 0.07, 0.02, 0)
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end

    inst.persists = false
    local workable = inst:AddComponent("workable")
    workable:SetWorkAction(ACTIONS.HAMMER)
    workable:SetWorkLeft(1)
    workable:SetWorkable(false)
    workable:SetOnFinishCallback(function(seed, worker)
        if seed.OnBroken then
            seed:OnBroken(worker)
        end
        seed:Remove()
    end)
    return inst
end

return Prefab("asc_df_seed", fn, assets)
