local G = rawget(_G, "GLOBAL") or _G
local N = require("ascension.bosses.minotaur.ordinary")
local M = {}
function M.install(env)
    local function ctl(i)
        return i._asc_mino_g2
    end
    local function add(name, clip, seconds, enter, update, timeout)
        env.AddStategraphState(
            "minotaur",
            G.State({
                name = "asc_mino_g2_" .. name,
                tags = { "busy", "attack" },
                onenter = function(i)
                    N.stop(i)
                    local animation = clip
                    if name == "m2_pre" and ctl(i).sweep_entry == "E31" then
                        animation = "asc_mino_g2_m5_sweep_pre"
                    elseif name == "recover" and ctl(i).reason == "M2-complete" then
                        animation = "asc_mino_g2_m2_recover"
                    elseif name == "recover" and ctl(i).reason == "M5-side-break" then
                        animation = "asc_mino_g2_m5_break_recover"
                    elseif name == "recover" and ctl(i).guard and ctl(i).guard.cast == ctl(i).seq then
                        animation = "asc_mino_g2_m5_settle"
                    end
                    i.AnimState:PlayAnimation(animation)
                    i.sg.statemem.g2_cast = ctl(i).seq
                    if i.AnimState:GetCurrentAnimationLength() <= 0 then
                        ctl(i):Finish("missing-animation:" .. clip)
                        i.sg:GoToState("idle")
                        return
                    end
                    i.sg:SetTimeout(type(seconds) == "function" and seconds(i) or seconds)
                    if enter then
                        enter(i)
                    end
                end,
                onupdate = update,
                ontimeout = timeout,
                onexit = N.stop,
                events = { G.EventHandler("locomote", function()
                    return true
                end) },
            })
        )
    end
    add("m4", "asc_mino_g2_m4", 2.7, nil, function(i)
        ctl(i):TickM4(i.sg.statemem.g2_cast, i.sg.timeinstate)
    end, function(i)
        ctl(i):EndM4()
    end)
    add("m6_pre", "asc_mino_g2_m6_pre", 1.2, nil, function(i, dt)
        ctl(i):TickPre(i.sg.statemem.g2_cast, i.sg.timeinstate, dt)
    end, function(i)
        ctl(i):BeginStep()
    end)
    add("m6_step", "asc_mino_g2_m6_step", 0.8, nil, function(i, dt)
        ctl(i):TickStep(i.sg.statemem.g2_cast, i.sg.timeinstate, dt)
    end, function(i)
        ctl(i):EndStep()
    end)
    local Sweep = require("ascension.bosses.minotaur.sweep")
    local Guard = require("ascension.bosses.minotaur.shell_guard")
    add("m5_pre", "asc_mino_g2_m5_pre", 0.9, function(i)
        i.SoundEmitter:PlaySound("ancientguardian_rework/minotaur2/scuff")
    end, function(i)
        Guard.tick(ctl(i))
    end, function(i)
        ctl(i):Go("m5_hold")
    end)
    add("m5_hold", "asc_mino_g2_m5_hold", 1, nil, function(i)
        Guard.tick(ctl(i))
    end, function(i)
        Guard.endhold(ctl(i))
    end)
    add("m2_wait", "asc_mino_g2_m2_wait", 0.8, nil, function(i)
        Sweep.wait(ctl(i), i.sg.timeinstate)
    end, function(i)
        ctl(i):Recover(1.5, "E22-control-timeout")
    end)
    add("m2_pre", "asc_mino_g2_m2_pre", 1.3, function(i)
        if not Sweep.cue(ctl(i), "sweep", "warning") then
            ctl(i):Recover(1.8, "M2-warning-missing")
        end
        i.SoundEmitter:PlaySound("ancientguardian_rework/minotaur2/scuff")
    end, function(i, dt)
        Sweep.pre(ctl(i), i.sg.timeinstate, dt)
    end, function(i)
        Sweep.begin(ctl(i))
    end)
    add("m2_sweep", "asc_mino_g2_m2_sweep", 14 / 30, function(i)
        i.SoundEmitter:PlaySound("ancientguardian_rework/minotaur2/bite")
    end, function(i)
        Sweep.tick(ctl(i), i.sg.timeinstate)
    end, function(i)
        Sweep.finish(ctl(i))
    end)
    add(
        "recover",
        "asc_mino_g2_recover",
        function(i)
            return ctl(i).recovery
        end,
        nil,
        nil,
        function(i)
            local c = ctl(i)
            c.ready_at = math.max(c.ready_at, G.GetTime() + 0.8)
            c.quiet_until = G.GetTime() + 0.8
            c:Finish(c.reason or "complete")
            i.sg:GoToState("idle")
        end
    )
    env.AddStategraphPostInit("minotaur", function(sg)
        local native = sg.events.locomote.fn
        sg.events.locomote.fn = function(i, data)
            if N.owned(i) then
                return true
            end
            return native(i, data)
        end
        -- collision_stun, attacked, hit, stun*, sleep, freeze and death untouched.
    end)
end
return M
