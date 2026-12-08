local assets = { Asset("ANIM", "anim/minotaur/asc_mino_g2_ground.zip") }
local function warning()
    local i = CreateEntity()
    i.entity:AddTransform()
    i.entity:AddAnimState()
    i.entity:AddNetwork()
    i:AddTag("FX")
    i:AddTag("NOCLICK")
    i.persists = false
    i.AnimState:SetBank("asc_mino_g2_ground")
    i.AnimState:SetBuild("asc_mino_g2_ground")
    i.AnimState:PlayAnimation("asc_mino_g2_ground_inner", true)
    i.AnimState:SetOrientation(ANIM_ORIENTATION.OnGround)
    i.AnimState:SetLayer(LAYER_WORLD_BACKGROUND)
    i.AnimState:SetSortOrder(3)
    i.AnimState:SetMultColour(1, 0.55, 0.16, 0.8)
    i.AnimState:SetLightOverride(1)
    i.entity:SetPristine()
    if not TheWorld.ismastersim then
        return i
    end
    i:DoTaskInTime(8, i.Remove) -- safety TTL is not a successful-cleanup verdict
    return i
end
local spike_assets = {
    Asset("ANIM", "anim/sand_spike.zip"),
    Asset("ANIM", "anim/sand_splash_fx.zip"),
    Asset("ANIM", "anim/minotaur/asc_mino_g2_spike.zip"),
}
local function spike()
    local i = CreateEntity()
    i.entity:AddTransform()
    i.entity:AddAnimState()
    i.entity:AddNetwork()
    i:AddTag("FX")
    i:AddTag("NOCLICK")
    i:AddTag("notarget")
    i.persists = false
    -- Deliberately no Physics/combat/health/workable, native spike callbacks,
    -- secondary damage, world destruction, loot or child FX.
    i.Transform:SetScale(0.64, 0.64, 0.64)
    i.AnimState:SetBank("sand_spike")
    i.AnimState:SetBuild("sand_spike")
    i.AnimState:OverrideSymbol("sand_splash", "sand_splash_fx", "sand_splash")
    i.AnimState:PlayAnimation("asc_mino_g2_spike_prepare", true)
    -- Use the installed sand_spike rendering contract. The previous custom

    i.AnimState:SetLayer(LAYER_BACKGROUND)
    i.AnimState:SetSortOrder(3)
    i.AnimState:SetMultColour(1, 1, 1, 1)
    i.entity:SetPristine()
    if not TheWorld.ismastersim then
        return i
    end
    function i:SetPhase(phase, pulse)
        self._phase = phase
        self._pulse = pulse
        if phase == "prepare" then
            self.AnimState:PlayAnimation("asc_mino_g2_spike_prepare", true)
        else
            self.AnimState:PlayAnimation("asc_mino_g2_spike_" .. pulse, false)
        end
    end
    i:DoTaskInTime(8, i.Remove) -- safety only; production controller removes
    return i
end
return Prefab("asc_mino_g2_warning", warning, assets), Prefab("asc_mino_g2_spike_fx", spike, spike_assets)
