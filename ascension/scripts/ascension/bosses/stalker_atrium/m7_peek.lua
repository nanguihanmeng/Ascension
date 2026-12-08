local P = { FACE_START = 0.23, FACE_CLEAR = 0.97, DAMAGE = 2.03, LAST_FACE_FRAME = 20 }
local FINISHED, CONTACT = 23, 24
local SOUND = "dontstarve/creatures/together/stalker/head"

function P.InitNetwork(inst)
    inst.peek_phase = net_smallbyte(inst.GUID, "asc_m7_peek.phase")
    inst.peek_ground = net_bool(inst.GUID, "asc_m7_peek.ground")
    inst.peek_trace = net_bool(inst.GUID, "asc_m7_peek.trace")
    inst.peek_points = {}
    for i = 1, 6 do
        inst.peek_points[i] = net_float(inst.GUID, "asc_m7_peek.point" .. i)
    end
end

function P.Commit(inst, route, ground_only, trace)
    for i, p in ipairs({ route.to, route.curtain, route.exit }) do
        inst.peek_points[i * 2 - 1]:set(p.x)
        inst.peek_points[i * 2]:set(p.z)
    end
    inst.peek_ground:set(ground_only)
    inst.peek_trace:set(trace)
    inst.peek_phase:set(1)
end

function P.UpdatePhase(inst, elapsed, shift)
    elapsed = elapsed - (shift or 0)
    local phase = 1
    if elapsed >= P.FACE_CLEAR then
        phase = FINISHED
    elseif elapsed >= P.FACE_START then
        phase = 2 + math.min(P.LAST_FACE_FRAME, math.floor((elapsed - P.FACE_START) / FRAMES))
    end
    if phase ~= inst.peek_phase:value() then
        inst.peek_phase:set(phase)
    end
end

function P.Contact(inst)
    inst.peek_phase:set(CONTACT)
end

local function log(inst, event, data)
    if not inst.peek_trace:value() then
        return
    end
    data = data or {}
    data.event, data.at, data.observer = event, GetTime(), inst.GUID
    print("[ASC_STALKER_M7_CLIENT] " .. json.encode(data))
end

local function close_face(state)
    if state.face then
        state.face:Kill()
        state.face = nil
    end
    if state.visible then
        state.face_exit = GetTime()
        log(state.inst, "face_exit")
    end
    state.visible = false
end

local function clear_images(state)
    close_face(state)
    if state.shade and state.shade:IsValid() then
        state.shade:Remove()
    end
    state.shade = nil
end

local function stop(state)
    clear_images(state)
    if state.task then
        state.task:Cancel()
    end
end

local function point(inst, i)
    return inst.peek_points[i * 2 - 1]:value(), inst.peek_points[i * 2]:value()
end

local function overlap(a, b)
    return a[1] < b[3] and a[3] > b[1] and a[2] < b[4] and a[4] > b[2]
end

local function segment_rect(ax, az, bx, bz, pad)
    local dx, dz = bx - ax, bz - az
    local len = math.sqrt(dx * dx + dz * dz)
    if len < 0.4 then
        return
    end
    local ox, oz = -pad * dz / len, pad * dx / len
    local x1, y1 = TheSim:GetScreenPos(ax + ox, 0, az + oz)
    local x2, y2 = TheSim:GetScreenPos(ax - ox, 0, az - oz)
    local x3, y3 = TheSim:GetScreenPos(bx + ox, 0, bz + oz)
    local x4, y4 = TheSim:GetScreenPos(bx - ox, 0, bz - oz)
    return {
        math.min(x1, x2, x3, x4) - 16,
        math.min(y1, y2, y3, y4) - 16,
        math.max(x1, x2, x3, x4) + 16,
        math.max(y1, y2, y3, y4) + 36,
    }
end

local function layout(state, preferred, shown_width, height, wide, tall, feet, danger, exit)
    local right = state.side
    if right == nil then
        right = preferred
    end
    -- Keep a margin around the stock crafting strip, top status area and bottom belt.
    local protected = {
        { 0, 0.18 * tall, 0.065 * wide, 0.95 * tall },
        { 0.89 * wide, 0.56 * tall, wide, tall },
        { 0, 0, wide, 0.16 * tall },
        feet,
        danger,
        exit,
    }
    for i = 1, 2 do
        for _, mid in ipairs({ 0.42, 0.55, 0.71 }) do
            local center = tall * mid
            local a, b = right and wide - shown_width or 0, right and wide or shown_width
            local rect = { a, center - height / 2, b, center + height / 2 }
            local clear = true
            for _, box in ipairs(protected) do
                if overlap(rect, box) then
                    clear = false
                    break
                end
            end
            if clear then
                return right, center
            end
        end
        if state.side ~= nil then
            return
        end
        right = not right
    end
end

local function make_face(player)
    local UIAnim = require("widgets/uianim")
    local face = player.HUD.overlayroot:AddChild(UIAnim())
    face:SetHAnchor(ANCHOR_MIDDLE)
    face:SetVAnchor(ANCHOR_MIDDLE)
    face:SetScaleMode(SCALEMODE_NONE)
    face:SetClickable(false)
    face:Hide()
    local anim = face:GetAnimState()
    anim:SetBank("oceanhorror")
    anim:SetBuild("shadow_oceanhorror")
    anim:AddOverrideBuild("shadowhand_fx")
    anim:AddOverrideBuild("brightmare_gestalt_head")
    return face
end

local function paint(state, player, frame, px, py, pz)
    local inst = state.inst
    local fx, fz = point(inst, 1)
    local tx, tz = point(inst, 2)
    local ex, ez = point(inst, 3)
    local danger = segment_rect(fx, fz, tx, tz, 1.35)
    local exit = segment_rect(fx, fz, ex, ez, 1.1)
    if not danger or not exit then
        return false, "projection"
    end
    local wide, tall = TheSim:GetScreenSize()
    local sx, sy = TheSim:GetScreenPos(px, py, pz)
    local preferred = (danger[1] + danger[3]) / 2 > sx
    local feet = { sx - 0.055 * tall, sy - 0.045 * tall, sx + 0.055 * tall, sy + 0.155 * tall }
    state.face = state.face or make_face(player)
    local anim = state.face:GetAnimState()
    local right = state.side
    if right == nil then
        right = preferred
    end
    local function pose(side)
        local name = "asc_stalker_m7_face_" .. (side and "r" or "l")
        if not anim:IsCurrentAnimation(name) then
            anim:PlayAnimation(name)
        end
        -- Select the original 30 Hz pose inside its first 60 FPS interval.
        anim:SetTime((frame + 0.125) * FRAMES)
        anim:Pause()
        return anim:GetVisualBB()
    end
    local x1, y1, x2, y2 = pose(right)
    if not x1 or x2 - x1 < 1 or y2 - y1 < 1 then
        return nil, "pending_art"
    end
    local scale = math.min(0.262 * tall / (y2 - y1), 0.32 * wide / (x2 - x1))
    local t = frame * FRAMES
    local progress = math.max(0, math.min(1, t / 0.22, (0.70 - t) / 0.32))
    local width = math.min(0.176 * wide, (x2 - x1) * scale) * progress
    local height = (y2 - y1) * scale
    local side, center = layout(state, preferred, width, height, wide, tall, feet, danger, exit)
    if side == nil then
        return false, "protected_projection"
    end
    if side ~= right then
        x1, y1, x2, y2 = pose(side)
    end
    state.side = side
    state.face:SetScale(scale)
    local x = side and wide - width - x1 * scale or width - x2 * scale
    state.face:SetPosition(x - wide / 2, center - tall / 2 - (y1 + y2) * scale / 2, 0)
    anim:SetMultColour(0.83, 0.81, 0.93, math.min(1, progress * 2.8))
    if width > 2 and not state.visible then
        state.visible = true
        state.face:Show()
        if TheFocalPoint and TheFocalPoint.SoundEmitter then
            TheFocalPoint.SoundEmitter:PlaySound(SOUND, nil, 0.38)
        end
        log(inst, "face_enter", { side = side and "right" or "left", frame = frame })
    end
    if width <= 2 and state.visible then
        close_face(state)
    end
    if state.visible and frame >= 7 and frame <= 12 and not state.peak then
        state.peak = true
        local rendered = state.face:GetWorldPosition()
        log(inst, "face_peak", {
            width_ratio = width / wide,
            frame = frame,
            side = side and "right" or "left",
            ui_x = rendered.x,
            ui_y = rendered.y,
            screen_width = wide,
            screen_height = tall,
        })
    end
    return true
end

local function shade_at_feet(state, px, pz, phase, fade)
    local inst = state.inst
    local ax, _, az = inst.Transform:GetWorldPosition()
    local dx, dz = px - ax, pz - az
    local len = math.max(0.01, math.sqrt(dx * dx + dz * dz))
    local tx, tz = px + 0.83 * dx / len, pz + 0.83 * dz / len
    if not state.shade then
        state.shade = SpawnPrefab("asc_stalker_m7_foot_shade")
        if not state.shade then
            return
        end
        state.shade.Transform:SetPosition(ax, 0, az)
        state.shade_at = GetTime()
        log(inst, "shade_begin")
    end
    local t = math.min(1, (GetTime() - state.shade_at) / 0.47)
    local sx, _, sz = state.shade.Transform:GetWorldPosition()
    local x, z = ax + (tx - ax) * t, az + (tz - az) * t
    if t >= 1 then
        x, z = sx + (tx - sx) * 0.28, sz + (tz - sz) * 0.28
    end
    state.shade.Transform:SetPosition(x, 0, z)
    state.shade.AnimState:SetMultColour(0.34, 0.27, 0.50, fade * (0.35 + 0.44 * t))
    if t >= 1 and not state.shade_reached then
        state.shade_reached = true
        log(inst, "shade_reached", { phase = phase, foot_gap = math.sqrt((x - px) ^ 2 + (z - pz) ^ 2) })
    end
end

function P.StartClient(inst)
    if TheNet:IsDedicated() then
        return
    end
    local state = { inst = inst, phase = 0, sample_at = 0 }
    inst:ListenForEvent("onremove", function()
        stop(state)
    end)
    state.task = inst:DoPeriodicTask(FRAMES, function()
        local player = ThePlayer
        if
            not player
            or not player:IsValid()
            or not player.HUD
            or player:HasTag("playerghost")
            or (state.player and state.player ~= player)
        then
            stop(state)
            return
        end
        state.player = player
        local phase = inst.peek_phase:value()
        if phase == 0 then
            return
        end
        if phase == CONTACT then
            log(inst, "curtain_contact_seen", { face_gap = state.face_exit and GetTime() - state.face_exit or nil })
            stop(state)
            return
        end
        if phase == FINISHED then
            clear_images(state)
            return
        end
        local px, py, pz = player.Transform:GetWorldPosition()
        if not player:IsNear(inst, 23) then
            stop(state)
            return
        end
        local now = GetTime()
        if phase ~= state.phase then
            state.phase, state.sample_at = phase, now
        end
        local fallback
        if phase >= 2 and not state.fallback then
            local ping = TheNet:GetAveragePing()
            if inst.peek_ground:value() or P.enabled == false then
                fallback = "disabled"
            elseif (ping and ping > 150) or now - state.sample_at > 0.115 then
                fallback = "late_sample"
            elseif TheFrontEnd:GetActiveScreen() ~= player.HUD then
                fallback = "other_screen"
            else
                local painted, reason = paint(state, player, phase - 2, px, py, pz)
                if painted == false then
                    fallback = reason
                end
            end
        end
        if fallback then
            state.fallback = fallback
            close_face(state)
            log(inst, "ground_fallback", { reason = fallback })
        end
        shade_at_feet(state, px, pz, phase, state.visible and 0.34 or 1)
    end)
end

return P
