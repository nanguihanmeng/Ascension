local weave = require("ascension.bosses.stalker_atrium.controller")
local native = require("stategraphs/SGstalker")
local states = {
    State({
        name = "idle",
        tags = { "idle" },
        onenter = function(inst)
            inst.components.locomotor:StopMoving()
            inst.Physics:Stop()
            inst.AnimState:PlayAnimation("idle", true)
        end,
    }),
    State({
        name = "walk",
        tags = { "moving", "canrotate" },
        onenter = function(inst)
            inst.AnimState:PlayAnimation("walk_loop", true)
        end,
    }),
    native.states.attack,
    native.states.snare,
    native.states.spikes,
}
for _, state in ipairs(weave.states) do
    states[#states + 1] = state
end
return StateGraph("asc_stalker_echo", states, {}, "idle")
