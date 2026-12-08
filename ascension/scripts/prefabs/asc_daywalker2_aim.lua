local assets = { Asset("ANIM", "anim/reticuleaoe.zip") }

local function fn()
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddAnimState()
    inst.entity:AddNetwork()
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst.Transform:SetScale(0.9, 0.9, 0.9)
    inst.AnimState:SetBank("reticuleaoe")
    inst.AnimState:SetBuild("reticuleaoe")
    inst.AnimState:PlayAnimation("idle_small_target", true)
    inst.AnimState:SetOrientation(ANIM_ORIENTATION.OnGround)
    inst.AnimState:SetLayer(LAYER_BACKGROUND)
    inst.AnimState:SetSortOrder(2)
    inst.AnimState:SetMultColour(0.96, 0.59, 0.24, 0.92)
    inst.entity:SetPristine()
    if TheWorld.ismastersim then
        inst.persists = false
    end
    return inst
end

local function grip()
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddAnimState()
    inst.entity:AddFollower()
    inst.entity:AddNetwork()
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst.entity:SetPristine()
    if TheWorld.ismastersim then
        inst.persists = false
        inst.Attach = function(piece, boss, build)
            piece.AnimState:SetBank(build)
            piece.AnimState:SetBuild(build)
            piece.AnimState:PlayAnimation("idle", true)
            piece.AnimState:SetScale(1.8, 1.8)
            piece.Follower:FollowSymbol(boss.GUID, "scrap_debris", 0, 0, 0, true)
        end
    end
    return inst
end

return Prefab("asc_daywalker2_aim", fn, assets), Prefab("asc_daywalker2_throw_grip", grip)
