-- Original, bounded M7 and meteor visuals. No native attack prefab side effects.
local assets = {
    Asset("ANIM", "anim/antlion_sinkhole.zip"),
    Asset("ANIM", "anim/meteor.zip"),
    Asset("ANIM", "anim/warning_shadow.zip"),
    Asset("ANIM", "anim/meteor_shadow.zip"),
    Asset("ANIM", "anim/sand_puff.zip"),
    Asset("ANIM", "anim/teleport_sand_fx.zip"),
    Asset("ANIM", "anim/sinkhole_spawn_fx.zip"),
    Asset("ANIM", "anim/cavein_debris_fx.zip"),
    Asset("ANIM", "anim/ground_chunks_breaking.zip"),
    Asset("ANIM", "anim/bearger_ring_fx.zip"),
    Asset("ANIM", "anim/mining_fx.zip"),
    Asset("ANIM", "anim/sand_splash_fx.zip"),
    Asset("ANIM", "anim/sand_block.zip"),
    Asset("ANIM", "anim/sand_spike.zip"),
}
local function make(bank, build, anim)
    local i = CreateEntity()
    i.entity:AddTransform()
    i.entity:AddAnimState()
    i.entity:AddSoundEmitter()
    i.entity:AddNetwork()
    i.AnimState:SetBank(bank)
    i.AnimState:SetBuild(build)
    i.AnimState:PlayAnimation(anim, true)
    i:AddTag("asc_al_resource")
    i.persists = false
    return i
end
local function crack(source)
    local i = make("sinkhole", "antlion_sinkhole", "idle")
    i.Transform:SetEightFaced()
    i.AnimState:SetOrientation(ANIM_ORIENTATION.OnGround)
    i.AnimState:SetLayer(LAYER_BACKGROUND)
    i.AnimState:SetSortOrder(2)
    i.AnimState:SetScale(source and 0.38 or 1.2, source and 0.38 or 1.2)
    i.AnimState:OverrideSymbol("cracks1", "antlion_sinkhole", "cracks_pre1")
    if source then
        i:AddTag("object")
    else
        i:AddTag("FX")
        i:AddTag("NOCLICK")
    end
    i.entity:SetPristine()
    if not TheWorld.ismastersim then
        return i
    end
    i.Close = function(e)
        if e._asc_al_closed then
            return
        end
        e._asc_al_closed = true
        e:AddTag("notarget")
        e:AddTag("NOCLICK")
        local start = GetTime()
        local t
        t = e:DoPeriodicTask(FRAMES, function()
            local a = math.max(0, 1 - (GetTime() - start) / 0.4)
            e.AnimState:SetMultColour(1, 1, 1, a)
            if a <= 0 then
                t:Cancel()
                e:Remove()
            end
        end)
    end
    i.Break = i.Close
    if source then
        i:AddComponent("inspectable")
        i:AddComponent("health")
        i:AddComponent("combat")
        i.components.health:SetMaxHealth(68)
        i.components.health.nofadeout = true
        i.components.health.canheal = false
        i.components.combat:SetDefaultDamage(0)
        i._asc_al_ready = true
        i:ListenForEvent("death", function(e)
            if e._asc_al_broken then
                e._asc_al_broken(e)
            end
            e:Close()
        end)
    end
    i:DoTaskInTime(source and 22 or 12, function(e)
        e:Close()
    end)
    return i
end
local function meteor()
    local i = make("warning_shadow", "meteor_shadow", "idle")
    i:AddTag("FX")
    i:AddTag("NOCLICK")
    i.AnimState:SetFinalOffset(3)
    i.AnimState:SetMultColour(1, 1, 1, 0.7)
    i.entity:SetPristine()
    if not TheWorld.ismastersim then
        return i
    end
    i.Break = i.Remove
    i:DoTaskInTime(1.6, i.Remove)
    return i
end
-- Own pure network FX instead of native prefabs with collision or side effects.
local function effect(bank, build, anim, ttl, splash)
    return function()
        local i = make(bank, build, anim)
        i.AnimState:PlayAnimation(anim, false)
        i.AnimState:SetLayer(LAYER_WORLD)
        i.AnimState:SetSortOrder(0)
        if bank == "bearger_ring_fx" then
            i.AnimState:SetOrientation(ANIM_ORIENTATION.OnGround)
            i.AnimState:SetLayer(LAYER_BACKGROUND)
            i.AnimState:SetSortOrder(3)
        end
        if splash then
            i.AnimState:OverrideSymbol("sand_splash", "sand_splash_fx", "sand_splash")
        end
        i:AddTag("FX")
        i:AddTag("NOCLICK")
        i.entity:SetPristine()
        if not TheWorld.ismastersim then
            return i
        end
        i.Break = i.Remove
        i.Close = i.Remove
        i:ListenForEvent("animover", i.Remove)
        i:DoTaskInTime(ttl, i.Remove)
        return i
    end
end
local function sandstone(tall)
    local bank = tall and "sand_spike" or "sand_block"
    local prefix = tall and "tall" or "block"
    local i = make(bank, bank, prefix .. "_pre")
    i.AnimState:OverrideSymbol("sand_splash", "sand_splash_fx", "sand_splash")
    i.AnimState:SetLayer(LAYER_WORLD)
    i.AnimState:SetSortOrder(0)
    i:AddTag("FX")
    i:AddTag("NOCLICK")
    i.entity:SetPristine()
    if not TheWorld.ismastersim then
        return i
    end
    i.Close = function(e)
        if e._asc_al_closed then
            return
        end
        e._asc_al_closed = true
        e.AnimState:PlayAnimation(prefix .. "_break")
        e:DoTaskInTime(1, e.Remove)
    end
    i.Break = i.Close
    i:DoTaskInTime(0.12, function(e)
        if e._asc_al_closed then
            return
        end
        e.AnimState:PlayAnimation(prefix .. "_pst")
        -- Preserve the full native rise before the authored break animation.
        e:DoTaskInTime((tall and 26 or 42) * FRAMES, function(w)
            w:Close()
        end)
    end)
    i:DoTaskInTime(2.6, i.Remove)
    return i
end
return Prefab("asc_al_m7_slab", function()
    return sandstone(false)
end, assets),
    Prefab("asc_al_m7_spall", function()
        return sandstone(true)
    end, assets),
    Prefab("asc_al_m7_puff", effect("sand_puff", "sand_puff", "forage_out", 0.8), assets),
    Prefab("asc_al_m7_portal_in", effect("teleport_sand_fx", "teleport_sand_fx", "portal_in", 1.2, true), assets),
    Prefab("asc_al_m7_portal_out", effect("teleport_sand_fx", "teleport_sand_fx", "portal_out", 1.2, true), assets),
    Prefab("asc_al_m7_burst1", effect("sinkhole_spawn_fx", "sinkhole_spawn_fx", "idle1", 1.4), assets),
    Prefab("asc_al_m7_burst2", effect("sinkhole_spawn_fx", "sinkhole_spawn_fx", "idle2", 1.3), assets),
    Prefab("asc_al_m7_burst3", effect("sinkhole_spawn_fx", "sinkhole_spawn_fx", "idle3", 1), assets),
    Prefab("asc_al_m7_debris", effect("cavein_debris_fx", "cavein_debris_fx", "anim", 1.6), assets),
    Prefab("asc_al_m7_chunks", effect("ground_breaking", "ground_chunks_breaking", "idle", 0.6), assets),
    Prefab("asc_al_m7_ring", effect("bearger_ring_fx", "bearger_ring_fx", "idle", 0.7), assets),
    Prefab("asc_al_m7_chips", effect("mining_fx", "mining_fx", "anim", 0.6), assets),
    Prefab("asc_al_m7_source", function()
        return crack(true)
    end, assets),
    Prefab("asc_al_m7_mark", function()
        return crack(false)
    end, assets),
    Prefab("asc_al_meteor", meteor, assets)
