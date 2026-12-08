local assets = {
    Asset("ANIM", "anim/fire.zip"),
    Asset("ANIM", "anim/warning_shadow.zip"),
    Asset("ANIM", "anim/dragonfly_ground_fx.zip"),
}

local function make(name, bank, clip, scale, duration)
    return Prefab("asc_df_" .. name, function()
        local inst = CreateEntity()
        inst.entity:AddTransform()
        inst.entity:AddAnimState()
        inst.entity:AddNetwork()
        inst:AddTag("FX")
        inst:AddTag("NOCLICK")
        inst:AddTag("asc_df_slice_fx")
        inst.AnimState:SetBank(bank)
        inst.AnimState:SetBuild(bank)
        inst.AnimState:PlayAnimation(clip, duration == nil)
        inst.AnimState:SetScale(scale, scale)
        if bank == "dragonfly_ground_fx" then
            inst.AnimState:SetOrientation(ANIM_ORIENTATION.OnGroundFixed)
            inst.AnimState:SetLayer(LAYER_BACKGROUND)
            inst.AnimState:SetSortOrder(3)
        elseif bank == "warning_shadow" then
            inst.AnimState:SetLayer(LAYER_BACKGROUND)
            inst.AnimState:SetSortOrder(3)
        elseif bank == "fire" then
            inst.AnimState:SetBloomEffectHandle("shaders/anim.ksh")
        end
        inst.entity:SetPristine()
        if TheWorld.ismastersim then
            inst.persists = false
            if duration then
                inst:DoTaskInTime(duration, inst.Remove)
            end
        end
        return inst
    end, assets)
end

return make("tail", "fire", "level2", 1.55),
    make("ember", "fire", "level2", 0.91),
    make("cut_ember", "fire", "level2", 0.69),
    make("tongue", "fire", "level2", 0.8),
    make("fan_ember", "fire", "level2", 0.68),
    make("pounce_shadow", "warning_shadow", "idle", 2.4),
    make("impact", "dragonfly_ground_fx", "idle", 0.6, 40 * FRAMES)
