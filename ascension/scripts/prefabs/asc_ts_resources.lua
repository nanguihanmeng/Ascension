-- New combat resource and passive art objects. Never instantiate native
-- sporebomb/sporecloud logic, debuffs, spoilage, AI, or loot.
local assets = {
    Asset("ANIM", "anim/sporebomb.zip"),
    Asset("ANIM", "anim/sporecloud.zip"),
    Asset("ANIM", "anim/sporecloud_base.zip"),
    Asset("ANIM", "anim/mushroombomb.zip"),
    Asset("ANIM", "anim/mushroombomb_base.zip"),
    Asset("ANIM", "anim/mushroomsprout.zip"),
    Asset("ANIM", "anim/mushroomsprout_upg_build.zip"),
    Asset("ANIM", "anim/mushroom_spore.zip"),
    Asset("ANIM", "anim/mushroom_spore_red.zip"),
    Asset("ANIM", "anim/mushroom_spore_blue.zip"),
}

local function visual(bank, build, animation)
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddAnimState()
    inst.entity:AddNetwork()
    inst.AnimState:SetBank(bank)
    inst.AnimState:SetBuild(build)
    inst.AnimState:PlayAnimation(animation, true)
    inst.persists = false
    return inst
end

local function sacfn()
    local inst = visual("sporebomb", "sporebomb", "sporebomb_loop")
    inst.entity:AddDynamicShadow()
    inst.DynamicShadow:SetSize(1.4, 0.7)
    inst:AddTag("asc_ts_resource")
    inst:AddTag("hostile")
    inst:AddTag("monster")
    -- Native fungal clouds/bombs exclude the same faction tag used by native
    -- sprouts. This resource is still attackable by ordinary player combat;
    -- it does not inherit a Boss component, defense, AI or infection.
    inst:AddTag("toadstool")
    inst.AnimState:SetScale(0.9, 0.9)
    inst.AnimState:SetLightOverride(0.25)
    inst.AnimState:SetFinalOffset(3)
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end
    inst:AddComponent("inspectable")
    inst:AddComponent("health")
    inst.components.health:SetMaxHealth(34)
    inst.components.health.nofadeout = true
    inst:AddComponent("combat")
    inst.components.combat:SetDefaultDamage(0)
    inst:ListenForEvent("death", function(_, data)
        local c = inst._asc_ts_controller
        if c then
            c:ResourceBroken(inst, data and data.afflicter)
        end
        inst:AddTag("NOCLICK")
        inst:RemoveTag("hostile")
        inst.AnimState:PlayAnimation("sporebomb_pst")
        inst:DoTaskInTime(0.45, inst.Remove)
    end)
    -- Independent final bound also applies if the owner disappears unexpectedly.
    inst:DoTaskInTime(20, inst.Remove)
    return inst
end

local function wallfn()
    local inst = visual("sporebomb", "sporebomb", "sporebomb_loop")
    inst.entity:AddDynamicShadow()
    inst.DynamicShadow:SetSize(1.6, 0.8)
    inst:AddTag("asc_ts_resource")
    inst:AddTag("hostile")
    inst:AddTag("monster")
    inst:AddTag("toadstool")
    inst.AnimState:SetScale(1.15, 1.4)
    inst.AnimState:SetLightOverride(0.4)
    inst.AnimState:SetMultColour(0.55, 1, 0.75, 1)
    inst.AnimState:SetFinalOffset(4)
    inst.persists = false
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end
    inst:AddComponent("inspectable")
    inst:AddComponent("health")
    inst.components.health:SetMaxHealth(68)
    inst.components.health.nofadeout = true
    inst:AddComponent("combat")
    inst.components.combat:SetDefaultDamage(0)
    inst:ListenForEvent("death", function(_, data)
        inst:AddTag("NOCLICK")
        inst:RemoveTag("hostile")
        inst.AnimState:PlayAnimation("sporebomb_pst")
        local c = inst._asc_ts_controller
        if c and type(c.WallBroken) == "function" then
            c:WallBroken(inst, data and data.afflicter)
        end
        inst:DoTaskInTime(0.45, inst.Remove)
    end)
    inst:ListenForEvent("onremove", function()
        local c = inst._asc_ts_controller
        if c and type(c.WallRemoved) == "function" then
            c:WallRemoved(inst)
        end
    end)
    inst:DoTaskInTime(14, inst.Remove)
    return inst
end

local function puffn()
    local inst = visual("sporecloud", "sporecloud", "sporecloud_pre")
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst:AddTag("asc_ts_fx")
    inst.AnimState:SetScale(0.3, 0.3)
    inst.AnimState:SetMultColour(1, 1, 1, 0.65)
    inst.AnimState:SetLightOverride(0.15)
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end
    inst:DoTaskInTime(0.6, function()
        inst.AnimState:PlayAnimation("sporecloud_pst")
    end)
    inst:DoTaskInTime(1.1, inst.Remove)
    return inst
end

local function echofn()
    local inst = visual("sporebomb", "sporebomb", "sporebomb_loop")
    inst:AddTag("NOCLICK")
    inst:AddTag("asc_ts_resource")
    inst:AddTag("toadstool")
    inst.AnimState:SetScale(0.72, 0.72)
    inst.AnimState:SetLightOverride(0.35)
    inst.AnimState:SetMultColour(0.7, 1, 0.8, 1)
    inst.AnimState:SetFinalOffset(2)
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end
    -- A travelling attack and later visible residue, not a fake HP enemy.
    inst:DoTaskInTime(20, inst.Remove)
    return inst
end

local function basefn()
    local inst = visual("sporecloud_base", "sporecloud_base", "sporecloud_base_idle")
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst:AddTag("asc_ts_fx")
    inst.AnimState:SetScale(0.87, 0.87)
    inst.AnimState:SetMultColour(1, 1, 1, 0.8)
    inst.AnimState:SetLayer(LAYER_BACKGROUND)
    inst.AnimState:SetSortOrder(2)
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end
    inst:DoTaskInTime(0.55, function()
        inst.AnimState:PlayAnimation("sporecloud_base_pst")
    end)
    inst:DoTaskInTime(1.2, inst.Remove)
    return inst
end

local function m7sacfn()
    local inst = sacfn()
    inst.AnimState:SetScale(1.15, 1.15)
    inst.AnimState:SetMultColour(0.92, 0.90, 0.86, 1)
    inst.AnimState:SetLightOverride(0.12)
    if not TheWorld.ismastersim then
        return inst
    end
    inst:ListenForEvent("onremove", function()
        local c = inst._asc_ts_controller
        if c and c.chain == "M7" then
            c:ResourceBroken(inst, nil)
        end
    end)
    return inst
end

-- Render-only native art clusters. The networked carrier owns each local
-- sprite; removing it always removes the entire cluster on that client.
-- No native aura, infection, projectile, loot, tree link or AI is instantiated.
local function m7details(inst, specs)
    if TheNet and TheNet:IsDedicated() then
        return
    end
    local children = {}
    inst._asc_ts_local_art = children
    for _, s in ipairs(specs) do
        local fx = CreateEntity()
        fx.entity:AddTransform()
        fx.entity:AddAnimState()
        fx:AddTag("FX")
        fx:AddTag("NOCLICK")
        fx.persists = false
        fx.entity:SetParent(inst.entity)
        fx.Transform:SetPosition(s[4] or 0, s[5] or 0, s[6] or 0)
        fx.AnimState:SetBank(s[1])
        fx.AnimState:SetBuild(s[2])
        fx.AnimState:PlayAnimation(s[3], true)
        fx.AnimState:SetScale(s[7], s[7])
        fx.AnimState:SetMultColour(1, 1, 1, s[8])
        fx.AnimState:SetLightOverride(0.08)
        if s[9] then
            fx.AnimState:SetOrientation(ANIM_ORIENTATION.OnGround)
            fx.AnimState:SetLayer(LAYER_BACKGROUND)
        end
        children[#children + 1] = fx
    end
    inst:ListenForEvent("onremove", function()
        for _, fx in ipairs(children) do
            if fx:IsValid() then
                fx:Remove()
            end
        end
    end)
end
local function m7passive(inst, lifetime)
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst:AddTag("asc_ts_fx")
    inst.entity:SetPristine()
    if TheWorld.ismastersim then
        inst:DoTaskInTime(lifetime, inst.Remove)
    end
    return inst
end
local function m7flowfn()
    local inst = visual("mushroombomb", "mushroombomb", "projectile_loop")
    inst:AddTag("NOCLICK")
    inst:AddTag("asc_ts_resource")
    inst:AddTag("toadstool")
    inst.AnimState:SetScale(0.8, 0.8)
    inst.AnimState:SetMultColour(0.96, 0.94, 0.90, 0.95)
    inst.AnimState:SetLightOverride(0.1)
    m7details(inst, {
        { "sporecloud", "sporecloud", "sporecloud_overlay_loop", -0.35, 0.1, 0, 0.42, 0.28 },
        { "mushroom_spore", "mushroom_spore", "flight_cycle", 0.5, 0.35, 0.25, 0.65, 0.8 },
        { "mushroom_spore", "mushroom_spore_red", "flight_cycle", -0.45, 0.65, -0.25, 0.5, 0.7 },
    })
    inst.entity:SetPristine()
    if TheWorld.ismastersim then
        inst:DoTaskInTime(20, inst.Remove)
    end
    return inst
end

local function m7ground(alpha)
    local inst = visual("sporecloud_base", "sporecloud_base", "sporecloud_base_idle")
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst:AddTag("asc_ts_fx")
    inst.AnimState:SetMultColour(0.94, 0.92, 0.86, alpha)
    inst.AnimState:SetOrientation(ANIM_ORIENTATION.OnGround)
    inst.AnimState:SetLayer(LAYER_BACKGROUND)
    inst.AnimState:SetSortOrder(1)
    inst.AnimState:SetLightOverride(0.06)
    m7details(inst, {
        { "mushroombomb_base", "mushroombomb_base", "idle", 0, 0, 0, 0.6, 0.25, true },
        { "mushroom_spore", "mushroom_spore_blue", "flight_cycle", 0.4, 0.25, 0.2, 0.45, 0.65 },
    })
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end
    inst:DoTaskInTime(0.35, function()
        inst.AnimState:PlayAnimation("sporecloud_base_pst")
    end)
    inst:DoTaskInTime(0.65, inst.Remove)
    return inst
end
local function m7floorfn()
    return m7ground(0.3)
end
local function m7warnfn()
    return m7ground(0.13)
end
local function m7dustfn()
    local inst = visual("sporecloud", "sporecloud", "sporecloud_loop")
    inst.AnimState:SetScale(0.4, 0.4)
    inst.AnimState:SetMultColour(1, 1, 1, 0.85)
    inst.AnimState:SetLayer(LAYER_BACKGROUND)
    inst.AnimState:SetSortOrder(3)
    m7details(inst, { { "mushroom_spore", "mushroom_spore", "flight_cycle", 0, 0.3, 0, 0.45, 0.6 } })
    if TheWorld.ismastersim then
        inst:DoTaskInTime(0.5, function()
            inst.AnimState:PlayAnimation("sporecloud_pst")
        end)
    end
    return m7passive(inst, 0.95)
end
local function m7bloomfn()
    local inst = visual("mushroombomb", "mushroombomb", "explode")
    inst.AnimState:PlayAnimation("explode")
    inst.AnimState:SetScale(0.8, 0.8)
    inst.AnimState:SetMultColour(1, 1, 1, 1)
    m7details(inst, {
        { "mushroom_spore", "mushroom_spore", "cough_out", 0.6, 0.2, 0, 0.65, 0.8 },
        { "mushroom_spore", "mushroom_spore_red", "flight_cycle", -0.6, 0.5, 0.2, 0.55, 0.7 },
        { "mushroom_spore", "mushroom_spore_blue", "flight_cycle", 0.2, 0.9, -0.3, 0.45, 0.6 },
    })
    return m7passive(inst, 0.55)
end
local function m7plumefn()
    local inst = visual("sporecloud", "sporecloud", "sporecloud_loop")
    inst.AnimState:SetScale(0.65, 0.65)
    inst.AnimState:SetMultColour(1, 1, 1, 1)
    inst.AnimState:SetLayer(LAYER_BACKGROUND)
    inst.AnimState:SetSortOrder(3)
    m7details(inst, {
        { "sporecloud", "sporecloud", "sporecloud_overlay_loop", 1.2, 0.2, 0, 0.7, 0.35 },
        { "sporecloud", "sporecloud", "sporecloud_overlay_loop", -1.2, 0.4, 0, 0.65, 0.3 },
        { "mushroom_spore", "mushroom_spore_red", "cough_out", 0.6, 1, 0.6, 0.8, 0.75 },
        { "mushroom_spore", "mushroom_spore_blue", "cough_out", -0.6, 1.4, -0.6, 0.65, 0.6 },
    })
    if TheWorld.ismastersim then
        inst:DoTaskInTime(0.85, function()
            inst.AnimState:PlayAnimation("sporecloud_pst")
        end)
    end
    return m7passive(inst, 1.4)
end
local function m7sproutfn()
    local inst = visual("mushroomsprout", "mushroomsprout_upg_build", "shroom_pre")
    inst.AnimState:SetScale(0.28, 0.28)
    inst.AnimState:SetMultColour(1, 1, 1, 0.6)
    inst.AnimState:HideSymbol("trunk")
    m7details(inst, { { "sporecloud", "sporecloud", "sporecloud_overlay_loop", 0, 0.2, 0, 0.45, 0.22 } })
    if TheWorld.ismastersim then
        inst:DoTaskInTime(0.7, function()
            inst.AnimState:PlayAnimation("fall")
        end)
    end
    return m7passive(inst, 1.8)
end

return Prefab("asc_ts_m7_dust", m7dustfn, assets),
    Prefab("asc_ts_m7_bloom", m7bloomfn, assets),
    Prefab("asc_ts_m7_plume", m7plumefn, assets),
    Prefab("asc_ts_m7_sprout", m7sproutfn, assets),
    Prefab("asc_ts_m7_flow", m7flowfn, assets),
    Prefab("asc_ts_m7_floor", m7floorfn, assets),
    Prefab("asc_ts_m7_warn", m7warnfn, assets),
    Prefab("asc_ts_m7_sac", m7sacfn, assets),
    Prefab("asc_ts_sac", sacfn, assets),
    Prefab("asc_ts_puff", puffn, assets),
    Prefab("asc_ts_base", basefn, assets),
    Prefab("asc_ts_echo", echofn, assets),
    Prefab("asc_ts_wall", wallfn, assets)
