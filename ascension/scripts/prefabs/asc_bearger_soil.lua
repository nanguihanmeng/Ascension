-- Dedicated ordinary soil assets. No native rock AI/workable/loot/damage.
local assets = {
    Asset("ANIM", "anim/rock.zip"),
    Asset("ANIM", "anim/bearger/asc_bearger_ground.zip"),
    Asset("ANIM", "anim/bearger/asc_bearger_c1.zip"),
    Asset("ANIM", "anim/bearger_ground_fx.zip"),
}
local function base(ground)
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddAnimState()
    inst.entity:AddNetwork()
    inst.persists = false
    if ground then
        inst:AddTag("FX")
        inst:AddTag("NOCLICK")
        inst.AnimState:SetBank("asc_bearger_ground")
        inst.AnimState:SetBuild("asc_bearger_ground")
        inst.AnimState:PlayAnimation("asc_bearger_ground_slam", true)
        inst.AnimState:SetOrientation(ANIM_ORIENTATION.OnGround)
        inst.AnimState:SetLayer(LAYER_WORLD_BACKGROUND)
        inst.AnimState:SetSortOrder(3)
        inst.AnimState:SetMultColour(0.9, 0.48, 0.12, 0.65)
        inst.AnimState:SetLightOverride(0.65)
    else
        inst.AnimState:SetBank("rock")
        inst.AnimState:SetBuild("rock")
        inst.AnimState:PlayAnimation("low")
        inst.AnimState:SetMultColour(0.65, 0.39, 0.18, 1)
        inst.AnimState:SetScale(0.48, 0.40)
    end
    return inst
end
local function clod()
    local inst = base(false)
    MakeObstaclePhysics(inst, 0.48)
    inst:AddTag("hostile")
    inst:AddTag("asc_bearger_resource")
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end
    inst:AddComponent("inspectable")
    inst:AddComponent("health")
    inst.components.health:SetMaxHealth(34)
    inst:AddComponent("combat")
    inst.components.combat:SetDefaultDamage(0)
    inst:ListenForEvent("death", function()
        inst:Remove()
    end)
    inst:DoTaskInTime(8, inst.Remove)
    return inst
end
local function fx()
    local inst = base(false)
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst.AnimState:SetScale(0.22, 0.18)
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end
    inst:DoTaskInTime(0.4, inst.Remove)
    return inst
end
local function roll()
    local inst = base(false)
    inst.entity:AddPhysics()
    inst.Physics:SetMass(1)
    inst.Physics:SetCollisionGroup(COLLISION.ITEMS)
    inst.Physics:ClearCollisionMask()
    inst.Physics:SetSphere(0.1)
    inst.entity:SetCanSleep(false)
    inst.Physics:SetFriction(0)
    inst.Physics:SetDamping(0)
    inst.Physics:SetRestitution(0)
    inst.Physics:SetCollisionMask(COLLISION.GROUND)
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst.AnimState:PlayAnimation("asc_bearger_soil_turn", true)
    inst.AnimState:SetScale(0.95, 0.95)
    inst.AnimState:SetMultColour(0.9, 0.62, 0.30, 1)
    inst.AnimState:SetAddColour(0.06, 0.025, 0, 0)
    inst.entity:AddDynamicShadow()
    inst.DynamicShadow:SetSize(1.5, 0.6)
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end
    inst:DoTaskInTime(1.1, inst.Remove)
    return inst
end
local function impact()
    -- Dedicated passive art only: no Physics, AI, combat, workable or drops.
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddAnimState()
    inst.entity:AddNetwork()
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst.persists = false
    inst.AnimState:SetBank("bearger_ground_fx")
    inst.AnimState:SetBuild("bearger_ground_fx")
    inst.AnimState:PlayAnimation("asc_bearger_soil_impact")
    inst.AnimState:SetScale(1.05, 0.55)
    inst.AnimState:SetMultColour(0.82, 0.63, 0.39, 0.82)
    inst.AnimState:SetFinalOffset(-1)
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end
    inst:DoTaskInTime(0.65, inst.Remove)
    return inst
end
local function heave()
    -- C1 released attack art. Pure FX; actual damage and obstacles stay in C1.
    local inst = base(false)
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst.AnimState:PlayAnimation("asc_bearger_slam_heave")
    inst.AnimState:SetScale(1, 1)
    inst.AnimState:SetMultColour(0.92, 0.80, 0.61, 1)
    inst.AnimState:SetAddColour(0.055, 0.035, 0.015, 0)
    inst.AnimState:SetFinalOffset(0)
    inst.entity:AddDynamicShadow()
    inst.DynamicShadow:SetSize(1.65, 0.55)
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end
    inst:DoTaskInTime(0.65, inst.Remove)
    return inst
end
local function warning()
    local inst = base(true)
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end
    inst:DoTaskInTime(6, inst.Remove)
    return inst
end
return Prefab("asc_bearger_clod", clod, assets),
    Prefab("asc_bearger_dust", fx, assets),
    Prefab("asc_bearger_roll", roll, assets),
    Prefab("asc_bearger_warning", warning, assets),
    Prefab("asc_bearger_soil_impact", impact, assets),
    Prefab("asc_bearger_slam_heave", heave, assets)
