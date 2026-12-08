-- M6 sequential diagonal landings -> M4 outward unloading of real remnants.
local G = rawget(_G, "GLOBAL") or _G
local M = {}
local PLAN = {
    { 7.8, -3.6, 1, 0 },
    { 6.9, -1.8, 1, 0.28 },
    { 6, 0, 1, 0.56 },
    { 6, 3.6, 2, 1.2 },
    { 4.7, 1.8, 2, 1.48 },
    {
        3.4,
        0,
        2,
        1.76,
    },
}
local function valid(e)
    return e and e:IsValid()
end
local function alive(e)
    return valid(e) and e.components.health and not e.components.health:IsDead()
end
local function done(records)
    for _, r in ipairs(records) do
        if not r.done then
            return false
        end
    end
    return true
end
local function dust(c, x, z)
    local e = c:FX("dust", x, z)
    if e then
        e.AnimState:SetScale(0.45, 0.45)
        e.AnimState:SetLayer(G.LAYER_BACKGROUND)
        e.AnimState:SetSortOrder(-2)
        e.AnimState:SetMultColour(1, 1, 1, 0.65)
    end
end
local function issue(c, r, phase)
    local cast = c.cast
    if r.source and not c:Source(r.source) then
        r.done = true
        return
    end
    local e = c:FX("fall", r.x, r.z)
    if not e then
        r.done = true
        return
    end
    e._asc_al_issued = true
    e._asc_al_source = r.source
    e.AnimState:SetScale(0.8, 0.8)
    e.Transform:SetPosition(r.x, 2.3, r.z)
    r.issued = true
    r.entity = e
    if r.source then
        r.source:Close()
        c:Trace("M4-source-consumed", {
            source = r.source.GUID,
            entity = e.GUID,
            x = r.x,
            z = r.z,
            end_x = r.endx,
            end_z = r.endz,
            actual_source = true,
        })
    end
    dust(c, r.endx, r.endz)
    c:Trace(phase .. "-rock-issued", {
        entity = e.GUID,
        source = r.source and r.source.GUID or false,
        x = r.x,
        z = r.z,
        end_x = r.endx,
        end_z = r.endz,
        group = r.group or false,
        locked = true,
    })
    local launched = G.GetTime()
    local hover = phase == "M6" and 1.3 or 0.5
    local duration = hover + 0.4
    local movement
    movement = e:DoPeriodicTask(G.FRAMES, function()
        if not valid(e) then
            movement:Cancel()
            return
        end
        if not alive(c.inst) then
            movement:Cancel()
            e:Remove()
            r.done = true
            return
        end
        local elapsed = G.GetTime() - launched
        local horizontal = phase == "M6" and 1 or math.min(1, elapsed / hover)
        local fall = math.max(0, math.min(1, (elapsed - hover) / 0.4))
        e.Transform:SetPosition(r.x + (r.endx - r.x) * horizontal, 2.3 * (1 - fall), r.z + (r.endz - r.z) * horizontal)
    end)
    c:After(duration, function()
        r.done = true
        if movement then
            movement:Cancel()
        end
        if not valid(e) then
            c:Trace("rock-impact-cancelled", { entity = e.GUID, phase = phase })
            return
        end
        e.Transform:SetPosition(r.endx, 0, r.endz)
        e.AnimState:PlayAnimation("fall")
        e.SoundEmitter:PlaySound("dontstarve/creatures/together/antlion/sfx/ground_break")
        c:Damage(r.endx, r.endz, 1.05, 120, phase == "M6" and "M6-diagonal-" .. r.group or "M4-unload")
        dust(c, r.endx, r.endz)
        c:Trace(phase .. "-impact", {
            entity = e.GUID,
            source = r.source and r.source.GUID or false,
            x = r.endx,
            z = r.endz,
            group = r.group or false,
            actual = true,
        })
        if phase == "M6" and c.active and c.phase == "M6" and c.cast == cast then
            local source = c:FX("rock", r.endx, r.endz)
            if source then
                source._asc_al_u = r.u
                source._asc_al_v = r.v
                source._asc_al_broken = function(w)
                    c:SourceBroken(w)
                end
                c.banks[#c.banks + 1] = source
                c:Trace("M6-ridge-landed", {
                    entity = source.GUID,
                    x = r.endx,
                    z = r.endz,
                    u = r.u,
                    v = r.v,
                    group = r.group,
                    actual_impact = e.GUID,
                    physics = false,
                })
            end
        end
        c:After(0.7, function()
            if valid(e) then
                e:Remove()
            end
        end, nil, true)
    end, nil, true)
end
function M.try(c, target)
    local i = c.inst
    target = target or (i.components.combat and i.components.combat.target)
    if
        c.active
        or G.GetTime() < c.ready
        or not alive(i)
        or not alive(target)
        or not target:HasTag("player")
        or target:HasTag("playerghost")
        or not i.components.combat
        or not i.components.combat:CanTarget(target)
        or i:IsAsleep()
        or not i.sg
        or i.sg.sg.name ~= "antlion_angry"
        or i.sg:HasStateTag("busy")
    then
        return false
    end
    local x, _, z = i.Transform:GetWorldPosition()
    local tx, _, tz = target.Transform:GetWorldPosition()
    local d = math.sqrt((tx - x) ^ 2 + (tz - z) ^ 2)
    if d < 1.9 or d > 9 then
        return false
    end
    c.x, c.z, c.ux, c.uz = x, z, (tx - x) / d, (tz - z) / d
    for _, p in ipairs(PLAN) do
        for _, u in ipairs({ p[1], p[1] + 2 }) do
            local gx, gz = c:At(u, p[2])
            if not c:Ground(gx, gz, 1.05, false, true) then
                c:Trace("root-rejected", { reason = "diagonal-ground-or-fixed-obstacle" })
                return false
            end
        end
    end
    c.cast = c.cast + 1
    c.chain = "C3"
    c.target = target
    c.active = true
    c.phase = "M6"
    c.phase_at = G.GetTime()
    c.banks = {}
    c.objects = {}
    c.tasks = {}
    c.hits = {}
    c.loop = false
    c.c3 = { records = {} }
    c.brain_owned = i.brain and not i.brain.stopped
    if c.brain_owned then
        i.brain:Stop("asc_al")
    end
    i:ClearBufferedAction()
    i.Physics:Stop()
    i:ForceFacePoint(tx, 0, tz)
    i.sg:GoToState("asc_al_cast")
    i.components.combat:StartAttack()
    c:Body("cast_pre")
    i.SoundEmitter:PlaySound("dontstarve/creatures/together/antlion/cast_pre")
    c:Trace("begin", {
        target = target.GUID,
        origin = { x = x, z = z },
        axis = { x = c.ux, z = c.uz },
        distance = d,
        natural = "native-doattack",
    })
    for index, p in ipairs(PLAN) do
        local px, pz = c:At(p[1], p[2])
        local r = { x = px, z = pz, endx = px, endz = pz, u = p[1], v = p[2], group = p[3], done = false }
        c.c3.records[#c.c3.records + 1] = r
        c:After(p[4], function()
            issue(c, r, "M6")
        end)
    end
    return true
end
local function unload(c)
    local sources = {}
    for _, e in ipairs(c.banks) do
        if c:Source(e) then
            sources[#sources + 1] = e
        end
    end
    if #sources == 0 then
        c:Recovery("no-real-landed-remnants")
        return
    end
    table.sort(sources, function(a, b)
        return a._asc_al_u < b._asc_al_u
    end)
    local ids = {}
    for _, e in ipairs(sources) do
        ids[#ids + 1] = e.GUID
    end
    c.phase = "M4"
    c.phase_at = G.GetTime()
    c.loop = false
    c.c3.records = {}
    c:Body("cast_sandcastle")
    c:Trace("E03", { sources = ids, locked = true, order = "inner-first-outward", actual_landing_required = true })
    for index, source in ipairs(sources) do
        local x, _, z = source.Transform:GetWorldPosition()
        local u = (x - c.x) * c.ux + (z - c.z) * c.uz
        local v = -(x - c.x) * c.uz + (z - c.z) * c.ux
        local endx, endz = c:At(u + 2, v)
        local r = { source = source, x = x, z = z, endx = endx, endz = endz, done = false }
        c.c3.records[#c.c3.records + 1] = r
        source._asc_al_unloading = true
        source.AnimState:PlayAnimation("wobble_less", true)
        c:Trace("M4-unload-warning", {
            source = source.GUID,
            x = x,
            z = z,
            end_x = endx,
            end_z = endz,
            delay = 1 + (index - 1) * 0.25,
            locked = true,
        })
        c:After(1 + (index - 1) * 0.25, function()
            issue(c, r, "M4")
        end, source)
    end
end
function M.update(c)
    local t = G.GetTime() - c.phase_at
    if c.phase == "M6" then
        if t >= 37 * G.FRAMES and not c.loop then
            c.loop = true
            c:Body("cast_loop_active")
        end
        if t >= 4 and done(c.c3.records) then
            unload(c)
        end
        return true
    elseif c.phase == "M4" then
        for _, r in ipairs(c.c3.records) do
            if not r.issued and not r.done and not c:Source(r.source) then
                r.done = true
                c:Trace("M4-unissued-cancelled", { source = r.source.GUID })
            end
        end
        if t >= 66 * G.FRAMES and not c.loop then
            c.loop = true
            c:Body("cast_loop_idle", true)
        end
        if done(c.c3.records) then
            c:Recovery("actual-unloading-finished")
        end
        return true
    end
    return false
end
return M
