-- Dedicated art-only network entities. No native prefab logic is inherited.
local G = rawget(_G, "GLOBAL") or _G
local specs = {
    spike = { "deerclops_icespike", "deerclops_icespike", "spike_big1" },
    ring = { "deer_ice_circle", "deer_ice_circle", "pre" },
    charge = { "deer_ice_charge", "deer_ice_charge", "loop" },
    burst = { "deer_ice_burst", "deer_ice_burst", "loop" },
    flakes = { "deer_ice_flakes", "deer_ice_flakes", "pre" },
    frost = { "deer_ice_fx", "deer_ice_fx", "pre" },
    crack = { "fx_ice_crackleandpop", "fx_ice_crackleandpop", "crackle" },
    debris = { "ice_debris", "ice_debris", "degrade_fx1" },
    snow = { "splash", "splash_snow", "idle" },
}
local out = {}
for key, s in pairs(specs) do
    local function fn()
        local inst = G.CreateEntity()
        inst.entity:AddTransform()
        inst.entity:AddAnimState()
        inst.entity:AddNetwork()
        inst:AddTag("FX")
        inst:AddTag("NOCLICK")
        inst:AddTag("NOBLOCK")
        inst.persists = false
        if key == "spike" then
            inst.Transform:SetFourFaced()
        end
        inst.AnimState:SetBank(s[1])
        inst.AnimState:SetBuild(s[2])
        inst.AnimState:PlayAnimation(s[3], key == "charge")
        if key == "ring" or key == "crack" or key == "frost" then
            inst.AnimState:SetOrientation(G.ANIM_ORIENTATION.OnGround)
            inst.AnimState:SetLayer(G.LAYER_BACKGROUND)
            inst.AnimState:SetSortOrder(2)
        end
        inst.AnimState:SetMultColour(0.65, 0.88, 1, key == "frost" and 0.20 or (key == "flakes" and 0.45 or 0.8))
        inst.entity:SetPristine()
        if not G.TheWorld.ismastersim then
            return inst
        end
        inst:DoTaskInTime(2.5, inst.Remove)
        return inst
    end
    out[#out + 1] = G.Prefab("asc_deer_m7_" .. key, fn, { G.Asset("ANIM", "anim/" .. s[2] .. ".zip") })
end
-- P3 only: original attack ice build, four native silhouettes, solid opacity.
local function final_ice(variation, bud)
    local function fn()
        local inst = G.CreateEntity()
        inst.entity:AddTransform()
        inst.entity:AddAnimState()
        inst.entity:AddNetwork()
        inst.Transform:SetFourFaced()
        inst:AddTag("FX")
        inst:AddTag("NOCLICK")
        inst:AddTag("NOBLOCK")
        inst.persists = false
        inst.AnimState:SetBank("deerclops_icespike")
        inst.AnimState:SetBuild("deerclops_icespike")
        inst.AnimState:PlayAnimation(
            bud and "asc_deer_m7_final_bud" or ("asc_deer_m7_final_ice" .. variation),
            bud == true
        )
        inst.AnimState:SetMultColour(1, 1, 1, bud and 0.60 or 1)
        inst.AnimState:SetLightOverride(bud and 0.05 or 0.18)
        inst.entity:SetPristine()
        if not G.TheWorld.ismastersim then
            return inst
        end
        inst:DoTaskInTime(2.5, inst.Remove)
        return inst
    end
    return G.Prefab(
        bud and "asc_deer_m7_final_bud" or ("asc_deer_m7_final_ice" .. variation),
        fn,
        { G.Asset("ANIM", "anim/deerclops_icespike.zip"), G.Asset("ANIM", "anim/deerclops/asc_deer_m7_ice.zip") }
    )
end
for i = 1, 4 do
    out[#out + 1] = final_ice(i, false)
end
out[#out + 1] = final_ice(1, true)
return unpack(out)
