-- Ascension prefab: ascension_player_glow  (optional fixed warm player light)
--
-- A Mod-owned, NETWORKED light entity that the player component parents to the
-- player. It is intentionally SEPARATE from the player's own `inst.Light` (the
-- official electrocute/ghost light): the Mod NEVER mutates an innate or
-- third-party light. Clients render this entity; it carries NO functionality on
-- the client (no components, no authority).
--
-- Contract:
--   * fixed warm colour, radius <= 2.5, intensity 0.6  (see
--     ascension.engine.player_options.GLOW / MAX_GLOW_RADIUS);
--   * no netvars are allocated (nothing needs syncing beyond the spawn/parent),
--     so there are no "dirty" args to broadcast;
--   * persists = false and it is removed by its owner on off / ghost / migration;
--   * it grants NO invincibility / night-damage immunity - it is only a light.
--
-- REGISTERING the file (RegisterPrefabFiles / PrefabFiles) is deliberately NOT
-- done here: it belongs to the NEXT integration job that is allowed to edit
-- modmain.lua. Until then SpawnPrefab("ascension_player_glow") returns nil and the
-- player component stays a safe no-op.

local assets = {}

local RADIUS = 2.0
local FALLOFF = 0.9
local INTENSITY = 0.6
local R, G, B = 1.0, 0.80, 0.55

local function fn()
    local inst = CreateEntity()

    inst.entity:AddTransform()
    inst.entity:AddLight()
    inst.entity:AddNetwork()

    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst:AddTag("DECOR")
    inst:AddTag("ascension_glow")

    -- Fixed warm light; configured on EVERY peer (before SetPristine) so a
    -- remote client renders the same values without any netvar.
    inst.Light:SetColour(R, G, B)
    inst.Light:SetRadius(RADIUS)
    inst.Light:SetFalloff(FALLOFF)
    inst.Light:SetIntensity(INTENSITY)
    inst.Light:Enable(true)

    inst.entity:SetPristine()

    if not TheWorld.ismastersim then
        return inst
    end

    -- No authoritative behaviour and no persistence: the owning player component
    -- controls the lifetime explicitly.
    inst.persists = false

    return inst
end

return Prefab("ascension_player_glow", fn, assets)
