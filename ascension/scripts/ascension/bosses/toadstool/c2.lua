-- Current native linked trees are borrowed, never created or re-linked here.
-- All body, wave and footprint choices are local to this isolated Boss.
local G = rawget(_G, "GLOBAL") or _G
local geometry = require("ascension.bosses.toadstool.geometry")
local M = {}
local function valid(v)
    return v and v:IsValid()
end
local function point(v)
    local x, _, z = v.Transform:GetWorldPosition()
    return x, z
end
local function living(v)
    return valid(v) and v.components.health and not v.components.health:IsDead()
end
function M.eligible(c, v)
    local w = valid(v) and v.components.workable
    return valid(v)
        and v.prefab == c:Profile().tree
        and v._link == c.inst
        and c.inst._links
        and c.inst._links[v]
        and w
        and w:CanBeWorked()
        and w:GetWorkAction() == G.ACTIONS.CHOP
        and w:GetWorkLeft() > 0
end
function M.sources(c, target)
    local rows = {}
    for v in pairs(c.inst._links or {}) do
        if M.eligible(c, v) then
            local x, z = point(v)
            rows[#rows + 1] = { tree = v, x = x, z = z }
        end
    end
    return rows
end
local function choose_sources(c)
    local rows = M.sources(c)
    for j = #rows, 2, -1 do
        local k = math.random(j)
        rows[j], rows[k] = rows[k], rows[j]
    end
    local players = #(G.AllPlayers or {})
    local wanted = 2 + players
    while #rows > wanted do
        table.remove(rows)
    end
    c:Trace("M2-marking", {
        grown_at = c.native_trees_grown_at,
        delay = 5,
        players = players,
        requested = wanted,
        selected = #rows,
        selection = "random-current-owner-trees",
    })
    return rows
end
local function source_signal(c, x, z)
    local fx = c:FX("puff", x, z, 0.5, 2.2)
    if fx then
        fx.AnimState:SetMultColour(0.5, 1, 0.8, 0.9)
    end
    c:FX("base", x, z, 0.4)
end
function M.start(c, rows)
    c.c2 = { sources = rows, arrivals = {}, waves = {}, next_emit = 1, next_preview = 0 }
    c.c2.mark_at = assert(c.native_trees_grown_at, "native trees must finish growing") + 5
    c:Phase("M2-tree-wait", "asc_ts_root_loop")
    c:Body("asc_ts_root_loop", true)
end
local function mark_sources(c)
    local q = c.c2
    q.sources = choose_sources(c)
    if #q.sources == 0 then
        return c:Recover("M2-no-source-after-growth", 3.5)
    end
    c:Phase("M2-pre", "asc_ts_root_pre")
    c.inst.SoundEmitter:PlaySound("dontstarve/creatures/together/toad_stool/channeling_LP", "asc_ts_root")
    for index, r in ipairs(q.sources) do
        c:Trace("M2-source-selected", {
            index = index,
            tree = r.tree.GUID,
            x = r.x,
            z = r.z,
            workleft = r.tree.components.workable:GetWorkLeft(),
            linked = r.tree._link == c.inst,
            emission_delay = 6 + (index - 1) * 0.6,
        })
        source_signal(c, r.x, r.z)
    end
end
local function path(c, r, ax, az, bx, bz)
    -- A wave leaves its genuine source's footprint. Only that source is
    -- ignored; other real character/giant obstacles still stop the wave.
    local owner = r.tree
    local d = geometry.distance(ax, az, bx, bz)
    for k = 0, math.max(1, math.ceil(d / 0.35)) do
        local t = k / math.max(1, math.ceil(d / 0.35))
        local x, z = ax + (bx - ax) * t, az + (bz - az) * t
        if not G.TheWorld.Map:IsPassableAtPoint(x, 0, z) or G.TheWorld.Map:IsPointNearHole(G.Vector3(x, 0, z)) then
            return false
        end
        for _, v in
            ipairs(G.TheSim:FindEntities(x, 0, z, 2, nil, { "INLIMBO", "FX", "playerghost", "asc_ts_resource" }))
        do
            if v ~= c.inst and v ~= owner and not v:HasTag("player") and v.Physics and v.Physics:IsActive() then
                local mask = v.Physics:GetCollisionMask()
                local vx, vz = point(v)
                if
                    (G.checkbit(mask, G.COLLISION.CHARACTERS) or G.checkbit(mask, G.COLLISION.GIANTS))
                    and geometry.distance(x, z, vx, vz) < 0.35 + v:GetPhysicsRadius(0)
                then
                    return false
                end
            end
        end
    end
    return true
end
local function sweep(c, ax, az, bx, bz, radius, raw, token)
    local query = geometry.distance(ax, az, bx, bz) / 2 + radius + 3
    for _, v in
        ipairs(
            G.TheSim:FindEntities(
                (ax + bx) / 2,
                0,
                (az + bz) / 2,
                query,
                { "_combat" },
                { "INLIMBO", "FX", "playerghost", "asc_ts_resource", "mushroomsprout" }
            )
        )
    do
        if living(v) then
            local x, z = point(v)
            if geometry.segment(x, z, ax, az, bx, bz, radius + v:GetPhysicsRadius(0)) then
                c:Damage(v, raw, token, radius)
            end
        end
    end
end
local function wave(c, kind, source, x, z, dx, dz, index, burst)
    local entity = G.SpawnPrefab("asc_ts_echo")
    if not entity then
        c:Trace("M2-wave-generation-failed", { index = index, kind = kind })
        return
    end
    entity.Transform:SetPosition(x, 0.55, z)
    entity._asc_ts_owner = c.inst
    entity._asc_ts_cast = c.cast
    if kind == "outward" then
        entity.AnimState:SetScale(1.08, 1.08)
    end
    local r = {
        kind = "echo",
        entity = entity,
        owner = c.inst,
        cast = c.cast,
        active = true,
        state = kind,
        tree = source,
        x = x,
        z = z,
        from_x = x,
        from_z = z,
        destination = { x = dx, z = dz },
        index = index,
        burst = burst,
        travelled = 0,
        next_fx = 0,
        expires = G.GetTime() + 8,
    }
    c.resources[#c.resources + 1] = r
    c.c2.waves[#c.c2.waves + 1] = r
    c:Trace(kind == "inward" and "M2-wave-released" or "M3-wave-released", {
        resource = entity.GUID,
        tree = source and source.GUID or false,
        index = index,
        x = x,
        z = z,
        destination_x = dx,
        destination_z = dz,
        speed = kind == "inward" and 5 or 8,
        radius = kind == "inward" and 1.35 or 2.4,
        raw_physical = c:ScaledDamage(kind == "inward" and 80 or 120),
        burst = burst or false,
    })
end
local function endwave(c, r, reason)
    r.active = false
    r.state = reason
    if valid(r.entity) and r.entity._asc_ts_owner == c.inst and r.entity._asc_ts_cast == c.cast then
        r.entity:Remove()
    end
    c:Trace("echo-wave-ended", {
        resource = r.entity.GUID,
        index = r.index,
        burst = r.burst or false,
        reason = reason,
        actual_travel = r.travelled,
    })
end
local function move(c, r, dt, now)
    if not r.active then
        return
    end
    if
        not valid(r.entity)
        or r.owner ~= c.inst
        or r.cast ~= c.cast
        or r.entity._asc_ts_owner ~= c.inst
        or r.entity._asc_ts_cast ~= c.cast
    then
        return endwave(c, r, "ownership-invalid")
    end
    if now >= r.expires then
        return endwave(c, r, "expired")
    end
    local ax, az = point(r.entity)
    local dest = r.destination
    if geometry.distance(ax, az, r.x, r.z) > 0.075 then
        return endwave(c, r, "external-displacement")
    end
    local remaining = geometry.distance(ax, az, dest.x, dest.z)
    local step = math.min(remaining, (r.state == "inward" and 5 or 8) * math.min(dt, 0.1))
    local bx, bz = ax, az
    if remaining > 0.001 then
        bx, bz = ax + (dest.x - ax) * step / remaining, az + (dest.z - az) * step / remaining
    end
    if not path(c, r, ax, az, bx, bz) then
        return endwave(c, r, "blocked")
    end
    r.entity.Transform:SetPosition(bx, 0.55, bz)
    local x, z = point(r.entity)
    local actual = geometry.distance(ax, az, x, z)
    if geometry.distance(x, z, bx, bz) > 0.075 or actual > step + 0.01 or actual < step * 0.5 then
        return endwave(c, r, "unconfirmed-motion")
    end
    r.travelled = r.travelled + actual
    r.x, r.z = x, z
    local inward = r.state == "inward"
    sweep(
        c,
        ax,
        az,
        x,
        z,
        inward and 1.35 or 2.4,
        inward and 80 or 120,
        inward and ("M2-wave-" .. r.index) or ("M3-wave-" .. r.index .. "-burst-" .. r.burst)
    )
    if now >= r.next_fx then
        r.next_fx = now + 0.14
        c:FX("puff", x, z, inward and 0.24 or 0.48)
        c:FX("base", x, z, inward and 0.4 or 0.75)
    end
    if geometry.distance(x, z, dest.x, dest.z) < 0.075 then
        if inward then
            local owner_x, owner_z = point(c.inst)
            if geometry.distance(x, z, owner_x, owner_z) > 0.15 then
                return endwave(c, r, "missed-current-owner")
            end
            local a = {
                tree = r.tree,
                tree_guid = r.tree.GUID,
                index = r.index,
                wave = r,
                x = r.from_x,
                z = r.from_z,
                arrival_x = x,
                arrival_z = z,
                at = now,
            }
            c.c2.arrivals[#c.c2.arrivals + 1] = a
            c:Trace("M2-arrived", {
                resource = r.entity.GUID,
                tree = a.tree_guid,
                index = r.index,
                x = x,
                z = z,
                source_x = a.x,
                source_z = a.z,
                actual_travel = r.travelled,
                cast = c.cast,
                residue = "actual-same-cast-arrival",
                consumed = false,
            })
            -- The actual arrived wave remains as finite visible residue,
            -- then is consumed by M3; no independent invisible qualification.
            r.state = "residue"
            r.expires = now + 3.5
        else
            endwave(c, r, "M3-arrived")
        end
    end
end
local function begin_pound(c)
    local q = c.c2
    if q.consumed then
        return c:Recover("E02-already-consumed", 3.5)
    end
    local arrivals = {}
    local owner_x, owner_z = point(c.inst)
    for _, a in ipairs(q.arrivals) do
        local r = a.wave
        if
            r
            and r.active
            and valid(r.entity)
            and r.state == "residue"
            and r.owner == c.inst
            and r.cast == c.cast
            and r.entity._asc_ts_owner == c.inst
            and r.entity._asc_ts_cast == c.cast
        then
            local x, z = point(r.entity)
            if geometry.distance(x, z, owner_x, owner_z) <= 0.15 then
                arrivals[#arrivals + 1] = a
            end
        end
    end
    q.arrivals = arrivals
    if #q.arrivals == 0 then
        return c:Recover("M2-no-arrival", 3.5)
    end
    q.pound_x, q.pound_z = point(c.inst)
    q.consumed = true
    c.inst.SoundEmitter:KillSound("asc_ts_root")
    c:Trace("E02-consumed", { arrivals = #q.arrivals, owner = c.inst.GUID, consumed_once = true })
    c:Phase("M3-pre", "asc_ts_pound_pre")
    c.inst.SoundEmitter:PlaySound("dontstarve/creatures/together/toad_stool/roar")
end
local function release_outward(c, burst)
    local q = c.c2
    local x, z = q.pound_x, q.pound_z
    q.bursts = burst
    c:Trace(
        "M3-spray-burst",
        { burst = burst, total = 3, interval = 1, radius = 2.4, max_distance = 11, arrivals = #q.arrivals }
    )
    c:Body("asc_ts_pound_impact")
    c.inst.SoundEmitter:PlaySound("dontstarve/creatures/together/toad_stool/spore_shoot")
    for _, a in ipairs(q.arrivals) do
        local dx, dz = a.x - x, a.z - z
        local d = math.sqrt(dx * dx + dz * dz)
        if d > 0.1 then
            wave(
                c,
                "outward",
                a.tree,
                x + dx / d * 2.8,
                z + dz / d * 2.8,
                x + dx / d * 11,
                z + dz / d * 11,
                a.index,
                burst
            )
        end
    end
end
local function release_pound(c)
    local q = c.c2
    local x, z = point(c.inst)
    if geometry.distance(x, z, q.pound_x, q.pound_z) > 0.075 then
        return c:Recover("M3-body-displaced", 3.5)
    end
    c:Phase("M3-release", "asc_ts_pound_impact")
    q.pounded = true
    q.first_burst_at = G.GetTime()
    q.last_burst_at = q.first_burst_at
    sweep(c, x, z, x, z, 4.8, 140, "M3-body")
    c:Trace(
        "M3-body-impact",
        { x = x, z = z, radius = 4.8, raw_physical = c:ScaledDamage(140), arrivals = #q.arrivals }
    )
    c.inst.SoundEmitter:PlaySound("dontstarve_DLC001/creatures/bearger/groundpound")
    for j = 1, 12 do
        local a = j * math.pi / 6
        c:FX("puff", x + math.cos(a) * 4, z + math.sin(a) * 4, 0.65)
    end
    for _, r in ipairs(q.waves) do
        if r.state == "residue" and r.active then
            endwave(c, r, "E02-consumed")
        end
    end
    release_outward(c, 1)
end
function M.update(c, dt, now, elapsed)
    local q = c.c2
    if not q then
        return c:Recover("C2-state-missing", 3.5)
    end
    for _, r in ipairs(q.waves) do
        if r.active and r.state ~= "residue" then
            move(c, r, dt, now)
        elseif r.active and now >= r.expires then
            endwave(c, r, "residue-expired")
        end
    end
    if c.phase == "M2-tree-wait" then
        if now >= q.mark_at then
            mark_sources(c)
        end
    elseif c.phase == "M2-pre" then
        if elapsed >= 0.6 and not q.loop then
            q.loop = true
            c:Body("asc_ts_root_loop", true)
        end
        if now >= q.next_preview then
            q.next_preview = now + 0.6
            for k = q.next_emit, #q.sources do
                local r = q.sources[k]
                if M.eligible(c, r.tree) then
                    local x, z = point(r.tree)
                    source_signal(c, x, z)
                end
            end
        end
        if elapsed >= 6 + (q.next_emit - 1) * 0.6 then
            local index = q.next_emit
            local r = q.sources[index]
            if r then
                if M.eligible(c, r.tree) then
                    local x, z = point(r.tree)
                    local dx, dz = point(c.inst)
                    local distance = geometry.distance(x, z, dx, dz)
                    if geometry.distance(x, z, r.x, r.z) <= 0.15 then
                        wave(c, "inward", r.tree, x, z, dx, dz, index)
                    else
                        c:Trace("M2-source-cancelled", {
                            index = index,
                            tree = r.tree.GUID,
                            reason = "source-position-or-current-range-changed",
                            selected_x = r.x,
                            selected_z = r.z,
                            actual_x = x,
                            actual_z = z,
                            current_owner_distance = distance,
                        })
                    end
                else
                    c:Trace(
                        "M2-source-cancelled",
                        { index = index, tree = r.tree.GUID, reason = "not-current-linked-workable-before-emission" }
                    )
                end
                q.next_emit = index + 1
            end
            if q.next_emit > #q.sources then
                c:Phase("M2-inward", "asc_ts_root_loop")
                c.inst.AnimState:PlayAnimation("asc_ts_root_loop", true)
            end
        end
    elseif c.phase == "M2-inward" then
        local pending = false
        for _, r in ipairs(q.waves) do
            if r.active and r.state == "inward" then
                pending = true
            end
        end
        if not pending then
            begin_pound(c)
        end
    elseif c.phase == "M3-pre" then
        if elapsed >= 1.2 then
            release_pound(c)
        end
    elseif c.phase == "M3-release" then
        if q.bursts < 3 and now >= q.first_burst_at + q.bursts then
            q.last_burst_at = now
            q.post = false
            release_outward(c, q.bursts + 1)
        end
        if now - q.last_burst_at >= 0.3 and not q.post then
            q.post = true
            c:Body("asc_ts_pound_post")
        end
        local pending = false
        for _, r in ipairs(q.waves) do
            if r.active and r.state == "outward" then
                pending = true
            end
        end
        if q.bursts == 3 and now - q.last_burst_at >= 0.9 and not pending then
            c:Recover("C2-complete", 3.5)
        end
    end
end
function M.recover(c)
    local q = c.c2
    if q and q.pounded then
        c:Body("asc_ts_c2_recover", true)
    else
        c:Body("asc_ts_root_post")
        if q then
            q.recovery_post_until = G.GetTime() + 0.8
        end
    end
end
function M.recovery_update(c, now)
    local q = c.c2
    if q then
        for _, r in ipairs(q.waves) do
            if r.active and now >= r.expires then
                endwave(c, r, "recovery-expired")
            end
        end
    end
    if q and q.recovery_post_until and now >= q.recovery_post_until then
        q.recovery_post_until = nil
        c:Body("asc_ts_root_recover", true)
    end
end
function M.cleanup(c)
    c.inst.SoundEmitter:KillSound("asc_ts_root")
    c.c2 = nil
end
return M
