-- Module: ascension.engine.simulation_registration
-- Responsibility: Install authoritative world, Boss, ordinary and player hooks.
-- Context: server
-- Exports: install
-- Owns: authoritative postinit callbacks for world, Boss, ordinary creatures and players.

local M = {}

local function boss_wanted(config)
    return config.boss_growth == true or config.multiplayer_scaling == true or config.bonus_rewards == true
end

local function attach_boss(inst, prefab, api)
    if not api.server_sim() or inst == nil or inst.components == nil then
        return
    end
    if inst.components.ascension_boss == nil then
        inst:AddComponent("ascension_boss")
    end
    local component = inst.components.ascension_boss
    if component ~= nil and component.Setup ~= nil then
        component:Setup(prefab)
    end
end

local function install_bosses(runtime, api, config)
    api.set_phase("boss-component-postinits")
    if not boss_wanted(config) then
        return
    end
    for _, prefab in ipairs(runtime.registry.boss_prefabs()) do
        api.add_prefab(prefab, function(inst)
            attach_boss(inst, prefab, api)
        end)
        api.note_registration()
    end
end

local function install_world(api, config, resolution)
    api.set_phase("world-postinit")
    api.add_prefab("world", function(inst)
        if not api.server_sim() or inst == nil or inst.components == nil then
            return
        end
        if inst.components.ascension_world == nil then
            inst:AddComponent("ascension_world")
        end
        local component = inst.components.ascension_world
        if component ~= nil and component.OnInit ~= nil then
            component:OnInit()
        end
        api.announce_status_once(config, resolution)
    end)
    api.note_registration()
end

local function ordinary_wanted(runtime, config, resolution)
    return config.world_growth == true
        and config.ordinary_growth == true
        and not runtime.compat.is_disabled(resolution, "growth")
end

local function install_ordinary(runtime, api, config, resolution)
    api.set_phase("ordinary-postinits")
    if not ordinary_wanted(runtime, config, resolution) or runtime.ordinary == nil then
        return
    end
    for _, prefab in ipairs(runtime.ordinary.PREFABS) do
        api.add_prefab(prefab, function(inst)
            if api.server_sim() then
                runtime.ordinary.attach(inst)
            end
        end)
        api.note_registration()
    end
end

local function player_wanted(runtime, config, resolution)
    if config.enabled == false then
        return false
    end
    local player_compat = not runtime.compat.is_disabled(resolution, "players")
    if player_compat and (config.player_growth == true or config.extra_health == true) then
        return true
    end
    return config.glow == true and not runtime.compat.is_disabled(resolution, "glow")
end

local function install_player(runtime, api, config, resolution)
    api.set_phase("player-postinit")
    if type(api.add_player) ~= "function" then
        return
    end
    api.add_player(function(inst)
        if not api.server_sim() or inst == nil or inst.components == nil then
            return
        end
        if player_wanted(runtime, config, resolution) then
            if inst.components.ascension_player == nil then
                inst:AddComponent("ascension_player")
            end
            local component = inst.components.ascension_player
            if component ~= nil and component.OnInit ~= nil then
                component:OnInit()
            end
        end
        api.modules.join_summary.attach(inst, api.world_component, api.print)
    end)
    api.note_registration()
end

--- Keep shard, Boss, world, ordinary, then player registration order.
function M.install(runtime, api, config, resolution)
    api.set_phase("simulation-api-check")
    if runtime.registry == nil then
        api.print("[Ascension] engine disabled: registry module unavailable")
        return false
    end
    if type(api.add_prefab) ~= "function" then
        api.print("[Ascension] engine disabled: AddPrefabPostInit unavailable")
        return false
    end
    api.modules.shard_registration.install(runtime, api)
    install_bosses(runtime, api, config)
    install_world(api, config, resolution)
    install_ordinary(runtime, api, config, resolution)
    install_player(runtime, api, config, resolution)
    api.set_phase("simulation-complete")
    return true
end

return M
