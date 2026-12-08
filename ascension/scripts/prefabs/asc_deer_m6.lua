-- Exclusive ordinary-Deer resources. No Physics/AI/workable/loot/environment.
local assets = {
    Asset("ANIM", "anim/deerclops/asc_deer_m6_ground.zip"),
    Asset("ANIM", "anim/deerclops/asc_deer_m6.zip"),
    Asset("ANIM", "anim/deerclops_icespike.zip"),
}
local function make(kind)
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddAnimState()
    inst.entity:AddNetwork()
    inst.persists = false
    if kind == "weakpoint" then
        inst.Transform:SetFourFaced()
        inst.AnimState:SetFinalOffset(3)
        inst:AddTag("hostile")
        inst:AddTag("monster")
        inst.AnimState:SetBank("deerclops_icespike")
        inst.AnimState:SetBuild("deerclops_icespike")
        inst.AnimState:PlayAnimation("asc_deer_m6_weakpoint", true)
        inst.Transform:SetScale(1, 1, 1)
        inst.AnimState:SetLightOverride(0.8)
        inst.AnimState:SetAddColour(0.15, 0.25, 0.35, 0)
    elseif kind == "ice" then
        inst.Transform:SetFourFaced()
        inst.AnimState:SetFinalOffset(3)
        inst.AnimState:SetLightOverride(0.85)
        inst:AddTag("FX")
        inst:AddTag("NOCLICK")
        inst.AnimState:SetBank("deerclops_icespike")
        inst.AnimState:SetBuild("deerclops_icespike")
        inst.AnimState:PlayAnimation("spike1")
        inst.Transform:SetScale(0.8, 0.8, 0.8)
    else
        inst:AddTag("FX")
        inst:AddTag("NOCLICK")
        inst.AnimState:SetBank("asc_deer_m6_ground")
        inst.AnimState:SetBuild("asc_deer_m6_ground")
        inst.AnimState:PlayAnimation("asc_deer_m6_ground_strip", true)
        inst.AnimState:SetOrientation(ANIM_ORIENTATION.OnGround)
        inst.AnimState:SetLayer(LAYER_WORLD_BACKGROUND)
        inst.AnimState:SetSortOrder(3)
        inst.AnimState:SetLightOverride(0.8)
        inst.AnimState:SetMultColour(0.3, 0.8, 1, 1)
        inst.AnimState:SetAddColour(0, 0.15, 0.35, 0)
    end
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end
    if kind == "weakpoint" then
        inst:AddComponent("health")
        inst.components.health:SetMaxHealth(30)
        inst:AddComponent("combat")
        inst.components.combat:SetDefaultDamage(0)
        inst:ListenForEvent("death", function()
            if inst.OnM6Broken then
                inst.OnM6Broken()
            end
            -- Let native Combat:GetAttacked finish resolving this living entity.
            inst:AddTag("NOCLICK")
            inst:AddTag("notarget")
            inst:Hide()
            inst:DoTaskInTime(0, inst.Remove)
        end)
        inst:ListenForEvent("onremove", function()
            if inst.OnM6Broken then
                inst.OnM6Broken()
            end
        end)
    end
    inst:DoTaskInTime(
        kind == "weakpoint" and 6 or (kind == "warning" and 4 or (kind == "ice" and 1.5 or 0.25)),
        inst.Remove
    )
    return inst
end
return Prefab("asc_deer_m6_weakpoint", function()
    return make("weakpoint")
end, assets),
    Prefab("asc_deer_m6_warning", function()
        return make("warning")
    end, assets),
    Prefab("asc_deer_m6_release", function()
        return make("release")
    end, assets),
    Prefab("asc_deer_m6_ice", function()
        return make("ice")
    end, assets)
