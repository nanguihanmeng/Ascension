local assets = {
    Asset("ANIM", "anim/moonglass.zip"),
    Asset("ANIM", "anim/merm_lunar_spike_fx.zip"),
    Asset("ANIM", "anim/bearger_ring_fx.zip"),
    Asset("ANIM", "anim/reticuleaoe.zip"),
    Asset("ANIM", "anim/reticuleline2.zip"),
    Asset("ANIM", "anim/moonrock_shell.zip"),
}

local function make(name, bank, clip, lifetime, ground)
    return Prefab("asc_mbearger_" .. name, function()
        local inst = CreateEntity()
        inst.entity:AddTransform()
        inst.entity:AddAnimState()
        inst.entity:AddNetwork()
        inst:AddTag("asc_mbearger_resource")
        inst:AddTag("FX")
        inst:AddTag("NOCLICK")
        inst.AnimState:SetBank(bank)
        inst.AnimState:SetBuild(bank)
        inst.AnimState:PlayAnimation(
            clip,
            name == "glass" or name == "guard" or name == "ridge" or name == "mark" or name == "track"
        )
        inst.AnimState:SetLightOverride(0.72)
        if name ~= "dust" then
            inst.AnimState:SetBloomEffectHandle("shaders/anim.ksh")
        end
        if ground then
            inst.AnimState:SetOrientation(ANIM_ORIENTATION.OnGround)
            inst.AnimState:SetLayer(LAYER_BACKGROUND)
            inst.AnimState:SetSortOrder(3)
        end
        inst.entity:SetPristine()
        if not TheWorld.ismastersim then
            return inst
        end
        inst.persists = false
        inst:DoTaskInTime(lifetime, inst.Remove)
        return inst
    end, assets)
end

return make("glass", "moonglass", "f2", 1.6),
    make("burst", "merm_lunar_spike_fx", "idle", 0.40),
    make("dust", "bearger_ring_fx", "idle", 17 * FRAMES, true),
    make("mark", "reticuleaoe", "idle_small", 1.6, true),
    make("track", "reticuleline2", "idle", 0.73, true),
    make("ridge", "moonglass", "f2", 2.5),
    make("guard", "moonrock_shell", "low", 2.2)
