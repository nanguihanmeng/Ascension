local assets = {
    Asset("ANIM", "anim/fossil_spike2.zip"),
    Asset("ANIM", "anim/stalker_atrium/asc_stalker_weave.zip"),
    Asset("ANIM", "anim/stalker_atrium/asc_stalker_normal.zip"),
    Asset("ANIM", "anim/stalker_atrium/asc_stalker_expanded.zip"),
    Asset("ANIM", "anim/shadow_fire_fx.zip"),
    Asset("ANIM", "anim/shadow_bishop_fx.zip"),
    Asset("ANIM", "anim/shadow_thrall_projectile_fx.zip"),
    Asset("ANIM", "anim/fossil_spike.zip"),
    Asset("ANIM", "anim/fossil_piece.zip"),
    Asset("ANIM", "anim/shadow_pillar_fx.zip"),
    Asset("ANIM", "anim/shadowhand_fx.zip"),
    Asset("ANIM", "anim/statue_ruins_fx.zip"),
    Asset("ANIM", "anim/cavein_dust_fx.zip"),
    Asset("ANIM", "anim/nightmare_crack_ruins_fx.zip"),
    Asset("ANIM", "anim/shadow_pillar_fx.zip"),
    Asset("ANIM", "anim/lavaarena_shadow_lunge_fx.zip"),
}

local function bone(clip, size, brightness, targetable)
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddAnimState()
    inst.entity:AddNetwork()
    inst:AddTag("asc_stalker_weave")
    if targetable then
        inst:AddTag("hostile")
    else
        inst:AddTag("FX")
        inst:AddTag("NOCLICK")
    end
    inst.AnimState:SetBank("fossil_spike2")
    inst.AnimState:SetBuild("fossil_spike2")
    inst.AnimState:PlayAnimation("asc_weave_" .. clip, true)
    inst.AnimState:SetScale(size, size)
    inst.AnimState:SetLightOverride(brightness)
    inst.entity:SetPristine()
    if TheWorld.ismastersim then
        inst.persists = false
    end
    return inst
end

local function breakable(clip, scale)
    local inst = bone(clip, scale, 0.8, true)
    if TheWorld.ismastersim then
        inst:AddComponent("inspectable")
        inst:AddComponent("health")
        inst.components.health.nofadeout = true
        inst.components.health:SetMaxHealth(12)
        inst:AddComponent("combat")
        inst.components.combat:SetDefaultDamage(0)
        inst:ListenForEvent("death", function(pin, data)
            if pin.OnWeaveBreak then
                pin:OnWeaveBreak(data and data.afflicter)
            end
            if pin:IsValid() then
                pin:Remove()
            end
        end)
    end
    return inst
end

local function veil()
    local inst = bone("thread", 1, 0.54)
    inst.AnimState:SetBank("shadow_fire_fx")
    inst.AnimState:SetBuild("shadow_fire_fx")
    inst.AnimState:PlayAnimation("asc_weave_hem")
    return inst
end

local function diagonal()
    local inst = bone("diagonal", 1.02, 0.85)
    inst.AnimState:PlayAnimation("asc_weave_diagonal")
    if TheWorld.ismastersim then
        inst:DoTaskInTime(0.48, inst.Remove)
    end
    return inst
end

return Prefab("asc_stalker_needle", function()
    return breakable("needle", 0.86)
end, assets),
    Prefab("asc_stalker_screen", function()
        return breakable("screen", 1.15)
    end, assets),
    Prefab("asc_stalker_veil", veil, assets),
    Prefab("asc_stalker_palm", function()
        return bone("palmblade", 1.2, 0.92)
    end, assets),
    Prefab("asc_stalker_flying_needle", function()
        return bone("needle", 0.62, 0.65)
    end, assets),
    Prefab("asc_stalker_fold", function()
        return bone("ridge", 1.12, 0.95)
    end, assets),
    Prefab("asc_stalker_crest", function()
        return bone("crest", 1.15, 0.95)
    end, assets),
    Prefab("asc_stalker_diagonal", diagonal, assets),
    Prefab("asc_stalker_thread", function()
        return bone("thread", 0.72, 0.2)
    end, assets)
