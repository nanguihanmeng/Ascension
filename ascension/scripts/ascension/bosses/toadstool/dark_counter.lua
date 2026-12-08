local G = rawget(_G, "GLOBAL") or _G
local redirect = require("ascension.bosses.toadstool.c3_redirect")
local M = {}
local SOUND = "dontstarve/wilson/hit_metal"
local SHOCK_SOUND = "dontstarve_DLC001/creatures/bearger/groundpound"
local REACH, HALF_ANGLE = 7, math.cos(math.pi / 8)
local CUT_RANGE, CUT_HALF = 6.6, 15 * math.pi / 180
local TURN_SOUND = "dontstarve_DLC001/creatures/bearger/step_soft"
local CUT_SOUND = "dontstarve/wilson/attack_whoosh"
local LAND_SOUND = "dontstarve_DLC001/creatures/bearger/step_stomp"
local function point(v)
    local x, _, z = v.Transform:GetWorldPosition()
    return x, z
end
local function live(v)
    return v and v:IsValid() and v.components.health and not v.components.health:IsDead()
end
local function fresh(c, d)
    return c.active
        and c.chain == "C3"
        and c.cast == d.cast
        and c.c3.dark_counter == d
        and c.c3.wall == d.resource
        and d.resource.owner == c.inst
        and d.resource.cast == c.cast
        and live(c.inst)
        and live(d.wall)
        and d.wall._asc_ts_owner == c.inst
        and d.wall._asc_ts_cast == c.cast
        and d.wall._asc_ts_controller == c
end
function M.clip(c, name)
    return "asc_ts_dark_" .. name .. (c.c3.side == 1 and "_l" or "_r")
end
function M.eligible(c)
    if not c:Profile().counter or not live(c.target) then
        return false
    end
    local x, z = point(c.inst)
    local ax, az = point(c.target)
    local dx, dz = ax - x, az - z
    local distance = math.sqrt(dx * dx + dz * dz)
    return distance > 0.01 and distance <= 6.5 and (dx * c.c3.nx + dz * c.c3.nz) / distance >= 0.5
end
function M.clear(c)
    local d = c.c3 and c.c3.dark_counter
    if not d then
        return
    end
    redirect.clear(c)
    if d.listener then
        c.inst:RemoveEventCallback("attacked", d.listener)
        d.listener = nil
    end
    if d.read_start then
        d.reader:RemoveEventCallback("performaction", d.read_start)
        d.reader:RemoveEventCallback("onmissother", d.read_miss)
        d.read_start, d.read_miss, d.read_action = nil, nil, nil
    end
    if d.retreat then
        c.inst.Physics:Stop()
        d.retreat = nil
    end
    d.pending = nil
end
local function commit(c, d, attacker, kind)
    local x, z = point(c.inst)
    local ax, az = point(attacker)
    local dx, dz = ax - x, az - z
    local length = math.sqrt(dx * dx + dz * dz)
    if length <= 0.01 then
        return false
    end
    d.used, d.kind = true, kind
    d.x, d.z, d.nx, d.nz = x, z, dx / length, dz / length
    local angle = math.atan2(-d.nz, d.nx)
    d.lock_angle = angle
    d.start_angle = c.inst.Transform:GetRotation() * G.DEGREES
    M.clear(c)
    return true
end
local function arm_read(c, d, in_window, path)
    local p, boss = c.target, c.inst
    d.reader, d.path = p, path
    local x, z = point(boss)
    local px, pz = point(p)
    local dx, dz = x - px, z - pz
    local distance = math.sqrt(dx * dx + dz * dz)
    -- A short retreat can make a real committed swing miss at spear reach.
    if distance >= 3.7 and distance <= 4.55 then
        d.read_pose = true
        d.retreat = { x = x, z = z, nx = dx / distance, nz = dz / distance }
    end
    if not d.read_pose or p.prefab ~= "wilson" then
        return
    end
    d.read_start = function(_, data)
        local action = data and data.action
        local sg = p.sg
        local hand = p.components.combat:GetWeapon()
        if
            not in_window()
            or not action
            or action ~= p.bufferedaction
            or action.action ~= G.ACTIONS.ATTACK
            or action.target ~= boss
            or action.doer ~= p
            or not hand
            or hand.prefab ~= "spear"
            or not sg
            or sg.currentstate.name ~= "attack"
            or not sg:HasStateTag("abouttoattack")
            or sg.statemem.attacktarget ~= boss
            or sg.statemem.recoilstate ~= "attack_recoil"
            or p.components.rider:IsRiding()
        then
            return
        end
        d.read_action, d.read_weapon, d.read_at = action, hand, G.GetTime()
    end
    d.read_miss = function(_, data)
        local action, weapon, at = d.read_action, d.read_weapon, d.read_at
        d.read_action = nil
        if
            not in_window()
            or not action
            or action ~= p.bufferedaction
            or at ~= G.GetTime()
            or not data
            or data.target ~= boss
            or data.weapon ~= weapon
            or not live(p)
        then
            return
        end
        local pc, bc = p.components.combat, boss.components.combat
        if
            pc:GetWeapon() ~= weapon
            or pc.AOEarc
            or pc.temprange
            or pc.temppos
            or pc.ignorehitrange
            or boss:IsInLimbo()
            or not bc:CanBeAttacked(p)
        then
            return
        end
        local px, py, pz = p.Transform:GetWorldPosition()
        local bx, by, bz = boss.Transform:GetWorldPosition()
        local distance_sq = (px - bx) ^ 2 + (py - by) ^ 2 + (pz - bz) ^ 2
        local hit_range_sq = pc:CalcHitRangeSq(boss)
        if distance_sq <= hit_range_sq or distance_sq > CUT_RANGE * CUT_RANGE or not commit(c, d, p, "miss") then
            return
        end
        c:Phase("M5-dark-read-turn", M.clip(c, "read_turn"))
        boss.SoundEmitter:PlaySound(TURN_SOUND)
        c:Trace("M5-dark-miss-confirm", {
            attacker = p.GUID,
            weapon = weapon.GUID,
            wall = d.wall.GUID,
            direction_x = d.nx,
            direction_z = d.nz,
            distance_sq = distance_sq,
            hit_range_sq = hit_range_sq,
            warning = 19 * G.FRAMES,
            sound = TURN_SOUND,
        })
    end
    p:ListenForEvent("performaction", d.read_start)
    p:ListenForEvent("onmissother", d.read_miss)
end
function M.arm(c, qualifies, path)
    local r = c.c3.wall
    local now = G.GetTime()
    local d = {
        cast = c.cast,
        resource = r,
        wall = r.entity,
        open = now + 6 * G.FRAMES,
        close = now + 40 * G.FRAMES,
        used = false,
        emitted = false,
    }
    c.c3.dark_counter = d
    local function in_window()
        local t = G.GetTime()
        return fresh(c, d) and c.phase == "M6-guard" and not d.used and t >= d.open - 1e-6 and t < d.close - 1e-6
    end
    local lease, reason = redirect.install(c, r, function(ctrl, res, attacker, damage, weapon, ...)
        local combat = live(attacker) and attacker.components.combat
        return in_window()
            and combat
            and attacker:HasTag("player")
            and combat:GetWeapon() == weapon
            and qualifies(ctrl, res, attacker, damage, weapon, ...)
    end, function(_, attacker, weapon)
        d.pending = {
            attacker = attacker,
            weapon = weapon,
            wall_hp = d.wall.components.health.currenthealth,
            boss_hp = c.inst.components.health.currenthealth,
        }
    end)
    if not lease then
        return false, reason
    end
    d.lease = lease
    d.listener = function(_, hit)
        local p = d.pending
        if
            not p
            or not in_window()
            or not hit
            or hit.redirected ~= d.wall
            or not hit.from_doattack
            or hit.attacker ~= p.attacker
            or hit.weapon ~= p.weapon
            or hit.damageresolved ~= 0
        then
            return
        end
        local wall_hp = d.wall.components.health.currenthealth
        local boss_hp = c.inst.components.health.currenthealth
        if wall_hp >= p.wall_hp or boss_hp ~= p.boss_hp or not live(hit.attacker) then
            return
        end
        if not commit(c, d, hit.attacker, "brace") then
            return
        end
        c.inst.Transform:SetRotation(math.atan2(-d.nz, d.nx) / G.DEGREES)
        c:Phase("M6-dark-load", M.clip(c, "load"))
        d.wall.AnimState:PlayAnimation("asc_ts_dark_wallkick")
        d.wall.AnimState:PushAnimation("sporebomb_loop", true)
        local wx, wz = point(d.wall)
        for _, side in ipairs({ -0.45, 0, 0.45 }) do
            c:FX("puff", wx + d.nx * 0.8 - d.nz * side, wz + d.nz * 0.8 + d.nx * side, 0.44, 0.22)
        end
        c.inst.SoundEmitter:PlaySound(SOUND)
        c:Trace("M6-dark-confirm", {
            attacker = hit.attacker.GUID,
            wall = d.wall.GUID,
            boss_before = p.boss_hp,
            boss_after = boss_hp,
            wall_before = p.wall_hp,
            wall_after = wall_hp,
            boss_resolved = hit.damageresolved,
            sound = SOUND,
            direction_x = d.nx,
            direction_z = d.nz,
            warning = 14 * G.FRAMES,
        })
    end
    c.inst:ListenForEvent("attacked", d.listener)
    arm_read(c, d, in_window, path)
    c:Body(M.clip(c, d.read_pose and "read_wait" or "plant"))
    c:Trace("M6-dark-armed", { wall = r.entity.GUID, opens = d.open, closes = d.close, side = c.c3.side })
    return true
end
local function retreat(c, d, elapsed, dt)
    local r = d.retreat
    if r == nil or elapsed < 8 * G.FRAMES then
        return
    end
    local x, z = point(c.inst)
    local progress = (x - r.x) * r.nx + (z - r.z) * r.nz
    local distance = math.max(0, math.min(0.89 - progress, 4.4 * dt))
    if
        elapsed >= 16 * G.FRAMES
        or distance < 0.015
        or not d.path(c, x, z, x + r.nx * distance, z + r.nz * distance)
    then
        c.inst.Physics:Stop()
        d.retreat = nil
        c:Trace("M5-dark-retreat-ended", { distance = progress })
        return
    end
    local angle = c.inst.Transform:GetRotation() * G.DEGREES
    local speed = distance / math.max(dt, 0.001)
    c.inst.Physics:SetMotorVel(
        (r.nx * math.cos(angle) - r.nz * math.sin(angle)) * speed,
        0,
        (r.nx * math.sin(angle) + r.nz * math.cos(angle)) * speed
    )
end
local function sweep(c, d, index)
    local angle = -d.lock_angle + (index - 2) * c.c3.side * 28 * G.DEGREES
    local nx, nz = math.cos(angle), math.sin(angle)
    if index == 1 then
        c.inst.SoundEmitter:PlaySound(CUT_SOUND)
    end
    c:Trace("M5-dark-sweep-contact", {
        sector = index,
        x = d.x,
        z = d.z,
        direction_x = nx,
        direction_z = nz,
        range = CUT_RANGE,
        half_angle = 15,
        raw_physical = c:ScaledDamage(120),
        sound = index == 1 and CUT_SOUND or false,
    })
    for _, v in ipairs(G.AllPlayers) do
        if live(v) and not v:HasTag("playerghost") then
            local x, z = point(v)
            local dx, dz = x - d.x, z - d.z
            local distance = math.sqrt(dx * dx + dz * dz)
            if distance > 0.01 and distance <= CUT_RANGE and (dx * nx + dz * nz) / distance >= math.cos(CUT_HALF) then
                local health = v.components.health.currenthealth
                c:Damage(v, 120, "M5-dark-read-cut", CUT_RANGE)
                if not c.active then
                    return
                end
                if v.components.health.currenthealth < health then
                    d.read_hit = true
                end
            end
        end
    end
    for _, dist in ipairs({ 3.1, 4.8, 6.3 }) do
        c:FX("puff", d.x + nx * dist, d.z + nz * dist, 0.54, 0.12)
    end
end
function M.update(c, now, elapsed, dt)
    local d = c.c3.dark_counter
    if not d then
        return false
    end
    if c.phase == "M6-guard" then
        if now >= d.close - 1e-6 then
            c:Trace("M6-dark-empty", { wall = d.wall.GUID, used = d.used })
            c:Recover("C3-dark-guard-empty", 4.5)
        elseif d.pending then
            d.pending = nil
            d.lease.used = false
        end
        if c.phase == "M6-guard" then
            retreat(c, d, elapsed, dt)
        end
    elseif c.phase == "M5-dark-read-turn" then
        local first = d.lock_angle + c.c3.side * 28 * G.DEGREES
        local delta = (first - d.start_angle + math.pi) % (2 * math.pi) - math.pi
        local t = math.min(elapsed / (12 * G.FRAMES), 1)
        t = t * t * (3 - 2 * t)
        c.inst.Transform:SetRotation((d.start_angle + delta * t) / G.DEGREES)
        if elapsed >= 19 * G.FRAMES - 1e-6 then
            c:Phase("M5-dark-read-sweep", M.clip(c, "read_cut"))
            d.sector = 1
            sweep(c, d, 1)
        end
    elseif c.phase == "M5-dark-read-sweep" then
        c.inst.Transform:SetRotation(
            d.lock_angle / G.DEGREES + c.c3.side * 28 * (1 - math.min(elapsed / (3 * G.FRAMES), 2))
        )
        if d.sector < 3 and elapsed >= d.sector * 3 * G.FRAMES - 1e-6 then
            d.sector = d.sector + 1
            sweep(c, d, d.sector)
        elseif d.sector == 3 and elapsed >= 11 * G.FRAMES - 1e-6 then
            d.read_landed = true
            c.inst.SoundEmitter:PlaySound(LAND_SOUND)
            c:Trace("M5-dark-read-land", { hit = d.read_hit == true, sound = LAND_SOUND })
            c:Recover(d.read_hit and "C3-dark-read-cut" or "C3-dark-read-baited", d.read_hit and 4 or 4.8)
        end
    elseif c.phase == "M6-dark-load" and elapsed >= 14 * G.FRAMES - 1e-6 then
        d.emitted = true
        c:Phase("M6-dark-strike", M.clip(c, "strike"))
        c.inst.SoundEmitter:PlaySound(SHOCK_SOUND)
        c:Trace("M6-dark-shock", {
            wall = d.wall.GUID,
            x = d.x,
            z = d.z,
            direction_x = d.nx,
            direction_z = d.nz,
            range = REACH,
            half_angle = 22.5,
            raw_physical = c:ScaledDamage(100),
            sound = SHOCK_SOUND,
        })
        for _, v in ipairs(G.AllPlayers) do
            if live(v) and not v:HasTag("playerghost") then
                local x, z = point(v)
                local dx, dz = x - d.x, z - d.z
                local distance = math.sqrt(dx * dx + dz * dz)
                if distance > 0.01 and distance <= REACH and (dx * d.nx + dz * d.nz) / distance >= HALF_ANGLE then
                    c:Damage(v, 100, "M6-dark-shock", REACH)
                    if not c.active then
                        return true
                    end
                end
            end
        end
        for _, dist in ipairs({ 2.6, 4.5, 6.5 }) do
            local spread = dist * 0.28
            for _, side in ipairs({ -spread, 0, spread }) do
                c:FX("puff", d.x + d.nx * dist - d.nz * side, d.z + d.nz * dist + d.nx * side, 0.72, 0.08)
            end
        end
    elseif c.phase == "M6-dark-strike" and elapsed >= 7 * G.FRAMES - 1e-6 then
        c:Recover("C3-dark-pull-free", 4)
    end
    return true
end
return M
