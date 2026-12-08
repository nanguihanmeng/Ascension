-- Original bounded event behaviour. No foraging, wall attacks or fire tasks.
require("behaviours/chaseandattack")
require("behaviours/leash")
require("behaviours/standstill")
local EventBrain = Class(Brain, function(self, inst)
    Brain._ctor(self, inst)
end)
local function home(inst)
    return inst.ascension_event_home
end
local function target_for(inst)
    local world = rawget(_G, "TheWorld")
    local runtime = world and world.ascension_optional
    local origin = home(inst)
    if runtime == nil or origin == nil then
        return nil
    end
    local players = rawget(_G, "AllPlayers") or {}
    local best, distance = nil, 900
    for i = 1, math.min(#players, 16) do
        local p = players[i]
        if
            p:IsValid()
            and p.userid ~= nil
            and not p:HasTag("playerghost")
            and runtime:is_target_allowed(tostring(p.userid))
            and p:GetDistanceSqToPoint(origin) <= 900
        then
            local d = inst:GetDistanceSqToInst(p)
            if d < distance then
                best, distance = p, d
            end
        end
    end
    return best
end
function EventBrain:OnStart()
    local inst = self.inst
    local combat = inst.components.combat
    combat:SetRetargetFunction(1, target_for)
    combat:SetKeepTargetFunction(function(_, target)
        local origin = home(inst)
        local world = rawget(_G, "TheWorld")
        local opt = world and world.ascension_optional
        return origin ~= nil
            and opt ~= nil
            and target ~= nil
            and target:IsValid()
            and target.userid ~= nil
            and not target:HasTag("playerghost")
            and target:GetDistanceSqToPoint(origin) <= 900
            and opt:is_target_allowed(tostring(target.userid))
    end)
    self.bt = BT(
        inst,
        PriorityNode({
            Leash(inst, home, 30, 20, true),
            ChaseAndAttack(inst, 10),
            StandStill(inst),
        }, 0.5)
    )
end
return EventBrain
