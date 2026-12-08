-- Independent objects. Native art only; no native ice-circle coldness, AI,
-- drops, environment destruction, pooling, duplicate damage or saved state.
local assets = {
    Asset("ANIM", "anim/mutateddeerclops/asc_md_c1.zip"),
    Asset("ANIM", "anim/deerclops_mutated.zip"),
    Asset("ANIM", "anim/coldfire_fire.zip"),
    Asset("ANIM", "anim/mutateddeerclops/asc_md_firecolumn.zip"),
    Asset("ANIM", "anim/reticuleaoe.zip"),
    Asset("ANIM", "anim/lunar_rift_crystals.zip"),
}
local function base(animation, clickable)
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddAnimState()
    inst.entity:AddNetwork()
    if not clickable then
        inst:AddTag("FX")
        inst:AddTag("NOCLICK")
    end
    inst:AddTag("asc_md_owned")
    inst.AnimState:SetBank("deerclops")
    inst.AnimState:SetBuild("deerclops_mutated")
    inst.AnimState:PlayAnimation(animation, true)
    inst.persists = false
    return inst
end
local function break_column(inst, reason, data)
    if inst._asc_md_broken then
        return
    end
    inst._asc_md_broken = true
    if inst.Physics then
        inst.Physics:SetActive(false)
    end
    local owner = inst._asc_md_owner
    if owner and owner:IsValid() and owner._asc_md then
        owner._asc_md:ColumnBroken(inst, reason or "manual", data)
    end
    local fx = SpawnPrefab("asc_md_shards")
    if fx then
        if owner and owner:IsValid() and owner._asc_md then
            owner._asc_md:Own(fx, "fx")
        end
        fx.Transform:SetPosition(inst.Transform:GetWorldPosition())
        if inst._asc_md_consume_fx_scale == 0.4 then
            fx.Transform:SetScale(0.4, 0.4, 0.4)
        end
    end
    -- Health death is inside native combat:GetAttacked. Allow that call to
    -- finish its hit/event bookkeeping before removing the dead entity.
    inst:AddTag("NOCLICK")
    inst:DoTaskInTime(0, inst.Remove)
end
local function column()
    local inst = base("asc_md_column", true)
    inst.entity:AddSoundEmitter()
    inst:AddTag("asc_md_column")
    inst:AddTag("structure")
    MakeObstaclePhysics(inst, 0.55)
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end
    inst:AddComponent("inspectable")
    inst.components.inspectable.nameoverride = "ICE"
    inst:AddComponent("health")
    inst.components.health:SetMaxHealth(68)
    inst:AddComponent("combat")
    inst.components.combat:SetDefaultDamage(0)
    inst:ListenForEvent("death", function(v, data)
        break_column(v, "combat-death", data)
    end)
    inst:ListenForEvent("attacked", function()
        if inst:IsValid() and not inst.components.health:IsDead() then
            if inst._asc_md_cat_source then
                inst.AnimState:PlayAnimation("half", true)
            elseif inst._asc_md_tall then
                if inst._asc_md_tall_until and GetTime() < inst._asc_md_tall_until then
                    local f = math.min(20, math.floor(inst.AnimState:GetCurrentAnimationTime() / FRAMES + 0.001))
                    inst.AnimState:PlayAnimation("asc_md_push_column_damaged_grow")
                    inst.AnimState:SetTime((f + 0.125) * FRAMES)
                    inst.AnimState:PushAnimation("asc_md_push_column_damaged", true)
                else
                    inst.AnimState:PlayAnimation("asc_md_push_column_damaged", true)
                end
            else
                inst.AnimState:PlayAnimation("asc_md_column_damaged", true)
            end
            inst.SoundEmitter:PlaySound("dontstarve_DLC001/common/iceboulder_smash")
            local owner = inst._asc_md_owner
            if owner and owner:IsValid() and owner._asc_md then
                owner._asc_md:Trace(
                    "column-attacked",
                    { column = inst.GUID, hp = inst.components.health.currenthealth }
                )
            end
        end
    end)
    inst:DoTaskInTime(24, function()
        if inst:IsValid() then
            local owner = inst._asc_md_owner
            if owner and owner:IsValid() and owner._asc_md then
                owner._asc_md:Trace("column-expired", { column = inst.GUID })
            end
            break_column(inst, "ttl")
        end
    end)
    inst.Break = break_column
    return inst
end
local function lance()
    local inst = base("asc_md_lance", false)
    inst.entity:AddPhysics()
    inst.Physics:SetMass(1)
    inst.Physics:SetSphere(0.1)
    inst.Physics:ClearCollisionMask()
    inst.Transform:SetTwoFaced()
    inst.AnimState:SetOrientation(ANIM_ORIENTATION.OnGround)
    inst.AnimState:SetLayer(LAYER_WORLD)
    inst.AnimState:SetSortOrder(2)
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end
    inst:DoTaskInTime(5.5, inst.Remove)
    return inst
end
local function face()
    local inst = base("asc_md_lance", false)
    inst.AnimState:SetOrientation(ANIM_ORIENTATION.OnGround)
    inst.AnimState:SetLayer(LAYER_WORLD_BACKGROUND)
    inst.AnimState:SetSortOrder(3)
    inst.AnimState:SetScale(0.55, 0.55)
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end
    inst:DoTaskInTime(5, inst.Remove)
    return inst
end
local function seed()
    local inst = base("asc_md_column", false)
    -- The actual footprint appears before the dangerous vertical growth.
    -- Native crystal facets, no geometric beam or five-metre native AoE ring.
    inst.AnimState:SetScale(1, 0.12)
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end
    inst:DoTaskInTime(1.2, inst.Remove)
    return inst
end
local function shards()
    local inst = base("asc_md_shards", false)
    inst.AnimState:PlayAnimation("asc_md_shards")
    inst.Transform:SetScale(0.6, 0.6, 0.6)
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end
    inst:ListenForEvent("animover", inst.Remove)
    inst:DoTaskInTime(1, inst.Remove)
    return inst
end
local function damage_source()
    local inst = CreateEntity()
    -- Native death text uses nameoverride. The actual afflicter remains this
    -- cast-owned source, linked to its Boss; no native onhitother is forwarded.
    inst.nameoverride = "mutateddeerclops"
    inst.entity:AddTransform()
    inst.entity:AddNetwork()
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst:AddTag("notarget")
    inst:AddTag("asc_md_owned")
    inst.entity:SetPristine()
    inst.persists = false
    if not TheWorld.ismastersim then
        return inst
    end
    inst:AddComponent("combat")
    inst.components.combat:SetDefaultDamage(0)
    inst:DoTaskInTime(15, inst.Remove)
    return inst
end
local function impact()
    local inst = base("asc_md_shards", false)
    inst.entity:AddSoundEmitter()
    inst.AnimState:PlayAnimation("asc_md_shards")
    inst.Transform:SetScale(1.35, 1.35, 1.35)
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end
    inst.SoundEmitter:PlaySound("dontstarve_DLC001/common/iceboulder_smash")
    inst:ListenForEvent("animover", inst.Remove)
    inst:DoTaskInTime(1, inst.Remove)
    return inst
end
local function hop_cue()
    local inst = base("asc_md_column", false)
    inst.AnimState:SetScale(1.7, 0.12)
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end
    inst:DoTaskInTime(0.8, inst.Remove)
    return inst
end
local function edgefire()
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddAnimState()
    inst.entity:AddSoundEmitter()
    inst.entity:AddNetwork()
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst:AddTag("asc_md_owned")
    inst.AnimState:SetBank("coldfire_fire")
    inst.AnimState:SetBuild("coldfire_fire")
    inst.AnimState:SetBloomEffectHandle("shaders/anim.ksh")
    inst.AnimState:SetFinalOffset(3)
    inst.AnimState:PlayAnimation("level3_redux", true)
    inst.AnimState:SetScale(0.6, 0.255)
    inst.persists = false
    inst.entity:SetPristine()
    require("ascension.bosses.mutateddeerclops.fire").attach(inst)
    if not TheWorld.ismastersim then
        return inst
    end
    -- Decorative native cold fire only. No heater, firefx component, burn,
    -- light, temperature, propagation, freezing, native damage or looping sound.
    -- Local rising flame volume is cosmetic, on both host and remote clients.
    inst.SoundEmitter:PlaySound("dontstarve_DLC001/common/coldfire", nil, 0.25)
    inst:DoTaskInTime(0.65, inst.Remove)
    return inst
end
local function firewarning()
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddAnimState()
    inst.entity:AddNetwork()
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst:AddTag("asc_md_owned")
    -- Only current native target-ring art. No reticule input/component logic.
    inst.AnimState:SetBank("reticuleaoe")
    inst.AnimState:SetBuild("reticuleaoe")
    inst.AnimState:PlayAnimation("idle_target_1", true)
    inst.AnimState:SetOrientation(ANIM_ORIENTATION.OnGroundFixed)
    inst.AnimState:SetLayer(LAYER_WORLD_BACKGROUND)
    inst.AnimState:SetSortOrder(3)
    inst.AnimState:SetScale(1.5 * 0.975, 1.5 * 0.975)
    inst.AnimState:SetMultColour(1, 0.32, 0.12, 0.72)
    inst.persists = false
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end
    inst:DoTaskInTime(2.5, inst.Remove)
    return inst
end
return Prefab("asc_md_column", column, assets),
    Prefab("asc_md_lance", lance, assets),
    Prefab("asc_md_face", face, assets),
    Prefab("asc_md_seed", seed, assets),
    Prefab("asc_md_shards", shards, assets),
    Prefab("asc_md_damage_source", damage_source),
    Prefab("asc_md_impact", impact, assets),
    Prefab("asc_md_hop_cue", hop_cue, assets),
    Prefab("asc_md_edgefire", edgefire, assets),
    Prefab("asc_md_firewarning", firewarning, assets)
