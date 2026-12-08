local assets = {
    Asset("ANIM", "anim/minotaur/asc_mino_m7_ground.zip"),
    Asset("ANIM", "anim/sand_spike.zip"),
    Asset("ANIM", "anim/minotaur/asc_mino_g2_spike.zip"),
    Asset("ANIM", "anim/sand_splash_fx.zip"),
}
local function base(stone)
    local i = CreateEntity()
    i.entity:AddTransform()
    i.entity:AddAnimState()
    i.entity:AddNetwork()
    i:AddTag("FX")
    i:AddTag("NOCLICK")
    i:AddTag("notarget")
    i.persists = false
    -- No Physics, AI, combat, workable, loot, destruction or native callbacks.
    if stone then
        i.AnimState:SetBank("sand_spike")
        i.AnimState:SetBuild("sand_spike")
        i.AnimState:OverrideSymbol("sand_splash", "sand_splash_fx", "sand_splash")
        i.AnimState:PlayAnimation("asc_mino_g2_spike_prepare", true)
        i.Transform:SetScale(1.15, 1.15, 1.15)
        i.AnimState:SetLayer(LAYER_BACKGROUND)
    else
        i.AnimState:SetBank("asc_mino_m7_ground")
        i.AnimState:SetBuild("asc_mino_m7_ground")
        i.AnimState:PlayAnimation("asc_mino_m7_left", true)
        i.AnimState:SetOrientation(ANIM_ORIENTATION.OnGround)
        i.AnimState:SetLayer(LAYER_WORLD_BACKGROUND)
        i.AnimState:SetSortOrder(2)
    end
    i.entity:SetPristine()
    if not TheWorld.ismastersim then
        return i
    end
    i:DoTaskInTime(stone and 1.1 or 7, i.Remove)
    return i
end
return Prefab("asc_mino_m7_plate_fx", function()
    return base(false)
end, assets),
    Prefab("asc_mino_m7_stone_fx", function()
        return base(true)
    end, assets)
