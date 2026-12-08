local ground = require("ascension.bosses.stalker_atrium.ground")
local motion = require("ascension.bosses.stalker_atrium.m7_contact")
local visual = require("ascension.bosses.stalker_atrium.m7_visual")
local peek = require("ascension.bosses.stalker_atrium.m7_peek")
local field = require("ascension.bosses.stalker_atrium.m7_field")
local score = require("ascension.bosses.stalker_atrium.m7_score")
local entry = require("ascension.bosses.stalker_atrium.m7_entry")
local M = {}
local NAME, REST = "asc_stalker_m7_slice", "asc_stalker_m7_recovery"
local PALM_DROP, PALM_TIMEOUT = 47, 56

local function trace(inst, state, event, data)
    if not M.trace then
        return
    end
    data = data or {}
    data.stage, data.round, data.at = event, state.id, GetTime()
    inst:PushEvent("asc_stalker_m7_slice_trace", data)
end

local function plant(inst, state)
    local route = state.route
    local bone = "obelisk"
    local near = visual.Spawn(state.register, bone, route.from)
    local far = visual.Spawn(state.register, bone, route.to)
    local ok, reason = motion.PalmContact(state.cast, state.hand, near, far)
    if not ok then
        motion.Cancel(state.cast, reason)
        return
    end
    state.rows = visual.StandWarp(inst, state.register, route.palm, route.from, route.to, true)
    local hits = ground.Strike(inst, route.palm, route.lane1, 1.05, 180, {})
    score.Shot(inst, state, 3)
    local x, y, z = state.hand.Transform:GetWorldPosition()
    trace(inst, state, "palm_contact", {
        near = near.GUID,
        far = far.GUID,
        hand = state.hand.GUID,
        hits = hits,
        x = x,
        y = y,
        z = z,
        animation_frame = inst.AnimState:GetCurrentAnimationFrame(),
    })
end

local function update_palm(inst, state, frame)
    local cast, route = state.cast, state.route
    if not state.hand:IsValid() or not inst.AnimState:IsCurrentAnimation(state.plant_animation) then
        motion.Cancel(cast, "palm_pose_lost")
        return
    end
    if frame > PALM_TIMEOUT then
        motion.Cancel(cast, "palm_pose_timeout")
        return
    end
    local pose_frame = visual.PoseTime(inst)
    if pose_frame >= 20 and not state.forewarn then
        state.forewarn = true
        score.Shot(inst, state, 2)
    end
    local x, y, z = inst.Transform:GetWorldPosition()
    local yaw = math.rad(inst.Transform:GetRotation() - state.yaw)
    local dx, dz = route.palm.x - route.origin.x, route.palm.z - route.origin.z
    local height = 2.35 * math.max(0, math.min(1, (PALM_DROP - pose_frame) / 12))
    state.hand.Transform:SetPosition(
        x + dx * math.cos(yaw) + dz * math.sin(yaw),
        y + height,
        z - dx * math.sin(yaw) + dz * math.cos(yaw)
    )
    if pose_frame >= PALM_DROP then
        plant(inst, state)
    end
end

local function crown(inst, state, t)
    local r = state.route
    if t >= 2.60 and not state.crowned then
        state.crowned = true
        visual.Body(inst, "crown", r.mirror)
        score.Shot(inst, state, 4)
    end
    if t >= 3.30 and not state.raised then
        state.raised = true
        score.Shot(inst, state, 5)
    end
    if t >= 4.25 and not state.left_pose then
        state.left_pose = visual.Body(inst, "leftpress", r.mirror)
        score.Shot(inst, state, 6)
    end
    if not state.left_pose or state.left_done then
        return
    end
    local frame = visual.PoseTime(inst)
    if not inst.AnimState:IsCurrentAnimation(state.left_pose) or not state.contact:IsValid() then
        motion.Cancel(state.cast, "left_palm_lost")
        return
    end
    if frame < 13 then
        state.contact.Transform:SetPosition(r.palm2.x, 1.5 * (1 - frame / 13), r.palm2.z)
    else
        local progress = math.min(1, (frame - 13) / 13)
        local point = field.Mix(r.palm2, r.lane2, progress)
        state.contact.Transform:SetPosition(point.x, 0, point.z)
        if not field.Contact(inst, state.contact, point) then
            motion.Cancel(state.cast, "left_palm_blocked")
            return
        end
        if not state.left_started then
            state.left_started = true
            inst.SoundEmitter:PlaySound("dontstarve/creatures/together/stalker/bone_drop")
            state.left_seen = {}
        end
        local previous = state.left_prev or r.palm2
        local hits = ground.Strike(inst, previous, point, 1.05, 90, state.left_seen)
        state.left_prev = point
        local step = math.floor(progress * 6)
        if step ~= (state.left_step or -1) then
            state.left_step = step
            visual.Spawn(state.register, "archive_stamp", point, 0, 1.09)
            visual.Spawn(state.register, "impact", point, 0, 0.60)
        end
        if progress == 1 then
            state.left_done = true
            trace(inst, state, "left_palm_arrived", { hits = hits, x = point.x, z = point.z })
        end
    end
end

local function start_peek(inst, state)
    state.peek_started = true
    local route = state.route
    local beacon = visual.Spawn(state.register, "peek_beacon", route.shade)
    if beacon then
        state.beacon = beacon
        peek.Commit(beacon, route, false, M.trace)
        local bow = visual.Spawn(state.register, "bowed_shade", route.shade, 0, 0.78)
        if bow then
            bow.AnimState:SetMultColour(0.65, 0.50, 0.84, 0.70)
        end
        trace(inst, state, "shadow_bow", { beacon = beacon.GUID, x = route.shade.x, z = route.shade.z })
    end
    score.Shot(inst, state, 9)
end

local function arm_curtain(inst, state)
    local cast, route = state.cast, state.route
    local ok, reason = motion.ArmCurtain(
        cast,
        { to = route.curtain, radius = 0.85, damage = 220, face_clear_after = peek.FACE_CLEAR + 0.55, hit_after = 2.44 }
    )
    if not ok then
        motion.Cancel(cast, reason)
        return
    end
    local curtain = cast.curtain
    visual.Body(inst, "full_hold", route.mirror)
    visual.ArmCurtain(inst, state.register, curtain, true)
    score.Shot(inst, state, 10)
    if cast.near:IsValid() then
        cast.near.AnimState:PlayAnimation("asc_stalker_m7_obelisk_sink")
    end
    visual.Retire(cast.front, "asc_stalker_m7_shuttle_settle", 0.41)
    visual.Retire(state.core, "projectile_impact", 0.52)
    visual.Retire(state.shadow, "pst", 0.62)
    trace(inst, state, "curtain_armed", {
        far = curtain.source.GUID,
        face_clear_at = curtain.face_clear_at,
        damage_at = curtain.damage_at,
        from_x = curtain.from.x,
        from_z = curtain.from.z,
        x = curtain.to.x,
        z = curtain.to.z,
        radius = curtain.radius,
    })
end

local function update_curtain(inst, state)
    local cast, route = state.cast, state.route
    local curtain = cast.curtain
    local now = GetTime()
    if state.beacon and state.beacon:IsValid() then
        peek.UpdatePhase(state.beacon, now - curtain.armed_at, 0.55)
    end
    if not state.peek_shot and now >= curtain.armed_at + peek.FACE_START + 0.55 then
        state.peek_shot = true
        score.Shot(inst, state, 11)
    end
    if now < curtain.face_clear_at then
        return
    end
    if not state.edge then
        local kind = route.mirror and "sail_l" or "sail_r"
        state.edge = visual.Spawn(state.register, kind, curtain.from, 1)
        if not state.edge then
            motion.Cancel(cast, "curtain_edge_missing")
            return
        end
        visual.Body(inst, "full_flip", route.mirror)
        score.Shot(inst, state, 12)
        inst.SoundEmitter:PlaySound("dontstarve/creatures/together/stalker/arm")
        trace(inst, state, "curtain_turn", { far = curtain.source.GUID, edge = state.edge.GUID })
    elseif not state.edge:IsValid() then
        motion.Cancel(cast, "curtain_edge_lost")
        return
    end
    local progress = math.min(1, (now - curtain.face_clear_at) / (curtain.damage_at - curtain.face_clear_at))
    visual.MoveCurtain(state.edge, curtain.from, curtain.to, progress)
    if progress < 1 then
        return
    end
    local ok, reason, hits = motion.CurtainContact(cast, state.edge)
    if not ok then
        motion.Cancel(cast, reason)
        return
    end
    if state.beacon and state.beacon:IsValid() then
        peek.Contact(state.beacon)
    end
    local x, y, z = state.edge.Transform:GetWorldPosition()
    visual.Retire(state.edge, "asc_stalker_m7_sail_down_" .. (route.mirror and "l" or "r"), 0.62)
    visual.Retire(cast.far, "asc_stalker_m7_obelisk_sink", 0.62)
    visual.CurtainImpact(inst, state.register, curtain, true)
    trace(
        inst,
        state,
        "curtain_hit",
        { far = curtain.source.GUID, edge = state.edge.GUID, x = x, y = y, z = z, hits = hits }
    )
    state.late_begin = math.max(state.first_at + 11.20, now + 0.62)
end

local function finish(inst, state, reason)
    state.ended = true
    motion.Cancel(state.cast, reason)
    local death = entry.Release(inst, state, false)
    if death then
        entry.ReplayDeath(inst, death)
    else
        inst.sg:GoToState(REST, state)
    end
end

M.state = State({
    name = NAME,
    tags = { "busy", "attack" },
    onenter = function(inst, state)
        local route = state.route
        state.first_at = GetTime()
        state.trace = function(event, data)
            trace(inst, state, event, data)
        end
        state.cast = motion.New(inst, route, {
            arrived = function(cast)
                trace(inst, state, "shuttle_arrived", { far = cast.far.GUID, front = cast.front.GUID })
            end,
            cancelled = function(_, reason)
                if reason == "owner_removed" then
                    entry.Release(inst, state, true)
                end
                trace(inst, state, "closed", { reason = reason })
            end,
        })
        if not state.cast then
            inst.sg:GoToState("idle")
            return
        end
        state.register = function(entity)
            return motion.Register(state.cast, entity)
        end
        inst.sg.statemem.slice = state
        state.contact = visual.Spawn(state.register, "contact", route.palm, 1.4)
        state.left_contact = visual.Spawn(state.register, "contact", route.palm2, 1.4)
        if not state.contact or not state.left_contact then
            finish(inst, state, "contact_missing")
            return
        end
        state.peak_seen = {}
        entry.Protect(inst, state)
        inst._asc_m7_used = true
        trace(inst, state, "begin", { mode = "natural", x = route.center.x, z = route.center.z })
        state.hand = visual.Spawn(state.register, "contact", route.palm, 2.35)
        if not state.hand then
            inst.sg:GoToState("idle")
            return
        end
        inst:ForceFacePoint(state.target.Transform:GetWorldPosition())
        state.yaw = inst.Transform:GetRotation()
        state.plant_animation = visual.Body(inst, "opening", route.mirror)
        visual.Spawn(state.register, "sigil", route.palm, 0, PALM_DROP * FRAMES)
        score.Shot(inst, state, 1)
    end,
    onupdate = function(inst)
        local state = inst.sg.statemem.slice
        if not state then
            return
        end
        local cast, route = state.cast, state.route
        if cast.closed then
            finish(inst, state, cast.reason)
            return
        end
        local t = inst.sg:GetTimeInState()
        local frame = t / FRAMES
        if cast.stage == "waiting_palm" then
            update_palm(inst, state, frame)
        elseif cast.stage == "planted" then
            crown(inst, state, t)
            if cast.closed or not state.left_done then
                return
            end
            if frame >= 156 and not state.draw then
                state.draw = true
                visual.Body(inst, "full_draw", route.mirror)
                inst.SoundEmitter:PlaySound("dontstarve/creatures/together/stalker/arm")
                score.Shot(inst, state, 7)
            end
            if frame >= 182 then
                local front = visual.Spawn(state.register, "full_shuttle", route.from)
                if front then
                    front.AnimState:SetMultColour(0.67, 0.55, 0.81, 1)
                end
                state.core = visual.Spawn(state.register, "shuttle_core", route.from, 1.06)
                state.shadow = visual.Spawn(state.register, "shuttle_shadow", route.from)
                if state.shadow then
                    state.shadow.AnimState:SetMultColour(0.72, 0.62, 0.95, 0.56)
                end
                local ok, reason = motion.StartShuttle(cast, front)
                if ok then
                    trace(inst, state, "shuttle_start", { front = front.GUID })
                    score.Shot(inst, state, 8)
                else
                    motion.Cancel(cast, reason)
                end
            end
        elseif cast.stage == "moving" then
            if not cast.front:IsValid() then
                motion.Cancel(cast, "front_lost")
                return
            end
            local begin, ending = 182, 244
            local progress = math.max(0, math.min(1, (frame - begin) / (ending - begin)))
            local previous = cast.progress
            visual.MoveFront(cast.front, state.core, state.shadow, route.from, route.to, progress)
            local ok, reason, hits = motion.Advance(cast)
            if ok then
                visual.ClearWake(state.rows, state.register, route.from, route.to, previous, cast.progress, true)
                trace(
                    inst,
                    state,
                    "shuttle_front",
                    { progress = cast.progress, x = cast.last.x, z = cast.last.z, hits = hits, reason = reason }
                )
                if cast.progress >= 0.60 and not state.peek_started then
                    start_peek(inst, state)
                end
                if reason == "arrived" then
                    arm_curtain(inst, state)
                end
            end
        elseif cast.stage == "curtain_armed" then
            update_curtain(inst, state)
        elseif cast.stage == "curtain_spent" then
            local now = GetTime()
            if now >= state.late_begin then
                local status, reason = score.Late(inst, state, now)
                if status == "done" or status == false then
                    finish(inst, state, reason or "complete")
                end
            end
        end
    end,
    onexit = function(inst)
        local state = inst.sg.statemem.slice
        if state then
            motion.Cancel(state.cast, "state_exit")
            local death = entry.Release(inst, state, not inst:IsValid())
            if death then
                inst:DoTaskInTime(0, function()
                    entry.ReplayDeath(inst, death)
                end)
            end
        end
        visual.WrapBody(inst)
    end,
})

M.recovery = State({
    name = REST,
    tags = { "busy" },
    onenter = function(inst, state)
        inst.sg.statemem.full_state = state
        visual.Body(inst, "recover", state.route.mirror)
        state.trace("recovery", { vulnerable = not inst.components.health:IsInvincible() and not inst.hasshield })
        score.RecoveryCue(inst, state)
        state.recovery_cleanup = function()
            for _, fx in ipairs(state.recovery_fx) do
                if fx:IsValid() then
                    fx:Remove()
                end
            end
            state.recovery_fx = {}
        end
        inst:ListenForEvent("onremove", state.recovery_cleanup)
        inst.sg:SetTimeout(6.8)
    end,
    ontimeout = function(inst)
        local state = inst.sg.statemem.full_state
        inst._asc_m7_native_due = true
        state.trace("hand_back")
        inst.sg:GoToState("idle")
    end,
    onexit = function(inst)
        local state = inst.sg.statemem.full_state
        if state then
            inst:RemoveEventCallback("onremove", state.recovery_cleanup)
            state.recovery_cleanup()
        end
        visual.WrapBody(inst)
    end,
})

function M.Try(inst, target)
    if inst._asc_m7_native_due then
        return true
    end
    if not entry.Eligible(inst, target) then
        return false
    end
    local route = field.Build(inst, target)
    if not route then
        return false
    end
    inst._asc_stalker_m7_slice_id = (inst._asc_stalker_m7_slice_id or 0) + 1
    if inst.components.talker then
        inst.components.talker:Chatter("ASC_STALKER_M7_LINE", 1, 3, true, CHATPRIORITIES.LOW)
    end
    inst.sg:GoToState(NAME, { route = route, target = target, id = inst._asc_stalker_m7_slice_id })
    return true
end

return M
