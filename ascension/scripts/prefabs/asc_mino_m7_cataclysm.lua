-- Dedicated render objects. NEVER instantiate native damaging/destructive FX
-- prefabs: only their ANIM banks/builds. All timing/damage belongs to M7.
local assets = {}
for _, name in ipairs({
    "rock_ruins",
    "cavein_boulder",
    "swap_cavein_boulder",
    "cavein_debris_fx",
    "cavein_dust_fx",
    "structure_collapse_fx",
    "bearger_ring_fx",
    "alterguardian_meteor",
    "alterguardian_spike",
    "wagboss_lunar_blast",
    "wagboss_fissure",
    "alterguardian_summon_fx",
}) do
    assets[#assets + 1] = Asset("ANIM", "anim/" .. name .. ".zip")
end
local definitions = {
    slab = { "rock_ruins", "rock_ruins", "fall1", 1.6, 0.65 },
    rubble = { "rock_ruins", "rock_ruins", "break_big", 1.4, 0.7 },
    boulder = { "cavein_boulder", "swap_cavein_boulder", "fall", 1.3, 1.45 },
    debris = { "cavein_debris_fx", "cavein_debris_fx", "anim", 1.6, 1.25 },
    dust = { "cavein_dust_fx", "cavein_dust_fx", "dust_low", 1.7, 2.4 },
    collapse = { "collapse", "structure_collapse_fx", "collapse_large", 1.5, 1.6 },
    ring = { "bearger_ring_fx", "bearger_ring_fx", "idle", 0.8, 1 },
    meteor = { "alterguardian_meteor", "alterguardian_meteor", "meteor_pre", 1.7, 1.4 },
    crystal = { "alterguardian_spike", "alterguardian_spike", "spike_pre", 1.4, 1.1 },
    blast = { "wagboss_lunar_blast", "wagboss_lunar_blast", "blast_01", 1.7, 1.35 },
    fissure = { "wagboss_fissure", "wagboss_fissure", "tile1_pre", 1.8, 1.2 },
    summon = { "alterguardian_summon_fx", "alterguardian_summon_fx", "summon_pre", 1.9, 1.4 },
}
local function make(kind)
    local d = definitions[kind]
    return function()
        local i = CreateEntity()
        i.entity:AddTransform()
        i.entity:AddAnimState()
        i.entity:AddNetwork()
        i:AddTag("FX")
        i:AddTag("NOCLICK")
        i:AddTag("notarget")
        i.persists = false
        i.AnimState:SetBank(d[1])
        i.AnimState:SetBuild(d[2])
        i.AnimState:PlayAnimation(d[3])
        if kind == "slab" then
            i.AnimState:PlayAnimation("fall" .. tostring(i.GUID % 4 + 1))
            i.AnimState:PushAnimation(i.GUID % 4 == 0 and "break_big" or "break_small", false)
        elseif kind == "crystal" then
            i.AnimState:PushAnimation("spike_pst", false)
        elseif kind == "fissure" then
            i.AnimState:PushAnimation("tile1_pst", false)
        elseif kind == "summon" then
            i.AnimState:PushAnimation("summon_pst", false)
        elseif kind == "meteor" then
            i.AnimState:PushAnimation("meteor_pst", false)
        end
        i.Transform:SetScale(d[5], d[5], d[5])
        if kind == "ring" or kind == "fissure" then
            i.AnimState:SetOrientation(ANIM_ORIENTATION.OnGround)
            i.AnimState:SetLayer(LAYER_WORLD_BACKGROUND)
            i.AnimState:SetSortOrder(4)
        end
        -- Dust is a translucent local volume, never a full-screen overlay.
        if kind == "dust" then
            i.AnimState:SetMultColour(0.9, 0.75, 0.55, 0.48)
        elseif kind == "crystal" or kind == "fissure" or kind == "blast" or kind == "summon" then
            i.AnimState:SetMultColour(1, 0.78, 0.45, 0.85)
            i.AnimState:SetLightOverride(0.7)
        else
            i.AnimState:SetMultColour(1, 1, 1, 0.9)
        end
        i.entity:SetPristine()
        if not TheWorld.ismastersim then
            return i
        end
        i:DoTaskInTime(d[4], i.Remove)
        return i
    end
end
local prefabs = {}
for kind in pairs(definitions) do
    prefabs[#prefabs + 1] = Prefab("asc_mino_m7_" .. kind .. "_fx", make(kind), assets)
end
return unpack(prefabs)
