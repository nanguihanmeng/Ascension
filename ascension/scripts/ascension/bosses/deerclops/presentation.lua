local G = rawget(_G, "GLOBAL") or _G
local M = {}
local PREFIX = "asc_deer_"
local function ctl(inst)
    return inst.components.ascension_deer_prototype
end
local function stop(inst)
    if inst.components.locomotor then
        inst.components.locomotor:Stop()
    end
    if inst.Physics then
        inst.Physics:ClearMotorVelOverride()
        inst.Physics:Stop()
    end
end
M.stop = stop
function M.owned(inst)
    return inst.sg and inst.sg.currentstate and inst.sg.currentstate.name:sub(1, #PREFIX) == PREFIX
end
function M.go(c, name)
    c.internal = true
    c.inst.sg:GoToState(PREFIX .. name)
    c.internal = false
end
local function sound(inst, key)
    local s = inst.sounds and inst.sounds[key]
    if s and inst.SoundEmitter then
        inst.SoundEmitter:PlaySound(s)
    end
end
local function exited(inst)
    local c = ctl(inst)
    if c and not c.internal then
        c:StateTakenOver()
    end
end
function M.install(e)
    local function at(frame, fn)
        return e.TimeEvent(frame / 30, fn)
    end
    local function state(name, clip, next_fn, events, options)
        options = options or {}
        local tags = { "busy" }
        if options.attack then
            tags[#tags + 1] = "attack"
        end
        e.AddStategraphState(
            "deerclops",
            e.State({
                name = PREFIX .. name,
                tags = tags,
                onenter = function(inst)
                    local c = ctl(inst)
                    if not c then
                        return
                    end
                    local selected = type(clip) == "function" and clip(c) or clip
                    stop(inst)
                    inst.AnimState:PlayAnimation(selected, false)
                    local len = inst.AnimState:GetCurrentAnimationLength()
                    c:Trace("animation", { clip = selected, length = len })
                    if len <= 0 then
                        c:Abort("missing-authored-animation", false, true)
                        return
                    end
                    if options.enter then
                        options.enter(c)
                    end
                    inst.sg:SetTimeout(len + 0.5)
                end,
                timeline = events or {},
                events = {
                    e.EventHandler("animover", function(inst)
                        if inst.AnimState:AnimDone() and next_fn then
                            next_fn(ctl(inst))
                        end
                    end),
                },
                onupdate = function(inst)
                    stop(inst)
                    local c = ctl(inst)
                    if c and options.update then
                        options.update(c)
                    end
                end,
                ontimeout = function(inst)
                    local c = ctl(inst)
                    if not c then
                        return
                    end
                    c:Abort("animation-event-missing", false, true)
                end,
                onexit = exited,
            })
        )
    end
    state("opening", "asc_deer_open", function(c)
        c:AfterOpening()
    end, {
        at(16, function(inst)
            ctl(inst):LockOpening()
        end),
        at(31, function(inst)
            ctl(inst):ReleaseOpening()
            sound(inst, "swipe")
        end),
        at(35, function(inst)
            ctl(inst):ChooseFollow()
        end),
    }, {
        attack = true,
        enter = function(c)
            sound(c.inst, "attack")
        end,
        update = function(c)
            c:AimOpening()
        end,
    })
    local function follow(name, clip)
        state(name, clip, function(c)
            c:Recover()
        end, {
            at(18, function(inst)
                ctl(inst):ReleaseBand(1)
                sound(inst, "swipe")
            end),
            at(25, function(inst)
                ctl(inst):ReleaseBand(2)
            end),
            at(32, function(inst)
                ctl(inst):ReleaseBand(3)
            end),
        }, {
            attack = true,
            enter = function(c)
                c:WarnFollow()
            end,
        })
    end
    follow("chase", "asc_deer_press")
    follow("split", function(c)
        return c.logic.branch_side == 1 and "asc_deer_lever_left" or "asc_deer_lever_right"
    end)
    state(
        "recovery",
        "asc_deer_unwind",
        function(c)
            c:Finish()
        end,
        nil,
        {
            enter = function(c)
                c:Trace("recovery-open")
            end,
        }
    )
end

local function samples(g)
    local points = {}
    local function add(x, z)
        points[#points + 1] = { x = x, z = z }
    end
    local function visit(v)
        if v.kind == "lanes" then
            for _, lane in ipairs(v.lanes) do
                visit(lane)
            end
        elseif v.kind == "circle" then
            add(v.x, v.z)
        elseif v.kind == "corridor" then
            local n = math.max(1, math.ceil(v.length / 0.9))
            for i = 0, n do
                local x, z = v.x + v.dx * v.length * i / n, v.z + v.dz * v.length * i / n
                local side = (i % 2 == 0) and 0.55 or -0.55
                add(x - v.dz * v.halfwidth * side, z + v.dx * v.halfwidth * side)
            end
        elseif v.kind == "sector" then
            local mid = (v.inner + v.outer) * 0.5
            for i = 0, 4 do
                local a = (-v.halfangle + 2 * v.halfangle * i / 4) * math.pi / 180
                local dx, dz = v.dx * math.cos(a) - v.dz * math.sin(a), v.dx * math.sin(a) + v.dz * math.cos(a)
                add(v.x + dx * mid, v.z + dz * mid)
            end
        end
    end
    visit(g)
    return points
end
local function ground(g, released, list)
    if g.kind == "lanes" then
        for _, v in ipairs(g.lanes) do
            ground(v, released, list)
        end
        return
    end
    local name
    if g.kind == "corridor" then
        if math.abs(g.length - 5) < 0.001 then
            name = "opening"
        elseif math.abs(g.length - 3.15) < 0.001 then
            name = "chase1"
        elseif math.abs(g.length - 2.4) < 0.001 then
            name = "chase2"
        elseif math.abs(g.length - 3) < 0.001 then
            name = "chase3"
        end
    elseif g.kind == "sector" then
        name = g.inner < 1 and "split1" or (g.inner < 3 and "split2" or "split3")
    end
    if not name then
        return
    end
    local e = G.SpawnPrefab(released and "asc_deer_ground_release" or "asc_deer_ground_warning")
    if e then
        e.Transform:SetPosition(g.x, 0, g.z)
        e.Transform:SetRotation(-math.atan2(g.dz, g.dx) * 180 / math.pi)
        e.AnimState:PlayAnimation("asc_deer_ground_" .. name, true)
        list[#list + 1] = e
    end
end
function M.warning(g)
    local list = {}
    ground(g, false, list)
    return list
end
function M.clear(list)
    for _, e in ipairs(list or {}) do
        if e:IsValid() then
            e:Remove()
        end
    end
end
function M.strike(g)
    ground(g, true, {})
    for _, p in ipairs(samples(g)) do
        local e = G.SpawnPrefab("deerclops_icespike_fx")
        if e then
            e.Transform:SetPosition(p.x, 0, p.z)
            e.Transform:SetScale(0.9, 0.9, 0.9)
            e:RestartFX(false, 1)
        end
    end
end
return M
