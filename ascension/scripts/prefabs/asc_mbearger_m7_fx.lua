local specs = {
    ridge = { "sharkboi_icespike", "spike4_med" },
    terminal = { "moonrock_shell", "full" },
    front = { "gridicecrack", "right", true, nil, "gridplacer" },
    scar = { "reticuleline2", "idle", true, 0.62 },
    hint = { "reticuleline2", "idle", true },
    burst = { "merm_lunar_spike_fx", "idle", false, 0.40 },
    dust = { "bearger_ring_fx", "idle", true, 0.56 },
    rubble = { "ice_debris", "degrade_fx1", false, 0.62 },
    flash = { "fx_ice_crackleandpop", "pop", false, 0.60 },
    crest = { "fx_ice_crackleandpop", "crackle" },
    sign = { "reticuleaoe", "idle_small", true },
    rim = { "reticuleaoe", "idle", true },
    frost = { "ice_puddle", "ice_puddle", true },
    groundbreak = { "ground_chunks_breaking", "idle", true, 0.47, "ground_breaking" },
    plume = { "cavein_dust_fx", "dust_high", false, 1.63 },
    shellbreak = { "moon_device_break", "stage1_break", false, 0.85 },
    fault = { "reticuleline2", "idle", true, 0.54 },
    sink = { "sinkhole_spawn_fx", "idle1", true, 1.31 },
    surge = { "moon_fissure_fx", "crack_open", false, 0.64 },
    calving = { "sharkboi_icespike", "spike4_med", false, 0.90 },
    avalanche = { "structure_collapse_fx", "collapse_large", false, 1.27, "collapse" },
    snow = { "deer_ice_flakes", "idle", false, 1.03 },
}

local function make(name, def)
    return Prefab("asc_mbearger_m7_" .. name, function()
        local inst = CreateEntity()
        inst.entity:AddTransform()
        inst.entity:AddAnimState()
        inst.entity:AddNetwork()
        inst:AddTag("asc_mbearger_m7_resource")
        inst:AddTag("FX")
        inst:AddTag("NOCLICK")
        inst.AnimState:SetBank(def[5] or def[1])
        inst.AnimState:SetBuild(def[1])
        inst.AnimState:PlayAnimation(def[2], def[4] == nil)
        inst.AnimState:SetLightOverride(name == "dust" and 0.30 or 0.82)
        if name ~= "dust" then
            inst.AnimState:SetBloomEffectHandle("shaders/anim.ksh")
        end
        if def[3] then
            inst.AnimState:SetOrientation(ANIM_ORIENTATION.OnGround)
            inst.AnimState:SetLayer(LAYER_BACKGROUND)
            inst.AnimState:SetSortOrder(name == "front" and 5 or 2)
        end
        inst.entity:SetPristine()
        if not TheWorld.ismastersim then
            return inst
        end
        inst.persists = false
        if def[4] then
            inst:DoTaskInTime(def[4], inst.Remove)
        end
        return inst
    end, { Asset("ANIM", "anim/" .. def[1] .. ".zip") })
end

local prefabs = {}
for name, def in pairs(specs) do
    prefabs[#prefabs + 1] = make(name, def)
end
return unpack(prefabs)
