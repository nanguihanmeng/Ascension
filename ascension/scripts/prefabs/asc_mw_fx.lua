-- Resource art only: no native owner hitbox, freezing, slipperiness or spawns.
local assets = { Asset("ANIM", "anim/warg_mutated_breath_fx.zip") }
local function make(kind)
    local function fn()
        local inst = CreateEntity()
        inst.entity:AddTransform()
        inst.entity:AddAnimState()
        inst.entity:AddNetwork()
        inst.AnimState:SetBank("warg_mutated_breath_fx")
        inst.AnimState:SetBuild("warg_mutated_breath_fx")
        inst.AnimState:SetBloomEffectHandle("shaders/anim.ksh")
        inst.AnimState:SetLightOverride(0.18)
        inst:AddTag("FX")
        inst:AddTag("NOCLICK")
        inst:AddTag("asc_mw_resource")
        inst.persists = false
        if kind ~= "heat" then
            inst.AnimState:PlayAnimation("flame1_pre")
            inst.AnimState:PushAnimation("flame1_loop", true)
        else
            inst.AnimState:PlayAnimation("ember1_ground", true)
        end
        if kind == "vent" then
            inst.AnimState:SetMultColour(0.86, 1, 0.92, 0.62)
        end
        if kind == "sweep" then
            inst.AnimState:SetMultColour(0.9, 1, 0.95, 0.82)
        end
        inst.entity:SetPristine()
        if not TheWorld.ismastersim then
            return inst
        end
        local lifetime = kind == "cataclysm" and 0.18 or kind ~= "heat" and 0.38 or 6
        inst:DoTaskInTime(lifetime, function()
            if kind ~= "heat" then
                if kind == "sweep" or kind == "cataclysm" then
                    inst.AnimState:SetMultColour(0.7, 1, 0.8, 0.26)
                end
                inst.AnimState:PlayAnimation("flame1_pst")
                inst:DoTaskInTime(11 * FRAMES, inst.Remove)
            else
                inst:Remove()
            end
        end)
        return inst
    end
    return fn
end
return Prefab("asc_mw_flame", make("flame"), assets),
    Prefab("asc_mw_heat", make("heat"), assets),
    Prefab("asc_mw_vent", make("vent"), assets),
    Prefab("asc_mw_sweep", make("sweep"), assets),
    Prefab("asc_mw_cataclysm", make("cataclysm"), assets)
