-- Main-agent authored ordinary routes. C2 follows the accepted limited C1 core.
local G = rawget(_G, "GLOBAL") or _G
local ColumnHealth = require("ascension.bosses.mutateddeerclops.column_health")
local M = {}
local C = {}
C.__index = C
local function valid(v)
    return v and v:IsValid()
end
local function living(v)
    return valid(v) and v.components.health and not v.components.health:IsDead()
end
local function point(v)
    local x, _, z = v.Transform:GetWorldPosition()
    return x, z
end
local function unit(x, z)
    local d = math.sqrt(x * x + z * z)
    if d < 0.001 then
        return nil
    end
    return x / d, z / d, d
end
local function segment(px, pz, ax, az, bx, bz, r)
    local dx, dz = bx - ax, bz - az
    local d = dx * dx + dz * dz
    local t = d > 0 and math.max(0, math.min(1, ((px - ax) * dx + (pz - az) * dz) / d)) or 0
    return (px - ax - dx * t) ^ 2 + (pz - az - dz * t) ^ 2 <= r * r
end
C.Segment = segment
function C:Trace(event, data)
    data = data or {}
    data.event = event
    data.at = G.GetTime()
    data.cast = self.cast
    data.chain = self.chain
    data.phase = self.phase
    data.boss = self.inst.GUID
    self.history[#self.history + 1] = data
    if #self.history > 160 then
        table.remove(self.history, 1)
    end
    print("[ASC_MD] " .. G.json.encode(data))
end
function C:Body(name, loop)
    self.body_name = name
    self.body_started = G.GetTime()
    self.body_sound_step = 0
    self.body_throw_sound = false
    self.inst.AnimState:PlayAnimation(name, loop or false)
    self:Trace("body", { animation = name, rotation = self.inst.Transform:GetRotation() })
end
function C:Sound(key, volume)
    local name = self.inst.sounds and self.inst.sounds[key]
    if name then
        self.inst.SoundEmitter:PlaySound(name, nil, volume or 1)
    end
end
function C:BodySounds()
    if not self.active then
        return
    end
    local name = self.body_name
    local age = G.GetTime() - (self.body_started or G.GetTime())
    if name == "asc_md_push_walk" or name == "asc_md_push_loop" then
        local step = math.floor((age + G.FRAMES) / (24 * G.FRAMES))
        if step > self.body_sound_step then
            self.body_sound_step = step
            self:Sound("step", 0.7)
        end
    elseif
        (name == "asc_md_throw" or name == "asc_md_m1_throw")
        and age >= 8 * G.FRAMES
        and not self.body_throw_sound
    then
        self.body_throw_sound = true
        self.inst.SoundEmitter:PlaySound("rifts3/mutated_deerclops/ice_throw_f13", nil, 0.7)
    end
end
function C:Phase(name, animation)
    self.phase = name
    self.phase_at = G.GetTime()
    if animation then
        self:Body(animation)
    end
    if name == "M2" then
        self:Sound("taunt_grrr", 0.4)
    elseif name == "M4-pre" then
        self:Sound("charge", 0.5)
    elseif name == "M4-approach" or name == "M4-push" then
        self:Sound("walk", 0.4)
    elseif name == "M5-windup" or name == "M6-draw" then
        self:Sound("taunt_grrr", 0.45)
    elseif name == "M5-cast" then
        self:Sound("attack", 0.6)
    end
    self:Trace(name)
end
function C:Own(v, kind)
    if not v then
        return nil
    end
    if kind == "column" then
        if v._asc_md_owner and (v._asc_md_owner ~= self.inst or v._asc_md_encounter ~= self.encounter) then
            self:Trace("column-health-rejected", { column = v.GUID, reason = "foreign-owner-or-encounter" })
            return nil
        end
        local snapshot, reason = ColumnHealth.Configure(v, self.inst)
        if not snapshot then
            self:Trace("column-health-rejected", { column = v.GUID, reason = reason })
            return nil
        end
        -- A surviving source keeps its original cast, birth, HP and lifetime.
        if v._asc_md_owner then
            return v
        end
        self:Trace("column-health-fixed", {
            column = v.GUID,
            boss_maxhealth = snapshot.boss_maxhealth,
            players = snapshot.players,
            maxhealth = snapshot.maxhealth,
        })
    end
    self:PruneObjects()
    v._asc_md_owner = self.inst
    v._asc_md_encounter = self.encounter
    v._asc_md_cast = self.cast
    if self.chain == "M7" then
        v._asc_md_m7 = true
    end
    if kind == "column" and not v._asc_md_born_at then
        v._asc_md_born_at = G.GetTime()
    end
    self.objects[#self.objects + 1] = { entity = v, kind = kind, cast = self.cast }
    return v
end
function C:PruneObjects()
    local live = {}
    for _, entry in ipairs(self.objects) do
        if valid(entry.entity) then
            live[#live + 1] = entry
        end
    end
    self.objects = live
end
function C:ClearCamera()
    local target = self.camera_target
    if valid(target) and target.RemoveCameraExtraDistance then
        target:RemoveCameraExtraDistance(self.inst, "asc_md_cast")
    end
    self.camera_target = nil
end
function C:FX(name, x, z)
    local v = self:Own(G.SpawnPrefab("asc_md_" .. name), "fx")
    if v then
        v.Transform:SetPosition(x, 0, z)
    end
    return v
end
function C:ColumnValid(column, samecast)
    return living(column)
        and column._asc_md_owner == self.inst
        and column._asc_md_encounter == self.encounter
        and (not samecast or column._asc_md_cast == self.cast)
end
function C:ClearHints()
    for _, entry in ipairs(self.objects) do
        if entry.kind == "hint" and valid(entry.entity) then
            entry.entity:Remove()
        end
    end
end
function C:Path(ax, az, bx, bz, clearance, route_source)
    local _, _, distance = unit(bx - ax, bz - az)
    if not distance then
        return false
    end
    local n = math.max(1, math.ceil(distance / 0.35))
    clearance = clearance or 0.35
    for k = 0, n do
        local x, z = ax + (bx - ax) * k / n, az + (bz - az) * k / n
        if not G.TheWorld.Map:IsPassableAtPoint(x, 0, z) or G.TheWorld.Map:IsPointNearHole(G.Vector3(x, 0, z)) then
            return false
        end
        for _, v in ipairs(G.TheSim:FindEntities(x, 0, z, clearance + 3, nil, { "INLIMBO", "FX", "playerghost" })) do
            if
                v ~= self.inst
                and v ~= self.column
                and v ~= route_source
                and not v:HasTag("player")
                and v.Physics
                and v.Physics:IsActive()
            then
                local mask = v.Physics:GetCollisionMask()
                local r = v:GetPhysicsRadius(0)
                if G.checkbit(mask, G.COLLISION.CHARACTERS) or G.checkbit(mask, G.COLLISION.GIANTS) then
                    local vx, vz = point(v)
                    if (vx - x) ^ 2 + (vz - z) ^ 2 < (clearance + r) ^ 2 then
                        return false
                    end
                end
            end
        end
    end
    return true
end
function C:Plan(target)
    if self:ColumnValid(self.column, false) then
        return nil, "existing-column"
    end
    local x, z = point(self.inst)
    local tx, tz = point(target)
    local fx, fz, distance = unit(tx - x, tz - z)
    if not fx or distance < 4.5 or distance > 10 then
        return nil, "distance"
    end
    for _, side in ipairs({ -1, 1 }) do
        local cx, cz = x + fx * 4.3 - fz * side * 3.2, z + fz * 4.3 + fx * side * 3.2
        local ix, iz, first = unit(cx - x, cz - z)
        -- Fixed outward turn sweeps toward the original player's lane; the
        -- complete direction is published before release, never resampled.
        local ox, oz = unit(tx - cx, tz - cz)
        local bx, bz = cx + ox * 12, cz + oz * 12
        local lx, lz = cx - fz * 1.4, cz + fx * 1.4
        local rx, rz = cx + fz * 1.4, cz - fx * 1.4
        if
            self:Path(x, z, cx, cz, 0.65)
            and self:Path(cx, cz, bx, bz, 0.5)
            and self:Path(lx, lz, tx, tz, 0.4)
            and self:Path(rx, rz, tx, tz, 0.4)
            and self:Path(lx, lz, x - fz * 1.8, z + fx * 1.8, 0.4)
        then
            local nx, nz = unit(ix - ox, iz - oz)
            return {
                x = x,
                z = z,
                cx = cx,
                cz = cz,
                ix = ix,
                iz = iz,
                first = first,
                ox = ox,
                oz = oz,
                bx = bx,
                bz = bz,
                nx = nx,
                nz = nz,
                length = 12,
                targetx = tx,
                targetz = tz,
                side = side,
            }
        end
    end
    return nil, "blocked-route"
end
function C:Damage(v, damage, token)
    if
        not living(self.inst)
        or not living(v)
        or v == self.inst
        or v:HasTag("asc_md_owned")
        or not v.components.combat
    then
        return
    end
    if not self.inst.components.combat:CanTarget(v) then
        return
    end
    local hits = self.hits[token] or {}
    self.hits[token] = hits
    if hits[v.GUID] then
        return
    end
    hits[v.GUID] = true
    local before = v.components.health.currenthealth
    -- GetAttacked also emits onhitother on the attacker in Build760178.
    -- A cast-owned source isolates native Boss coldness/temperature callbacks.
    -- Victim combat still performs all native armour, health and hit reactions.
    local source = self.damage_source
    if
        not valid(source)
        or source._asc_md_owner ~= self.inst
        or source._asc_md_cast ~= self.cast
        or source._asc_md_encounter ~= self.encounter
    then
        return false
    end
    source.Transform:SetPosition(self.inst.Transform:GetWorldPosition())
    -- The native public GetAttacked wrapper has no return value. A matching
    -- direct attacked event, rather than range or HP subtraction, qualifies a
    -- real hit. Block/dodge/invulnerability/redirect never manufacture a hop.
    local landed = false
    local function resolved(_, data)
        if
            data
            and data.attacker == source
            and not data.redirected
            and (data.damageresolved or data.damage or 0) > 0
        then
            landed = true
        end
    end
    v:ListenForEvent("attacked", resolved)
    local ok, err = pcall(function()
        v.components.combat:GetAttacked(source, damage)
    end)
    v:RemoveEventCallback("attacked", resolved)
    if not ok then
        error(err)
    end
    self:Trace("damage", {
        target = v.GUID,
        token = token,
        physical = damage,
        before = before,
        after = valid(v) and v.components.health.currenthealth or false,
        source = source.GUID,
        source_owner = self.inst.GUID,
        direct_hit = landed,
    })
    return landed
end
function C:Sweep(ax, az, bx, bz, width, damage, token)
    local length = math.sqrt((bx - ax) ^ 2 + (bz - az) ^ 2)
    for _, v in
        ipairs(
            G.TheSim:FindEntities(
                (ax + bx) / 2,
                0,
                (az + bz) / 2,
                length / 2 + width + 3,
                { "_combat" },
                { "INLIMBO", "FX", "playerghost", "asc_md_owned" }
            )
        )
    do
        if living(v) then
            local x, z = point(v)
            if segment(x, z, ax, az, bx, bz, width + v:GetPhysicsRadius(0)) then
                self:Damage(v, damage, token)
            end
        end
    end
end
function C:SpawnColumn()
    if not self.active or self.phase ~= "M2" then
        return
    end
    local p = self.plan
    local v = G.SpawnPrefab("asc_md_column")
    if not v then
        self:Trace("column-spawn-failed")
        return self:Recover("M2-spawn-failure", 3.2)
    end
    self.column = self:Own(v, "column")
    v.Transform:SetPosition(p.cx, 0, p.cz)
    if not self.column then
        v:Remove()
        return self:Recover("M2-source-health-failure", 3.2)
    end
    self.inst.SoundEmitter:PlaySound("rifts3/mutated_deerclops/ice_grow_4f_leadin", nil, 0.7)
    if valid(self.seed) then
        self.seed:Remove()
    end
    v.AnimState:PlayAnimation("asc_md_column_grow")
    v.AnimState:PushAnimation("asc_md_column", true)
    self:Trace("column-born", {
        column = v.GUID,
        x = p.cx,
        z = p.cz,
        hp = v.components.health.currenthealth,
        owner = self.inst.GUID,
        origin_cast = self.cast,
        ttl = 24,
    })
    self:Sweep(p.cx, p.cz, p.cx, p.cz, 0.75, 75, "M2-rise")
end
function C:ColumnBroken(v, reason, data)
    if self.chain == "M7" then
        self:Trace("column-broken", {
            column = v.GUID,
            origin_cast = v._asc_md_cast,
            reason = reason or "manual",
            hp = v.components.health.currenthealth,
            attacker = data and data.afflicter and data.afflicter.GUID or false,
        })
        if v._asc_md_m7 then
            require("ascension.bosses.mutateddeerclops.m7").SourceBroken(self, v)
        end
        return
    end
    self:Trace("column-broken", {
        column = v.GUID,
        origin_cast = v._asc_md_cast,
        reason = reason or "manual",
        hp = v.components.health.currenthealth,
        attacker = data and data.afflicter and data.afflicter.GUID or false,
    })
    if self.active and v == self.column then
        if self.chain == "C2" then
            return require("ascension.bosses.mutateddeerclops.c2").SourceBroken(self)
        end
        if self.chain == "C3" then
            return require("ascension.bosses.mutateddeerclops.c3").SourceBroken(self, v, reason)
        end
        if not self.shot then
            self:Recover("source-broken-before-launch", 4)
        end
    end
end
function C:BeginM3()
    if not self:ColumnValid(self.column, true) then
        return self:Recover("E01-no-cast-source", 4)
    end
    local p = self.plan
    self.inst:ForceFacePoint(p.cx, 0, p.cz)
    self.inst:SwitchToEightFaced()
    self:Phase("M3-bridge", "asc_md_grow_to_throw")
    self:Trace("E01", {
        column = self.column.GUID,
        first = { p.x, p.z, p.cx, p.cz },
        outgoing = { p.cx, p.cz, p.bx, p.bz },
        normal = {
            p.nx,
            p.nz,
        },
    })
    self.face = self:Own(G.SpawnPrefab("asc_md_face"), "hint")
    if self.face then
        self.face.Transform:SetPosition(p.cx + p.ox * 0.8, 0.06, p.cz + p.oz * 0.8)
        self.face.Transform:SetRotation(math.atan2(-p.oz, p.ox) / G.DEGREES)
    end
end
function C:Launch()
    if not self:ColumnValid(self.column, true) then
        return self:Recover("source-broken-before-launch", 4)
    end
    local p = self.plan
    local entity = self:Own(G.SpawnPrefab("asc_md_lance"), "shot")
    if not entity then
        return self:Recover("projectile-spawn-failure", 3.2)
    end
    local start = 1.65
    entity.Transform:SetPosition(p.x + p.ix * start, 0.65, p.z + p.iz * start)
    entity.Transform:SetRotation(math.atan2(-p.iz, p.ix) / G.DEGREES)
    self.shot = {
        entity = entity,
        stage = "incoming",
        travel = start,
        lastx = p.x + p.ix * start,
        lastz = p.z + p.iz * start,
        token = "M3-" .. self.cast,
        column = self.column,
        cast = self.cast,
        age = 0,
        velocity = 18,
        pulses = 0,
        centers = {},
        physical = 480,
    }
    self:ClearHints()
    self:Trace(
        "M3-release",
        { projectile = entity.GUID, column = self.column.GUID, x = self.shot.lastx, z = self.shot.lastz }
    )
    self.inst.SoundEmitter:PlaySound("rifts3/mutated_deerclops/ice_throw_f47")
end
function C:FirstContact(ax, az, bx, bz)
    local best, bestt
    local dx, dz = bx - ax, bz - az
    local length = dx * dx + dz * dz
    for _, v in
        ipairs(
            G.TheSim:FindEntities(
                (ax + bx) / 2,
                0,
                (az + bz) / 2,
                math.sqrt(length) / 2 + 3,
                { "player" },
                { "INLIMBO", "playerghost" }
            )
        )
    do
        if living(v) and self.inst.components.combat:CanTarget(v) then
            local x, z = point(v)
            local r = 0.55 + v:GetPhysicsRadius(0)
            local projection = length > 0 and ((x - ax) * dx + (z - az) * dz) / length or 0
            local closest = math.max(0, math.min(1, projection))
            if (x - ax - dx * closest) ^ 2 + (z - az - dz * closest) ^ 2 <= r * r then
                -- First circle entry on this actual swept interval; entity
                -- enumeration order cannot choose a more distant recipient.
                local perpendicular = (x - ax) ^ 2 + (z - az) ^ 2 - projection * projection * length
                local entry = length > 0
                        and math.max(0, projection - math.sqrt(math.max(0, r * r - perpendicular) / length))
                    or 0
                if not best or entry < bestt or entry == bestt and v.GUID < best.GUID then
                    best, bestt = v, entry
                end
            end
        end
    end
    return best
end
function C:NextRecipient(x, z, s)
    local best, bestd
    for _, v in ipairs(G.TheSim:FindEntities(x, 0, z, 8, { "player" }, { "INLIMBO", "playerghost" })) do
        if living(v) and not s.centers[v.GUID] and self.inst.components.combat:CanTarget(v) then
            local vx, vz = point(v)
            local d = (vx - x) ^ 2 + (vz - z) ^ 2
            if not best or d < bestd or d == bestd and v.GUID < best.GUID then
                best, bestd = v, d
            end
        end
    end
    return best
end
function C:Blast(x, z, primary)
    local s = self.shot
    if not s then
        return
    end
    s.entity.Physics:ClearMotorVelOverride()
    s.entity.Physics:Stop()
    s.pulses = s.pulses + 1
    if primary then
        s.centers[primary.GUID] = true
    end
    local targets = G.TheSim:FindEntities(x, 0, z, 5, { "player" }, { "INLIMBO", "playerghost" })
    table.sort(targets, function(a, b)
        return a.GUID < b.GUID
    end)
    local hits = {}
    local token = s.token .. "-blast-" .. s.pulses
    for _, v in ipairs(targets) do
        if self.shot ~= s or not living(self.inst) then
            return
        end
        if living(v) then
            local vx, vz = point(v)
            local r = 2 + v:GetPhysicsRadius(0)
            if (vx - x) ^ 2 + (vz - z) ^ 2 <= r * r and self:Damage(v, s.physical, token) then
                hits[#hits + 1] = v.GUID
            end
        end
    end
    -- Damage callbacks may synchronously kill/remove the Boss even on the last
    -- victim. Never create a new visual, target or route after that cleanup.
    if self.shot ~= s or not living(self.inst) or s.cast ~= self.cast then
        return
    end
    self:FX("impact", x, z)
    self:Trace("M3-blast", {
        projectile = s.entity.GUID,
        index = s.pulses,
        x = x,
        z = z,
        radius = 2,
        physical = s.physical,
        primary = primary and primary.GUID or false,
        hits = hits,
        token = token,
    })
    if #hits == 0 or s.pulses >= 3 then
        return self:FinishShot("blast-chain-finished")
    end
    local nextv = self:NextRecipient(x, z, s)
    if not nextv then
        return self:FinishShot("no-other-player")
    end
    local tx, tz = point(nextv)
    local dx, dz, length = unit(tx - x, tz - z)
    if not dx then
        dx, dz, length = 1, 0, 0
    end
    -- One committed route per complete explosion, never one route per victim.
    -- Once selected, target movement/death cannot change these coordinates.
    s.hop = { x = x, z = z, tx = tx, tz = tz, dx = dx, dz = dz, length = length, target = nextv, guid = nextv.GUID }
    s.centers[nextv.GUID] = true
    s.physical = s.physical / 2
    s.travel = 0
    s.stage = "hop-windup"
    s.depart_at = G.GetTime() + 0.3
    s.lastx, s.lastz = x, z
    s.cue = self:Own(G.SpawnPrefab("asc_md_hop_cue"), "shotcue")
    if s.cue then
        s.cue.Transform:SetPosition(tx, 0, tz)
    end
    s.entity.Transform:SetRotation(math.atan2(-dz, dx) / G.DEGREES)
    self:Trace("M3-hop-commit", {
        projectile = s.entity.GUID,
        hop = s.pulses,
        target = nextv.GUID,
        x = x,
        z = z,
        locked_x = tx,
        locked_z = tz,
        physical = s.physical,
        speed = 18,
        windup = 0.3,
        range = 8,
    })
end
function C:FinishShot(reason)
    local shot = self.shot
    if not shot then
        return
    end
    if valid(shot.cue) then
        shot.cue:Remove()
    end
    if valid(shot.entity) then
        shot.entity.Physics:ClearMotorVelOverride()
        shot.entity.Physics:Stop()
        shot.entity:Remove()
    end
    self:Trace(
        "projectile-end",
        { projectile = shot.entity.GUID, reason = reason, stage = shot.stage, travel = shot.travel }
    )
    self.shot = nil
    if not self.active then
        self:ClearCamera()
    end
    if self.active and self.phase ~= "recover" then
        self:Recover(
            reason == "source-lost-at-column" and reason or "M3-finished",
            reason == "source-lost-at-column" and 4 or 3.2
        )
    end
end
function C:UpdateShot(dt)
    local s = self.shot
    if not s then
        return
    end
    if not valid(s.entity) then
        return self:FinishShot("projectile-expired")
    end
    if
        s.cast ~= self.cast
        or s.entity._asc_md_owner ~= self.inst
        or s.entity._asc_md_cast ~= s.cast
        or s.entity._asc_md_encounter ~= self.encounter
    then
        return self:FinishShot("projectile-identity-lost")
    end
    s.age = s.age + dt
    if s.age > 5 then
        return self:FinishShot("bounded-timeout")
    end
    if s.stage == "hop-windup" then
        if G.GetTime() < s.depart_at then
            return
        end
        s.stage = "hop"
        if valid(s.cue) then
            s.cue:Remove()
        end
        s.cue = nil
        if s.hop.length < 0.001 then
            local x, z = point(s.entity)
            return self:Blast(x, z, s.hop.target)
        end
    end
    local p = self.plan
    local x, z = point(s.entity)
    local hop = s.stage == "hop" and s.hop or nil
    if not hop then
        local contact = self:FirstContact(s.lastx, s.lastz, x, z)
        if contact then
            return self:Blast(x, z, contact)
        end
    end
    local along = hop and ((x - hop.x) * hop.dx + (z - hop.z) * hop.dz)
        or s.stage == "incoming" and ((x - p.x) * p.ix + (z - p.z) * p.iz)
        or ((x - p.cx) * p.ox + (z - p.cz) * p.oz)
    local total = hop and hop.length or s.stage == "incoming" and p.first or p.length
    s.travel = along
    -- Physics motor changes blend over a simulation step. End while the
    -- remaining distance still covers a full step; never extend the published
    -- finite twelve-metre outgoing budget by a delayed brake.
    if s.stage == "outgoing" and total - along <= 18 * dt + 0.05 then
        return self:FinishShot("range-end")
    end
    if along >= total - 0.035 then
        if hop then
            if (x - hop.tx) ^ 2 + (z - hop.tz) ^ 2 > 0.55 ^ 2 then
                return self:FinishShot("missed-hop-point")
            end
            return self:Blast(x, z, hop.target)
        elseif s.stage == "incoming" then
            if not self:ColumnValid(s.column, true) then
                return self:FinishShot("source-lost-at-column")
            end
            local cx, cz = point(s.column)
            if (x - cx) ^ 2 + (z - cz) ^ 2 > 0.55 ^ 2 then
                return self:FinishShot("missed-committed-face")
            end
            -- Motor has been shortened on the preceding tick to physically
            -- arrive here. No teleport or fresh target/column lookup occurs.
            s.stage = "outgoing"
            s.travel = 0
            s.entity.Transform:SetRotation(math.atan2(-p.oz, p.ox) / G.DEGREES)
            self:FX("shards", p.cx, p.cz)
            self:Trace("M3-reflect", {
                projectile = s.entity.GUID,
                column = s.column.GUID,
                x = x,
                z = z,
                committed_x = p.ox,
                committed_z = p.oz,
                count = 1,
                contact_error = math.sqrt((x - cx) ^ 2 + (z - cz) ^ 2),
                collision_radius = 0.55,
            })
        else
            return self:FinishShot("range-end")
        end
    end
    local dx, dz =
        hop and hop.dx or s.stage == "incoming" and p.ix or p.ox,
        hop and hop.dz or s.stage == "incoming" and p.iz or p.oz
    local remaining = (hop and hop.length or s.stage == "incoming" and p.first or p.length) - s.travel
    local speed = math.min(18, math.max(0, remaining) / math.max(dt, G.FRAMES))
    local nextx, nextz = x + dx * speed * dt, z + dz * speed * dt
    if not self:Path(x, z, nextx, nextz, 0.15) then
        return self:FinishShot("world-obstacle")
    end
    s.entity.Physics:SetMotorVelOverride(speed, 0, 0)
    s.lastx, s.lastz = x, z
    self:Trace("projectile-position", { projectile = s.entity.GUID, x = x, z = z, stage = s.stage, speed = speed })
end
function C:Recover(reason, seconds)
    if not self.active then
        return
    end
    if self.phase == "recover" then
        return
    end
    if self.chain == "C2" then
        local c2 = require("ascension.bosses.mutateddeerclops.c2")
        c2.Stop(self)
        c2.RecoverBody(self)
    end
    if self.chain == "C3" then
        require("ascension.bosses.mutateddeerclops.c3").RecoverBody(self)
    end
    local keep_body = self.phase == "M3-follow"
    if not keep_body then
        local clips = {
            asc_md_grow = { "g", 35 },
            asc_md_grow_pst = { "p", 22 },
            asc_md_grow_to_throw = { "b", 14 },
            asc_md_throw = { "t", 64 },
        }
        local clip = clips[self.body_name]
        if clip then
            local frame = math.max(
                0,
                math.min(clip[2], math.floor(self.inst.AnimState:GetCurrentAnimationTime() / G.FRAMES + 0.001))
            )
            self.inst:SwitchToEightFaced()
            self:Body("asc_md_cancel_" .. clip[1] .. "_" .. frame)
            self.inst.AnimState:PushAnimation("idle_loop", true)
        end
    end
    self:ClearHints()
    self:Phase("recover")
    self.recovery_seconds = seconds
    self:Trace(
        "recovery-begin",
        { reason = reason, seconds = seconds, boss_hp = self.inst.components.health.currenthealth }
    )
end
function C:End(reason, clear)
    if not self.active and not clear then
        return
    end
    if
        reason == "complete"
        and not clear
        and self.active
        and self.chain ~= "M7"
        and self.inst._asc_md_m7_enabled == true
        and self.normal
        and self.normal.running
    then
        require("ascension.bosses.mutateddeerclops.m7_schedule").OrdinaryComplete(self)
    end
    if self.chain == "M7" then
        require("ascension.bosses.mutateddeerclops.m7").End(self, reason, clear)
    end
    if self.active then
        require("ascension.bosses.mutateddeerclops.normal").End(self)
    end
    if self.chain == "C2" then
        require("ascension.bosses.mutateddeerclops.c2").Stop(self)
    end
    self:ClearHints()
    self.active = false
    if clear then
        for _, entry in ipairs(self.objects) do
            if valid(entry.entity) then
                entry.entity:Remove()
            end
        end
        self.objects = {}
        self.shot = nil
        self.column = nil
        self.edge_hazards = {}
        self.c3_shots = nil
        self.c3 = nil
        self.walk_from = nil
        self.walk_settling = nil
        if self.settle_brain_owned and living(self.inst) and self.inst.brain then
            self.inst.brain:Start("asc_md_settle")
        end
        self.settle_brain_owned = false
    else
        self:PruneObjects()
    end
    if
        clear
        or not (self.m7 and (self.m7.shot or self.m7.kind == "terminal"))
            and not self.shot
            and not (self.edge_hazards and #self.edge_hazards > 0)
            and not (self.c3_shots and #self.c3_shots > 0)
    then
        self:ClearCamera()
    end
    self.ready = G.GetTime() + 4
    self:Trace("end", { reason = reason, clear = clear or false })
    if not self.native_exiting and living(self.inst) and self.inst.sg.currentstate.name == "asc_md_cast" then
        self.inst.sg:GoToState("idle")
    end
    if
        self.brain_owned
        and self.inst.brain
        and living(self.inst)
        and not (self.chain == "M7" and self.inst:IsAsleep())
    then
        self.inst.brain:Start("asc_md")
    end
    self.brain_owned = false
end
function C:Try(target)
    local inst = self.inst
    target = target or inst.components.combat.target
    if
        self.active
        or self.shot
        or self.m7 and (self.m7.shot or self.m7.kind == "terminal")
        or self.edge_hazards and #self.edge_hazards > 0
        or self.c3_shots and #self.c3_shots > 0
        or G.GetTime() < self.ready
        or not living(inst)
        or inst:IsAsleep()
        or not living(target)
        or not target:HasTag("player")
        or target:HasTag("playerghost")
        or inst.sg:HasStateTag("busy")
        or inst.sg.mem.noice ~= nil
        or inst.sg.mem.noeyeice
    then
        return false
    end
    if self.walk_settling then
        return false
    end
    if
        inst._asc_md_m7_enabled == true and require("ascension.bosses.mutateddeerclops.m7_schedule").Try(self, target)
    then
        return true
    end
    return require("ascension.bosses.mutateddeerclops.normal").Try(self, target)
end
function C:TryC1(target)
    local inst = self.inst
    local p, reason = self:Plan(target)
    if not p then
        self:Trace("root-rejected", { reason = reason })
        return false
    end
    self.cast = self.cast + 1
    self.chain = "C1"
    self.active = true
    self.target = target
    self.plan = p
    self.hits = {}
    self.shot = nil
    self.column_attempted = false
    self.shot_launched = false
    self.damage_source = self:Own(G.SpawnPrefab("asc_md_damage_source"), "source")
    if not self.damage_source then
        self.active = false
        return false
    end
    self.brain_owned = inst.brain ~= nil and not inst.brain.stopped
    if self.brain_owned then
        inst.brain:Stop("asc_md")
    end
    inst.components.locomotor:Stop()
    inst:ClearBufferedAction()
    inst.Physics:Stop()
    if target.AddCameraExtraDistance then
        target:AddCameraExtraDistance(inst, 18, "asc_md_cast")
        self.camera_target = target
        self:Trace("camera-space", { target = target.GUID, extra = 18, source = "native-player-extra-distance" })
    end
    inst:ForceFacePoint(p.cx, 0, p.cz)
    inst.sg:GoToState("asc_md_cast")
    self:Phase("M2", "asc_md_grow")
    self.seed = self:Own(G.SpawnPrefab("asc_md_seed"), "hint")
    if self.seed then
        self.seed.Transform:SetPosition(p.cx, 0, p.cz)
    end
    self:Trace(
        "begin",
        { target = target.GUID, natural = "native-doattack", origin = { p.x, p.z }, column_point = { p.cx, p.cz } }
    )
    return true
end
function C:Update(dt)
    self:BodySounds()
    if self.m7 and self.m7.detached then
        require("ascension.bosses.mutateddeerclops.m7").Detached(self, dt)
    end
    if self.active and self.chain == "M7" then
        return require("ascension.bosses.mutateddeerclops.m7").Update(self, dt)
    end
    if self.shot then
        self:UpdateShot(dt)
    end
    if self.chain == "C2" and self.edge_hazards then
        require("ascension.bosses.mutateddeerclops.c2").Hazards(self)
    end
    if self.c3_shots then
        require("ascension.bosses.mutateddeerclops.c3").Hazards(self, dt)
    end
    if not self.active then
        require("ascension.bosses.mutateddeerclops.normal").Tick(self)
        return
    end
    if not living(self.inst) then
        return self:End("boss-dead", true)
    end
    if require("ascension.bosses.mutateddeerclops.normal").PhaseBlocked(self) then
        return self:End("native-phase-change", false)
    end
    if self.chain == "C2" then
        return require("ascension.bosses.mutateddeerclops.c2").Update(self, dt)
    end
    if self.chain == "C3" then
        return require("ascension.bosses.mutateddeerclops.c3").Update(self, dt)
    end
    local t = G.GetTime() - self.phase_at
    if self.phase == "M2" then
        if t >= 0.9 and not self:ColumnValid(self.column, true) and not self.column_attempted then
            self.column_attempted = true
            self:SpawnColumn()
        end
        if self.phase == "M2" and t >= 1.2 then
            self:Phase("M2-post", "asc_md_grow_pst")
        end
    elseif self.phase == "M2-post" and t >= 23 * G.FRAMES then
        self:BeginM3()
    elseif self.phase == "M3-bridge" and t >= 15 * G.FRAMES then
        self:Phase("M3-throw", "asc_md_throw")
    elseif self.phase == "M3-throw" then
        if t >= 60 * G.FRAMES and not self.shot_launched then
            self.shot_launched = true
            self:Launch()
        end
        if self.phase == "M3-throw" and t >= 65 * G.FRAMES then
            self:Phase("M3-follow", "asc_md_recover")
        end
    elseif self.phase == "recover" and t >= self.recovery_seconds and not self.shot then
        self:End("complete")
    end
end
function M.attach(inst)
    if inst._asc_md then
        return inst._asc_md
    end
    local c = setmetatable({
        inst = inst,
        cast = 0,
        encounter = tostring(inst.GUID) .. ":" .. tostring(G.GetTime()),
        objects = {},
        history = {},
        hits = {},
        ready = 0,
    }, C)
    inst._asc_md = c
    inst:ListenForEvent("death", function()
        c:End("death", true)
    end)
    inst:ListenForEvent("onremove", function()
        c:End("remove", true)
    end)
    inst:ListenForEvent("entitysleep", function()
        c:End("sleep", true)
    end)
    inst:ListenForEvent("droppedtarget", function()
        local token = c.cast
        inst:DoTaskInTime(6, function()
            if c.cast == token and not inst.components.combat:HasTarget() then
                c:End("disengage", true)
            end
        end)
    end)
    inst:DoPeriodicTask(G.FRAMES, function()
        c:Update(G.FRAMES)
    end)
    local combat = inst.components.combat
    local oldcantarget = combat.CanTarget
    combat.CanTarget = function(self, target, ...)
        if target and target:HasTag("asc_md_owned") then
            return false
        end
        return oldcantarget(self, target, ...)
    end
    return c
end
function M.install(api)
    api.AddStategraphState(
        "deerclops",
        api.State({
            name = "asc_md_cast",
            tags = { "busy", "attack", "asc_md_cast" },
            onenter = function(inst)
                inst.components.locomotor:Stop()
            end,
            events = { api.EventHandler("animover", function() end) },
            onexit = function(inst)
                local c = inst._asc_md
                if c and c.active then
                    c.native_exiting = true
                    c:End("native-takeover", false)
                    c.native_exiting = false
                end
                inst:SwitchToFourFaced()
            end,
        })
    )
    api.AddStategraphPostInit("deerclops", function(sg)
        local old = sg.events.doattack.fn
        sg.events.doattack.fn = function(inst, data)
            local c = inst._asc_md
            if c and (c.active or c.walk_settling) then
                return
            end
            if c and c:Try(data and data.target) then
                return
            end
            return old(inst, data)
        end
        -- Keep the original state, timing, locomotion stop and authority events.
        -- Only this mutated instance receives a pose that starts at its actual
        -- walking frame instead of jumping to native walk_pst frame zero.
        for name, spec in pairs({ walk = { code = "loop", frames = 48 }, walk_start = { code = "pre", frames = 8 } }) do
            local walkspec = spec
            local s = sg.states and sg.states[name]
            if s then
                local function try_normal(inst, target)
                    local c = inst._asc_md
                    return c and c:Try(target)
                end
                for _, event in ipairs(s.events or {}) do
                    if event.name == "doattack" then
                        local original = event.fn
                        event.fn = function(inst, data, ...)
                            if inst.sg.statemem.canact and try_normal(inst, data and data.target) then
                                return true
                            end
                            return original(inst, data, ...)
                        end
                    end
                end
                local action_frames = name == "walk" and { 23, 47 } or { 7 }
                for _, event in ipairs(s.timeline or {}) do
                    local action = false
                    for _, f in ipairs(action_frames) do
                        if math.abs(event.time - f * G.FRAMES) < 0.000001 then
                            action = true
                            break
                        end
                    end
                    if action then
                        local original = event.fn
                        event.fn = function(inst, ...)
                            -- Native icegrow keeps priority over a queued
                            -- attack. Replace only an actually legal root at
                            -- the same native action point, never the clock.
                            local pending = inst.sg.statemem
                            if
                                not pending.doicegrow
                                and pending.doattack ~= nil
                                and try_normal(inst, pending.doattack)
                            then
                                return
                            end
                            return original(inst, ...)
                        end
                    end
                end
                local exit = s.onexit
                s.onexit = function(inst, ...)
                    local c = inst._asc_md
                    if c then
                        c.walk_from = {
                            code = walkspec.code,
                            frame = math.max(0, math.floor(inst.AnimState:GetCurrentAnimationFrame()))
                                % walkspec.frames,
                            at = G.GetTime(),
                        }
                    end
                    if exit then
                        return exit(inst, ...)
                    end
                end
            end
        end
        local stop = sg.states and sg.states.walk_stop
        if stop then
            local enter, exit = stop.onenter, stop.onexit
            stop.onenter = function(inst, ...)
                if enter then
                    enter(inst, ...)
                end
                local c = inst._asc_md
                local p = c and c.walk_from
                if p and G.GetTime() - p.at <= 2 * G.FRAMES then
                    c.walk_settling = true
                    c.settle_brain_owned = inst.brain ~= nil and not inst.brain.stopped
                    if c.settle_brain_owned then
                        inst.brain:Stop("asc_md_settle")
                    end
                    c:Body("asc_md_walk_stop_" .. p.code .. "_" .. p.frame)
                    c:Trace("walk-settle", { source = p.code, frame = p.frame, frames = 14 })
                end
            end
            stop.onexit = function(inst, ...)
                local c = inst._asc_md
                if c then
                    c.walk_settling = nil
                    c.walk_from = nil
                    if c.settle_brain_owned and living(inst) and inst.brain then
                        inst.brain:Start("asc_md_settle")
                    end
                    c.settle_brain_owned = false
                end
                if exit then
                    return exit(inst, ...)
                end
            end
        end
        for _, name in ipairs({ "attack", "icelance", "laserbeam" }) do
            local native_name = name
            local s = sg.states and sg.states[name]
            if s then
                local enter = s.onenter
                s.onenter = function(inst, ...)
                    if inst._asc_md then
                        require("ascension.bosses.mutateddeerclops.normal").Native(inst._asc_md, native_name)
                    end
                    if enter then
                        return enter(inst, ...)
                    end
                end
            end
        end
    end)
end
M.Controller = C
M.segment = segment
return M
