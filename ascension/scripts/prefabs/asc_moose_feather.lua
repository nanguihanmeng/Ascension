local assets = { Asset("ANIM", "anim/goose_feather.zip") }

local function makeFeather(name, conductor, edge, lifetime)
    return Prefab(name, function()
        local inst = CreateEntity()
        inst.entity:AddTransform()
        inst.entity:AddAnimState()
        inst.entity:AddNetwork()
        inst:AddTag("asc_moose_resource")
        if not conductor then
            inst:AddTag("FX")
            inst:AddTag("NOCLICK")
        end
        inst.AnimState:SetBank("goose_feather")
        inst.AnimState:SetBuild("goose_feather")
        inst.AnimState:PlayAnimation("idle", true)
        inst.AnimState:SetLightOverride(0.8)
        if edge then
            inst.AnimState:SetOrientation(ANIM_ORIENTATION.OnGround)
            inst.AnimState:SetLayer(LAYER_WORLD_BACKGROUND)
            inst.AnimState:SetSortOrder(3)
        else
            inst.AnimState:SetFinalOffset(2)
        end
        inst.entity:SetPristine()
        if not TheWorld.ismastersim then
            return inst
        end
        inst.persists = false
        if conductor then
            local work = inst:AddComponent("workable")
            work:SetWorkAction(ACTIONS.HAMMER)
            work:SetWorkLeft(1)
            work:SetOnFinishCallback(function(feather, worker)
                if feather.OnBroken then
                    feather.OnBroken(worker)
                end
                feather:Remove()
            end)
        end
        inst:DoTaskInTime(lifetime or 4, inst.Remove)
        return inst
    end, assets)
end

return makeFeather("asc_moose_feather", true),
    makeFeather("asc_moose_wind_feather", false),
    makeFeather("asc_moose_edge", false, true),
    makeFeather("asc_moose_gate", false, true, 13),
    makeFeather("asc_moose_storm_feather", true, false, 13)
