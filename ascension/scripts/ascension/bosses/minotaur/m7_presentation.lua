local G = rawget(_G, "GLOBAL") or _G
local M7 = require("ascension.bosses.minotaur.m7")
local N = require("ascension.bosses.minotaur.ordinary")
local M = {}
function M.install(env)
    env.AddStategraphState(
        "minotaur",
        G.State({
            name = "asc_mino_m7_cast",
            tags = { "busy", "attack" },
            onenter = function(i)
                local c = i._asc_mino_m7
                N.stop(i)
                c:SetPhase(1, "load", "left")
            end,
            onupdate = function(i, dt)
                i._asc_mino_m7:Tick(i.sg.timeinstate, dt)
            end,
            onexit = N.stop,
            events = { G.EventHandler("locomote", function()
                return true
            end) },
        })
    )
    env.AddStategraphState(
        "minotaur",
        G.State({
            name = "asc_mino_m7_recover",
            tags = { "busy" },
            onenter = function(i)
                N.stop(i)
                i.AnimState:PlayAnimation("asc_mino_m7_recover", true)
                i.sg:SetTimeout(8)
            end,
            onexit = N.stop,
            ontimeout = function(i)
                i._asc_mino_m7:Finish("complete")
                i.sg:GoToState("idle")
            end,
            events = { G.EventHandler("locomote", function()
                return true
            end) },
        })
    )
    env.AddStategraphPostInit("minotaur", function(sg)
        local fn = sg.events.locomote.fn
        sg.events.locomote.fn = function(i, data)
            if M7.owned(i) then
                return true
            end
            return fn(i, data)
        end
    end)
end
return M
