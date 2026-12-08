-- Art-only wrappers: no native workable, loot, AI, Physics or attack.
local assets = {}
for _, name in ipairs({
    "rock",
    "ground_chunks_breaking",
    "bearger_ground_fx",
    "bearger_ring_fx",
    "bearger/asc_bearger_c1",
    "bearger/asc_bearger_c3",
    "bearger/asc_bearger_m7",
    "sand_spike",
    "cavein_debris_fx",
    "cavein_dust_fx",
    "structure_collapse_fx",
    "farm_soil_debris",
    "farm_soil",
    "shovel_dirt",
    "sinkhole_spawn_fx",
    "sand_splash_fx",
    "round_puff_fx",
}) do
    assets[#assets + 1] = Asset("ANIM", "anim/" .. name .. ".zip")
end
local function make(bank, build, clip, ttl, ground, rate)
    return function()
        local i = CreateEntity()
        i.entity:AddTransform()
        i.entity:AddAnimState()
        i.entity:AddNetwork()
        i:AddTag("FX")
        i:AddTag("NOCLICK")
        i.persists = false
        i.AnimState:SetBank(bank)
        i.AnimState:SetBuild(build)
        i.AnimState:PlayAnimation(clip)
        i.AnimState:SetDeltaTimeMultiplier(rate or 1)
        if bank == "farm_soil_debris" then
            i.AnimState:OverrideSymbol("soil01", "farm_soil", "soil01")
        end
        if bank == "rock" or bank == "sand_spike" then
            i.entity:AddDynamicShadow()
            i.DynamicShadow:SetSize(1.9, 0.65)
            i.AnimState:SetAddColour(0.05, 0.025, 0.01, 0)
            i.AnimState:SetFinalOffset(1)
        end
        if ground then
            i.AnimState:SetOrientation(ANIM_ORIENTATION.OnGround)
            i.AnimState:SetLayer(LAYER_BACKGROUND)
            i.AnimState:SetSortOrder(3)
        end
        i:DoTaskInTime(0.12, function(v)
            if v:IsValid() then
                print(
                    "[ASC_BEARGER_M7_FX_LOAD]",
                    TheWorld.ismastersim and "server" or "client",
                    bank,
                    clip,
                    v.AnimState:GetCurrentAnimationFrame(),
                    v.AnimState:GetCurrentAnimationLength()
                )
            end
        end)
        i.entity:SetPristine()
        if not TheWorld.ismastersim then
            return i
        end
        i:DoTaskInTime(ttl - 0.25, function(v)
            v:DoPeriodicTask(0.05, function(w)
                w._m7_fade = (w._m7_fade or 1) - 0.2
                local c = w._m7_colour or { 1, 0.88, 0.7, 1 }
                w.AnimState:SetMultColour(c[1], c[2], c[3], c[4] * math.max(0, w._m7_fade))
            end)
        end)
        i:DoTaskInTime(ttl, i.Remove)
        return i
    end
end
return Prefab("asc_bearger_m7_plate", make("rock", "rock", "asc_bearger_m7_heave", 1.35, false), assets),
    Prefab("asc_bearger_m7_shear", make("sand_spike", "sand_spike", "asc_bearger_m7_shear", 1.35, false), assets),
    Prefab("asc_bearger_m7_chunks", make("ground_breaking", "ground_chunks_breaking", "idle", 0.7, false), assets),
    Prefab("asc_bearger_m7_dust", make("bearger_ground_fx", "bearger_ground_fx", "idle", 0.65, false), assets),
    Prefab("asc_bearger_m7_air", make("bearger_ring_fx", "bearger_ring_fx", "asc_bearger_c3_air", 0.9, true), assets),
    Prefab("asc_bearger_m7_fall", make("cavein_debris_fx", "cavein_debris_fx", "anim", 1.1, false, 1.5), assets),
    Prefab("asc_bearger_m7_haze", make("cavein_dust_fx", "cavein_dust_fx", "dust_low", 1.2, false, 1.6), assets),
    Prefab(
        "asc_bearger_m7_collapse",
        make("collapse", "structure_collapse_fx", "collapse_large", 1.05, false, 1.5),
        assets
    ),
    Prefab("asc_bearger_m7_soil", make("farm_soil_debris", "farm_soil_debris", "f2_pre", 0.65, false, 1.2), assets),
    Prefab("asc_bearger_m7_dig", make("shovel_dirt", "shovel_dirt", "anim", 0.55, false), assets),
    Prefab("asc_bearger_m7_rift", make("sinkhole_spawn_fx", "sinkhole_spawn_fx", "idle3", 0.9, false), assets),
    Prefab("asc_bearger_m7_splash", make("sand_splash_fx", "sand_splash_fx", "idle", 0.8, false, 1.3), assets),
    Prefab("asc_bearger_m7_puff", make("round_puff_fx", "round_puff_fx", "puff_hi", 0.6, false), assets)
