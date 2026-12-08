-- Native death provenance and concrete item identity are both required.
local profiles = require("ascension.engine.native_loot_profiles")
local M = {}
local info = debug and debug.getinfo
local getlocal = debug and debug.getlocal
local getupvalue = debug and debug.getupvalue
local random_antlion = { trinket_1 = 2, trinket_3 = 2, trinket_8 = 2, trinket_9 = 2, antliontrinket = 1 }
local hats = { red_mushroomhat_blueprint = true, green_mushroomhat_blueprint = true, blue_mushroomhat_blueprint = true }
local spores = { spore_small = true, spore_medium = true, spore_tall = true }
-- Calls inside the named vanilla loot setup functions. Generated random
-- choices are observed once and never regenerated.
local setup_lines = {
    mutateddeerclops = { fixed = { 652 } },
    mutatedbearger = { fixed = { 755 } },
    mutatedwarg = { fixed = { 779 } },
    daywalker = { fixed = { 1101 } },
    daywalker2 = { random = { 1046, 1051, 1055 } },
    stalker = { chance = { 1561, 1563, 1564, 1565, 1566, 1567 } },
    stalker_atrium = {
        chance = { 1013, 1015, 1016, 1017, 1018, 1019, 1020, 1021, 1022, 1023, 1024, 1026, 1027, 1028, 1029 },
    },
    lordfruitfly = { chance = { 113, 116, 117 } },
    vault_pillar_guard = { fixed = { 361 } },
    alterguardian_phase4_lunarrift = { fixed = { 812 } },
    shadow_rook = { fixed = { 67 } },
    shadow_knight = { fixed = { 67 } },
    shadow_bishop = { fixed = { 67 } },
}

local function path(frame)
    if frame and frame.source then
        local source = frame.source:gsub("\\", "/")
        return source:match("^@?scripts/(.+)%.lua$") or source:match("^@?%.%./data/scripts/(.+)%.lua$")
    end
end

local function at(frame, name, line)
    return path(frame) == name and frame.currentline == line
end

local function in_lines(line, lines)
    for _, value in ipairs(lines or {}) do
        if value == line then
            return true
        end
    end
    return false
end

local function from_death(frame, profile)
    return frame and in_lines(frame.currentline, profile.routes[path(frame)])
end

local versions =
    { ["2039181790"] = "Under the Weather Pt.1 v1.5.5.0", ["3360553731"] = "0.4.17.3", ["3435352667"] = "1.0.82" }
local function workshop(frame, id, file, line, definition)
    local source = frame and frame.source and frame.source:gsub("\\", "/")
    local mod, relative
    if source then
        mod, relative = source:match("^@?%.%./mods/(workshop%-%d+)/(.+)%.lua$")
        if not mod then
            mod, relative = source:match("^@?mods/(workshop%-%d+)/(.+)%.lua$")
        end
    end
    if mod ~= "workshop-" .. id or relative ~= file or frame[definition and "linedefined" or "currentline"] ~= line then
        return false
    end
    local known = KnownModIndex and KnownModIndex.GetModInfo and KnownModIndex:GetModInfo(mod)
    return known and known.version == versions[id]
end

local function upvalue(fn, key)
    if type(fn) ~= "function" or not getupvalue then
        return
    end
    for index = 1, 20 do
        local name, value = getupvalue(fn, index)
        if not name then
            break
        end
        if name == key then
            return value
        end
    end
end

local function native_method(fn, line)
    local frame = type(fn) == "function" and info(fn, "S")
    return path(frame) == "components/lootdropper" and frame.linedefined == line
end

local function core_generation(fn)
    if
        not workshop(info(fn, "S"), "3435352667", "postinit/components/lootdropper", 119, true)
        or not native_method(upvalue(fn, "_GenerateLoot"), 186)
    then
        return false
    end
    local variant = upvalue(fn, "VisualVariantPrefabCopyOf")
    local resolve = upvalue(variant, "GetVariantPrefab")
    local copy = upvalue(variant, "CopyVariantFromSource")
    -- The verified resolver can only introduce visualvariant_* identities,
    -- which cannot inherit a native name's source proof.
    return type(variant) == "function"
        and type(resolve) == "function"
        and type(copy) == "function"
        and workshop(info(variant, "S"), "3435352667", "postinit/components/lootdropper", 106, true)
        and workshop(info(resolve, "S"), "3435352667", "scripts/prefabs/visualvariant_defs", 14, true)
        and workshop(info(copy, "S"), "3435352667", "scripts/prefabs/visualvariant_defs", 19, true)
        and upvalue(variant, "POSSIBLE_VARIANTS") == upvalue(resolve, "POSSIBLE_VARIANTS")
end

local function native_death(dropper, profile, um_drop)
    local level = 4 -- this helper, our hook, native DropLoot, then its caller
    local frame = info(level, "fSl")
    if frame and frame.what == "tail" then
        -- UM's native fallback is a proper Lua 5.1 tail call.
        if not um_drop or dropper.DropLoot ~= um_drop then
            return false
        end
        level = level + 1
        frame = info(level, "fSl")
    elseif workshop(frame, "3435352667", "postinit/components/lootdropper", 86) then
        local _, owner = getlocal(level, 1)
        if owner ~= dropper or not native_method(upvalue(frame.func, "_DropLoot"), 415) then
            return false
        end
        level = level + 1
        frame = info(level, "fSl")
    elseif workshop(frame, "3360553731", "scripts/tools/upvalueBWB", 1145) then
        local before, after = upvalue(frame.func, "beforeFn"), upvalue(frame.func, "afterFn")
        if
            not native_method(upvalue(frame.func, "oldVal"), 415)
            or type(before) ~= "function"
            or type(after) ~= "function"
            or not workshop(
                info(before, "S"),
                "3360553731",
                "scripts/mains/postinit/prefabs/bwb_treasurebag",
                1049,
                true
            )
            or not workshop(
                info(after, "S"),
                "3360553731",
                "scripts/mains/postinit/prefabs/bwb_treasurebag",
                1053,
                true
            )
            or upvalue(before, "inst") ~= dropper.inst
            or upvalue(after, "inst") ~= dropper.inst
        then
            return false
        end
        level = level + 1
        frame = info(level, "fSl")
    end
    if at(frame, "entityscript", 2189) then
        frame = info(level + 1, "Sl")
    end
    return from_death(frame, profile)
end

local function add(signature, name, value)
    if type(name) ~= "string" then
        return
    end
    local values = signature[name] or {}
    signature[name] = values
    local key = tostring(value)
    values[key] = (values[key] or 0) + 1
end

local function equal(a, b)
    if a == nil or b == nil then
        return a == b
    end
    for k, v in pairs(a) do
        if b[k] ~= v then
            return false
        end
    end
    for k, v in pairs(b) do
        if a[k] ~= v then
            return false
        end
    end
    return true
end

local function match(approved, actual, expected)
    for name in pairs(actual) do
        if not equal(expected[name], actual[name]) then
            approved[name] = false
        elseif approved[name] == nil then
            approved[name] = true
        end
    end
end

local function toad_chance(dropper, dark)
    local result, hat_count, light_count, full_spores, half_spores = {}, 0, 0, 0, 0
    local seen = {}
    for _, row in ipairs(dropper.chanceloot or {}) do
        local name, chance = row.prefab, row.chance
        if hats[name] and chance == 1 and not seen[name] then
            seen[name], hat_count = true, hat_count + 1
            add(result, name, chance)
        elseif
            not dark
            and chance == 1
            and (name == "mushroom_light_blueprint" or name == "mushroom_light2_blueprint")
        then
            light_count = light_count + 1
            add(result, name, chance)
        elseif spores[name] and (chance == 1 or chance == 0.5) then
            if chance == 1 then
                full_spores = full_spores + 1
            else
                half_spores = half_spores + 1
            end
            add(result, name, chance)
        end
    end
    if hat_count ~= (dark and 2 or 1) or light_count ~= (dark and 0 or 1) or full_spores ~= 2 or half_spores ~= 1 then
        return {}
    end
    -- A duplicated identity in a mixed list cannot inherit the first row's proof.
    return result
end

local function set_keys(expected, names)
    for _, name in ipairs(names or {}) do
        add(expected, name, 1)
    end
end

local function eligible(dropper, profile, evidence)
    local prefab, approved = dropper.inst.prefab, {}
    local actual, expected = {}, {}
    for _, row in ipairs(LootTables[dropper.chanceloottable] or {}) do
        add(actual, row[1], row[2])
    end
    if dropper.chanceloottable == profile.shared then
        for _, row in ipairs(profile.chance or {}) do
            add(expected, row[1], row[2])
        end
    end
    match(approved, actual, expected)
    actual, expected = {}, evidence.fixed
    set_keys(actual, dropper.loot)
    set_keys(expected, profile.fixed)
    if prefab == "twinofterror1" or prefab == "twinofterror2" then
        set_keys(expected, { "chesspiece_twinsofterror_sketch", "shieldofterror" })
    end
    match(approved, actual, expected)
    actual, expected = {}, evidence.chance
    for _, row in ipairs(dropper.chanceloot or {}) do
        add(actual, row.prefab, row.chance)
    end
    if prefab == "toadstool" or prefab == "toadstool_dark" then
        expected = toad_chance(dropper, prefab == "toadstool_dark")
    elseif prefab == "klaus" and IsSpecialEventActive(SPECIAL_EVENTS.WINTERS_FEAST) then
        add(expected, "winter_food3", 1)
        add(expected, "winter_food3", 1)
    end
    match(approved, actual, expected)
    actual, expected = {}, evidence.random
    local pool = dropper:GetRandomLootTable()
    for _, row in ipairs(pool or {}) do
        add(actual, row.prefab, row.weight)
    end
    if prefab == "antlion" and dropper.numrandomloot == 2 and dropper.chancerandomloot == nil then
        for name, weight in pairs(random_antlion) do
            add(expected, name, weight)
        end
    end
    match(approved, actual, expected)
    -- An unknown secondary producer with the same identity obscures source.
    for _, row in ipairs(dropper.ifnotchanceloot or {}) do
        approved[row.prefab] = false
    end
    if dropper.droprecipeloot and AllRecipes[dropper.inst.prefab] then
        return {}
    end
    return approved
end

local function capture_setup(dropper, profile)
    local evidence = { fixed = {}, chance = {}, random = {} }
    local rules = setup_lines[dropper.inst.prefab]
    if not rules then
        return evidence, function() end
    end
    local restore = {}
    for method, kind in pairs({ SetLoot = "fixed", AddChanceLoot = "chance", AddRandomLoot = "random" }) do
        local original, owned = dropper[method], rawget(dropper, method)
        local function observe(self, name, weight)
            local caller = info(2, "Sl")
            if path(caller) == profile.setup[1] and in_lines(caller.currentline, rules[kind]) then
                if kind == "fixed" then
                    evidence.fixed = {}
                    set_keys(evidence.fixed, name)
                else
                    add(evidence[kind], name, weight)
                end
            end
            return original(self, name, weight)
        end
        dropper[method] = observe
        restore[#restore + 1] = function()
            if dropper[method] == observe then
                dropper[method] = owned
            end
        end
    end
    return evidence, function()
        for _, fn in ipairs(restore) do
            fn()
        end
    end
end

function M.Copy(dropper, name, loot)
    if loot.skinname or loot.skin_id or loot.linked_skinname then
        return nil, "skin"
    end
    local sketch = loot.GetSpecificSketchPrefab and loot:GetSpecificSketchPrefab()
    local teacher = loot.components and loot.components.teacher
    local recipe = teacher and teacher.recipe
    if loot.prefab == "sketch" then
        if sketch ~= name then
            return nil, "sketch"
        end
    elseif loot.prefab == "blueprint" then
        if type(recipe) ~= "string" or name ~= recipe .. "_blueprint" then
            return nil, "blueprint"
        end
    elseif loot.prefab ~= name or (loot.components and loot.components.container) then
        return nil, "identity"
    end
    local src_stack = loot.components and loot.components.stackable
    local copy = dropper:SpawnLootPrefab(name)
    if not copy or not copy:IsValid() then
        return nil, "spawn"
    end
    local components = copy.components or {}
    local wrong = copy == loot
        or copy.prefab ~= loot.prefab
        or (sketch and (not copy.GetSpecificSketchPrefab or copy:GetSpecificSketchPrefab() ~= sketch))
        or (recipe and (not components.teacher or components.teacher.recipe ~= recipe or copy.is_rare ~= loot.is_rare))
        or (src_stack and not components.stackable)
    if wrong then
        if copy ~= loot then
            copy:Remove()
        end
        return nil, "copy-identity"
    end
    if src_stack then
        components.stackable:SetStackSize(src_stack:StackSize())
    end
    return copy
end

function M.Identity(name, loot)
    if not loot or not loot:IsValid() or loot.skinname or loot.skin_id or loot.linked_skinname then
        return false
    end
    if loot.prefab == "sketch" then
        return loot.GetSpecificSketchPrefab and loot:GetSpecificSketchPrefab() == name
    elseif loot.prefab == "blueprint" then
        local teacher = loot.components and loot.components.teacher
        return teacher and teacher.recipe and name == teacher.recipe .. "_blueprint"
    end
    return loot.prefab == name and not (loot.components and loot.components.container)
end

function M.Attach(component)
    local inst = component.inst
    local profile, dropper = profiles[inst.prefab], inst.components.lootdropper
    if not (profile and dropper and info and getlocal and tostring(APP_VERSION) == "765779") then
        return
    end
    local generation = native_method(dropper.GenerateLoot, 186) or core_generation(dropper.GenerateLoot)
    if not generation and inst.prefab ~= "klaus" then
        return
    end
    local source, spawn = dropper.GenerateLoot, dropper.SpawnLootPrefab
    local original_source, original_spawn = rawget(dropper, "GenerateLoot"), rawget(dropper, "SpawnLootPrefab")
    local current_drop = dropper.DropLoot
    local um_drop = workshop(info(current_drop, "S"), "2039181790", "postinit/components/lootdropper", 118, true)
            and native_method(upvalue(current_drop, "_DropLoot"), 415)
            and current_drop
        or nil
    local batch
    local function generate(self)
        local caller = info(2, "Sl")
        batch = nil
        if not at(caller, "components/lootdropper", 416) then
            return source(self)
        end
        if not native_death(self, profile, um_drop) or not component:CanCopyDeathLoot() then
            return source(self)
        end
        local setup = self.lootsetupfn and info(self.lootsetupfn, "S")
        if
            (profile.setup and (path(setup) ~= profile.setup[1] or setup.linedefined ~= profile.setup[2]))
            or (not profile.setup and setup)
        then
            return source(self)
        end
        local evidence, restore = capture_setup(self, profile)
        local ok, list = pcall(source, self)
        restore()
        if not ok then
            error(list, 0)
        end
        local burnable = inst.components.burnable
        if inst:HasTag("burnt") or (burnable and burnable:IsBurning()) then
            return list
        end
        local names = eligible(self, profile, evidence)
        -- A batch belongs to this exact native DropLoot invocation. No new
        -- copies are attributed to the event bus or winter ornament branch.
        batch = { list = list, names = names }
        return list
    end
    local function observe(self, name, ...)
        if not batch or component.copying_death_loot then
            return spawn(self, name, ...)
        end
        local caller = info(2, "Sl")
        local allowed
        if at(caller, "components/lootdropper", 444) then
            if native_death(self, profile, um_drop) then
                -- Confirm the same vanilla call's local 'prefabs', not stale authorization
                -- from another firing or another mod's explicit-list DropLoot.
                local key, list = getlocal(2, 3)
                allowed = key == "prefabs" and list == batch.list
            end
        end
        local loot = spawn(self, name, ...)
        if allowed and batch.names[name] then
            component:DuplicateDeathLoot(name, loot)
        elseif allowed then
            batch.skipped = batch.skipped or {}
            if not batch.skipped[name] then
                batch.skipped[name] = true
                component:DeathLootSkip(name, "unverified-source")
            end
        end
        return loot
    end
    if generation then
        dropper.GenerateLoot, dropper.SpawnLootPrefab = generate, observe
    end
    local function on_key(_, key)
        for level = 2, 10 do
            local frame = info(level, "Sl")
            if not frame then
                break
            end
            if at(frame, "stategraphs/SGklaus", 317) then
                local owner_name, owner = getlocal(level, 1)
                local key_name, original = getlocal(level, 2)
                if owner_name == "inst" and owner == inst and key_name == "key" and original == key then
                    component:DuplicateDeathLoot("klaussackkey", key)
                end
                break
            end
        end
    end
    if inst.prefab == "klaus" then
        inst:ListenForEvent("dropkey", on_key)
    end
    component.release_death_loot = function()
        if dropper.GenerateLoot == generate then
            dropper.GenerateLoot = original_source
        end
        if dropper.SpawnLootPrefab == observe then
            dropper.SpawnLootPrefab = original_spawn
        end
        if inst.prefab == "klaus" then
            inst:RemoveEventCallback("dropkey", on_key)
        end
        batch = nil
    end
end

return M
