-- Ascension pure-Lua module: bilingual (zh / en) player-facing text.
-- Lua 5.1 compatible. No engine dependency. No globals written.
--
-- Chinese is the DEFAULT language. Every message is a template with a small,
-- fixed argument list; formatting is guarded so a caller that passes the wrong

-- unknown game objects fall back to an EXPLICIT marker (never a silently
-- concatenated debug string, never a copy of a historic mod string).
--
-- Stage ranges / the day-1000 ceiling are read from `ascension.constants` and
-- are NOT duplicated here. The boss name table covers the 45 catalog bosses;
-- the primitive table covers all 14 shared skill mechanics in both languages.

local C = require("ascension.constants")

-- Lua 5.1 uses the global `unpack`; later runtimes expose `table.unpack`.
local unpack = table.unpack or unpack

local M = {}

M.DEFAULT_LANG = "zh"
M.LANGS = { "zh", "en" }

-- The game's locale is independent of the host's announcement language.
function M.client_lang(locale_code)
    if locale_code == nil or locale_code == "zh" or locale_code == "zht" or locale_code == "zhr" then
        return "zh"
    end
    return "en"
end

--- Normalise any accepted language token to "zh" or "en". Unknown -> zh.
function M.normalize_lang(lang)
    if type(lang) ~= "string" then
        return M.DEFAULT_LANG
    end
    local s = string.lower(lang)
    if s == "en" or s == "english" or s == "en-us" or s == "en-gb" then
        return "en"
    end
    return "zh"
end

--------------------------------------------------------------------------
-- Message templates
--------------------------------------------------------------------------

M.MESSAGES = {
    ------------------------------------------------------------- stages / world
    stage_announce = {
        zh = "升格进入 %s（第 %d–%d 天）",
        en = "Ascension reaches %s (days %d-%d)",
    },
    stage_current_range = {
        zh = "当前阶段范围：第 %d–%d 天",
        en = "Current stage range: days %d-%d",
    },
    stage_next_boundary = {
        zh = "下一阶段将于第 %d 天开始",
        en = "Next stage begins on day %d",
    },
    world_cap = {
        zh = "世界数值已于第 %d 天达到上限",
        en = "World scaling reached its ceiling on day %d",
    },
    join_summary = {
        zh = "欢迎：当前世界处于 %s（第 %d 天）",
        en = "Welcome: the world is in %s (day %d)",
    },
    adopt_summary = {
        zh = "已接入升格：按 %s 运行（等效第 %d 天）",
        en = "Ascension adopted: running at %s (effective day %d)",
    },
    onboarding = {
        zh = "升格适应期：剩余 %d 天",
        en = "Ascension onboarding: %d day(s) left",
    },
    ------------------------------------------------------------- boss death
    boss_death = {
        zh = "已击败 %s",
        en = "%s has been defeated",
    },
    boss_death_by = {
        zh = "已击败 %s（击败者：%s）",
        en = "%s defeated by %s",
    },
    boss_death_environment = {
        zh = "已击败 %s（环境因素）",
        en = "%s defeated by the environment",
    },
    ------------------------------------------------------------- events
    event_warning = {
        zh = "警告：%s 将在 %d 秒后开始",
        en = "Warning: %s begins in %d seconds",
    },
    event_start = {
        zh = "事件开始：%s",
        en = "Event started: %s",
    },
    event_end = {
        zh = "%s已结束。",
        en = "%s has ended.",
    },
    event_cancel = {
        zh = "事件取消：%s（%s）",
        en = "Event cancelled: %s (%s)",
    },
    event_skip = {
        zh = "事件跳过：%s（%s）",
        en = "Event skipped: %s (%s)",
    },
    event_cooldown = {
        zh = "%s 冷却中：剩余 %d 天",
        en = "%s on cooldown: %d day(s) left",
    },
    ------------------------------------------------------------- compatibility
    conflict_notice = {
        zh = "检测到已知冲突模块：%s；已停用：%s；保留：%s",
        en = "Known conflicting mod(s): %s; disabled: %s; retained: %s",
    },
    ------------------------------------------------------------- explicit fallbacks
    untranslated = {
        zh = "[未翻译文本：%s]",
        en = "[untranslated: %s]",
    },
    format_error = {
        zh = "[文本参数错误：%s]",
        en = "[text argument error: %s]",
    },
    unknown_boss = {
        zh = "未知首领：%s",
        en = "Unknown boss: %s",
    },
    unknown_skill = {
        zh = "未知技能：%s",
        en = "Unknown skill: %s",
    },
    unknown_stage = {
        zh = "未知阶段：%s",
        en = "Unknown stage: %s",
    },
}

local function normalize_args(args)
    if args == nil then
        return {}
    end
    local t = type(args)
    if t == "table" then
        local list = {}
        for i = 1, #args do
            list[i] = args[i]
        end
        -- a map-style table with no array part is treated as a single value
        if #list == 0 then
            for _, v in pairs(args) do
                if type(v) ~= "table" then
                    list[#list + 1] = v
                end
            end
            table.sort(list, function(a, b)
                return tostring(a) < tostring(b)
            end)
        end
        return list
    end
    return { args }
end

local function safe_format(template, args)
    if type(template) ~= "string" then
        return nil
    end
    local ok, out = pcall(string.format, template, unpack(args))
    if ok then
        return out
    end
    return nil
end

local function render(lang, key, args)
    local entry = M.MESSAGES[key]
    if entry == nil then
        return safe_format(M.MESSAGES.untranslated[lang], { tostring(key) }) or ("[" .. tostring(key) .. "]")
    end
    local template = entry[lang] or entry.zh
    local out = safe_format(template, normalize_args(args))
    if out == nil then
        return safe_format(M.MESSAGES.format_error[lang], { tostring(key) }) or ("[" .. tostring(key) .. "]")
    end
    return out
end

-- Keep original entity IDs stable across locales.
local prefab_text = {
    ASC_AL_BANK = { "沙垒", "Sand Bulwark", "打散它，沙势就该停了。", "Breaking it should stop the sand." },
    ASC_AL_BED = { "流沙床", "Shifting Sand Bed", "沙子跟着沙脊走。", "The sand follows the crest." },
    ASC_AL_M7_SOURCE = {
        "松动沙层",
        "Unstable Sand Layer",
        "压力正从这里传来。",
        "The pressure is coming from here.",
    },
    ASC_AL_ROCK = {
        "砂岩脊",
        "Sandstone Ridge",
        "这块石头还撑着上面的沙。",
        "That ridge is still holding the sand up.",
    },
    ASC_BEARGER_CLOD = {
        "翻起的土块",
        "Uprooted Clod",
        "它把地皮都掀起来了。",
        "It tore up the ground.",
    },
    ASC_DEER_M6_WEAKPOINT = { "冰结", "Ice Knot" },
    ASC_DF_SEED = { "龙蝇火种", "Dragonfly Ember Seed" },
    ASC_DW_LEECH = { "寄生暗影", "Parasitic Shadeling" },
    ASC_KL_ANCHOR = {
        "锁链锚",
        "Chain Anchor",
        "打断锁链，剩下的火焰就出不来了。",
        "Break the lock to stop the remaining flames.",
    },
    ASC_MD_COLUMN = { "冰柱", "Ice Column" },
    ASC_MINOTAUR_DECOY = { "守卫落石", "Guardian Boulder" },
    ASC_MINOTAUR_STONE = {
        "守卫落石",
        "Guardian Boulder",
        "那头守卫掷来的石头。",
        "The Guardian hurled this one.",
    },
    ASC_MOOSE_FEATHER = { "束风羽", "Windbound Feather" },
    ASC_MOOSE_STORM_FEATHER = { "束风羽", "Windbound Feather" },
    ASC_SHADOW_CHESS_BISHOP_KNOT = { "暗影羽结", "Shadow Feather Knot" },
    ASC_STALKER_ECHO_CAVE = { "洞穴骨架", "Cavern Echo" },
    ASC_STALKER_ECHO_FOREST = { "森林骨架", "Forest Echo" },
    ASC_STALKER_NEEDLE = {
        "织影骨针",
        "Shadowwoven Bone Needle",
        "暗影缠着这根骨针。",
        "Shadows are wound around the bone.",
    },
    ASC_STALKER_SCREEN = {
        "披影骨屏",
        "Shadowwoven Bone Screen",
        "骨头之间满是暗影。",
        "Shadow fills the gaps between the bones.",
    },
    ASC_TS_SAC = { "孢囊", "Spore Sac", "里面的孢子越来越多了。", "It's swelling with spores." },
    ASC_TS_WALL = { "胞壁", "Spore Bulwark", "它护住了一侧。", "It shields one side." },
}

function M.register_prefab_text(strings, lang)
    local index = M.normalize_lang(lang) == "en" and 2 or 1
    for prefab, text in pairs(prefab_text) do
        strings.NAMES[prefab] = text[index]
        if text[index + 2] then
            strings.CHARACTERS.GENERIC.DESCRIBE[prefab] = text[index + 2]
        end
    end
end

--- Format one known message. Unknown key -> explicit "[untranslated: key]"
--- marker. Argument-shape mismatch -> explicit "[text argument error: key]".
-- @param lang  "zh" (default) or "en"
-- @param key   message key (see M.MESSAGES)
-- @param args  array of substitutions, or a single scalar
function M.message(lang, key, args)
    return render(M.normalize_lang(lang), key, args)
end

function M.keys()
    local out = {}
    for k in pairs(M.MESSAGES) do
        out[#out + 1] = k
    end
    table.sort(out)
    return out
end

--------------------------------------------------------------------------
-- Boss display names (45 catalog prefabs)
--------------------------------------------------------------------------

M.BOSS_NAMES = {
    deerclops = { zh = "巨鹿", en = "Deerclops" },
    mutateddeerclops = { zh = "变异巨鹿", en = "Crystal Deerclops" },
    bearger = { zh = "熊獾", en = "Bearger" },
    mutatedbearger = { zh = "变异熊獾", en = "Armored Bearger" },
    moose = { zh = "鹿角鹅", en = "Moose/Goose" },
    minotaur = { zh = "远古守护者", en = "Ancient Guardian" },
    klaus = { zh = "克劳斯", en = "Klaus" },
    dragonfly = { zh = "龙蝇", en = "Dragonfly" },
    antlion = { zh = "蚁狮", en = "Antlion" },
    worm_boss = { zh = "洞穴蠕虫首领", en = "Great Depths Worm" },
    beequeen = { zh = "蜂王", en = "Bee Queen" },
    toadstool = { zh = "毒蕈蛤蟆", en = "Toadstool" },
    toadstool_dark = { zh = "苦难毒蕈蛤蟆", en = "Misery Toadstool" },
    stalker = { zh = "暗影潜伏者", en = "Reanimated Skeleton" },
    stalker_forest = { zh = "森林潜伏者", en = "Reanimated Skeleton" },
    stalker_atrium = { zh = "远古织影者", en = "Ancient Fuelweaver" },
    daywalker = { zh = "日行者", en = "Nightmare Werepig" },
    daywalker2 = { zh = "日行者（废墟）", en = "Scrappy Werepig" },
    malbatross = { zh = "邪天翁", en = "Malbatross" },
    crabking = { zh = "蟹王", en = "Crab King" },
    sharkboi = { zh = "鲨鱼王", en = "Frostjaw" },
    eyeofterror = { zh = "恐怖之眼", en = "Eye of Terror" },
    twinofterror1 = { zh = "恐怖之瞳·左", en = "Twin of Terror I" },
    twinofterror2 = { zh = "恐怖之瞳·右", en = "Twin of Terror II" },
    wagboss_robot = { zh = "废料机甲", en = "W.A.R.B.O.T." },
    vault_pillar_guard = { zh = "遗迹守卫", en = "Ancient Guard Tower" },
    alterguardian_phase1 = { zh = "天体守卫·第一相", en = "Celestial Champion I" },
    alterguardian_phase1_lunarrift = { zh = "裂隙天体守卫·第一相", en = "Rift Celestial Champion I" },
    alterguardian_phase2 = { zh = "天体守卫·第二相", en = "Celestial Champion II" },
    alterguardian_phase3 = { zh = "天体守卫·第三相", en = "Celestial Champion III" },
    alterguardian_phase4_lunarrift = { zh = "裂隙天体守卫·第四相", en = "Rift Celestial Champion IV" },
    shadow_rook = { zh = "暗影战车", en = "Shadow Rook" },
    shadow_knight = { zh = "暗影骑士", en = "Shadow Knight" },
    shadow_bishop = { zh = "暗影主教", en = "Shadow Bishop" },
    spiderqueen = { zh = "蜘蛛女王", en = "Spider Queen" },
    leif = { zh = "树精", en = "Treeguard" },
    leif_sparse = { zh = "稀疏树精", en = "Treeguard" },
    lordfruitfly = { zh = "果蝇领主", en = "Lord of the Fruit Flies" },
    warg = { zh = "座狼", en = "Varg" },
    claywarg = { zh = "陶土座狼", en = "Clay Varg" },
    gingerbreadwarg = { zh = "姜饼座狼", en = "Gingerbread Varg" },
    mutatedwarg = { zh = "变异座狼", en = "Possessed Varg" },
    walrus = { zh = "海象", en = "MacTusk" },
    spat = { zh = "喷吐兽", en = "Ewecus" },
    archive_centipede = { zh = "档案蜈蚣", en = "Archive Centipede" },
}

local function lookup_name(table_, key, lang)
    if key == nil then
        return nil
    end
    local entry = table_[key]
    if entry == nil then
        return nil
    end
    return entry[lang] or entry.zh
end

--- Localized display name for a boss prefab / id.
--- Unknown prefab uses `fallback` when supplied, otherwise an explicit marker.
function M.boss_name(lang, prefab, fallback)
    lang = M.normalize_lang(lang)
    local v = lookup_name(M.BOSS_NAMES, prefab, lang)
    if v ~= nil then
        return v
    end
    if fallback ~= nil then
        return fallback
    end
    return render(lang, "unknown_boss", { tostring(prefab) })
end

function M.count_boss_names()
    local n = 0
    for _ in pairs(M.BOSS_NAMES) do
        n = n + 1
    end
    return n
end

--- Names present for a prefab in BOTH languages.
function M.has_boss_name(prefab)
    local e = M.BOSS_NAMES[prefab]
    return e ~= nil and type(e.zh) == "string" and type(e.en) == "string"
end

--- Given a list of prefabs, return those missing a complete name entry.
function M.missing_boss_names(prefabs)
    local out = {}
    for i = 1, #(prefabs or {}) do
        local p = prefabs[i]
        if not M.has_boss_name(p) then
            out[#out + 1] = p
        end
    end
    table.sort(out)
    return out
end

--------------------------------------------------------------------------
-- Shared skill primitive mechanics (14 families) + composed skill names
--------------------------------------------------------------------------

-- id -> { zh = name, en = name, zh_meaning, en_meaning }
M.PRIMITIVES = {
    radial_pulse = {
        zh = "震荡环",
        en = "Radial Pulse",
        zh_meaning = "以施法者为中心向外扩张的环形冲击，需向外跑出环带或提前留在圈内",
        en_meaning = "an expanding ring centred on the caster; run outward past it or stay inside early",
    },
    targeted_line = {
        zh = "锁定射线",
        en = "Targeted Line",
        zh_meaning = "起手锁定落点后固定的直线路径，横向走位躲开",
        en_meaning = "a straight lane locked to a point at windup; sidestep out of the lane",
    },
    rotating_fan = {
        zh = "旋转扇扫",
        en = "Rotating Fan",
        zh_meaning = "起手锁定方向后扫过的扇形，站在扫过的方向或扇区之外",
        en_meaning = "a wedge that sweeps around the caster; stand behind the sweep or outside the arc",
    },
    donut_safe_center = {
        zh = "空心中环",
        en = "Donut (Safe Centre)",
        zh_meaning = "环形危险带，中心安全，贴住内圈即可",
        en_meaning = "an annulus of danger with a safe centre; hug the eye of the storm",
    },
    sequential_wave = {
        zh = "连环震波",
        en = "Sequential Wave",
        zh_meaning = "沿路径依次引爆的连续脉冲，垂直移动或踩进间隙",
        en_meaning = "a chain of pulses along a path; move perpendicular or step between them",
    },
    crossing_lanes = {
        zh = "交错通道",
        en = "Crossing Lanes",
        zh_meaning = "并排的危险通道，中间始终保留可走的空隙",
        en_meaning = "parallel danger lanes with open gaps; the gap lanes stay walkable",
    },
    delayed_target_marks = {
        zh = "延时标记",
        en = "Delayed Target Marks",
        zh_meaning = "落在玩家脚下的延时标记，出现后走开即可",
        en_meaning = "ground marks under selected players; walk off your mark after it appears",
    },
    orbiting_zones = {
        zh = "环绕区域",
        en = "Orbiting Zones",
        zh_meaning = "围绕中心持续公转的危险区域，穿过移动的空隙",
        en_meaning = "hazard zones orbiting a centre; slip through the moving gaps",
    },
    finite_add_support = {
        zh = "有限召援",
        en = "Finite Add Support",
        zh_meaning = "有数量与寿命上限的召唤援军，可击杀或拖过时限",
        en_meaning = "a bounded group of summoned helpers; kill them or wait out their lifetime",
    },
    shield_break_window = {
        zh = "护盾破绽",
        en = "Shield + Break Window",
        zh_meaning = "限时护盾，需在窗口内打破或先重新寻找位置",
        en_meaning = "a temporary barrier; break it inside the window or reposition",
    },
    movable_obstacle_zone = {
        zh = "移动障碍区",
        en = "Movable Obstacle Zone",
        zh_meaning = "沿固定方向滑动的危险区，站到它已经滑过的位置",
        en_meaning = "a hazard zone sliding on a fixed direction; stand where it already passed",
    },
    safe_rush = {
        zh = "安全冲撞",
        en = "Safe Rush",
        zh_meaning = "直线冲撞并标出安全走廊，站到走廊之外",
        en_meaning = "a straight charge with a marked safe corridor; stay outside the corridor",
    },
    pincer_converge = {
        zh = "两侧夹击",
        en = "Pincer Converge",
        zh_meaning = "两侧向内收拢，始终保留一侧可走的缺口",
        en_meaning = "two fronts closing inward; one open side always remains walkable",
    },
    growing_hazard_field = {
        zh = "蔓延险地",
        en = "Growing Hazard Field",
        zh_meaning = "先扩张再消退的地面区域，不会永久封锁空间",
        en_meaning = "a ground field that grows then decays; it never covers the whole arena",
    },
}

M.PRIMITIVE_IDS = {}
for id in pairs(M.PRIMITIVES) do
    M.PRIMITIVE_IDS[#M.PRIMITIVE_IDS + 1] = id
end
table.sort(M.PRIMITIVE_IDS)

function M.primitive_name(lang, primitive)
    lang = M.normalize_lang(lang)
    local v = lookup_name(M.PRIMITIVES, primitive, lang)
    if v ~= nil then
        return v
    end
    return render(lang, "unknown_skill", { tostring(primitive) })
end

function M.primitive_meaning(lang, primitive)
    lang = M.normalize_lang(lang)
    local e = M.PRIMITIVES[primitive]
    if e == nil then
        return render(lang, "unknown_skill", { tostring(primitive) })
    end
    return (lang == "en" and e.en_meaning) or e.zh_meaning
end

--- Composed, player-facing skill name: boss + primitive mechanic + tier.
--- Missing boss is omitted; missing primitive uses an explicit marker.
function M.skill_name(lang, boss_id, primitive, tier)
    lang = M.normalize_lang(lang)
    local pname = M.primitive_name(lang, primitive)
    local boss = lookup_name(M.BOSS_NAMES, boss_id, lang)
    local t = tonumber(tier)
    if boss == nil then
        if t ~= nil then
            return (lang == "en") and string.format("%s (Tier %d)", pname, t) or string.format("%s·第%d式", pname, t)
        end
        return pname
    end
    if lang == "en" then
        if t ~= nil then
            return string.format("%s - %s (Tier %d)", boss, pname, t)
        end
        return string.format("%s - %s", boss, pname)
    end
    if t ~= nil then
        return string.format("%s「%s」·第%d式", boss, pname, t)
    end
    return string.format("%s「%s」", boss, pname)
end

--------------------------------------------------------------------------
-- Stage names + helpers (dates always come from ascension.constants)
--------------------------------------------------------------------------

M.STAGE_NAMES = {
    W1 = { zh = "适应", en = "Adaptation" },
    W2 = { zh = "起步", en = "Onset" },
    W3 = { zh = "进阶", en = "Advance" },
    W4 = { zh = "强化", en = "Reinforce" },
    W5 = { zh = "成熟", en = "Mature" },
    W6 = { zh = "深度挑战", en = "Deep Challenge" },
    W7 = { zh = "极限挑战", en = "Final Challenge" },
}

function M.stage_name(lang, index)
    lang = M.normalize_lang(lang)
    local st = C.STAGES[index]
    if st == nil then
        return render(lang, "unknown_stage", { tostring(index) })
    end
    return lookup_name(M.STAGE_NAMES, st.id, lang) or st.id
end

--- "W3 进阶" / "W3 Advance".
function M.stage_label(lang, index)
    lang = M.normalize_lang(lang)
    local st = C.STAGES[index]
    if st == nil then
        return render(lang, "unknown_stage", { tostring(index) })
    end
    return st.id .. " " .. M.stage_name(lang, index)
end

--- Inclusive current range, e.g. "当前阶段范围：第 71–150 天".
function M.stage_range(lang, index)
    lang = M.normalize_lang(lang)
    local st = C.STAGES[index]
    if st == nil then
        return render(lang, "unknown_stage", { tostring(index) })
    end
    return render(lang, "stage_current_range", { st.first, st.last })
end

--- The first day of the next stage, or nil at the final stage.
function M.next_stage_boundary(index)
    local nxt = C.STAGES[index + 1]
    if nxt == nil then
        return nil
    end
    return nxt.first
end

--- "下一阶段将于第 451 天开始" (or an explicit end-of-curve note).
function M.next_stage_message(lang, index)
    lang = M.normalize_lang(lang)
    local day = M.next_stage_boundary(index)
    if day == nil then
        return M.world_cap_message(lang)
    end
    return render(lang, "stage_next_boundary", { day })
end

function M.world_cap_message(lang)
    return render(M.normalize_lang(lang), "world_cap", { C.WORLD_MAX_DAY })
end

--- True once the world day has reached the documented ceiling.
function M.is_capped(day)
    return type(day) == "number" and day >= C.WORLD_MAX_DAY
end

--- Onboarding / join summaries.
function M.join_summary(lang, stage_index, day)
    lang = M.normalize_lang(lang)
    return render(lang, "join_summary", { M.stage_label(lang, stage_index), day })
end

function M.adopt_summary(lang, stage_index, effective_day)
    lang = M.normalize_lang(lang)
    return render(lang, "adopt_summary", { M.stage_label(lang, stage_index), effective_day })
end

function M.onboarding_message(lang, days_left)
    return render(M.normalize_lang(lang), "onboarding", { days_left })
end

--------------------------------------------------------------------------
-- Boss death / afflicter & environment fallback
--------------------------------------------------------------------------

--- Kill announcement. nil / empty afflicter -> explicit environment message.
function M.boss_death(lang, prefab, afflicter)
    lang = M.normalize_lang(lang)
    local name = M.boss_name(lang, prefab)
    if afflicter == nil or afflicter == "" then
        return render(lang, "boss_death_environment", { name })
    end
    return render(lang, "boss_death_by", { name, tostring(afflicter) })
end

--------------------------------------------------------------------------
-- Event prose
--------------------------------------------------------------------------

M.EVENT_NAMES = {
    invasion = { zh = "怪物入侵", en = "Monster Invasion" },
    fullmoon = { zh = "满月疯猪", en = "Full-Moon Werepigs" },
}

function M.event_name(lang, event_type)
    return lookup_name(M.EVENT_NAMES, event_type, M.normalize_lang(lang)) or tostring(event_type)
end

function M.event_warning(lang, event_type, seconds)
    lang = M.normalize_lang(lang)
    return render(lang, "event_warning", { M.event_name(lang, event_type), seconds })
end

function M.event_start(lang, event_type)
    lang = M.normalize_lang(lang)
    return render(lang, "event_start", { M.event_name(lang, event_type) })
end

local event_cancel_reasons = {
    ["target-invalid"] = { zh = "没有可用目标", en = "no valid target" },
    ["remote-cancel"] = { zh = "负责的世界分片已取消事件", en = "the host shard called it off" },
    ["restart-cancel"] = { zh = "世界已重启", en = "the world restarted" },
    ["world-remove"] = { zh = "世界正在关闭", en = "the world is shutting down" },
}

function M.event_end(lang, event_type, reason)
    lang = M.normalize_lang(lang)
    local event = M.event_name(lang, event_type)
    local explanation = event_cancel_reasons[reason]
    if explanation ~= nil then
        return render(lang, "event_cancel", { event, explanation[lang] })
    end
    return render(lang, "event_end", { event })
end

function M.event_cancel(lang, event_type, reason)
    lang = M.normalize_lang(lang)
    return render(lang, "event_cancel", { M.event_name(lang, event_type), tostring(reason) })
end

function M.event_skip(lang, event_type, reason)
    lang = M.normalize_lang(lang)
    return render(lang, "event_skip", { M.event_name(lang, event_type), tostring(reason) })
end

function M.event_cooldown(lang, event_type, days)
    lang = M.normalize_lang(lang)
    return render(lang, "event_cooldown", { M.event_name(lang, event_type), days })
end

--------------------------------------------------------------------------
-- Known-conflict module prose (compat.lua feeds module keys in)
--------------------------------------------------------------------------

M.MODULE_NAMES = {
    growth = { zh = "世界成长", en = "world growth" },
    players = { zh = "角色成长", en = "player growth" },
    bosses = { zh = "首领技能", en = "boss skills" },
    boss_stats = { zh = "首领数值", en = "boss stats" },
    boss_mp_scaling = { zh = "首领人数适配", en = "boss multiplayer scaling" },
    boss_announcements = { zh = "首领公告", en = "boss announcements" },
    events = { zh = "可选事件", en = "optional events" },
    rewards = { zh = "额外奖励", en = "bonus rewards" },
    glow = { zh = "固定发光", en = "fixed glow" },
    diagnostics = { zh = "诊断信息", en = "diagnostics" },
}

M.CONFLICT_NAMES = {
    stronger_original = { zh = "原版全面加强", en = "Stronger Giants & Players (original)" },
    stronger_fixed = { zh = "全面加强（修复版）", en = "Stronger Giants & Players (fixed)" },
    wrath_of_giants = { zh = "巨人之怒", en = "Wrath of the Giants!" },
}

function M.module_name(lang, module_key)
    return lookup_name(M.MODULE_NAMES, module_key, M.normalize_lang(lang)) or tostring(module_key)
end

function M.conflict_name(lang, conflict_key)
    return lookup_name(M.CONFLICT_NAMES, conflict_key, M.normalize_lang(lang)) or tostring(conflict_key)
end

local function join_names(lang, keys, namer)
    local out = {}
    for i = 1, #(keys or {}) do
        out[i] = namer(lang, keys[i])
    end
    local sep = (lang == "en") and ", " or "、"
    return table.concat(out, sep)
end

--- One combined conflict notice for the client. Lists are arrays of keys.
function M.conflict_notice(lang, conflict_keys, disabled_modules, retained_modules)
    lang = M.normalize_lang(lang)
    local none = (lang == "en") and "none" or "无"
    local function list(keys, namer)
        if keys == nil or #keys == 0 then
            return none
        end
        return join_names(lang, keys, namer)
    end
    return render(lang, "conflict_notice", {
        list(conflict_keys, M.conflict_name),
        list(disabled_modules, M.module_name),
        list(retained_modules, M.module_name),
    })
end

return M
