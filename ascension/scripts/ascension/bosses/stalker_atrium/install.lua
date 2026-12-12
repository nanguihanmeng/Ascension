-- Ancient Fuelweaver chains, echoes and M7. See the ordinary controller, M7 stategraph and anim/stalker_atrium/.
return function(api)
    local GLOBAL = api.GLOBAL
    local require = api.require
    local Asset = api.Asset
    local ipairs = api.ipairs
    local AddPlayerPostInit = api.AddPlayerPostInit
    local AddStategraphState = api.AddStategraphState
    local AddPrefabPostInit = api.AddPrefabPostInit
    local AddClassPostConstruct = api.AddClassPostConstruct
    local Assets, PrefabFiles
    local options = { peek_overlay = true, trace = false }
    local function GetModConfigData(key)
        return options[key]
    end
    Assets = {
        Asset("ANIM", "anim/stalker_atrium/asc_stalker_weave.zip"),
        Asset("ANIM", "anim/stalker_atrium/asc_stalker_normal.zip"),
        Asset("ANIM", "anim/stalker_atrium/asc_stalker_expanded.zip"),
    }
    PrefabFiles = { "asc_stalker_bones", "asc_stalker_echo" }
    require("ascension.bosses.stalker_atrium.dialogue")(GLOBAL.STRINGS, api.language)

    local weave = require("ascension.bosses.stalker_atrium.controller")
    local echoes = require("ascension.bosses.stalker_atrium.echo_lifecycle")
    weave.trace = GetModConfigData("trace") == true
    AddPlayerPostInit(function(player)
        local flag = GLOBAL.net_bool(player.GUID, "asc_stalker.echo_solid")
        player._asc_stalker_echo_solid = flag
        if GLOBAL.TheWorld.ismastersim then
            local function sync()
                flag:set(echoes.CanPlayerDamage(player))
            end
            player:ListenForEvent("sanitydelta", sync)
            player:ListenForEvent("equip", sync)
            player:ListenForEvent("unequip", sync)
            player:DoTaskInTime(0, sync)
        end
    end)
    for _, state in ipairs(weave.states) do
        AddStategraphState("SGstalker", state)
    end
    AddPrefabPostInit("stalker_atrium", function(inst)
        if GLOBAL.TheWorld.ismastersim then
            weave.Attach(inst)
        end
    end)

    Assets[#Assets + 1] = Asset("ANIM", "anim/stalker_atrium/asc_stalker_m7_slice.zip")
    PrefabFiles[#PrefabFiles + 1] = "asc_stalker_m7_slice_fx"

    local slice = require("ascension.bosses.stalker_atrium.m7_stategraph")
    slice.trace = GetModConfigData("trace") == true
    local peek = require("ascension.bosses.stalker_atrium.m7_peek")
    peek.enabled = GetModConfigData("peek_overlay", true) ~= false
    local entry = require("ascension.bosses.stalker_atrium.m7_entry")
    weave.offer_m7 = slice.Try
    weave.observe_m7_native = entry.Handoff
    AddStategraphState("SGstalker", slice.state)
    AddStategraphState("SGstalker", slice.recovery)
    AddPrefabPostInit("stalker_atrium", function(inst)
        if GLOBAL.TheWorld.ismastersim then
            entry.Attach(inst)
        end
    end)

    Assets[#Assets + 1] = Asset("ANIM", "anim/archive_runes.zip")

    if not GLOBAL.TheNet:IsDedicated() then
        local m7chat = require("ascension.bosses.stalker_atrium.m7_chat")
        m7chat.Bind(GLOBAL.STRINGS.ASC_STALKER_M7_LINE[1])
        AddClassPostConstruct("widgets/redux/chatline", m7chat.Attach)
    end

    return Assets, PrefabFiles
end
