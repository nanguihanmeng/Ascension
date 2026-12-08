local echoes = require("ascension.bosses.stalker_atrium.echo_lifecycle")

local function solid_for(viewer)
    return viewer and viewer._asc_stalker_echo_solid and viewer._asc_stalker_echo_solid:value()
end

local function combat_target(inst, target)
    local owner = inst._asc_stalker_echo_owner
    return owner
        and owner:IsValid()
        and not owner.components.health:IsDead()
        and not owner._asc_stalker_dialogue
        and owner:IsNearAtrium(inst)
        and target
        and target:IsValid()
        and target:HasTag("player")
        and owner:IsNearAtrium(target)
        and inst.components.combat:CanTarget(target)
end

local function cancel_native(inst)
    if inst._asc_spiral then
        inst._asc_spiral:Cancel()
        inst._asc_spiral = nil
    end
    for spike in pairs(inst._asc_spikes) do
        if spike:IsValid() then
            spike:Remove()
        end
    end
end

local function spawn_spikes(inst)
    cancel_native(inst)
    local x, _, z = inst.Transform:GetWorldPosition()
    local angle, index = math.random() * TWOPI, 0
    inst._asc_spiral = inst:DoPeriodicTask(2 * FRAMES, function()
        index = index + 1
        local radius = 2 + 0.2 * index
        angle = angle + (inst._asc_echo_kind == "forest" and 1 or -1) * PI * 1.7 / radius
        local px, pz = x + radius * math.cos(angle), z + radius * math.sin(angle)
        if TheWorld.Map:IsPassableAtPoint(px, 0, pz) then
            local spike = SpawnPrefab("fossilspike2")
            if spike then
                inst._asc_spikes[spike] = true
                spike:ListenForEvent("onremove", function()
                    inst._asc_spikes[spike] = nil
                end)
                spike.Transform:SetPosition(px, 0, pz)
                spike.components.combat.playerdamagepercent = 0.25
                spike.components.combat.customdamagemultfn = function()
                    return echoes.DamageScale(inst)
                end
                spike:RestartSpike(0, (index - 1) % 7 + 1, index / 30)
            end
        end
        if index == 30 then
            inst._asc_spiral:Cancel()
            inst._asc_spiral = nil
        end
    end, 0)
end

local function spawn_snares(inst, targets)
    local owner = inst._asc_stalker_echo_owner
    if owner and owner:IsValid() and not owner._asc_stalker_dialogue then
        owner.SpawnSnares(inst, targets)
    end
end

local function start_ability(inst, ability)
    local timer = inst.components.timer
    local name = ability .. "_cd"
    timer:StopTimer(name)
    timer:StartTimer(name, TUNING["STALKER_" .. string.upper(name)])
end

local function enemy_of_echo(target, inst)
    return target ~= inst._asc_stalker_echo_owner and not target:HasTag("shadow_aligned")
end

local function native_attack(inst, state, target)
    if
        not combat_target(inst, target)
        or (inst.sg.currentstate.name ~= "idle" and inst.sg.currentstate.name ~= "walk")
        or inst.components.timer:TimerExists(state .. "_cd")
        or (state == "attack" and not target:IsNear(inst, TUNING.STALKER_ATTACK_RANGE))
        or (state == "snare" and not target:IsNear(inst, TUNING.STALKER_SNARE_MAX_RANGE))
        or (state == "spikes" and not target:IsNear(inst, 8))
    then
        return
    end
    inst.components.combat:SetTarget(target)
    if inst.components.combat.target ~= target then
        return
    end
    inst:ForceFacePoint(target.Transform:GetWorldPosition())
    inst.sg:GoToState(state, state == "snare" and { target } or nil)
end

local function approach(inst)
    local state = inst.sg.currentstate.name
    if state ~= "idle" and state ~= "walk" then
        return
    end
    local owner = inst._asc_stalker_echo_owner
    local target = owner and owner.components.combat.target
    if combat_target(inst, target) and not target:IsNear(inst, TUNING.STALKER_ATTACK_RANGE * 0.9) then
        local x, _, z = inst.Transform:GetWorldPosition()
        local tx, _, tz = target.Transform:GetWorldPosition()
        local distance = math.sqrt((tx - x) ^ 2 + (tz - z) ^ 2)
        local step = math.min(1.6, distance)
        local px, pz = x + (tx - x) * step / distance, z + (tz - z) * step / distance
        if
            TheWorld.Map:IsPassableAtPoint(px, 0, pz)
            and TheWorld.Pathfinder:IsClear(x, 0, z, px, 0, pz, inst.components.locomotor.pathcaps)
        then
            if state ~= "walk" then
                inst.sg:GoToState("walk")
            end
            inst:ForceFacePoint(tx, 0, tz)
            inst.components.locomotor:WalkForward(true)
            return
        end
    end
    if state == "walk" then
        inst.sg:GoToState("idle")
    end
end

local function refresh_view(inst)
    local solid = solid_for(ThePlayer) == true
    if inst._asc_echo_solid ~= solid then
        inst._asc_echo_solid = solid
        inst.AnimState:OverrideMultColour(1, 1, 1, solid and 1 or 0.27)
    end
end

local function echo(kind, build, colour)
    local assets = {
        Asset("ANIM", "anim/stalker_basic.zip"),
        Asset("ANIM", "anim/stalker_action.zip"),
        Asset("ANIM", "anim/stalker_shadow_build.zip"),
        Asset("ANIM", "anim/" .. build .. ".zip"),
        Asset("ANIM", "anim/stalker_atrium/asc_stalker_weave.zip"),
        Asset("ANIM", "anim/stalker_atrium/asc_stalker_normal.zip"),
        Asset("ANIM", "anim/stalker_atrium/asc_stalker_expanded.zip"),
    }
    local function fn()
        local inst = CreateEntity()
        inst.entity:AddTransform()
        inst.entity:AddAnimState()
        inst.entity:AddSoundEmitter()
        inst.entity:AddNetwork()
        inst.Transform:SetFourFaced()
        MakeCharacterPhysics(inst, 250, 0.62)
        RemovePhysicsColliders(inst)
        inst.AnimState:SetBank("stalker")
        inst.AnimState:SetBuild("stalker_shadow_build")
        inst.AnimState:AddOverrideBuild(build)
        inst.AnimState:PlayAnimation("idle", true)
        inst:AddTag("asc_stalker_weave")
        inst:AddTag("asc_stalker_echo")
        inst:AddTag("monster")
        inst:AddTag("hostile")
        inst:AddTag("shadow_aligned")
        inst._asc_echo_kind = kind
        local talker = inst:AddComponent("talker")
        talker.fontsize = 40
        talker.font = TALKINGFONT
        talker.colour = colour
        talker.name_colour = colour
        talker.offset = Vector3(0, -475, 0)
        talker.symbol = "fossil_chest"
        talker.chaticon = "npcchatflair_stalker"
        talker:MakeChatter()
        if not TheNet:IsDedicated() then
            inst:DoPeriodicTask(0.15, refresh_view, 0)
            inst.controller_priority_override_is_targeting_player = function()
                return solid_for(ThePlayer) == true
            end
        end
        inst.entity:SetPristine()
        if not TheWorld.ismastersim then
            return inst
        end
        inst.persists = false
        inst:AddComponent("inspectable")
        inst:AddComponent("health")
        inst.components.health.nofadeout = true
        inst.components.health:SetMaxHealth(600)
        inst:AddComponent("combat")
        inst.components.combat:SetDefaultDamage(120)
        inst.components.combat.playerdamagepercent = 0.25
        inst.components.combat:SetRange(TUNING.STALKER_ATTACK_RANGE, TUNING.STALKER_HIT_RANGE)
        local do_area_attack = inst.components.combat.DoAreaAttack
        inst.components.combat.DoAreaAttack = function(
            self,
            target,
            range,
            weapon,
            validfn,
            stimuli,
            excludetags,
            onlyontarget
        )
            return do_area_attack(self, target, range, weapon, function(victim, actor)
                return enemy_of_echo(victim, actor) and (not validfn or validfn(victim, actor))
            end, stimuli, excludetags, onlyontarget)
        end
        inst:AddComponent("timer")
        inst:AddComponent("epicscare")
        inst.components.epicscare:SetRange(TUNING.STALKER_EPICSCARE_RANGE)
        inst:AddComponent("locomotor")
        inst.components.locomotor.walkspeed = TUNING.STALKER_SPEED
        inst._asc_spikes = {}
        inst.AscCancelNative = cancel_native
        inst.AscNativeAttack = native_attack
        inst.StartAbility = start_ability
        inst.SpawnSnares = spawn_snares
        inst.SpawnSpikes = spawn_spikes
        inst:ListenForEvent("onremove", cancel_native)
        inst:SetStateGraph("SGasc_stalker_echo")
        inst:DoPeriodicTask(0.3, approach, 0.3)
        return inst
    end
    return Prefab("asc_stalker_echo_" .. kind, fn, assets, { "fossilspike2", "horrorfuel" })
end

return echo("forest", "stalker_forest_build", Vector3(195 / 255, 219 / 255, 155 / 255)),
    echo("cave", "stalker_cave_build", Vector3(168 / 255, 200 / 255, 236 / 255))
