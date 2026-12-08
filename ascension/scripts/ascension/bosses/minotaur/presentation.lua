local G = rawget(_G, "GLOBAL") or _G
local Config = require("ascension.bosses.minotaur.config")
local A = require("ascension.bosses.minotaur.adapter")
local M = {}
function M.install(e)
    local function c(inst)
        return inst._asc_minotaur
    end
    local function sound(inst, key)
        inst.SoundEmitter:PlaySound("ancientguardian_rework/minotaur2/" .. key)
    end
    local function add(name, tags, clip, enter, update, timeout, events, timeline)
        events = events or {}
        -- Our committed motor owns movement inside these states. The ordinary
        -- locomotor is stopped while the native brain is reserved, so its
        -- queued locomote notification must not translate charge into run_stop.
        -- State-local handler leaves all native movement and stun handlers intact.
        events[#events + 1] = G.EventHandler("locomote", function()
            return true
        end)
        e.AddStategraphState(
            "minotaur",
            G.State({
                name = "asc_minotaur_" .. name,
                tags = tags,
                onenter = function(inst)
                    A.stop(inst)
                    inst.AnimState:PlayAnimation(clip, name == "charge" or name == "wait")
                    if inst.AnimState:GetCurrentAnimationLength() <= 0 then
                        c(inst):Finish("missing-animation:" .. clip, true)
                        inst.sg:GoToState("idle")
                        return
                    end
                    if enter then
                        enter(inst)
                    end
                end,
                onupdate = update,
                ontimeout = timeout,
                timeline = timeline or {},
                events = events,
                onexit = function(inst)
                    A.stop(inst)
                end,
            })
        )
    end
    add("place", { "busy", "attack" }, "asc_minotaur_lift", function(inst)
        inst.sg:SetTimeout(3)
        sound(inst, "scuff")
    end, function(inst)
        c(inst):LiftUpdate()
    end, function(inst)
        c(inst):Abort("place-timeout")
    end, { G.EventHandler("animover", function(inst)
        c(inst):Go("wait")
    end) }, {
        G.TimeEvent(Config.lift_release_frame / 30, function(inst)
            sound(inst, "voice")
            c(inst):Throw()
        end),
    })
    add("wait", { "busy", "attack" }, "paw_loop", function(inst)
        inst.sg:SetTimeout(1.2)
    end, function(inst)
        A.stop(inst)
        if c(inst):StoneValid() then
            c(inst):Connect()
        elseif c(inst).flight_error or not c(inst).stone:IsValid() or c(inst).stone._broken then
            c(inst):Abort("stone-not-landed")
        end
    end, function(inst)
        c(inst):Abort("landing-timeout")
    end)
    add(
        "charge_pre",
        { "busy", "attack", "atk_pre" },
        "asc_minotaur_aim",
        function(inst)
            inst.sg:SetTimeout(Config.pre_seconds)
            sound(inst, "scuff")
        end,
        function(inst)
            A.stop(inst)
            if not c(inst):StoneValid() then
                c(inst):Abort("stone-broken-before-charge")
            end
            if c(inst).active and not c(inst).locked then
                c(inst):PrepareFacing()
            end
        end,
        function(inst)
            c(inst):Charge()
        end,
        nil,
        {
            G.TimeEvent(Config.lock_seconds, function(inst)
                c(inst):Lock()
            end),
            G.TimeEvent(1.03, function(inst)
                sound(inst, "scuff")
            end),
        }
    )
    add("charge", { "busy", "attack", "running", "moving", "atk_pre" }, "atk", function(inst)
        inst.sg:SetTimeout(Config.max_charge_seconds + 0.1)
        inst.components.combat:StartAttack()
        sound(inst, "step")
    end, function(inst)
        c(inst):MoveCharge()
    end, function(inst)
        c(inst):Go("brake")
    end)
    add("brake", { "busy" }, "atk_skid", function(inst)
        inst.sg:SetTimeout(Config.brake_seconds)
        sound(inst, "scuff")
    end, function(inst)
        local u = math.max(0, 1 - inst.sg.timeinstate / Config.brake_seconds)
        c(inst):Face(c(inst).aim)
        inst.Physics:SetMotorVelOverride(G.TUNING.MINOTAUR_RUN_SPEED * 0.35 * u * u, 0, 0)
    end, function(inst)
        c(inst):Go("recover")
    end)
    add(
        "recover",
        { "busy" },
        "atk_pst",
        function(inst)
            inst.sg:SetTimeout(Config.recovery_seconds)
        end,
        nil,
        function(inst)
            c(inst):Finish(c(inst).abort_reason or "complete", false)
            inst.sg:GoToState("idle")
        end,
        {
            G.EventHandler("animover", function(inst)
                -- Keep the terminal reward after the short native corner-unwind;
                -- breathing idle is a recovery, never an extra connection.
                inst.AnimState:PlayAnimation("idle", true)
            end),
        }
    )
    e.AddStategraphPostInit("minotaur", function(sg)
        local native_locomote = sg.events.locomote.fn
        sg.events.locomote.fn = function(inst, data)
            -- Queued events carry the state name from enqueue time. An old
            -- charge_pre Stop notification skips charge's local handler and
            -- falls through globally, so guard the owned state here as well.
            if A.owned(inst) then
                return true
            end
            return native_locomote(inst, data)
        end
        local native = sg.states.run_start.onenter
        sg.states.run_start.onenter = function(inst, ...)
            local ctl = c(inst)
            if ctl and ctl:TryBegin() then
                return
            end
            return native(inst, ...)
        end
        -- Original collision_stun, hit, stun/pre/loop/hit/pst left untouched.
    end)
end
return M
