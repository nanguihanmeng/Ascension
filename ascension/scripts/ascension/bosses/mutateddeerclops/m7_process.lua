-- Main-owned first three stages: physical rupture, central throw and routing.
local G = rawget(_G, "GLOBAL") or _G
local Field = require("ascension.bosses.mutateddeerclops.m7_field")
local M = {}
local function valid(v)
    return v and v:IsValid()
end
local function live(v)
    return valid(v) and v.components.health and not v.components.health:IsDead()
end
local function point(v)
    local x, _, z = v.Transform:GetWorldPosition()
    return x, z
end
local function current(c, p)
    return c.m7 == p and live(c.inst)
end
local function owned(c, p, v)
    return c:ColumnValid(v, true) and v._asc_md_m7 and v._asc_md_cast == p.cast
end
local function mask(c, p)
    return Field.Mask(p.sources, function(v)
        return owned(c, p, v)
    end)
end

function M.Birth(c, p)
    p.core = c:Own(G.SpawnPrefab("asc_md_face"), "m7-core")
    p.front = c:Own(G.SpawnPrefab("asc_md_cat_front"), "m7-front")
    if not p.core or not p.front then
        return c:End("M7-process-resource-failed", false)
    end
    p.core.Transform:SetPosition(p.cx, 0, p.cz)
    p.core.AnimState:SetBank("moonglass_charged")
    p.core.AnimState:SetBuild("moonglass_charged_tile")
    p.core.AnimState:PlayAnimation("centre_idle2", true)
    p.core.AnimState:SetScale(1.3, 1.3)
    p.front.Transform:SetPosition(p.cx, 0, p.cz)
    p.front:SetFront(3, p.angle, mask(c, p))
    p.wave_start = G.GetTime() + 0.3
    p.wave_radius = 3
    c.inst.SoundEmitter:PlaySound("rifts3/mutated_deerclops/ice_grow_4f_leadin", nil, 0.85)
    c:Trace("M7-P1-front-born", {
        center = { p.cx, p.cz },
        radius = 3,
        max_radius = 24,
        speed = 14,
        width = 0.8,
        telegraph_lead = 0.3,
        damage = 55,
        tracking = false,
        core = p.core.GUID,
        core_clickable = false,
    })
end

local function wave(c, p)
    if not p.wave_start or p.wave_done then
        return
    end
    local radius = math.min(24, 3 + math.max(0, G.GetTime() - p.wave_start) * 14)
    local selected = mask(c, p)
    if valid(p.front) then
        p.front:SetFront(radius, p.angle, selected)
    end
    if G.GetTime() >= p.wave_start then
        for _, v in ipairs(G.AllPlayers) do
            if live(v) and not v:HasTag("playerghost") then
                local x, z = point(v)
                local d = math.sqrt((x - p.cx) ^ 2 + (z - p.cz) ^ 2)
                if
                    d >= p.wave_radius - 0.8 - v:GetPhysicsRadius(0)
                    and d <= radius + 0.8 + v:GetPhysicsRadius(0)
                    and Field.Contains(x, z, p.cx, p.cz, 35, p.angle, selected)
                then
                    c:Damage(v, 55, "M7-P1-front")
                    if not current(c, p) then
                        return
                    end
                end
            end
        end
    end
    p.wave_radius = radius
    if radius >= 24 then
        p.wave_done = true
        if valid(p.front) then
            p.front:Remove()
        end
        c:Trace("M7-P1-front-ended", { radius = radius, completed = true })
    end
end

function M.LaunchCentral(c, p)
    p.launched = true
    if not valid(p.core) then
        return false
    end
    local x, z = point(c.inst)
    local dx, dz = p.cx - x, p.cz - z
    local d = math.sqrt(dx * dx + dz * dz)
    if d < 0.1 then
        return false
    end
    local e = c:Own(G.SpawnPrefab("asc_md_lance"), "m7-projectile")
    if not e then
        return false
    end
    e.Transform:SetPosition(x, 0, z)
    e.Transform:SetRotation(math.atan2(-dz, dx) / G.DEGREES)
    e.AnimState:SetScale(2.5, 2.5)
    e.AnimState:SetFinalOffset(3)
    p.central =
        { entity = e, x = x, z = z, lastx = x, lastz = z, dx = dx / d, dz = dz / d, length = d, born = G.GetTime() }
    c:Trace("M7-P2-central-release", {
        projectile = e.GUID,
        core = p.core.GUID,
        from = { x, z },
        to = { p.cx, p.cz },
        speed = 18,
        width = 1.2,
        damage = 180,
        retarget = false,
    })
    return true
end

local function central(c, p, dt)
    local s = p.central
    if not s or s.done then
        return
    end
    local function finish(reason)
        s.done = true
        if valid(s.entity) then
            s.entity.Physics:Stop()
            s.entity:Remove()
        end
        c:Trace("M7-P2-central-end", { projectile = s.entity.GUID, reason = reason })
    end
    if not valid(s.entity) or G.GetTime() - s.born > 3 then
        return finish("bounded-lifetime")
    end
    local x, z = point(s.entity)
    c:Sweep(s.lastx, s.lastz, x, z, 1.2, 180, "M7-P2-central")
    if not current(c, p) or s.done or not valid(s.entity) then
        return
    end
    local d = (x - s.x) * s.dx + (z - s.z) * s.dz
    c:Trace("M7-P2-central-position", { projectile = s.entity.GUID, x = x, z = z, along = d })
    if d >= s.length - 0.04 then
        local error = math.sqrt((x - p.cx) ^ 2 + (z - p.cz) ^ 2)
        if valid(p.core) and error <= 0.55 and not p.detached then
            p.central_arrived = true
            c:Trace(
                "M7-P2-central-arrive",
                { projectile = s.entity.GUID, core = p.core.GUID, contact_error = error, qualification_count = 1 }
            )
            local shards = c:FX("impact", p.cx, p.cz)
            if valid(shards) then
                shards.AnimState:SetMultColour(0.86, 0.96, 1, 0.45)
            end
            c:Sound("attack", 0.75)
            p.pending = p.pending + 1
            p.tasks[#p.tasks + 1] = c.inst:DoTaskInTime(0.3, function()
                if not current(c, p) then
                    return
                end
                c:Trace("M7-P3-core-resolve", { center = { p.cx, p.cz }, radius = 2.2, damage = 160 })
                for _, v in ipairs(G.AllPlayers) do
                    if live(v) and not v:HasTag("playerghost") then
                        local vx, vz = point(v)
                        if (vx - p.cx) ^ 2 + (vz - p.cz) ^ 2 <= 2.2 ^ 2 then
                            c:Damage(v, 160, "M7-P3-core")
                            if not current(c, p) then
                                return
                            end
                        end
                    end
                end
                p.pending = p.pending - 1
            end)
        end
        return finish("committed-arrival")
    end
    local speed = math.min(18, math.max(0, s.length - d) / math.max(dt, G.FRAMES))
    if not c:Path(x, z, x + s.dx * speed * dt, z + s.dz * speed * dt, 0.15) then
        return finish("world-obstacle")
    end
    s.entity.Physics:SetMotorVelOverride(speed, 0, 0)
    s.lastx = x
    s.lastz = z
end

function M.Tick(c, p, dt)
    wave(c, p)
    if current(c, p) then
        central(c, p, dt)
    end
end
function M.Flying(p)
    return (p.wave_start and not p.wave_done and 1 or 0) + (p.central and not p.central.done and 1 or 0)
end
function M.Stop(p)
    if p.central and valid(p.central.entity) then
        p.central.entity.Physics:Stop()
        p.central.entity:Remove()
    end
end
return M
