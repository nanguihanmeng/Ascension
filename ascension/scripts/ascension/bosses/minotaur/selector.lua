local G = rawget(_G, "GLOBAL") or _G
local Normal = require("ascension.bosses.minotaur.ordinary")
local M = {}
function M.install(env)
    require("behaviourtree")
    local Slice = G.Class(G.BehaviourNode, function(self, inst)
        G.BehaviourNode._ctor(self, "Ascension M4-M6")
        self.inst = inst
    end)
    function Slice:Visit()
        local m7 = self.inst._asc_mino_m7
        if m7 and not m7.disabled and (m7.active or m7:TryBegin()) then
            self.status = G.RUNNING
            return
        end
        local c = self.inst._asc_mino_g2
        if c and not c.disabled and (c.active or c:HoldsQuiet() or c:TryBegin()) then
            self.status = G.RUNNING
        else
            self.status = G.FAILED
        end
    end
    env.AddBrainPostInit("minotaurbrain", function(brain)
        if not brain.bt or not brain.bt.root or brain.bt.root._asc_g2_wrapper then
            return
        end
        Normal.attach(brain.inst)
        local root = G.PriorityNode({ Slice(brain.inst), brain.bt.root }, 0.25, true)
        root._asc_g2_wrapper = true
        brain.bt.root = root
    end)
end
return M
