-- Chatter sends a table key and line index. Each client resolves that pair locally.
local lines = {
    ASC_STALKER_CHAIN_C1 = {
        zh = { "回头吧。我见过这条路的尽头。" },
        en = { "Turn back. I've seen where this road ends." },
    },
    ASC_STALKER_CHAIN_C2 = {
        zh = { "再借我一缕影。代价，我来付。" },
        en = { "Lend me one more thread of shadow. I'll pay the price." },
    },
    ASC_STALKER_CHAIN_C4 = {
        zh = { "盾碎了。我还站在门前。" },
        en = { "The shield is shattered. I still stand at the gate." },
    },
    ASC_STALKER_SUMMON_BODY = {
        zh = {
            "诸位，既然把门后的东西请醒了，容我替你们送客。",
            "我当年也嫌劝我的人碍事。",
            "我也曾把这把钥匙，当成救命的东西。",
            "这副骨头是它们借我的。怎么用，我还做得了主。",
            "恨我无妨。要是有谁肯替你们杀我，先问问它图什么。",
        },
        en = {
            "You've woken what lies beyond the gate. Allow me to see you out.",
            "I, too, thought those who warned me were in my way.",
            "I once thought this key would save my life.",
            "They lent me these bones. What I do with them is still my choice.",
            "Hate me if you must. If someone offers to kill me for you, first ask what they stand to gain.",
        },
    },
    ASC_STALKER_SUMMON_FOREST = {
        zh = {
            "我把活人领回林子，树根还记得他们的脚步。",
            "路越往下走，劝我们的人就越少。",
            "那时，我们也只是想活下去。",
            "那我去拦活人。能劝走一个，就少一个。",
            "当年我们走投无路，它们也说愿意帮忙。",
        },
        en = {
            "I led the living back to the woods. The roots still remember their footsteps.",
            "The deeper we went, the fewer voices urged us to turn back.",
            "Back then, all we wanted was to live.",
            "Then I'll stop the living. Every soul I turn back is one less through the gate.",
            "When we had nowhere left to turn, They offered to help, too.",
        },
    },
    ASC_STALKER_SUMMON_CAVE = {
        zh = {
            "我留下关门，迟来的客人就留一副骨头吧。",
            "等走到门前，已经没人能拉住我们了。",
            "后来，连死都由不得我们。",
            "我留在门前。骨头要散，也散在这儿。",
            "我只剩一副骨头了，它们还是不肯放手。",
        },
        en = {
            "I'll stay and shut the gate. Late guests can leave their bones behind.",
            "By the time we reached the gate, no one could hold us back.",
            "In the end, even death was no longer ours to choose.",
            "I'll stay at the gate. If my bones must fall apart, let them fall here.",
            "I'm nothing but bones now, and They still won't let me go.",
        },
    },
    ASC_STALKER_M7_LINE = {
        zh = { "化弃我族，我曾向藏俯首。再想过这道门，先踏碎我的骨头！" },
        en = { "Alter forsook my people. I bowed to Shrouden.\nTo pass this gate again, tread my bones to dust!" },
    },
}

return function(strings, language)
    for key, text in pairs(lines) do
        strings[key] = text[language]
    end
end
