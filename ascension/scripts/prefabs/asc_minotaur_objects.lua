local assets = { Asset("ANIM", "anim/rock.zip"), Asset("ANIM", "anim/minotaur/asc_minotaur_warning.zip") }
local Config = require("ascension.bosses.minotaur.config")

local function warningfn()
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddAnimState()
    inst.entity:AddNetwork()
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst.AnimState:SetBank("asc_minotaur_warning")
    inst.AnimState:SetBuild("asc_minotaur_warning")
    inst.AnimState:PlayAnimation("asc_minotaur_warning_landing", true)
    inst.AnimState:SetOrientation(ANIM_ORIENTATION.OnGround)
    inst.AnimState:SetLayer(LAYER_WORLD_BACKGROUND)
    inst.AnimState:SetSortOrder(3)
    inst.AnimState:SetMultColour(1, 0.72, 0.18, 0.85)
    inst.AnimState:SetLightOverride(1)
    inst.entity:SetPristine()
    inst.persists = false
    if not TheWorld.ismastersim then
        return inst
    end
    inst:DoTaskInTime(8, inst.Remove)
    return inst
end

local function decoyfn()
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddAnimState()
    inst.entity:AddNetwork()
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst:AddTag("asc_minotaur_decoy")
    -- No Physics, workable, health or charge_barrier. Even an accidental
    -- overlap cannot stop the physical charge or dispatch native stun.
    inst.AnimState:SetBank("rock")
    inst.AnimState:SetBuild("rock")
    inst.AnimState:PlayAnimation("full")
    inst.AnimState:SetScale(0.4, 0.4)
    inst.entity:SetPristine()
    inst.persists = false
    if not TheWorld.ismastersim then
        return inst
    end
    inst.Reveal = function(v)
        v.AnimState:PlayAnimation("med")
        v.AnimState:SetScale(0.32, 0.27)
        v.AnimState:SetMultColour(1, 1, 1, 0.65)
    end
    inst.SetLanded = function(v)
        v._landed = true
        return true
    end
    inst:DoTaskInTime(Config.stone_ttl, inst.Remove)
    return inst
end

local function stonefn()
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddAnimState()
    inst.entity:AddSoundEmitter()
    inst.entity:AddDynamicShadow()
    inst.entity:AddNetwork()
    MakeObstaclePhysics(inst, Config.stone_radius)
    inst.Physics:SetActive(false)
    inst.AnimState:SetBank("rock")
    inst.AnimState:SetBuild("rock")
    -- Native full rock is about 596 pixels wide at 150 px/metre. .4 matches
    -- this prototype's physical diameter 1.6m instead of depicting a tall pillar.
    inst.AnimState:PlayAnimation("full")
    inst.AnimState:SetScale(0.4, 0.4)
    inst.DynamicShadow:SetSize(1.6, 0.8)
    inst:AddTag("asc_minotaur_stone")
    inst:AddTag("NOCLICK")
    inst.entity:SetPristine()
    inst.persists = false
    if not TheWorld.ismastersim then
        return inst
    end
    inst:AddComponent("inspectable")
    inst:AddComponent("workable")
    inst.components.workable:SetWorkAction(ACTIONS.MINE)
    inst.components.workable:SetWorkLeft(Config.stone_work)
    inst.components.workable:SetWorkable(false)
    inst.components.workable:SetOnFinishCallback(function(stone, worker)
        if stone._broken then
            return
        end
        stone._broken = true
        stone:RemoveTag("charge_barrier")
        stone.Physics:SetActive(false)
        stone:PushEvent("asc_stone_broken", { worker = worker })
        local fx = SpawnPrefab("rock_break_fx")
        if fx then
            fx.Transform:SetPosition(stone.Transform:GetWorldPosition())
            fx.Transform:SetScale(0.6, 0.6, 0.6)
        end
        stone:Hide()
        stone.SoundEmitter:PlaySound("ancientguardian_rework/environment/pillar_break")
        stone:DoTaskInTime(0.1, stone.Remove)
    end)
    inst.SetLanded = function(stone)
        if stone._broken or stone._landed then
            return false
        end
        stone._landed = true
        stone:RemoveTag("NOCLICK")
        stone:AddTag("charge_barrier")
        stone.Physics:SetActive(true)
        stone.components.workable:SetWorkable(true)
        stone.SoundEmitter:PlaySound("ancientguardian_rework/minotaur2/step")
        stone:PushEvent("asc_stone_landed")
        return true
    end
    inst:DoTaskInTime(Config.stone_ttl, inst.Remove)
    return inst
end

return Prefab("asc_minotaur_stone", stonefn, assets, { "rock_break_fx" }),
    Prefab("asc_minotaur_warning", warningfn, assets),
    Prefab("asc_minotaur_decoy", decoyfn, assets)
