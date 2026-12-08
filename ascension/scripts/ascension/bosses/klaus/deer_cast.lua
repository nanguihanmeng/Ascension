-- Scoped fast casts on the actual gemmed deer. Unowned native casts are intact.
local G = rawget(_G, "GLOBAL") or _G
local M = {}
local native
local function keeper(e)
    local k = e.components.entitytracker and e.components.entitytracker:GetEntity("keeper")
    local c = k and k._asc_kl
    return c and c.ordinary and (c.active or G.GetTime() < c.next_at) and k.components.commander:IsSoldier(e) and c
        or nil
end
function M.attach(e)
    local updateoffset = e.OnUpdateOffset
    e.OnUpdateOffset = function(inst, offset)
        local c = keeper(inst)
        if c and c.angle then
            local a = c.angle * G.DEGREES
            local side = inst.gem == "red" and 1 or -1
            local distance = c.inst.deer_dist or 3.5
            offset = G.Vector3(
                math.sin(a) * distance * side - math.cos(a) * 2.5,
                0,
                math.cos(a) * distance * side + math.sin(a) * 2.5
            )
        end
        return updateoffset(inst, offset)
    end
    local combat = e.components.combat
    local targetfn, keepfn = combat.targetfn, combat.keeptargetfn
    combat.targetfn = function(inst, ...)
        if keeper(inst) then
            return nil
        end
        if targetfn then
            return targetfn(inst, ...)
        end
    end
    combat.keeptargetfn = function(inst, target)
        if keeper(inst) then
            return false
        end
        return keepfn == nil or keepfn(inst, target)
    end
end
function M.install(api)
    local State, TimeEvent, EventHandler = api.State, api.TimeEvent, api.EventHandler
    api.AddStategraphState(
        "deer",
        State({
            name = "asc_kl_magic_pre",
            tags = { "attack", "busy", "casting" },
            onenter = function(e, targets)
                native.pre.onenter(e, targets)
                e.AnimState:PlayAnimation(e.gem == "red" and "asc_kl_deer_pre_red" or "asc_kl_deer_pre_blue")
                e.sg:SetTimeout((e.gem == "red" and 3 or 4) * G.FRAMES)
                e.SoundEmitter:PlaySound("dontstarve/creatures/together/deer/huff")
            end,
            timeline = {
                TimeEvent(2 * G.FRAMES, function(e)
                    if e.gem == "blue" then
                        e.sg.statemem.spells = e:DoCast(e.sg.statemem.targets)
                        e.sg.statemem.targets = nil
                    end
                end),
            },
            ontimeout = function(e)
                local d = { fx = e.sg.statemem.fx, spells = e.sg.statemem.spells, targets = e.sg.statemem.targets }
                e.sg.statemem.magic = true
                e.sg:GoToState(e.gem == "red" and "asc_kl_magic_pst" or "asc_kl_magic_loop", d)
            end,
            onexit = function(e)
                native.pre.onexit(e)
            end,
        })
    )
    api.AddStategraphState(
        "deer",
        State({
            name = "asc_kl_magic_loop",
            tags = { "attack", "busy", "casting" },
            onenter = function(e, d)
                e.sg.statemem.data = d
                e.AnimState:PlayAnimation("asc_kl_deer_loop")
                e.sg:SetTimeout(G.FRAMES)
            end,
            ontimeout = function(e)
                local d = e.sg.statemem.data
                e.sg.statemem.magic = true
                e.sg:GoToState("asc_kl_magic_pst", d)
            end,
            onexit = function(e)
                native.loop.onexit(e)
            end,
        })
    )
    api.AddStategraphState(
        "deer",
        State({
            name = "asc_kl_magic_pst",
            tags = { "attack", "busy", "casting" },
            onenter = function(e, d)
                native.pst.onenter(e, d)
                e.AnimState:PlayAnimation("asc_kl_deer_pst")
                e.sg:SetTimeout(12 * G.FRAMES)
            end,
            timeline = {
                TimeEvent(3 * G.FRAMES, function(e)
                    local spells = e.sg.statemem.spells
                    if e.gem == "red" then
                        spells = e:DoCast(e.sg.statemem.targets)
                    end
                    local success = false
                    if spells then
                        for _, spell in pairs(spells) do
                            if spell:IsValid() then
                                success = true
                                spell:TriggerFX()
                            end
                        end
                    end
                    if e.sg.statemem.fx then
                        e.sg.statemem.fx:KillFX(success and "blast" or nil)
                        e.sg.statemem.fx = nil
                    end
                    e.sg:RemoveStateTag("casting")
                    e.SoundEmitter:PlaySound("dontstarve/creatures/together/deer/grrr")
                end),
            },
            ontimeout = function(e)
                e.sg:GoToState("idle")
            end,
            onexit = function(e)
                native.pst.onexit(e)
            end,
        })
    )
    api.AddStategraphPostInit("deer", function(sg)
        native = { pre = sg.states.magic_pre, loop = sg.states.magic_loop, pst = sg.states.magic_pst }
        local attack, cast = sg.events.doattack, sg.events.deercast
        sg.events.doattack = EventHandler("doattack", function(e, data)
            if keeper(e) then
                return
            end
            if attack then
                attack.fn(e, data)
            end
        end)
        sg.events.deercast = EventHandler("deercast", function(e, data)
            local l = e._asc_kl_lease
            local c = keeper(e)
            if c and l and l.controller == c and c:PermitValid(l) and not e.sg:HasStateTag("busy") then
                local targets = e:FindCastTargets()
                if targets then
                    e.sg:GoToState("asc_kl_magic_pre", targets)
                end
                return
            end
            if cast then
                cast.fn(e, data)
            end
        end)
    end)
end
return M
