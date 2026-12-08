-- Shadow Chess encounter. origin.lua owns groups, reign.lua owns the finale and encounter.lua exposes the server API.
return function(api)
    local GLOBAL = api.GLOBAL
    local require = api.require
    local Asset = api.Asset
    local ipairs = api.ipairs
    local pairs = api.pairs
    local AddStategraphState = api.AddStategraphState
    local AddStategraphPostInit = api.AddStategraphPostInit
    local AddPrefabPostInit = api.AddPrefabPostInit
    local Assets, PrefabFiles
    local options = { trace = false }
    local function GetModConfigData(key)
        return options[key]
    end
    Assets = {
        Asset("ANIM", "anim/shadow_chess/asc_shadow_chess_motion.zip"),
        Asset("ANIM", "anim/shadow_chess/asc_shadow_bishop_motion.zip"),
    }
    Assets[#Assets + 1] = Asset("ANIM", "anim/shadow_chess/asc_shadow_chess_reign_motion.zip")
    PrefabFiles = { "asc_shadow_chess_fx", "asc_shadow_chess_reign_fx" }

    local origin = require("ascension.bosses.shadow_chess.origin")
    local chain = require("ascension.bosses.shadow_chess.controller")
    local reign = require("ascension.bosses.shadow_chess.reign")
    local reign_fx = require("ascension.bosses.shadow_chess.reign_fx")
    origin.trace = GetModConfigData("trace") == true
    origin.OnReignDeath, origin.OnReignRemoved = reign.Death, reign.Removed
    chain.Reign, chain.ReignAllows = reign, reign_fx.Allows
    reign_fx.Install(chain.states)

    for _, role in ipairs({ "rook", "knight", "bishop" }) do
        AddPrefabPostInit("shadow_" .. role, function(inst)
            if GLOBAL.TheWorld.ismastersim then
                origin.AttachMember(inst, role)
                chain.Attach(inst, role)
                reign.Attach(inst, role)
            end
        end)
        AddPrefabPostInit("sculpture_" .. role .. "body", function(inst)
            if GLOBAL.TheWorld.ismastersim then
                origin.AttachSculpture(inst, role)
            end
        end)
        -- The installed SpawnPrefabFromSim dispatches the canonical name before
        -- the material-specific registration name.
        AddPrefabPostInit("chesspiece_" .. role, function(inst)
            if GLOBAL.TheWorld.ismastersim then
                origin.AttachChesspiece(inst, role)
            end
        end)
        AddStategraphPostInit("shadow_" .. role, function(sg)
            origin.WrapRoar(sg, role == "bishop" and 12 or 30)
            reign_fx.WrapNative(sg, role)
        end)
    end

    for role, states in pairs(chain.states) do
        for _, state in ipairs(states) do
            AddStategraphState("shadow_" .. role, state)
        end
    end

    AddPrefabPostInit("world", require("ascension.bosses.shadow_chess.encounter").Install)

    return Assets, PrefabFiles
end
