-- infection, channel, combat scaling, and authoritative hard states remain native.
local G = rawget(_G, "GLOBAL") or _G
local geometry = require("ascension.bosses.toadstool.geometry")
local roots = require("ascension.bosses.toadstool.c2")
local walls = require("ascension.bosses.toadstool.c3")
local storm = require("ascension.bosses.toadstool.m7")
local ORDINARY = { tree = "mushroomsprout", speed = 1, damage = 1, recast = 6, counter = false }
local DARK = { tree = "mushroomsprout_dark", speed = 0.6, damage = 1.5, recast = 3.6, counter = true }
local M = {}
local C = {}
C.__index = C
local SOURCE_RADIUS = 2.475
local function valid(v)
    return v and v:IsValid()
end
local function living(v)
    return valid(v) and v.components.health and not v.components.health:IsDead() and not v:HasTag("playerghost")
end
local function point(v)
    local x, _, z = v.Transform:GetWorldPosition()
    return x, z
end

function C:Trace(event, row)
    row = row or {}
    row.event = event
    row.at = G.GetTime()
    row.cast = self.cast
    row.chain = self.chain
    row.phase = self.phase
    row.boss = self.inst.GUID
    self.history[#self.history + 1] = row
    if #self.history > 160 then
        table.remove(self.history, 1)
    end
    print("[ASC_TS] " .. G.json.encode(row))
end
function C:FXCount()
    local n = 0
    for _, v in ipairs(self.fx) do
        if valid(v) then
            n = n + 1
        end
    end
    return n
end
function C:ResourceCount()
    local n = 0
    for _, r in ipairs(self.resources) do
        if (r.kind == "echo" and r.active and valid(r.entity)) or (r.kind ~= "echo" and living(r.entity)) then
            n = n + 1
        end
    end
    return n
end
function C:FX(kind, x, z, scale, height)
    local list = {}
    for _, v in ipairs(self.fx) do
        if valid(v) then
            list[#list + 1] = v
        end
    end
    self.fx = list
    if #list >= (self.chain == "M7" and 96 or 64) then
        return
    end
    local v = G.SpawnPrefab("asc_ts_" .. kind)
    if not v then
        return
    end
    v.Transform:SetPosition(x, height or 0, z)
    if scale then
        v.AnimState:SetScale(scale, scale)
    end
    v._asc_ts_owner = self.inst
    v._asc_ts_cast = self.cast
    list[#list + 1] = v
    return v
end
function C:Body(name, loop)
    self.inst.AnimState:PlayAnimation(name, loop or false)
    self:Trace("body", { animation = name, rotation = self.inst.Transform:GetRotation() })
end
function C:Phase(name, animation)
    self.phase = name
    self.phase_at = G.GetTime()
    if animation then
        self:Body(animation)
    end
    self:Trace(name)
end
function C:Path(ax, az, bx, bz)
    local d = geometry.distance(ax, az, bx, bz)
    local steps = math.max(1, math.ceil(d / 0.4))
    for k = 0, steps do
        local u = k / steps
        local x, z = ax + (bx - ax) * u, az + (bz - az) * u
        if not G.TheWorld.Map:IsPassableAtPoint(x, 0, z) or G.TheWorld.Map:IsPointNearHole(G.Vector3(x, 0, z)) then
            return false
        end
        for _, v in ipairs(G.TheSim:FindEntities(x, 0, z, 1.2, nil, { "INLIMBO", "FX", "playerghost" })) do
            if
                v ~= self.inst
                and not v:HasTag("player")
                and not v:HasTag("asc_ts_resource")
                and v.Physics
                and v.Physics:IsActive()
                and v:GetPhysicsRadius(0) > 0.15
            then
                local vx, vz = point(v)
                -- Native physics queries use the collision mask, not sphere
                -- size alone. Birds/items may have an active world-only
                -- sphere without obstructing a character or giant.
                local mask = v.Physics:GetCollisionMask()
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
function C:Profile()
    return self.inst.prefab == "toadstool_dark" and DARK or ORDINARY
end
function C:ScaledDamage(raw)
    return self.chain == "M7" and raw or raw * self:Profile().damage
end
function C:Damage(v, raw, token, radius)
    if
        not living(v)
        or v == self.inst
        or not v.components.combat
        or v._asc_ts_owner == self.inst
        or v:HasTag("mushroomsprout")
    then
        return false
    end
    local combat = self.inst.components.combat
    if not combat:CanTarget(v) then
        return false
    end
    local seen = self.hits[token] or {}
    self.hits[token] = seen
    if seen[v.GUID] then
        return false
    end
    seen[v.GUID] = true
    local old, range = combat.defaultdamage, combat.ignorehitrange
    local before = v.components.health.currenthealth
    raw = self:ScaledDamage(raw)
    combat:SetDefaultDamage(raw)
    combat.ignorehitrange = true
    local ok, err = pcall(combat.DoAttack, combat, v)
    combat:SetDefaultDamage(old)
    combat.ignorehitrange = range
    self:Trace("damage", {
        target = v.GUID,
        token = token,
        raw_physical = raw,
        playerdamagepercent = combat.playerdamagepercent or false,
        before = before,
        after = valid(v) and v.components.health.currenthealth or false,
        ok = ok,
        effect_radius = radius or false,
    })
    if
        ok
        and v == self.target
        and living(v)
        and v.components.health.currenthealth < before
        and (self.phase == "M1-ground" or self.phase == "M4-pre")
        and self.motion
        and not self.motion.first_damage
    then
        self:StartMotionRead("first-M1-damage", true)
    end
    if not ok then
        error(err)
    end
    return true
end
function C:SacDanger(resource, ax, az, bx, bz, token)
    local cx, cz = (ax + bx) / 2, (az + bz) / 2
    local query = geometry.distance(ax, az, bx, bz) / 2 + 5.0
    for _, v in
        ipairs(
            G.TheSim:FindEntities(
                cx,
                0,
                cz,
                query,
                { "_combat" },
                { "INLIMBO", "FX", "playerghost", "asc_ts_resource", "mushroomsprout" }
            )
        )
    do
        if living(v) then
            local x, z = point(v)
            if geometry.segment(x, z, ax, az, bx, bz, SOURCE_RADIUS + v:GetPhysicsRadius(0)) then
                self:Damage(v, 80, token, SOURCE_RADIUS)
            end
        end
    end
end
function C:SelectNormal(target, x, z, tx, tz)
    local i = self.inst
    local timer = i.components.timer
    if i.sg.mem.sleeping then
        self:Trace("normal-native-yield", { mode = "NORMAL", reason = "native-sleep-priority" })
        return
    end
    if
        timer:TimerExists("channel")
        or i.sg:HasStateTag("channeling")
        or (i.engaged and i.level < 3 and not timer:TimerExists("mushroomsprout_cd"))
    then
        self:Trace("normal-native-yield", { mode = "NORMAL", reason = "native-channel-priority" })
        return
    end
    if self.sac or self.c2 or self.c3 or self.c3_redirect or self:ResourceCount() > 0 then
        self:Trace("normal-native-yield", { mode = "NORMAL", reason = "unreleased-context" })
        return
    end
    local sources = roots.sources(self, target)
    local c1 = self:Path(x + (tx - x) * 0.6, z + (tz - z) * 0.6, tx, tz)
    local c2 = #sources > 0 and self.native_trees_grown_at ~= nil and not self.native_growth_pending
    local d = geometry.distance(x, z, tx, tz)
    local fx, fz = (tx - x) / d, (tz - z) / d
    local side = (self.cast + 1) % 2 == 1 and 1 or -1
    local a = 55 * math.pi / 180
    local wx, wz =
        x + (fx * math.cos(a) + fz * side * math.sin(a)) * 4.8, z + (fz * math.cos(a) - fx * side * math.sin(a)) * 4.8
    local c3 = G.TheWorld.Map:IsPassableAtPoint(wx, 0, wz) and not G.TheWorld.Map:IsPointNearHole(G.Vector3(wx, 0, wz))
    local candidates = {
        { chain = "C1", eligible = c1, reason = c1 and "eligible" or "source-path-blocked" },
        {
            chain = "C2",
            eligible = c2,
            reason = #sources == 0 and "no-current-native-tree" or (c2 and "eligible" or "native-growth-unconfirmed"),
        },
        { chain = "C3", eligible = c3, reason = c3 and "eligible" or "wall-point-blocked" },
    }
    local cursor = self.normal_cursor or 1
    for offset = 0, 2 do
        local index = (cursor - 1 + offset) % 3 + 1
        if candidates[index].eligible then
            return {
                chain = candidates[index].chain,
                index = index,
                cursor_before = cursor,
                cursor_after = index % 3 + 1,
                candidates = candidates,
                sources = sources,
            }
        end
    end
    self:Trace("normal-native-yield", { mode = "NORMAL", reason = "no-eligible-root", candidates = candidates })
end
function C:AcceptNormal(selection)
    self.normal_cursor = selection.cursor_after
    self.normal_turns = (self.normal_turns or 0) + 1
    self:Trace("normal-selection", {
        mode = "NORMAL",
        selected_chain = selection.chain,
        cursor_before = selection.cursor_before,
        cursor_after = selection.cursor_after,
        turn = self.normal_turns,
        candidates = selection.candidates,
        available_sources = #selection.sources,
        target = self.target.GUID,
        ready = self.ready,
    })
end
function C:Try(target)
    local i = self.inst
    target = target or i.components.combat.target
    if
        self.active
        or G.GetTime() < self.ready
        or not living(i)
        or i:IsAsleep()
        or not living(target)
        or not target:HasTag("player")
        or target:HasTag("notarget")
        or i.sg:HasStateTag("busy")
        or i.sg.mem.wantstoroar
        or i.sg.mem.wantstochannel
        or i.sg.mem.wantstoburrow
    then
        return false
    end
    local x, z = point(i)
    local tx, tz = point(target)
    local distance = geometry.distance(x, z, tx, tz)
    if distance < 3 or distance > 9 then
        return false
    end
    if i.components.combat:CanTarget(target) and storm.eligible(self, target) then
        self.cast = self.cast + 1
        self.chain = "M7"
        self.active = true
        self.target = target
        self.origin = { x = x, z = z }
        self.lock = { x = tx, z = tz }
        self.hits = {}
        self.resources = {}
        self.motion = nil
        self.brain_owned = i.brain ~= nil and not i.brain.stopped
        if self.brain_owned then
            i.brain:Stop("asc_ts")
        end
        i.components.locomotor:Stop()
        i:ClearBufferedAction()
        i.Physics:Stop()
        i:ForceFacePoint(tx, 0, tz)
        self.rotation = i.Transform:GetRotation()
        self.phase = "M7-seed-pre"
        self.phase_at = G.GetTime()
        i.sg:GoToState("asc_ts_cast")
        if self:Profile().counter then
            self:Trace("counter-reservations-cleared", {
                ordinary_cast = self.cast - 1,
                contexts_clear = self.c3 == nil and self.c3_redirect == nil,
                normal_cursor = self.normal_cursor,
            })
        end
        self:Trace("begin", {
            target = target.GUID,
            initial_distance = distance,
            rotation = self.rotation,
            natural = "native-doattack",
            mode = "NORMAL",
            native_level = i.level,
            native_links = i._numlinks,
            native_absorb = i.components.health.absorb,
        })
        storm.start(self)
        return true
    end
    if not i.components.combat:CanTarget(target) then
        return false
    end
    local selection = self:SelectNormal(target, x, z, tx, tz)
    if not selection then
        return false
    end
    if selection.chain == "C3" then
        self.cast = self.cast + 1
        self.chain = "C3"
        self.active = true
        self.target = target
        self.origin = { x = x, z = z }
        self.lock = { x = tx, z = tz }
        self.hits = {}
        self.resources = {}
        self.motion = nil
        self:AcceptNormal(selection)
        self.brain_owned = i.brain ~= nil and not i.brain.stopped
        if self.brain_owned then
            i.brain:Stop("asc_ts")
        end
        i.components.locomotor:Stop()
        i:ClearBufferedAction()
        i.Physics:Stop()
        i:ForceFacePoint(tx, 0, tz)
        self.rotation = i.Transform:GetRotation()
        self.phase = "M6-pre"
        self.phase_at = G.GetTime()
        i.sg:GoToState("asc_ts_cast")
        self:Trace("begin", {
            target = target.GUID,
            initial_distance = distance,
            rotation = self.rotation,
            natural = "native-doattack",
            mode = "NORMAL",
            normal_turn = self.normal_turns,
            native_level = i.level,
            native_links = i._numlinks,
            native_absorb = i.components.health.absorb,
        })
        walls.start(self)
        return true
    end
    local chain = selection.chain
    local sources = selection.sources
    if chain == "C2" and (#sources == 0 or not self.native_trees_grown_at) then
        return false
    end
    if chain == "C1" and not self:Path(x + (tx - x) * 0.6, z + (tz - z) * 0.6, tx, tz) then
        return false
    end
    self.cast = self.cast + 1
    self.chain = chain
    self.active = true
    self.target = target
    self.origin = { x = x, z = z }
    self.lock = { x = tx, z = tz }
    self.hits = {}
    self.resources = {}
    self.motion = nil
    self:AcceptNormal(selection)
    self.brain_owned = i.brain ~= nil and not i.brain.stopped
    if self.brain_owned then
        i.brain:Stop("asc_ts")
    end
    i.components.locomotor:Stop()
    i:ClearBufferedAction()
    i.Physics:Stop()
    i:ForceFacePoint(tx, 0, tz)
    self.rotation = i.Transform:GetRotation()
    if chain == "C2" then
        self.phase = "M2-pre"
        self.phase_at = G.GetTime()
        i.sg:GoToState("asc_ts_cast")
        self:Trace("begin", {
            target = target.GUID,
            initial_distance = distance,
            rotation = self.rotation,
            natural = "native-doattack",
            mode = "NORMAL",
            normal_turn = self.normal_turns,
            native_level = i.level,
            native_links = i._numlinks,
            native_absorb = i.components.health.absorb,
            available_sources = #sources,
        })
        roots.start(self, sources)
        return true
    end
    self.phase = "M1-pre"
    self.phase_at = G.GetTime()
    i.sg:GoToState("asc_ts_cast")
    self:Body("asc_ts_m1_pre")
    i.SoundEmitter:PlaySound("dontstarve/creatures/together/toad_stool/infection_attack_pre")
    self:Trace("begin", {
        target = target.GUID,
        initial_distance = distance,
        rotation = self.rotation,
        lock_x = tx,
        lock_z = tz,
        natural = "native-doattack",
        mode = "NORMAL",
        normal_turn = self.normal_turns,
        native_level = i.level,
        native_links = i._numlinks,
        native_absorb = i.components.health.absorb,
    })
    self:Trace("M1-pre", { lock_x = tx, lock_z = tz })
    return true
end
function C:SpawnSac()
    local v = G.SpawnPrefab("asc_ts_sac")
    if not v then
        return self:Recover("M1-resource-generation-failed", 3.5)
    end
    local x, z = geometry.ray(self.origin.x, self.origin.z, self.rotation, 2.8)
    v.Transform:SetPosition(x, 0.45, z)
    v._asc_ts_owner = self.inst
    v._asc_ts_cast = self.cast
    v._asc_ts_controller = self
    local r = {
        entity = v,
        owner = self.inst,
        cast = self.cast,
        state = "flight",
        x = x,
        z = z,
        destination = { x = self.lock.x, z = self.lock.z },
        expires = G.GetTime() + 16,
        danger_at = 0,
        next_fx = 0,
        travelled = 0,
    }
    self.resources[1] = r
    self.sac = r
    self:Phase("M1-release", "asc_ts_m1_launch")
    self.inst.SoundEmitter:PlaySound("dontstarve/creatures/together/toad_stool/infection_attack")
    self:Trace("resource-created", {
        resource = v.GUID,
        x = x,
        z = z,
        state = "flight",
        destination_x = self.lock.x,
        destination_z = self.lock.z,
        health = 34,
    })
end
function C:ResourceBroken(entity, attacker)
    if self.chain == "M7" then
        return storm.broken(self, entity, attacker, false)
    end
    local r = self.sac
    if not self.active or not r or r.entity ~= entity or r.cast ~= self.cast or r.broken then
        return
    end
    r.broken = true
    r.state = "broken"
    local x, z = point(entity)
    self:Trace("resource-broken", {
        resource = entity.GUID,
        x = x,
        z = z,
        actual_health = entity.components.health.currenthealth,
        source = "actual-resource-health-death",
        attacker = valid(attacker) and attacker.GUID or false,
        attacker_prefab = valid(attacker) and attacker.prefab or false,
        ordinary_player_attack = valid(attacker) and attacker:HasTag("player") or false,
    })
    self:FX("puff", x, z, 0.45)
    self:Recover("source-destroyed", 4.5)
end
function C:MoveSac(dt)
    local r = self.sac
    if not r or not living(r.entity) or r.cast ~= self.cast then
        return false, "resource-invalid"
    end
    local ax, az = point(r.entity)
    local dest = r.destination
    local remaining = geometry.distance(ax, az, dest.x, dest.z)
    if remaining < 0.075 then
        return true
    end
    local speed = 9
    local distance = math.min(remaining, speed * math.min(dt, 0.1))
    local bx, bz = ax + (dest.x - ax) * distance / remaining, az + (dest.z - az) * distance / remaining
    if not self:Path(ax, az, bx, bz) then
        return false, "path-blocked"
    end
    r.entity.Transform:SetPosition(bx, r.state == "flight" and 0.45 or 0, bz)
    local actual_x, actual_z = point(r.entity)
    local moved = geometry.distance(ax, az, actual_x, actual_z)
    if moved > distance + 0.01 or moved < distance * 0.5 then
        return false, "unconfirmed-motion"
    end
    r.travelled = r.travelled + moved
    -- Flight confirms the actual body-to-ground resource motion. It has no
    -- damage; M4 separately confirms each actual circular segment.
    r.x, r.z = actual_x, actual_z
    return geometry.distance(actual_x, actual_z, dest.x, dest.z) < 0.075
end
function C:StartMotionRead(reason, first_damage)
    if not living(self.target) then
        return
    end
    local cx, cz = point(self.inst)
    local x, z = point(self.target)
    local direction = self.cast % 2 == 1 and 1 or -1
    self.motion = {
        center_x = cx,
        center_z = cz,
        last = math.atan2(z - cz, x - cx),
        sum = 0,
        direction = direction,
        stance = direction,
        first_damage = first_damage or false,
        released = false,
        followed = false,
        reverse = 0,
        started = G.GetTime(),
    }
    self:Trace("motion-read", {
        reason = reason,
        target = self.target.GUID,
        x = x,
        z = z,
        center_x = cx,
        center_z = cz,
        first_damage = first_damage or false,
        no_motion_stance = direction,
        threshold_degrees = 6,
        follow_limit = 1,
    })
end
function C:ObserveMotion()
    local m = self.motion
    if not m or not living(self.target) then
        return
    end
    local x, z = point(self.target)
    local cx, cz = m.center_x, m.center_z
    if geometry.distance(x, z, cx, cz) < 1 then
        return
    end
    local angle = math.atan2(z - cz, x - cx)
    local delta = geometry.angle_delta(angle, m.last)
    m.last = angle
    -- A teleport/large discontinuity never buys a new direction or turn.
    if math.abs(delta) > math.pi / 6 then
        m.reverse = 0
        m.reverse_at = nil
        return
    end
    if not m.released then
        m.sum = m.sum + delta
        if math.abs(m.sum) >= math.pi / 30 then
            local direction = m.sum > 0 and 1 or -1
            if direction ~= m.direction or not m.observed then
                m.direction = direction
                m.observed = true
                self:Trace("direction-preview", {
                    direction = direction,
                    actual_degrees = m.sum * 180 / math.pi,
                    reference = m.first_damage and "after-first-M1-damage" or "after-M1-landed",
                    target = self.target.GUID,
                })
                self:WindWisps(direction)
            end
        end
    elseif not m.followed then
        if delta * m.direction < -0.0001 then
            m.reverse_at = m.reverse_at or G.GetTime()
            m.reverse = m.reverse + math.abs(delta)
            if m.reverse >= math.pi / 30 and G.GetTime() - m.reverse_at >= 0.12 then
                m.followed = true
                self:RedirectWind(-m.direction)
            end
        elseif delta * m.direction > 0.0001 then
            m.reverse = 0
            m.reverse_at = nil
        end
    end
end
function C:WindWisps(direction)
    local r = self.sac
    if not r or not r.arc then
        return
    end
    local a = r.arc
    local start = a.start + a.signed_progress
    for _, fraction in ipairs({ 0.08, 0.16 }) do
        local x, z = geometry.arc_point(a.x, a.z, a.radius, start, direction * math.pi * fraction)
        self:FX("puff", x, z, 0.28)
    end
end
function C:ArcPath(arc, direction, remaining)
    local start = arc.start + arc.signed_progress
    local px, pz = geometry.arc_point(arc.x, arc.z, arc.radius, start, 0)
    local steps = math.max(1, math.ceil(remaining * arc.radius / 0.4))
    for k = 1, steps do
        local x, z = geometry.arc_point(arc.x, arc.z, arc.radius, start, direction * remaining * k / steps)
        if not self:Path(px, pz, x, z) then
            return false
        end
        px, pz = x, z
    end
    return true, px, pz
end
function C:CommitWind()
    local r = self.sac
    local a = r and r.arc
    local m = self.motion
    if not a or not living(r.entity) or not m then
        return false, "no-live-source-or-read"
    end
    local direction = m.direction
    local ok, x, z = self:ArcPath(a, direction, math.pi)
    if not ok then
        return false, "no-committed-arc"
    end
    a.direction = direction
    r.destination = { x = x, z = z }
    m.released = true
    m.reverse = 0
    m.reverse_at = nil
    if living(self.target) then
        local tx, tz = point(self.target)
        m.last = math.atan2(tz - a.z, tx - a.x)
    end
    self:Trace("direction-lock", {
        direction = direction,
        actual_degrees = m.sum * 180 / math.pi,
        reference = m.first_damage and "after-first-M1-damage" or "after-M1-landed",
        observed = m.observed or false,
        stance = m.stance,
        follow_limit = 1,
        target = valid(self.target) and self.target.GUID or false,
        center_x = a.x,
        center_z = a.z,
        destination_x = x,
        destination_z = z,
    })
    return true
end
function C:RedirectWind(direction)
    local r = self.sac
    local a = r and r.arc
    local m = self.motion
    if self.phase ~= "M4-release" or not a or not m or a.redirected or a.progress >= math.pi - 0.0001 then
        return
    end
    local remaining = math.pi - a.progress
    local ok, x, z = self:ArcPath(a, direction, remaining)
    if not ok then
        return self:Recover("M4-follow-path-blocked", 3.5)
    end
    a.redirected = true
    a.pending_direction = direction
    a.turn_at = G.GetTime() + 0.3
    r.destination = { x = x, z = z }
    r.body_loop = true
    self:Body("asc_ts_wind_turn")
    self:WindWisps(direction)
    self:Trace("direction-follow-once", {
        direction = direction,
        previous_direction = a.direction,
        actual_degrees = a.progress * 180 / math.pi,
        remaining_degrees = remaining * 180 / math.pi,
        signed_degrees = a.signed_progress * 180 / math.pi,
        turn_at = a.turn_at,
        reverse_degrees = m.reverse * 180 / math.pi,
        hold_seconds = 0.3,
        x = r.x,
        z = r.z,
        destination_x = x,
        destination_z = z,
        followed = 1,
        remaining_follows = 0,
    })
end
function C:BeginWind()
    local r = self.sac
    if not geometry.edge(self.chain, "M1", "M4", r, self.inst, self.cast) then
        return self:Recover("E01-no-live-landed-source", 3.5)
    end
    local x, z = point(r.entity)
    local cx, cz = point(self.inst)
    local arc = geometry.arc(cx, cz, x, z)
    if not arc then
        return self:Recover("E01-invalid-radial-source", 3.5)
    end
    if not self.motion then
        self:StartMotionRead("M1-landed", false)
    end
    -- A committed flight can outlive its player. No movement reference is
    -- created for a dead/removed target; do not consume E01 or dereference nil.
    if not self.motion then
        return self:Recover("E01-no-live-source-or-read", 3.5)
    end
    r.source = { x = x, z = z }
    r.edge_used = true
    r.arc = arc
    self:Trace("E01", {
        resource = r.entity.GUID,
        source_x = x,
        source_z = z,
        center_x = cx,
        center_z = cz,
        arc_radius = arc.radius,
        committed_degrees = 180,
        direction = "read-post-hit-or-landed-player-motion",
        follow_limit = 1,
        path = "boss-centered-180-total-degrees-one-reversal",
        effect_radius = SOURCE_RADIUS,
    })
    self:Phase("M4-pre", "asc_ts_wind_pre")
    self.inst.SoundEmitter:PlaySound("dontstarve/creatures/together/toad_stool/infection_attack_pre")
    self:WindWisps(self.motion.direction)
end
function C:MoveArc(dt)
    local r = self.sac
    if not r or not living(r.entity) or r.cast ~= self.cast or not r.arc then
        return false, "resource-invalid"
    end
    local arc = r.arc
    local ax, az = point(r.entity)
    local expected_x, expected_z = geometry.arc_point(arc.x, arc.z, arc.radius, arc.start, arc.signed_progress)
    if geometry.distance(ax, az, expected_x, expected_z) > 0.075 then
        return false, "unconfirmed-arc-position"
    end
    if arc.pending_direction then
        if G.GetTime() < arc.turn_at then
            self:SacDanger(r, ax, az, ax, az, "M4-moving")
            return false
        end
        arc.direction = arc.pending_direction
        arc.pending_direction = nil
        self.motion.direction = arc.direction
        self:Body("asc_ts_wind_loop", true)
        self:Trace("direction-changed", {
            direction = arc.direction,
            followed = 1,
            actual_degrees = arc.progress * 180 / math.pi,
            remaining_degrees = (math.pi - arc.progress) * 180 / math.pi,
            x = ax,
            z = az,
            remaining_follows = 0,
        })
    end
    local delta = math.min(math.pi - arc.progress, arc.angular_speed * math.min(dt, 0.1))
    local bx, bz = geometry.arc_point(arc.x, arc.z, arc.radius, arc.start, arc.signed_progress + arc.direction * delta)
    if not self:Path(ax, az, bx, bz) then
        return false, "path-blocked"
    end
    r.entity.Transform:SetPosition(bx, 0, bz)
    local actual_x, actual_z = point(r.entity)
    local moved = geometry.distance(ax, az, actual_x, actual_z)
    local planned = geometry.distance(ax, az, bx, bz)
    local angle = math.atan2(actual_z - arc.z, actual_x - arc.x)
    local actual_delta = geometry.angle_delta(angle, arc.start + arc.signed_progress)
    local actual_step = actual_delta * arc.direction
    if
        moved > planned + 0.01
        or moved < planned * 0.5
        or actual_step < delta * 0.5
        or actual_step > delta + 0.001
        or math.abs(geometry.distance(actual_x, actual_z, arc.x, arc.z) - arc.radius) > 0.075
    then
        return false, "unconfirmed-arc-motion"
    end
    arc.progress = math.min(math.pi, arc.progress + actual_step)
    arc.signed_progress = arc.signed_progress + actual_delta
    arc.actual_length = arc.actual_length + arc.radius * actual_step
    r.travelled = r.travelled + moved
    r.x, r.z = actual_x, actual_z
    self:SacDanger(r, ax, az, actual_x, actual_z, "M4-moving")
    return arc.progress >= math.pi - 0.0001
        and geometry.distance(actual_x, actual_z, r.destination.x, r.destination.z) < 0.075
end
function C:FaceMovingSac(dt)
    local r = self.sac
    if not r or not valid(r.entity) then
        return
    end
    local x, z = point(r.entity)
    local rotation = self.inst.Transform:GetRotation()
    self.inst:ForceFacePoint(x, 0, z)
    local wanted = self.inst.Transform:GetRotation()
    self.inst.Transform:SetRotation(geometry.turn(rotation, wanted, 90 * math.min(dt, 0.1)))
end
function C:ServiceSac(now)
    local r = self.sac
    if not r or not living(r.entity) then
        return
    end
    if now >= r.expires then
        r.state = "expired"
        r.entity:Remove()
        self:Trace("resource-expired", { resource = r.entity.GUID })
        return
    end
    if (r.state == "ground" or r.state == "destination") and now >= r.danger_at then
        local x, z = point(r.entity)
        r.pulse = (r.pulse or 0) + 1
        r.danger_at = now + 0.8
        self:SacDanger(r, x, z, x, z, "M1-source-" .. r.pulse)
    end
    if now >= r.next_fx then
        local x, z = point(r.entity)
        r.next_fx = now + 0.4
        if r.state ~= "flight" then
            self:FX("base", x, z)
        end
        self:FX("puff", x, z)
    end
end
function C:WallBroken(entity, attacker)
    walls.resource_broken(self, entity, attacker)
end
function C:WallRemoved(entity)
    walls.resource_removed(self, entity)
end
function C:Recover(reason, seconds)
    if not self.active then
        return
    end
    if self.phase == "recover" then
        -- A late real break earns the same total4.5s from the original
        -- recovery start. It never resets another full window on top.
        local untiltime = self.phase_at + seconds
        if reason == "source-destroyed" and untiltime > self.recover_until then
            local previous = self.recover_until
            self.recover_until = untiltime
            self.quiet_until = untiltime + 0.7
            self.reason = reason
            self:Trace("recovery-extended", {
                reason = reason,
                original_at = self.phase_at,
                previous_untiltime = previous,
                untiltime = untiltime,
                quiet_until = self.quiet_until,
                total_seconds = seconds,
                resources = self:ResourceCount(),
            })
        end
        return
    end
    if self.chain == "C3" then
        walls.revoke(self)
    end
    self.inst.Physics:Stop()
    self.inst.SoundEmitter:KillSound("asc_ts_wind")
    self.reason = reason
    self.phase = "recover"
    self.phase_at = G.GetTime()
    self.recover_until = self.phase_at + seconds
    self.quiet_until = self.recover_until + 0.7
    self.inst.sg:GoToState("asc_ts_recover")
    if self.chain == "M7" then
        storm.recover(self)
    elseif self.chain == "C3" then
        walls.recover(self)
    elseif self.chain == "C2" then
        roots.recover(self)
    else
        self:Body("asc_ts_recover", true)
    end
    self:Trace("recovery", {
        reason = reason,
        seconds = seconds,
        untiltime = self.recover_until,
        quiet_until = self.quiet_until,
        resources = self:ResourceCount(),
    })
end
function C:Release(reason, complete)
    if not self.active then
        return
    end
    self.active = false
    self.phase = nil
    self.ready = G.GetTime() + self:Profile().recast
    self.inst.Physics:Stop()
    self.inst.SoundEmitter:KillSound("asc_ts_wind")
    walls.cleanup(self)
    storm.cleanup(self)
    for _, r in ipairs(self.resources) do
        if valid(r.entity) and r.entity._asc_ts_owner == self.inst and r.entity._asc_ts_cast == self.cast then
            r.entity:Remove()
        end
    end
    self.resources = {}
    self.sac = nil
    roots.cleanup(self)
    if complete then
        self.last_chain = self.chain
        if self.chain ~= "M7" then
            self.ordinary_finishes = (self.ordinary_finishes or 0) + 1
        end
    end
    if not complete then
        for _, v in ipairs(self.fx) do
            if valid(v) then
                v:Remove()
            end
        end
        self.fx = {}
    end
    if self.brain_owned and living(self.inst) and self.inst.brain then
        self.inst.brain:Start("asc_ts")
    end
    self.brain_owned = false
    self:Trace(complete and "finish" or "abort", {
        reason = reason,
        ready = self.ready,
        remaining_fx = self:FXCount(),
        remaining_resources = self:ResourceCount(),
    })
end
function C:Abort(reason)
    self:Release(reason, false)
end
function C:Update(dt)
    if not self.active then
        return
    end
    if not living(self.inst) then
        return self:Abort("owner-death")
    end
    local now = G.GetTime()
    local elapsed = now - self.phase_at
    if self.phase == "recover" then
        roots.recovery_update(self, now)
        if self.chain == "C3" then
            walls.recovery_update(self, now)
        end
        self:ServiceSac(now)
        if now >= self.quiet_until then
            self:Release(self.reason, true)
            if living(self.inst) then
                self.inst.sg:GoToState("idle")
            end
        end
        return
    end
    if self.chain == "M7" then
        return storm.update(self, dt, now, elapsed)
    end
    if self.chain == "C3" then
        return walls.update(self, dt, now, elapsed)
    end
    if self.chain == "C2" then
        self.inst.Transform:SetRotation(self.rotation)
        if (self.phase == "M2-tree-wait" or self.phase == "M2-pre") and #self.c2.waves == 0 then
            local combat = self.inst.components.combat
            local target_ok = living(self.target)
                and not self.target:HasTag("notarget")
                and combat:CanTarget(self.target)
            if not target_ok then
                self:Trace(
                    "M2-original-target-unavailable",
                    { target = valid(self.target) and self.target.GUID or false }
                )
                return self:Recover("original-target-invalid-before-release", 3.5)
            end
            -- The announced sources belong to this cast's original player.
            -- Native aggro selection continues independently; it cannot erase
            -- an untouched source or replace the already committed player.
            if combat.target ~= self.target and not self.c2.native_target_change_reported then
                self.c2.native_target_change_reported = true
                self:Trace("M2-native-target-change-retained", {
                    target = self.target.GUID,
                    native_target = valid(combat.target) and combat.target.GUID or false,
                    native_target_prefab = valid(combat.target) and combat.target.prefab or false,
                })
            end
        end
        return roots.update(self, dt, now, elapsed)
    end
    local r = self.sac
    if r and now >= r.expires then
        return self:Recover("source-expired", 3.5)
    end
    -- Before the shot is committed, target loss cancels it. Once fired the
    -- same source finishes its committed corridor without reacquiring.
    if
        self.phase == "M1-pre"
        and (
            not living(self.target)
            or self.target:HasTag("notarget")
            or self.inst.components.combat.target ~= self.target
        )
    then
        return self:Recover("original-target-invalid-before-release", 3.5)
    end
    if self.phase ~= "M4-release" then
        self.inst.Transform:SetRotation(self.rotation)
    end
    local prior = self.phase
    if self.phase == "M1-ground" or self.phase == "M4-pre" or self.phase == "M4-release" then
        self:ObserveMotion()
    end
    if self.phase ~= prior then
        return
    end
    if self.phase == "M1-pre" then
        if elapsed >= 1.2 then
            self:SpawnSac()
        end
    elseif self.phase == "M1-release" then
        local arrived, reason = self:MoveSac(dt)
        if reason then
            return self:Recover("M1-" .. reason, 3.5)
        end
        if arrived then
            r.state = "ground"
            r.danger_at = now + 0.6
            r.landed_at = now
            r.entity.Transform:SetPosition(r.x, 0, r.z)
            self:Trace("M1-arrive", {
                resource = r.entity.GUID,
                x = r.x,
                z = r.z,
                actual_travel = r.travelled,
                source_danger = "CURRENT_ENTITY_ONLY",
            })
            self:Phase("M1-ground", "asc_ts_m1_settle")
            self:StartMotionRead("M1-landed", false)
        end
    elseif self.phase == "M1-ground" then
        if elapsed >= 0.65 then
            self:BeginWind()
        end
    elseif self.phase == "M4-pre" then
        if not living(r and r.entity) then
            return self:Recover("M4-source-invalid", 3.5)
        end
        if elapsed >= 1.1 then
            local committed, reason = self:CommitWind()
            if not committed then
                return self:Recover("E01-" .. reason, 3.5)
            end
            local x, z = point(r.entity)
            r.state = "moving"
            r.travelled = 0
            r.danger_at = math.huge
            self:Phase("M4-release", "asc_ts_wind_fire")
            self.inst.SoundEmitter:PlaySound("dontstarve/creatures/together/toad_stool/spore_shoot")
            self:Trace(
                "source-disabled",
                { resource = r.entity.GUID, x = x, z = z, fixed_source_active = false, moving_source_active = true }
            )
        end
    elseif self.phase == "M4-release" then
        if elapsed >= 0.6 and not r.body_loop and not r.arc.pending_direction then
            r.body_loop = true
            self:Body("asc_ts_wind_loop", true)
        end
        local arrived, reason = self:MoveArc(dt)
        if reason then
            return self:Recover("M4-" .. reason, 3.5)
        end
        self:FaceMovingSac(dt)
        if arrived then
            r.state = "destination"
            r.danger_at = now + 0.12
            self:Trace("M4-arrive", {
                resource = r.entity.GUID,
                x = r.x,
                z = r.z,
                actual_travel = r.travelled,
                source_x = r.source.x,
                source_z = r.source.z,
                actual_arc_length = r.arc.actual_length,
                actual_degrees = r.arc.progress * 180 / math.pi,
                signed_degrees = r.arc.signed_progress * 180 / math.pi,
                direction = r.arc.direction,
                followed = r.arc.redirected and 1 or 0,
                center_x = r.arc.x,
                center_z = r.arc.z,
                arc_radius = r.arc.radius,
                source_active = false,
                destination_active = true,
            })
            self:Recover("C1-complete", 3.5)
        end
    end
    if self.active then
        self:ServiceSac(now)
    end
end
function M.attach(inst)
    if inst._asc_ts then
        return inst._asc_ts
    end
    local c = setmetatable({
        inst = inst,
        active = false,
        cast = 0,
        chain = "C1",
        ready = 0,
        normal_cursor = 1,
        normal_turns = 0,
        resources = {},
        fx = {},
        hits = {},
        history = {},
    }, C)
    inst._asc_ts = c
    local profile = c:Profile()
    if profile.counter then
        local function set_attack_period(owner)
            owner.components.combat:SetAttackPeriod(
                G.TUNING.TOADSTOOL_ATTACK_PERIOD_LVL[owner.level or 0] * profile.speed
            )
        end
        set_attack_period(inst)
        -- Native tree level updates restore the unscaled period before this event.
        inst:ListenForEvent("toadstoollevel", set_attack_period)
    end
    inst:ListenForEvent("newstate", function(_, data)
        if data and data.statename == "channel_pst" then
            c.native_growth_pending = true
            c.native_trees_grown_at = nil
        end
    end)
    inst:DoPeriodicTask(0.1, function()
        if not living(inst) then
            return
        end
        local existing = not c.native_trees_grown_at
        if not c.native_growth_pending and not existing then
            return
        end
        if inst.components.timer:TimerExists("channel") then
            return
        end
        if inst.sg:HasStateTag("channeling") then
            return
        end
        local count = 0
        for v in pairs(inst._links or {}) do
            if valid(v) and roots.eligible(c, v) then
                if v.AnimState:IsCurrentAnimation("shroom_pre") then
                    return
                end
                count = count + 1
            end
        end
        if count > 0 then
            c.native_growth_pending = false
            c.native_trees_grown_at = G.GetTime()
            c:Trace("native-trees-grown", {
                links = count,
                all_growth_animations_finished = true,
                mark_delay = 5,
                observed_existing = existing or false,
            })
        end
    end)
    inst:ListenForEvent("death", function()
        c:Abort("owner-death")
    end)
    inst:ListenForEvent("onremove", function()
        c:Abort("owner-remove")
        for _, v in ipairs(c.fx) do
            if valid(v) then
                v:Remove()
            end
        end
        c.fx = {}
    end)
    return c
end
function M.install(api)
    api.AddStategraphPostInit("toadstool", function(sg)
        local handler = assert(sg.events.doattack)
        local original = handler.fn
        handler.fn = function(inst, data, ...)
            local c = inst._asc_ts
            if c and (c.active or c:Try(data and data.target)) then
                return true
            end
            return original(inst, data, ...)
        end
        -- The native hit handler owns its queued ChooseAttack outside our casts.
        local hit = sg.states.hit
        if hit and hit.events and hit.events.doattack then
            local prior = hit.events.doattack.fn
            hit.events.doattack.fn = function(inst, data, ...)
                local c = inst._asc_ts
                if c and c.active then
                    return true
                end
                return prior(inst, data, ...)
            end
        end
    end)
    for _, state in ipairs({ "asc_ts_cast", "asc_ts_recover" }) do
        local events = {}
        for _, event in ipairs({ "doattack", "locomote", "animover" }) do
            events[#events + 1] = api.EventHandler(event, function()
                return true
            end)
        end
        events[#events + 1] = api.EventHandler("attacked", function(inst, data)
            if G.CommonHandlers then
                G.CommonHandlers.TryElectrocuteOnAttacked(inst, data)
            end
            return true
        end)
        api.AddStategraphState(
            "toadstool",
            api.State({
                name = state,
                tags = { "busy", "attack", "asc_ts_owned" },
                events = events,
                onenter = function(inst)
                    inst.components.locomotor:Stop()
                    inst.Physics:Stop()
                end,
                onupdate = function(inst, dt)
                    if inst._asc_ts then
                        inst._asc_ts:Update(dt)
                    end
                end,
                onexit = function(inst, nextstate)
                    if
                        nextstate ~= "asc_ts_cast"
                        and nextstate ~= "asc_ts_recover"
                        and inst._asc_ts
                        and inst._asc_ts.active
                    then
                        inst._asc_ts:Abort("native-state-" .. tostring(nextstate))
                    end
                end,
            })
        )
    end
end
M.Controller = C
return M
