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
    GLOBAL.STRINGS.NAMES.ASC_STALKER_NEEDLE = "织影骨针"
    GLOBAL.STRINGS.NAMES.ASC_STALKER_SCREEN = "披影骨屏"
    GLOBAL.STRINGS.NAMES.ASC_STALKER_ECHO_FOREST = "森林骨架"
    GLOBAL.STRINGS.NAMES.ASC_STALKER_ECHO_CAVE = "洞穴骨架"
    GLOBAL.STRINGS.ASC_STALKER_CHAIN_C1 = { "回头吧。我见过这条路的尽头。" }
    GLOBAL.STRINGS.ASC_STALKER_CHAIN_C2 = { "再借我一缕影。代价，我来付。" }
    GLOBAL.STRINGS.ASC_STALKER_CHAIN_C4 = { "盾碎了。我还站在门前。" }
    GLOBAL.STRINGS.ASC_STALKER_SUMMON_BODY = {
        "诸位，既然把门后的东西请醒了，容我替你们送客。",
        "我当年也嫌劝我的人碍事。",
        "我也曾把这把钥匙，当成救命的东西。",
        "这副骨头是它们借我的。怎么用，我还做得了主。",
        "恨我无妨。要是有谁肯替你们杀我，先问问它图什么。",
    }
    GLOBAL.STRINGS.ASC_STALKER_SUMMON_FOREST = {
        "我把活人领回林子，树根还记得他们的脚步。",
        "路越往下走，劝我们的人就越少。",
        "那时，我们也只是想活下去。",
        "那我去拦活人。能劝走一个，就少一个。",
        "当年我们走投无路，它们也说愿意帮忙。",
    }
    GLOBAL.STRINGS.ASC_STALKER_SUMMON_CAVE = {
        "我留下关门，迟来的客人就留一副骨头吧。",
        "等走到门前，已经没人能拉住我们了。",
        "后来，连死都由不得我们。",
        "我留在门前。骨头要散，也散在这儿。",
        "我只剩一副骨头了，它们还是不肯放手。",
    }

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
    GLOBAL.STRINGS.ASC_STALKER_M7_LINE =
        { "化弃我族，我曾向藏俯首。再想过这道门，先踏碎我的骨头！" }

    if not GLOBAL.TheNet:IsDedicated() then
        local m7chat = require("ascension.bosses.stalker_atrium.m7_chat")
        m7chat.Bind(GLOBAL.STRINGS.ASC_STALKER_M7_LINE[1])
        AddClassPostConstruct("widgets/redux/chatline", m7chat.Attach)
    end

    return Assets, PrefabFiles
end
