local assets = {
    Asset("ANIM", "anim/moonglass.zip"),
    Asset("ANIM", "anim/merm_lunar_spike_fx.zip"),
    Asset("ANIM", "anim/bearger_ring_fx.zip"),
    Asset("ANIM", "anim/gridicecrack.zip"),
    Asset("ANIM", "anim/moonrock_shell.zip"),
}

local function make(name, build, clip, lifetime, ground, bank)
    return Prefab("asc_mbearger_" .. name, function()
        local inst = CreateEntity()
        inst.entity:AddTransform()
        inst.entity:AddAnimState()
        inst.entity:AddNetwork()
        inst:AddTag("asc_mbearger_resource")
        inst:AddTag("FX")
        inst:AddTag("NOCLICK")
        inst.AnimState:SetBank(bank or build)
        inst.AnimState:SetBuild(build)
        inst.AnimState:PlayAnimation(clip, name == "glass" or name == "guard" or name == "ridge")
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
    make("track", "gridicecrack", "right", 0.73, true, "gridplacer"),
    make("ridge", "moonglass", "f2", 2.5),
    make("guard", "moonrock_shell", "low", 2.2)
