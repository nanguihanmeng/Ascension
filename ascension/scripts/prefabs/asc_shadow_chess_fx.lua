local assets = {
    Asset("ANIM", "anim/sand_puff.zip"),
    Asset("ANIM", "anim/shadow_thrall_projectile_fx.zip"),
    Asset("ANIM", "anim/shadow_bishop_fx.zip"),
    Asset("ANIM", "anim/shadowrift_portal.zip"),
    Asset("ANIM", "anim/shadow_teleport.zip"),
    Asset("ANIM", "anim/shadow_pillar_fx.zip"),
    Asset("ANIM", "anim/nightmare_crack_ruins_fx.zip"),
    Asset("ANIM", "anim/shadow_fire_fx.zip"),
    Asset("ANIM", "anim/statue_ruins_fx.zip"),
    Asset("ANIM", "anim/rock_ruins.zip"),
    Asset("ANIM", "anim/puff_spawning.zip"),
    Asset("ANIM", "anim/round_puff_fx.zip"),
    Asset("ANIM", "anim/inventory_fx_shadow.zip"),
    Asset("ANIM", "anim/cane_shadow_fx.zip"),
    Asset("ANIM", "anim/shadow_breath.zip"),
    Asset("ANIM", "anim/saddle_shadow_tracks.zip"),
    Asset("ANIM", "anim/daywalker_swipe_fx.zip"),
    Asset("ANIM", "anim/sharkboi_swipe_fx.zip"),
    Asset("ANIM", "anim/impact.zip"),
    Asset("ANIM", "anim/merm_shadow_fx.zip"),
    Asset("ANIM", "anim/shadow_thrall_parasite_transition_fx.zip"),
    Asset("ANIM", "anim/abigail_attack_fx_shadow_build.zip"),
    Asset("ANIM", "anim/ground_chunks_breaking.zip"),
    Asset("ANIM", "anim/rhino_impact.zip"),
    Asset("ANIM", "anim/cavein_debris_fx.zip"),
    Asset("ANIM", "anim/bearger_ground_fx.zip"),
    Asset("ANIM", "anim/portal_debris.zip"),
    Asset("ANIM", "anim/turf_smoke_fx.zip"),
}

local function make(name, bank, clip, ground, lifetime, loop, next_clip, build)
    return Prefab("asc_shadow_chess_" .. name, function()
        local inst = CreateEntity()
        inst.entity:AddTransform()
        if name == "rookless_claw" or name == "knight_outer_edge" or name == "knight_kick_edge" then
            inst.Transform:SetEightFaced()
        end
        inst.entity:AddAnimState()
        inst.entity:AddNetwork()
        inst.entity:SetCanSleep(false)
        inst:AddTag("FX")
        inst:AddTag("NOCLICK")
        inst:AddTag("asc_shadow_chess_fx")
        inst.AnimState:SetBank(bank)
        inst.AnimState:SetBuild(build or bank)
        inst.AnimState:PlayAnimation(clip, loop == true)
        if name == "bishop_front" or name == "bishop_crest" then
            inst.AnimState:SetFinalOffset(1)
            inst.AnimState:SetLightOverride(0.9)
            inst.AnimState:SetMultColour(0.64, 0.88, 1, 0.95)
            inst.AnimState:SetAddColour(0.22, 0.46, 0.60, 0)
        elseif name == "bishop_clear_front" then
            inst.AnimState:SetFinalOffset(3)
            inst.AnimState:SetLightOverride(1)
            inst.AnimState:SetMultColour(0.75, 0.95, 1, 1)
            inst.AnimState:SetAddColour(0.37, 0.65, 0.77, 0)
        end
        if name == "lifted_hoof" then
            inst.AnimState:OverrideSymbol("footprint_1", bank, "swap_footprint1")
        end
        if next_clip then
            inst.AnimState:PushAnimation(next_clip, true)
        end
        if ground then
            inst.AnimState:SetOrientation(ANIM_ORIENTATION.OnGround)
            inst.AnimState:SetLayer(LAYER_WORLD_BACKGROUND)
            inst.AnimState:SetSortOrder(3)
            inst.AnimState:SetLightOverride(0.7)
        elseif name:sub(1, 5) == "solo_" then
            inst.AnimState:SetFinalOffset(2)
            inst.AnimState:SetLightOverride(0.86)
        elseif name == "knight_outer_edge" or name == "knight_kick_edge" then
            inst.AnimState:SetFinalOffset(2)
            inst.AnimState:SetLightOverride(0.9)
        elseif
            name == "feather"
            or name == "shore"
            or name == "plume"
            or name == "spark"
            or name == "return_fold"
            or name == "fold_hit"
            or name == "rookless_claw"
        then
            inst.AnimState:SetFinalOffset(1)
            inst.AnimState:SetLightOverride(0.8)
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

local ROCK, SPARK, PLUME, SMOKE = "fx/debris_rock.tex", "fx/spark.tex", "fx/petal.tex", "fx/animsmoke.tex"
local SHADER = "shaders/vfx_particle_reveal.ksh"
local AIR, ADD = "shaders/vfx_particle.ksh", "shaders/vfx_particle_add.ksh"
local particle_assets = {
    Asset("IMAGE", ROCK),
    Asset("IMAGE", SPARK),
    Asset("IMAGE", PLUME),
    Asset("IMAGE", SMOKE),
    Asset("SHADER", SHADER),
    Asset("SHADER", AIR),
    Asset("SHADER", ADD),
}
local tiles = { [ROCK] = { 4, 2, AIR }, [SPARK] = { 4, 1, ADD }, [PLUME] = { 8, 1, AIR }, [SMOKE] = { 1, 1, SHADER } }
local VIOLET, AMBER, BLUE = { 0.78, 0.39, 1 }, { 1, 0.64, 0.28 }, { 0.65, 0.86, 1 }
local INK = { 0.25, 0.16, 0.32 }

local function knot()
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddAnimState()
    inst.entity:AddNetwork()
    inst.entity:SetCanSleep(false)
    inst:AddTag("asc_shadow_chess_fx")
    inst.AnimState:SetBank("shadow_bishop_fx")
    inst.AnimState:SetBuild("shadow_bishop_fx")
    inst.AnimState:SetLightOverride(0.9)
    inst.AnimState:SetMultColour(0.87, 0.70, 1, 1)
    inst.AnimState:SetAddColour(0.28, 0.17, 0.48, 0)
    inst.AnimState:PlayAnimation("asc_bishop_solo_knot", true)
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end
    inst.persists = false
    inst:AddComponent("health")
    inst.components.health:SetMaxHealth(1)
    inst.components.health.nofadeout = true
    inst:AddComponent("combat")
    inst:DoTaskInTime(2, inst.Remove)
    return inst
end

local function burst(name, texture, tint, bright, haze, size, spread, travel, lift, glow)
    local key = "asc_shadow_chess_sample_" .. name
    local registered
    local function emitter(effect, index, tex, colour, count, scale, additive)
        local envelope = key .. index
        local life = index == 0 and 0.22 or 0.42
        local tile = tiles[tex]
        if not registered then
            local r, g, b = unpack(colour)
            EnvelopeManager:AddColourEnvelope(envelope, {
                { 0, { r, g, b, 0.5 } },
                { 0.16, { r, g, b, 0.92 } },
                { 0.58, { r * 0.8, g * 0.8, b * 0.8, 0.55 } },
                { 1, { r * 0.45, g * 0.45, b * 0.45, 0 } },
            })
            EnvelopeManager:AddVector2Envelope(envelope .. "_scale", {
                { 0, { scale * 0.5, scale * 0.5 } },
                { 0.28, { scale, scale } },
                { 1, { scale * (additive and 0.38 or 1.25), scale * (additive and 0.38 or 1.25) } },
            })
        end
        effect:SetRenderResources(index, tex, tile[3])
        effect:SetMaxNumParticles(index, count)
        effect:SetMaxLifetime(index, life)
        effect:SetColourEnvelope(index, envelope)
        effect:SetScaleEnvelope(index, envelope .. "_scale")
        effect:SetRotationStatus(index, true)
        effect:SetUVFrameSize(index, 1 / tile[1], 1 / tile[2])
        effect:SetSortOffset(index, index == 0 and 2 or 0)
        effect:SetKillOnEntityDeath(index, true)
        effect:SetBlendMode(index, additive and BLENDMODE.AlphaAdditive or BLENDMODE.AlphaBlended)
        return life
    end
    return Prefab(key, function()
        local inst = CreateEntity()
        inst.entity:AddTransform()
        inst.entity:AddNetwork()
        inst:AddTag("FX")
        inst:AddTag("NOCLICK")
        inst:AddTag("asc_shadow_chess_fx")
        inst.entity:SetCanSleep(false)
        inst.entity:SetPristine()
        if TheWorld.ismastersim then
            inst.persists = false
            inst:DoTaskInTime(0.48, inst.Remove)
        end
        if TheNet:IsDedicated() then
            return inst
        end
        local effect = inst.entity:AddVFXEffect()
        effect:InitEmitters(haze > 0 and 2 or 1)
        local flash = emitter(effect, 0, texture, tint, bright, size, glow)
        local smoke = haze > 0 and emitter(effect, 1, SMOKE, INK, haze, size * 1.45, false)
        registered = true
        effect:SetRadius(0, 2.8)
        local emitted
        -- The renderer emits after the network transform arrives. Each anchor emits once.
        EmitterManager:AddEmitter(inst, nil, function()
            if emitted then
                return
            end
            emitted = true
            local a = -inst.Transform:GetRotation() / RADIANS
            local dx, dz = math.cos(a), math.sin(a)
            for layer = 0, haze > 0 and 1 or 0 do
                local count, life = layer == 0 and bright or haze, layer == 0 and flash or smoke
                local tile = tiles[layer == 0 and texture or SMOKE]
                for i = 1, count do
                    local t = (i - 0.5) / count
                    local rad = t * math.pi * 2
                    local x, z = math.cos(rad), math.sin(rad)
                    local force = 0.012 + 0.025 * t
                    effect:AddRotatingParticleUV(
                        layer,
                        life * (0.72 + 0.28 * t),
                        x * spread,
                        0.12 + lift * t,
                        z * spread,
                        dx * travel + x * force,
                        (layer == 0 and 0.026 or 0.012) * t,
                        dz * travel + z * force,
                        i * 137.5,
                        1.25 * (1 - 2 * t),
                        (i % tile[1]) / tile[1],
                        (math.floor(i / tile[1]) % tile[2]) / tile[2]
                    )
                end
            end
        end)
        return inst
    end, particle_assets)
end

return burst("rook_wake", ROCK, VIOLET, 5, 2, 0.33, 0.22, 0.063, 0.18, false),
    burst("rook_break", ROCK, VIOLET, 15, 3, 0.39, 0.29, 0.038, 0.16, false),
    burst("hoof", SPARK, AMBER, 12, 4, 0.24, 0.23, 0.008, 0.13, true),
    burst("claw", SPARK, AMBER, 9, 4, 0.31, 0.24, 0.058, 0.30, true),
    burst("wing", PLUME, BLUE, 8, 3, 0.32, 0.23, 0.032, 0.30, false),
    burst("wing_edge", SPARK, { 0.63, 0.91, 1 }, 12, 0, 0.30, 0.25, 0.052, 0.18, true),
    burst("fold", PLUME, BLUE, 27, 9, 0.40, 0.31, 0.039, 0.42, false),
    burst("hit", SPARK, { 1, 0.83, 0.66 }, 14, 3, 0.33, 0.22, 0.006, 0.44, true),
    make("feather", "shadow_bishop_fx", "asc_chess_feather_crown", false, 2.5, true),
    make("shore", "shadow_bishop_fx", "asc_chess_feather_scatter", false, 1.56),
    make("dust", "sand_puff", "forage_out", false, 0.7),
    make("impact", "shadow_thrall_projectile_fx", "projectile_impact", false, 0.6),
    make("rift", "shadowrift_portal", "stage_1_pre", true, 1.35, false, "stage_1_loop"),
    make("rift_close", "shadowrift_portal", "disappear", true, 0.85),
    make("vortex", "shadow_teleport", "portal_in", true, 0.82),
    make("ink", "shadow_pillar_fx", "pre", true, 0.58),
    make("crack", "nightmare_crack_ruins_fx", "open_1", true, 0.77, false, "idle_open"),
    make("spark", "shadow_thrall_projectile_fx", "projectile_loop", false, 1.2, true),
    make("plume", "shadow_bishop_fx", "asc_chess_feather_scatter", false, 0.25),
    make("blackflame", "shadow_fire_fx", "anim1", false, 0.43),
    make("outer_spray", "shadow_breath", "idle2", false, 0.25),
    make("shatter", "statue_ruins_fx", "transform_nightmare", false, 0.80),
    make("stone", "rock_ruins", "break_small", false, 0.70),
    make("rook_load", "spawn_fx", "medium", false, 0.85, false, nil, "puff_spawning"),
    make("rook_spray", "round_puff_fx", "puff_sm", false, 0.36),
    make("rook_grit", "sand_puff", "forage_out", false, 1.1, true),
    make("knight_focus", "inventory_fx_shadow", "idle", false, 0.86),
    make("knight_shear", "cane_shadow_fx", "shad1", false, 0.32),
    make("lifted_hoof", "saddle_shadow_tracks", "asc_chess_lifted_hoof", true, 4, true),
    make("rookless_claw", "daywalker_swipe_fx", "atk1", false, 0.37),
    make("knight_outer_edge", "sharkboi_swipe_fx", "atk1", false, 0.31),
    make("knight_kick_edge", "sharkboi_swipe_fx", "atk2", false, 0.34),
    make("bite_hit", "impact", "idle", false, 0.21),
    make("return_gather", "merm_shadow_fx", "spawn_poof", false, 0.65),
    make("return_fold", "shadow_thrall_parasite_transition_fx", "transition", false, 0.8),
    make("fold_hit", "abigail_attack_fx", "attack2_pre", false, 0.29, false, nil, "abigail_attack_fx_shadow_build"),
    make("solo_charge", "round_puff_fx", "puff_sm", false, 0.31),
    make("solo_shear", "ground_breaking", "idle", false, 0.40, false, nil, "ground_chunks_breaking"),
    make("solo_old_seat", "cavein_debris_fx", "asc_rook_seat_eject", false, 0.40),
    make("solo_gate", "bearger_ground_fx", "idle", false, 0.47),
    make("solo_side_seat", "portal_debris", "asc_rook_landing_burst", false, 0.40),
    make("solo_reverse", "turf_smoke_fx", "fx", false, 0.43),
    make("bishop_front", "shadow_bishop_fx", "asc_bishop_solo_front", false, 3.15, true),
    make("bishop_clear_front", "shadow_bishop_fx", "asc_bishop_solo_front", false, 3.15, true),
    make("bishop_crest", "shadow_bishop_fx", "asc_bishop_solo_crest", false, 0.82, false),
    Prefab("asc_shadow_chess_bishop_knot", knot, assets)
