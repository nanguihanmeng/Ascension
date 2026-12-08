-- Ascension pure-Lua module: verified survival boss catalog (runtime data).
-- Lua 5.1 compatible. No engine dependency.
--
-- DATA SOURCE: fresh extracted official scripts, Build 756039

-- its actual official Prefab(...) registration; no prefab name is invented.
--
-- CLASSIFICATION: large if native MAXIMUM combat health > min(DEERCLOPS_HEALTH,
-- MOOSE_HEALTH) = 4000, using UN-scaled official tuning. Boundary-equal cases
-- are marked `boundary = true` and classified large (rule: uncertain -> large).
-- lifecycle-variable health uses the combat maximum (e.g. shadow chesspieces).
--
-- Excluded objects (not independent bosses) are listed in M.EXCLUDED with the
-- reason, so nothing is silently dropped.

local C = require("ascension.constants")

local M = {}

-- Compact helper keeps the table readable.
local function boss(t)
    t.role = t.role or "boss"
    if t.large == nil then
        t.large = (t.health or 0) > C.LARGE_THRESHOLD or t.boundary == true
    end
    return t
end

M.BOSSES = {
    ------------------------------------------------------------------ giant_brute
    boss({
        id = "deerclops",
        prefab = "deerclops",
        family = "giant_brute",
        health = 4000,
        health_ref = "TUNING.DEERCLOPS_HEALTH = 2000 * 2",
        boundary = true,
        boundary_note = "equals threshold 4000; boundary -> large",
        terrain = "land",
        epic = true,
        source = "scripts/prefabs/deerclops.lua",
        tuning = { damage = nil, attack_period = nil },
        adapt = "Official earthquake/spike-fire and collapse animations preserved. Mod skills never pre-empt the official death or spawn-in.",
    }),
    boss({
        id = "mutateddeerclops",
        prefab = "mutateddeerclops",
        family = "giant_brute",
        health = 6000,
        health_ref = "TUNING.MUTATED_DEERCLOPS_HEALTH = 6000",
        terrain = "land",
        epic = nil,
        source = "scripts/prefabs/deerclops.lua",
        flags = { "epic tag not re-verified this pass; mutation path shares deerclops postinit" },
        adapt = "Lunar-mutant form from the same file. Mutation transition is official and must not be intercepted.",
    }),
    boss({
        id = "bearger",
        prefab = "bearger",
        family = "giant_brute",
        health = 6000,
        health_ref = "TUNING.BEARGER_HEALTH = 3000 * 2",
        terrain = "land",
        epic = true,
        source = "scripts/prefabs/bearger.lua",
        adapt = "Hibernation, ground-pound and tree-eating official behaviour preserved; no Mod skill during official sleep.",
    }),
    boss({
        id = "mutatedbearger",
        prefab = "mutatedbearger",
        family = "giant_brute",
        health = 8000,
        health_ref = "TUNING.MUTATED_BEARGER_HEALTH = 8000",
        terrain = "land",
        epic = nil,
        source = "scripts/prefabs/bearger.lua",
        flags = { "epic tag not re-verified this pass; mutation path shares bearger postinit" },
        adapt = "Lunar-mutant form from the same file; official mutation flow preserved.",
    }),
    boss({
        id = "moose",
        prefab = "moose",
        family = "giant_brute",
        health = 6000,
        health_ref = "TUNING.MOOSE_HEALTH = 3000 * 2",
        terrain = "land",
        epic = true,
        source = "scripts/prefabs/moose.lua",
        adapt = "Goose/Goosemoose charge and egg-laying preserved. Mossling children are adds, not the boss.",
    }),
    boss({
        id = "minotaur",
        prefab = "minotaur",
        family = "giant_brute",
        health = 10000,
        health_ref = "TUNING.MINOTAUR_HEALTH = 2500 * 4",
        terrain = "land",
        epic = true,
        source = "scripts/prefabs/minotaur.lua",
        adapt = "Ancient Guardian in the ruins; leap/charge official behaviour preserved; never bypass official invulnerability windows.",
    }),
    boss({
        id = "klaus",
        prefab = "klaus",
        family = "giant_brute",
        health = 10000,
        health_ref = "TUNING.KLAUS_HEALTH = 10000",
        terrain = "land",
        epic = true,
        source = "scripts/prefabs/klaus.lua",
        health_note = "KLAUS_ENRAGE_SCALE = 1.4 modifies enrage form; combat maximum stays 10000 base",
        phases = { "bag", "enraged" },
        transition = "official",
        adapt = "Two-stage bag -> enrage is official; the deer_red/deer_blue guards are separate entities and stay official.",
    }),
    ------------------------------------------------------------------ fire_giant
    boss({
        id = "dragonfly",
        prefab = "dragonfly",
        family = "fire_giant",
        health = 27500,
        health_ref = "TUNING.DRAGONFLY_HEALTH = 27500",
        terrain = "flying",
        epic = true,
        source = "scripts/prefabs/dragonfly.lua",
        adapt = "Official enrage (DRAGONFLY_ENRAGE_DURATION) and lavae spawns preserved. Flying phase and freeze-recovery are official.",
    }),
    ------------------------------------------------------------------ burrow_ambush
    boss({
        id = "antlion",
        prefab = "antlion",
        family = "burrow_ambush",
        health = 6000,
        health_ref = "TUNING.ANTLION_HEALTH = 6000",
        terrain = "land",
        epic = true,
        source = "scripts/prefabs/antlion.lua",
        adapt = "Sandstorm/sinkhole/wall official attacks preserved. Rage/tribute calendar is official and must not be overwritten.",
    }),
    boss({
        id = "worm_boss",
        prefab = "worm_boss",
        family = "burrow_ambush",
        health = 5000,
        health_ref = "TUNING.WORM_BOSS_HEALTH = 5000",
        terrain = "land",
        epic = true,
        source = "scripts/prefabs/worm_boss.lua",
        controller = "health lives on worm_boss only",
        shared_health = "worm_boss_head / worm_boss_tail / worm_boss_segment are body adapters",
        adapt = "Head/tail/segment carry official invincibility and follow the controller health. Mod skills anchor on the controller; head/tail must be adapted, never given their own health scaling.",
    }),
    ------------------------------------------------------------------ swarm_queen
    boss({
        id = "beequeen",
        prefab = "beequeen",
        family = "swarm_queen",
        health = 22500,
        health_ref = "TUNING.BEEQUEEN_HEALTH = 22500",
        terrain = "land",
        epic = true,
        source = "scripts/prefabs/beequeen.lua",
        adapt = "Guard spawning (BEEQUEEN_TOTAL_GUARDS = 8) and honey trail are official. Mod adds must respect the entity budget.",
    }),
    ------------------------------------------------------------------ fungal
    boss({
        id = "toadstool",
        prefab = "toadstool",
        family = "fungal",
        health = 52500,
        health_ref = "TUNING.TOADSTOOL_HEALTH = 52500",
        terrain = "land",
        epic = true,
        source = "scripts/prefabs/toadstool.lua",
        health_note = "three official size levels share one prefab",
        adapt = "Three official size levels, mushroom bombs, spore clouds and mushroom sprout chopping preserved.",
    }),
    boss({
        id = "toadstool_dark",
        prefab = "toadstool_dark",
        family = "fungal",
        health = 99999,
        health_ref = "TUNING.TOADSTOOL_DARK_HEALTH = 99999",
        terrain = "land",
        epic = true,
        source = "scripts/prefabs/toadstool.lua",
        adapt = "Misery form; own absorption levels. Never give the dark form extra shield beyond its official absorption.",
    }),
    ------------------------------------------------------------------ shadow_construct
    boss({
        id = "stalker",
        prefab = "stalker",
        family = "shadow_construct",
        health = 4000,
        health_ref = "TUNING.STALKER_HEALTH = 4000",
        boundary = true,
        boundary_note = "equals threshold 4000; boundary -> large",
        terrain = "land",
        epic = true,
        source = "scripts/prefabs/stalker.lua",
        controller = "inst.canfight gates combat for the stalker family",
        adapt = "Cave stalker. Snare/spikes/channelers/minions/mind-control are official; keep official gate usage and phase-2 health trigger.",
    }),
    boss({
        id = "stalker_forest",
        prefab = "stalker_forest",
        family = "shadow_construct",
        health = 4000,
        health_ref = "TUNING.STALKER_HEALTH = 4000",
        boundary = true,
        boundary_note = "equals threshold 4000; boundary -> large",
        terrain = "land",
        epic = true,
        source = "scripts/prefabs/stalker.lua",
        flags = {
            "canfight is NOT set for stalker_forest: it has health+combat components but no attack targets (DoNotKeepTargetFn)",
        },
        adapt = "Forest stalker is a non-attacking giant. Skills are defined for parity but MUST stay dormant unless the runtime confirms an official combat engagement; recorded as an adapt risk, not claimed playable.",
    }),
    boss({
        id = "stalker_atrium",
        prefab = "stalker_atrium",
        family = "shadow_construct",
        health = 16000,
        health_ref = "TUNING.STALKER_ATRIUM_HEALTH = 16000",
        terrain = "land",
        epic = true,
        source = "scripts/prefabs/stalker.lua",
        phases = { "phase1", "phase2" },
        transition = "official",
        adapt = "Ancient Fuelweaver form. Official shield/hasshield gate, door use and minion count are preserved; Mod must not bypass _hasshield.",
    }),
    boss({
        id = "daywalker",
        prefab = "daywalker",
        family = "shadow_construct",
        health = 10000,
        health_ref = "TUNING.DAYWALKER_HEALTH = 10000",
        terrain = "land",
        epic = true,
        source = "scripts/prefabs/daywalker.lua",
        adapt = "Ruins Daywalker; spawns shadow_leech adds (official). Regeneration while out of combat is official (DAYWALKER_HEALTH_REGEN = 25/s).",
    }),
    boss({
        id = "daywalker2",
        prefab = "daywalker2",
        family = "shadow_construct",
        health = 10000,
        health_ref = "TUNING.DAYWALKER_HEALTH = 10000",
        terrain = "land",
        epic = true,
        source = "scripts/prefabs/daywalker2.lua",
        health_note = "DAYWALKER2_DAMAGE_TAKEN_MULT = 0.8 official armour; regen 25/s out of combat",
        adapt = "Second Daywalker (junk-pile). Official item-wielding (DAYWALKER2_MULTIWIELD_CD), buried state and cannon are preserved.",
    }),
    ------------------------------------------------------------------ ocean_predator
    boss({
        id = "malbatross",
        prefab = "malbatross",
        family = "ocean_predator",
        health = 5000,
        health_ref = "TUNING.MALBATROSS_HEALTH = 2500 * 2",
        terrain = "ocean",
        epic = true,
        source = "scripts/prefabs/malbatross.lua",
        terrain_note = "flies above the ocean; boat-level combat",
        adapt = "Ocean-only. Official boat damage/push and stolen-fish logic preserved; Mod skills must be sea-safe (no land placement).",
    }),
    boss({
        id = "crabking",
        prefab = "crabking",
        family = "ocean_predator",
        health = 12000,
        health_ref = "TUNING.CRABKING_HEALTH = 12000",
        terrain = "ocean",
        epic = true,
        source = "scripts/prefabs/crabking.lua",
        health_note = "CRABKING_HEALTH_BONUS = 1000 per mechanic stone; combat maximum improves with socketed gems",
        controller = "crabking holds health; claws/cannons/icewalls are separate official entities",
        shared_health = "crabking_claw (CRABKING_CLAW_HEALTH), crabking_cannontower (300), crabking_icewall (100)",
        phases = { "stage1", "stage2" },
        transition = "official",
        adapt = "Ocean arena. Official stage thresholds, claw regen, icewall break and geyser casts preserved; Mod must not delete official claws/towers.",
    }),
    boss({
        id = "sharkboi",
        prefab = "sharkboi",
        family = "ocean_predator",
        health = 8000,
        health_ref = "TUNING.SHARKBOI_HEALTH = 8000",
        terrain = "land",
        epic = true,
        source = "scripts/prefabs/sharkboi.lua",
        terrain_note = "land arena form; ocean form is sharkboi_water",
        water_form = "sharkboi_water",
        adapt = "Arena shrink/ice mechanics are official. sharkboi_water is the ocean movement adapter with NO health component; skills must target sharkboi and treat sharkboi_water as a movement adapter only.",
    }),
    ------------------------------------------------------------------ eye_terror
    boss({
        id = "eyeofterror",
        prefab = "eyeofterror",
        family = "eye_terror",
        health = 5000,
        health_ref = "TUNING.EYEOFTERROR_HEALTH = 5000",
        terrain = "land",
        epic = true,
        source = "scripts/prefabs/eyeofterror.lua",
        health_note = "heals EYEOFTERROR_HEALTHPCT_PERDAY = 5%/day and transforms to the Twins",
        phases = { "eye", "twins" },
        transition = "official",
        adapt = "Official phase transition into twinofterror1/2 must be preserved; Mod skills stop while the eye transforms.",
    }),
    boss({
        id = "twinofterror1",
        prefab = "twinofterror1",
        family = "eye_terror",
        health = 10000,
        health_ref = "TUNING.TWIN1_HEALTH = 10000",
        terrain = "land",
        epic = true,
        source = "scripts/prefabs/eyeofterror.lua",
        controller = "twinmanager coordinates the pair",
        shared_health = "twin death/summon handled by twinmanager; transform back when combined health drops",
        adapt = "First twin. Official twinmanager coordination is authoritative; Mod must not manage twin lifecycle.",
    }),
    boss({
        id = "twinofterror2",
        prefab = "twinofterror2",
        family = "eye_terror",
        health = 10000,
        health_ref = "TUNING.TWIN2_HEALTH = 10000",
        terrain = "land",
        epic = true,
        source = "scripts/prefabs/eyeofterror.lua",
        controller = "twinmanager coordinates the pair",
        shared_health = "paired with twinofterror1",
        adapt = "Second twin. Same twinmanager rules; treat the pair as one encounter, never double-count participants.",
    }),
    ------------------------------------------------------------------ clockwork
    boss({
        id = "wagboss_robot",
        prefab = "wagboss_robot",
        family = "clockwork",
        health = 22500,
        health_ref = "TUNING.WAGBOSS_ROBOT_HEALTH = 22500",
        terrain = "land",
        epic = true,
        source = "scripts/prefabs/wagboss_robot.lua",
        controller = "wagboss_robot holds health; legs/beam are separate official entities",
        shared_health = "wagboss_robot_leg (phase parts)",
        phases = { "stationary", "mobile" },
        transition = "official",
        adapt = "Official beam/leg phase changes preserved. Mod must not detach official legs or hijack the beam.",
    }),
    boss({
        id = "vault_pillar_guard",
        prefab = "vault_pillar_guard",
        family = "clockwork",
        health = 6000,
        health_ref = "TUNING.VAULT_PILLAR_GUARD_HEALTH = 6000",
        terrain = "land",
        epic = true,
        source = "scripts/prefabs/vault_pillar_guard.lua",
        health_note = "official stagger window (6-15s) and stagger damage mult 1.5",
        dormancy = "vault_pillar_guard_dormant and vault_pillar_guard_constr are non-combat build states",
        adapt = "Ruins vault guard. Official stagger window and spin/quickjump cooldowns preserved; dormant/construction prefabs are not bosses.",
    }),
    ------------------------------------------------------------------ lunar_construct
    boss({
        id = "alterguardian_phase1",
        prefab = "alterguardian_phase1",
        family = "lunar_construct",
        health = 10000,
        health_ref = "TUNING.ALTERGUARDIAN_PHASE1_HEALTH = 10000",
        terrain = "land",
        epic = true,
        source = "scripts/prefabs/alterguardian_phase1.lua",
        phases = { "phase1", "phase2", "phase3" },
        transition = "official",
        controller = "each phase is its own prefab; official transition spawns the next phase",
        shared_health = "phase2 start = ALTERGUARDIAN_PHASE2_STARTHEALTH 13000, phase3 start = 14000",
        adapt = "Celestial Champion phase 1. Official phase transitions spawn phase2/phase3; Mod must not block or duplicate them.",
    }),
    boss({
        id = "alterguardian_phase1_lunarrift",
        prefab = "alterguardian_phase1_lunarrift",
        family = "lunar_construct",
        health = 8000,
        health_ref = "TUNING.ALTERGUARDIAN_PHASE1_LUNARRIFT_HEALTH = 8000",
        terrain = "land",
        epic = true,
        source = "scripts/prefabs/alterguardian_phase1.lua",
        controller = "lunarrift variant of phase 1",
        shared_health = "gestalt-lunar rift spawn path",
        adapt = "Lunar-rift-invasion variant of phase 1. Same official transition chain.",
    }),
    boss({
        id = "alterguardian_phase2",
        prefab = "alterguardian_phase2",
        family = "lunar_construct",
        health = 20000,
        health_ref = "TUNING.ALTERGUARDIAN_PHASE2_MAXHEALTH = 20000 (start 13000)",
        terrain = "land",
        epic = true,
        source = "scripts/prefabs/alterguardian_phase2.lua",
        phases = { "phase2", "phase3" },
        transition = "official",
        controller = "starts from ALTERGUARDIAN_PHASE2_STARTHEALTH, full-heals to MAXHEALTH on official transition",
        adapt = "Phase 2 spike-trail state. The official start->max health jump must NOT be confused with the SetMaxHealth full-heal hazard.",
    }),
    boss({
        id = "alterguardian_phase3",
        prefab = "alterguardian_phase3",
        family = "lunar_construct",
        health = 22500,
        health_ref = "TUNING.ALTERGUARDIAN_PHASE3_MAXHEALTH = 22500 (start 14000)",
        terrain = "land",
        epic = true,
        source = "scripts/prefabs/alterguardian_phase3.lua",
        controller = "ALTERGUARDIAN_PHASE3_STARTHEALTH = 14000 then MAXHEALTH",
        shared_health = "alterguardian_phase3dead is the official dead state",
        adapt = "Phase 3 laser/trap. Official start->max health jump and dead prefab preserved.",
    }),
    boss({
        id = "alterguardian_phase4_lunarrift",
        prefab = "alterguardian_phase4_lunarrift",
        family = "lunar_construct",
        health = 16000,
        health_ref = "TUNING.ALTERGUARDIAN_PHASE4_LUNARRIFT_HEALTH = 16000",
        terrain = "land",
        epic = true,
        source = "scripts/prefabs/alterguardian_phase4_lunarrift.lua",
        adapt = "Lunar-rift phase 4 slam/erupt. Official slam/erupt fx and transitions preserved.",
    }),
    ------------------------------------------------------------------ shadow_chess
    boss({
        id = "shadow_rook",
        prefab = "shadow_rook",
        family = "shadow_chess",
        health = 10000,
        health_ref = "TUNING.SHADOW_ROOK.HEALTH = {1000, 4000, 10000}",
        health_note = "max level 3 = 10000; lifecycle-variable health uses the combat maximum",
        terrain = "land",
        epic = true,
        source = "scripts/prefabs/shadowchesspieces.lua",
        adapt = "Levels are procedural. Mod skills scale with the entity's current level, not only the max.",
    }),
    boss({
        id = "shadow_knight",
        prefab = "shadow_knight",
        family = "shadow_chess",
        health = 8100,
        health_ref = "TUNING.SHADOW_KNIGHT.HEALTH = {900, 2700, 8100}",
        health_note = "max level 3 = 8100",
        terrain = "land",
        epic = true,
        source = "scripts/prefabs/shadowchesspieces.lua",
        adapt = "Levels are procedural; level 3 crosses the large threshold.",
    }),
    boss({
        id = "shadow_bishop",
        prefab = "shadow_bishop",
        family = "shadow_chess",
        health = 7500,
        health_ref = "TUNING.SHADOW_BISHOP.HEALTH = {800, 2500, 7500}",
        health_note = "max level 3 = 7500",
        terrain = "land",
        epic = true,
        source = "scripts/prefabs/shadowchesspieces.lua",
        adapt = "Levels are procedural; level 3 crosses the large threshold.",
    }),
    ------------------------------------------------------------------ small
    boss({
        id = "spiderqueen",
        prefab = "spiderqueen",
        family = "arachnid",
        health = 2500,
        health_ref = "TUNING.SPIDERQUEEN_HEALTH = 1250 * 2",
        terrain = "land",
        epic = true,
        source = "scripts/prefabs/spiderqueen.lua",
        adapt = "M2 slice boss. Official brood spawning and hit-recovery (1.5s) preserved.",
    }),
    boss({
        id = "leif",
        prefab = "leif",
        family = "tree",
        health = 3750,
        health_ref = "TUNING.LEIF_HEALTH = 3000 * scale (evergreen leifscale max 1.25)",
        health_note = "base 3000; max scale 1.25 -> 3750 < threshold",
        terrain = "land",
        epic = true,
        source = "scripts/prefabs/leif.lua",
        adapt = "Treeguard. Scale affects size and speed too; skill reach must read the entity scale.",
    }),
    boss({
        id = "leif_sparse",
        prefab = "leif_sparse",
        family = "tree",
        health = 3750,
        health_ref = "TUNING.LEIF_HEALTH = 3000 * scale",
        health_note = "base 3000; max scale 1.25 -> 3750 < threshold",
        terrain = "land",
        epic = true,
        source = "scripts/prefabs/leif.lua",
        adapt = "Lumpy/sparse treeguard; same offical scale system.",
    }),
    boss({
        id = "lordfruitfly",
        prefab = "lordfruitfly",
        family = "fly",
        health = 1500,
        health_ref = "TUNING.LORDFRUITFLY_HEALTH = 1500",
        terrain = "flying",
        epic = true,
        source = "scripts/prefabs/fruitfly.lua",
        adapt = "Friendly Fruit Fly fruitfly / friendlyfruitfly are separate friendly entities, not the boss.",
    }),
    boss({
        id = "warg",
        prefab = "warg",
        family = "hound_pack",
        health = 1800,
        health_ref = "TUNING.WARG_HEALTH = 600 * 3",
        terrain = "land",
        epic = nil,
        source = "scripts/prefabs/warg.lua",
        controller = "inst.SpawnHounds / inst.NumHoundsToSpawn are per-variant",
        adapt = "Common miniboss. Official howl hound summon is bounded by inst.max_hound_spawns; Mod add-support reuses the same budget rules.",
    }),
    boss({
        id = "claywarg",
        prefab = "claywarg",
        family = "hound_pack",
        health = 1800,
        health_ref = "TUNING.WARG_HEALTH = 600 * 3",
        terrain = "land",
        epic = nil,
        source = "scripts/prefabs/warg.lua",
        controller = "claywarg does not summon (NumHoundsToSpawn = NoHoundsToSpawn)",
        adapt = "Clay statue form. Official statue state and reanimation are preserved; no Mod skill while a statue.",
    }),
    boss({
        id = "gingerbreadwarg",
        prefab = "gingerbreadwarg",
        family = "hound_pack",
        health = 1800,
        health_ref = "TUNING.WARG_HEALTH = 600 * 3",
        terrain = "land",
        epic = nil,
        source = "scripts/prefabs/warg.lua",
        controller = "gingerbreadwarg does not summon; uses goo icing",
        adapt = "Winter's Feast form. Official goo-icing projectile attack preserved.",
    }),
    boss({
        id = "mutatedwarg",
        prefab = "mutatedwarg",
        family = "hound_pack",
        health = 3000,
        health_ref = "TUNING.MUTATED_WARG_HEALTH = 3000",
        terrain = "land",
        epic = true,
        source = "scripts/prefabs/warg.lua",
        controller = "mutatedwarg summons hounds and has a flamethrower timer",
        adapt = "Lunar mutant. Official flamethrower cooldown and planar damage preserved; ember/flame pools must be owner-cleaned by the Mod only for its own adds.",
    }),
    boss({
        id = "walrus",
        prefab = "walrus",
        family = "miniboss_ambush",
        health = 300,
        health_ref = "TUNING.WALRUS_HEALTH = 150 * 2",
        terrain = "land",
        epic = nil,
        source = "scripts/prefabs/walrus.lua",
        role = "miniboss",
        adapt = "MacTusk. Official dart/melee range and regen period preserved. LITTLE_WALRUS (100 hp) is an add, not the boss.",
    }),
    boss({
        id = "spat",
        prefab = "spat",
        family = "miniboss_ambush",
        health = 800,
        health_ref = "TUNING.SPAT_HEALTH = 800",
        terrain = "land",
        epic = nil,
        source = "scripts/prefabs/spat.lua",
        role = "miniboss",
        adapt = "Hunt ambusher. Official phlegm projectile (spat_bomb) and pin (pinnable) preserved; spat_bomb is a projectile, not a boss.",
    }),
    boss({
        id = "archive_centipede",
        prefab = "archive_centipede",
        family = "burrow_ambush",
        health = 1200,
        health_ref = "TUNING.ARCHIVE_CENTIPEDE.HEALTH = 400 * 3",
        terrain = "land",
        epic = nil,
        source = "scripts/prefabs/archive_centipede.lua",
        role = "miniboss",
        adapt = "Archive miniboss; husk (HUSK_HEALTH = 300) is a derivative body part.",
    }),
}

-- Non-independent / non-combat objects, documented so nothing is silently lost.
M.EXCLUDED = {
    {
        prefab = "boarrior",
        reason = "The Forge-only event boss; no survival spawn path",
        source = "scripts/prefabs/lavaarena_boarrior.lua",
    },
    {
        prefab = "beetletaur",
        reason = "The Forge-only event boss; no survival spawn path",
        source = "scripts/prefabs/lavaarena_beetletaur.lua",
    },
    {
        prefab = "stalker_npc",
        reason = "Non-combat NPC form of the stalker (isnpc = true)",
        source = "scripts/prefabs/stalker.lua",
    },
    {
        prefab = "stalker_npc_combat",
        reason = "Commented-out registration in the official file; not spawned",
        source = "scripts/prefabs/stalker.lua",
    },
    {
        prefab = "worm_boss_head",
        reason = "Body adapter of worm_boss (shared controller health)",
        source = "scripts/prefabs/worm_boss.lua",
    },
    { prefab = "worm_boss_tail", reason = "Body adapter of worm_boss", source = "scripts/prefabs/worm_boss.lua" },
    {
        prefab = "worm_boss_segment",
        reason = "Body adapter of worm_boss; invincible segment",
        source = "scripts/prefabs/worm_boss.lua",
    },
    {
        prefab = "twinmanager",
        reason = "Manager entity coordinating twinofterror1/2, not a combat body",
        source = "scripts/prefabs/eyeofterror.lua",
    },
    {
        prefab = "crabking_claw",
        reason = "Summoned limb of crabking (200 hp)",
        source = "scripts/prefabs/crabking.lua",
    },
    {
        prefab = "crabking_cannontower",
        reason = "Stationary crabking turret (300 hp)",
        source = "scripts/prefabs/crabking.lua",
    },
    {
        prefab = "crabking_icewall",
        reason = "Destructible crabking wall (100 hp)",
        source = "scripts/prefabs/crabking.lua",
    },
    {
        prefab = "wagboss_robot_leg",
        reason = "Separate limb entity of wagboss_robot",
        source = "scripts/prefabs/wagboss_robot.lua",
    },
    {
        prefab = "vault_pillar_guard_dormant",
        reason = "Dormant (non-combat) state of vault_pillar_guard",
        source = "scripts/prefabs/vault_pillar_guard.lua",
    },
    {
        prefab = "vault_pillar_guard_constr",
        reason = "Construction (non-combat) state of vault_pillar_guard",
        source = "scripts/prefabs/vault_pillar_guard.lua",
    },
    {
        prefab = "sharkboi_water",
        reason = "Ocean movement adapter of sharkboi; has NO health component",
        source = "scripts/prefabs/sharkboi_water.lua",
    },
    {
        prefab = "deciduous_root",
        reason = "Deciduous-monster attack helper (whip root), not a standalone boss",
        source = "scripts/prefabs/deciduous_root.lua",
    },
    { prefab = "shadowchanneler", reason = "stalker_atrium summoned helper", source = "scripts/prefabs/stalker.lua" },
    { prefab = "stalker_minion", reason = "stalker summoned minion", source = "scripts/prefabs/stalker_minions.lua" },
    { prefab = "shadow_leech", reason = "daywalker summoned add", source = "scripts/prefabs/daywalker.lua" },
    { prefab = "mossling", reason = "moose egg child, not the boss", source = "scripts/prefabs/mossling.lua" },
    {
        prefab = "alterguardian_phase3dead",
        reason = "Official dead-state marker of phase 3",
        source = "scripts/prefabs/alterguardian_phase3dead.lua",
    },
    { prefab = "wargcorpse", reason = "Corpse prop", source = "scripts/prefabs/warg.lua" },
    { prefab = "koalefantcorpse", reason = "Hunt corpse prop", source = "scripts/prefabs/warg.lua" },
}

M.UNRESOLVED = {
    {
        name = "varglet",
        reason = "No Prefab registration and no reference exists anywhere in Build 756039 scripts (case-insensitive search). Requested audit item is reported NON-EXISTENT rather than invented.",
    },
    {
        name = "leif_short",
        reason = "Research mention only; not registered in the official build. leif and leif_sparse are the real names.",
    },
}

local by_id, by_prefab = {}, {}
for _, b in ipairs(M.BOSSES) do
    by_id[b.id] = b
    by_prefab[b.prefab] = b
end

function M.by_id(id)
    return by_id[id]
end
function M.by_prefab(p)
    return by_prefab[p]
end

function M.large()
    local out = {}
    for _, b in ipairs(M.BOSSES) do
        if b.large then
            table.insert(out, b)
        end
    end
    return out
end

function M.small()
    local out = {}
    for _, b in ipairs(M.BOSSES) do
        if not b.large then
            table.insert(out, b)
        end
    end
    return out
end

function M.count(class)
    if class == "large" then
        return #M.large()
    end
    if class == "small" then
        return #M.small()
    end
    return #M.BOSSES
end

--- Every prefab name that this catalog asserts exists officially.
function M.prefab_names()
    local out = {}
    for _, b in ipairs(M.BOSSES) do
        table.insert(out, b.prefab)
    end
    return out
end

return M
