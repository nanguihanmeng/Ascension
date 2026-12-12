-- DST mod metadata and server configuration.

local INHERIT = "preset" -- dropdown sentinel: "inherit the selected preset"

-- One boolean gameplay toggle. The FIRST option (and default) is the inherit
-- sentinel, so selecting a preset is never silently overridden by a toggle's
-- own default; On/Off are explicit overrides.
local function toggle(name, label, hover)
    return {
        name = name,
        label = label,
        hover = hover,
        options = {
            { description = "Preset 预设", data = INHERIT },
            { description = "On 开", data = true },
            { description = "Off 关", data = false },
        },
        default = INHERIT,
    }
end

name = "[DST]Ascension升格"
version = "v1.0.2"
description = version
    .. "\n"
    .. "A tougher world as the days pass, with reworked boss fights for long-running Don't Starve Together worlds. 巨人之怒x全面加强完全重制版，兼容最新的饥荒版本，BOSS机制技能完全重制，你的世界的对手会随着时间的流逝变得越来越强，准备好迎接硬核级别的难度了吗。"
author = "南桂寒梦"

api_version = 10

dst_compatible = true
dont_starve_compatible = false
reign_of_giants_compatible = false

-- Server decides combat results; every client needs the Mod for telegraphs.
all_clients_require_mod = true
client_only_mod = false
server_only_mod = false

priority = -1000

icon_atlas = "modicon.xml"
icon = "modicon.tex"

server_filter_tags = { "ascension", "boss", "progression" }

configuration_options = {
    {
        name = "preset",
        label = "Preset / 预设",
        hover = "Light, Standard, and Challenge apply 0.5x, 1x, and 2x world growth. Challenge enables invasions. 轻量、标准、挑战的世界成长幅度分别为0.5倍、1倍和2倍。挑战档默认开启入侵。",
        options = {
            { description = "Standard 标准升格", data = "standard" },
            { description = "Light 更轻松的体验", data = "light" },
            { description = "Challenge 面向最硬核的饥荒玩家", data = "challenge" },
        },
        default = "standard",
    },

    -- Gameplay toggles inherit the selected preset by default.
    toggle(
        "world_growth",
        "World growth / 世界成长",
        "Scales listed enemies and bosses over seven stages, capped at world day 1000. 敌人随着游戏时间长度的增加会越来越强。"
    ),
    toggle(
        "player_growth",
        "Player attack growth / 角色成长",
        "Attack: up to +20% by age day 140, plus 3% per unique qualifying boss defeat up to +30%. 角色攻击力随着游戏时长与BOSS图鉴解锁度提高。"
    ),
    toggle(
        "multiplayer_scaling",
        "Participant health scaling / 人数生命适配",
        "Health-only scaling for confirmed participants, capped at 4 players. 仅对BOSS生效，BOSS血量随着人数增加会进行动态调整适配。"
    ),
    toggle(
        "boss_skills",
        "New boss skills / 首领新技能",
        "Enables new boss attacks. Turn this off to keep vanilla attacks and boss stat growth. 控制首领原创新技能，关闭后数值成长仍然生效。"
    ),
    toggle(
        "bonus_rewards",
        "Bonus boss rewards / 额外奖励",
        "On by default. Gem chance: Light 10%, Standard 25%, Challenge 100%. Challenge also rolls a 20% chance to double eligible vanilla loot and a 5% chance to drop an Iridescent Gem. 默认开启。轻量/标准/挑战有10%/25%/100%概率追加一枚橙、绿或黄宝石。挑战档另有20%概率翻倍掉落，5%掉落彩虹宝石。"
    ),

    {
        name = "language",
        label = "Announcement language / 公告语言",
        hover = "Sets the language of server announcements. Boss dialogue and object names follow each player's game language. 设置服务器公告语言，首领台词和物件名称随玩家的游戏语言。",
        options = {
            { description = "中文", data = "zh" },
            { description = "English", data = "en" },
        },
        default = "zh",
    },
    -- Retain stored overrides. The configuration screen lists only indexed entries.
    ordinary_growth = { name = "ordinary_growth", default = INHERIT },
    boss_growth = { name = "boss_growth", default = INHERIT },
    onboarding_days = { name = "onboarding_days", default = INHERIT },
}
