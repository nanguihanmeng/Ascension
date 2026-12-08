-- Original networked layouts using native textures; no native circle behavior.
local chainassets = { Asset("ANIM", "anim/klaus/asc_kl_chain.zip"), Asset("ANIM", "anim/klaus_build.zip") }
local fireassets = { Asset("ANIM", "anim/deer_fire_circle.zip"), Asset("ANIM", "anim/campfire_fire.zip") }
local function entity(bank, build, anim, ground)
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddAnimState()
    inst.entity:AddNetwork()
    inst.AnimState:SetBank(bank)
    inst.AnimState:SetBuild(build)
    inst.AnimState:PlayAnimation(anim)
    inst.AnimState:SetFinalOffset(1)
    if ground then
        inst.AnimState:SetOrientation(ANIM_ORIENTATION.OnGround)
        inst.AnimState:SetLayer(LAYER_BACKGROUND)
        inst.AnimState:SetSortOrder(3)
    end
    inst:AddTag("asc_kl_resource")
    return inst
end
local function anchorfn()
    local inst = entity("klaus", "klaus_build", "asc_kl_anchor", true)
    inst.Transform:SetScale(1.4, 1.4, 1.4)
    inst.entity:AddSoundEmitter()
    -- Attackable lock, with no collision wall or world inventory behavior.
    inst:AddTag("hostile")
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end
    inst.persists = false
    inst:AddComponent("inspectable")
    inst:AddComponent("health")
    inst.components.health:SetMaxHealth(34)
    inst.components.health.nofadeout = true
    inst:AddComponent("combat")
    inst.components.combat:SetDefaultDamage(0)
    inst.components.combat:SetKeepTargetFunction(function()
        return false
    end)
    inst:ListenForEvent("death", function(e)
        if e._asc_kl_closed then
            return
        end
        e._asc_kl_closed = true
        if e._asc_kl_controller then
            e._asc_kl_controller:AnchorLost(e, "broken")
        end
        e.SoundEmitter:PlaySound("dontstarve/creatures/together/klaus/chain_foley")
        -- Combat emits attacked after Health emits death. Keep the dead lock
        -- for one bounded tick so the real attacker event remains auditable.
        e:DoTaskInTime(0.1, e.Remove)
    end)
    inst:ListenForEvent("onremove", function(e)
        if not e._asc_kl_closed and e._asc_kl_controller then
            e._asc_kl_closed = true
            e._asc_kl_controller:AnchorLost(e, "removed")
        end
    end)
    inst._asc_kl_expiry = inst:DoTaskInTime(18, function(e)
        if e._asc_kl_controller then
            e._asc_kl_controller:AnchorLost(e, "expired")
        end
        e._asc_kl_closed = true
        e:Remove()
    end)
    inst:DoTaskInTime(11 * FRAMES, function(e)
        e.AnimState:SetTime(11.125 * FRAMES)
    end)
    return inst
end
local function linkfn()
    local inst = entity("klaus", "klaus_build", "asc_kl_link", true)
    inst.Transform:SetScale(1.6, 1.6, 1.6)
    inst.AnimState:SetFinalOffset(2)
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end
    inst.persists = false
    inst:DoTaskInTime(45, inst.Remove)
    return inst
end
local function firefn()
    local inst = entity("deer_fire_circle", "deer_fire_circle", "loop", true)
    inst.AnimState:PlayAnimation("loop", true)
    inst.AnimState:SetLightOverride(1)
    inst.AnimState:SetBloomEffectHandle("shaders/anim.ksh")
    inst.Transform:SetScale(0.29, 0.29, 0.29)
    inst.AnimState:SetMultColour(1, 1, 1, 0.3)
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end
    inst.persists = false
    inst:DoTaskInTime(0.65, function(e)
        e.AnimState:PlayAnimation("pst")
        e:DoTaskInTime(1.25, e.Remove)
    end)
    return inst
end
local function flamefn(lifetime)
    -- The native deer burst is a transient spark, not sustained fire. Reuse
    -- only campfire art, with no heater/firefx/propagator or ignite behavior.
    local inst = entity("campfire_fire", "campfire_fire", "level3", false)
    inst.AnimState:PlayAnimation("level3", true)
    inst.Transform:SetScale(1.6, 1.8, 1.6)
    inst.AnimState:SetLightOverride(1)
    inst.AnimState:SetBloomEffectHandle("shaders/anim.ksh")
    inst.AnimState:SetFinalOffset(3)
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end
    inst.persists = false
    inst:DoTaskInTime(tonumber(lifetime) or 0.65, inst.Remove)
    return inst
end
local function impactfn()
    local inst = entity("klaus", "klaus_build", "asc_kl_impact", true)
    inst.Transform:SetScale(2, 2, 2)
    inst.AnimState:SetFinalOffset(3)
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end
    inst.persists = false
    inst:DoTaskInTime(0.65, inst.Remove)
    return inst
end
local iceassets = {
    Asset("ANIM", "anim/klaus/asc_kl_chain.zip"),
    Asset("ANIM", "anim/deer_ice_circle.zip"),
    Asset("ANIM", "anim/deerclops_icespike.zip"),
}
local function icefn()
    local inst = entity("deer_ice_circle", "deer_ice_circle", "impact", true)
    inst.Transform:SetScale(0.32, 0.32, 0.32)
    inst.AnimState:SetLightOverride(1)
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end
    inst.persists = false
    inst:DoTaskInTime(0.55, inst.Remove)
    return inst
end
local function shardsfn()
    local inst = entity("deerclops_icespike", "deerclops_icespike", "asc_kl_icefront", false)
    inst.Transform:SetScale(1.1, 1.3, 1.1)
    inst.AnimState:SetFinalOffset(3)
    inst.AnimState:SetMultColour(0.6, 0.85, 1, 1)
    inst.AnimState:SetLightOverride(0.8)
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end
    inst.persists = false
    inst:DoTaskInTime(0.55, inst.Remove)
    return inst
end
local function headfn()
    local inst = entity("klaus", "klaus_build", "asc_kl_chainhead", false)
    inst.Transform:SetScale(1.5, 1.5, 1.5)
    inst.AnimState:SetFinalOffset(2)
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end
    inst.persists = false
    inst:DoTaskInTime(0.55, inst.Remove)
    return inst
end
local function gapfn()
    -- A quiet rim exposes the actual safe ground; it is never a damage object.
    local inst = entity("deer_ice_circle", "deer_ice_circle", "loop", true)
    inst.AnimState:PlayAnimation("loop", true)
    inst.Transform:SetScale(0.42, 0.42, 0.42)
    inst.AnimState:SetMultColour(0.35, 1, 0.8, 0.22)
    inst.AnimState:SetSortOrder(0)
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end
    inst.persists = false
    inst:DoTaskInTime(18, inst.Remove)
    return inst
end
local function targetfn()
    local inst = entity("deer_fire_circle", "deer_fire_circle", "loop", true)
    inst.AnimState:PlayAnimation("loop", true)
    inst.Transform:SetScale(0.29, 0.29, 0.29)
    inst.AnimState:SetMultColour(1, 0.3, 0.05, 0.28)
    inst.AnimState:SetLightOverride(1)
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end
    inst.persists = false
    inst:DoTaskInTime(0.45, inst.Remove)
    return inst
end
local function fallfn()
    local inst = entity("deer_fire_circle", "deer_fire_circle", "loop", true)
    inst.AnimState:PlayAnimation("loop", true)
    inst.AnimState:SetLightOverride(1)
    inst.AnimState:SetSortOrder(1)
    inst.Transform:SetScale(0.9, 0.9, 0.9)
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end
    inst.persists = false
    inst:DoTaskInTime(7, inst.Remove)
    return inst
end
local m7assets = {
    Asset("ANIM", "anim/lavaarena_fire_fx.zip"),
    Asset("ANIM", "anim/deer_ice_fx.zip"),
    Asset("ANIM", "anim/deer_fire_flakes.zip"),
    Asset("ANIM", "anim/deer_ice_flakes.zip"),
}
local function frostfn()
    local inst = entity("deer_ice_circle", "deer_ice_circle", "loop", true)
    inst.AnimState:PlayAnimation("loop", true)
    inst.Transform:SetScale(0.7, 0.7, 0.7)
    inst.AnimState:SetLightOverride(1)
    inst.AnimState:SetSortOrder(1)
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end
    inst.persists = false
    inst:DoTaskInTime(7, inst.Remove)
    return inst
end
local function m7burstfn(red)
    local bank = red and "lavaarena_fire_fx" or "deer_ice_fx"
    local inst = entity(bank, bank, red and "flame_burst_triple" or "pre", false)
    inst.AnimState:SetDeltaTimeMultiplier(red and 2.8 or 1.6)
    inst.AnimState:SetLightOverride(1)
    inst.AnimState:SetMultColour(1, 1, 1, 0.8)
    inst.AnimState:SetFinalOffset(1)
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end
    inst.persists = false
    inst:DoTaskInTime(0.55, inst.Remove)
    return inst
end
local function fallingchainfn()
    local inst = entity("klaus", "klaus_build", "asc_kl_m7_fallchain", false)
    inst.AnimState:SetFinalOffset(2)
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end
    inst.persists = false
    inst:DoTaskInTime(0.55, inst.Remove)
    return inst
end
local function motesfn(red)
    local bank = red and "deer_fire_flakes" or "deer_ice_flakes"
    local inst = entity(bank, bank, "loop", false)
    inst.AnimState:PlayAnimation("loop", true)
    inst.AnimState:SetMultColour(1, 1, 1, 0.8)
    inst.AnimState:SetLightOverride(0.8)
    inst.AnimState:SetFinalOffset(1)
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end
    inst.persists = false
    inst:DoTaskInTime(2.8, inst.Remove)
    return inst
end
return Prefab("asc_kl_anchor", anchorfn, chainassets),
    Prefab("asc_kl_link", linkfn, chainassets),
    Prefab("asc_kl_fire", firefn, fireassets),
    Prefab("asc_kl_flame", flamefn, fireassets),
    Prefab("asc_kl_impact", impactfn, chainassets),
    Prefab("asc_kl_ice", icefn, iceassets),
    Prefab("asc_kl_ice_shards", shardsfn, iceassets),
    Prefab("asc_kl_hotfront", function()
        return flamefn(0.55)
    end, fireassets),
    Prefab("asc_kl_chainhead", headfn, chainassets),
    Prefab("asc_kl_gap", gapfn, iceassets),
    Prefab("asc_kl_target", targetfn, fireassets),
    Prefab("asc_kl_fall", fallfn, fireassets),
    Prefab("asc_kl_frost", frostfn, iceassets),
    Prefab("asc_kl_firebreak", function()
        return m7burstfn(true)
    end, m7assets),
    Prefab("asc_kl_icebreak", function()
        return m7burstfn(false)
    end, m7assets),
    Prefab("asc_kl_falling_chain", fallingchainfn, chainassets),
    Prefab("asc_kl_fire_motes", function()
        return motesfn(true)
    end, m7assets),
    Prefab("asc_kl_ice_motes", function()
        return motesfn(false)
    end, m7assets)
