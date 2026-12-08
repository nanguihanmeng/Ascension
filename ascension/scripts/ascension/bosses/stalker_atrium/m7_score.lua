local field = require("ascension.bosses.stalker_atrium.m7_field")
local visual = require("ascension.bosses.stalker_atrium.m7_visual")
local ground = require("ascension.bosses.stalker_atrium.ground")

local S = {}
local SOUND = "dontstarve/creatures/together/stalker/"
local LATE = {
    { 0, "full_tear" },
    { 1.05, "rip" },
    { 2.35, "reach" },
    { 3.80, "load" },
    { 5.05, "knee" },
    { 6.55, "shoulder" },
    { 8.30, "pinch" },
    { 9.30, "fall" },
    { 10.60, "coda" },
}
local CONTACTS = {
    [14] = { frame = 17, part = "rip" },
    [17] = { frame = 9, part = "knee" },
    [18] = { frame = 19, part = "shoulder" },
    [20] = { frame = 11, part = "peak" },
}

local function place(state, kind, p, y, ttl, scale)
    local fx = visual.Spawn(state.register, kind, p, y, ttl)
    if fx and scale then
        fx.AnimState:SetScale(scale, scale)
    end
    return fx
end

local function sound(inst, key)
    inst.SoundEmitter:PlaySound(SOUND .. key)
end

local function line(state, kind, a, b, n, ttl, scale)
    for i = 0, n - 1 do
        place(state, kind, field.Mix(a, b, i / math.max(1, n - 1)), 0, ttl, scale)
    end
end

local function open_lips(state, first, last)
    local r = state.route
    state.lips = state.lips or {}
    for i = first, last do
        local p = field.Mix(r.seam, r.out, i / 6)
        for k = -1, 1, 2 do
            local edge = { x = p.x + r.ez * k * 2.05, z = p.z - r.ex * k * 2.05 }
            local fx = place(state, "seam_guide", edge, 0, nil, 0.82)
            state.lips[#state.lips + 1] = { fx = fx, index = i }
        end
    end
end

local function wing_name(state, part)
    return "asc_stalker_m7_" .. part .. (state.route.mirror and "_l" or "_r")
end

local function fold_wings(state, part)
    local fx = state.wings
    if fx and fx:IsValid() then
        fx.AnimState:PlayAnimation(wing_name(state, part))
    end
end

local function supports(state, phase, kind, first, spacing, scale)
    local r = state.route
    local group = {}
    for i = 0, 2 do
        for j = -1, 1 do
            local p = field.Point(r, r.depth + first + i * spacing, (j + (i % 2) * 0.26) * spacing)
            if field.Band(r, phase, p) then
                local fx = place(state, kind, p, 0, nil, scale)
                group[#group + 1] = { fx = fx, position = p }
            end
        end
    end
    return group
end

local COURT = { "shadow_court_knight", "bowed_shade", "shadow_court_bishop" }

local function convene(state)
    local r = state.route
    state.court = {}
    for rank = 0, 2 do
        for side = -1, 1, 2 do
            local p = field.Point(r, r.depth + 3 + rank * 3.6, side * (8.2 + rank * 2.1))
            local fx = place(state, COURT[rank + 1], p, 0, nil, 0.76 + rank * 0.12)
            if fx then
                fx.AnimState:SetMultColour(0.54, 0.48, 0.63, 0.77)
                fx.AnimState:PlayAnimation("appear")
                fx.AnimState:PushAnimation("taunt")
                state.court[#state.court + 1] = fx
            end
        end
    end
end

function S.Shot(inst, state, n)
    local r = state.route
    state.trace("shot", { n = n, x = r.center.x, z = r.center.z })
    if n == 1 then
        place(state, "rift_dust", r.palm, 0, 1, 0.48)
        place(state, "feather", r.origin, 2.1, 0.78, 0.82)
    elseif n == 2 then
        line(state, "sigil", r.from, r.lane1, 3, 1, 0.64)
        place(state, "archive_stamp", r.palm, 0, 1.09, 1.38)
        sound(inst, "arm")
    elseif n == 3 then
        line(state, "archive_stamp", r.from, r.lane1, 4, 1.08, 0.86)
        line(state, "impact", r.from, r.lane1, 3, 0.60, 0.94)
    elseif n == 4 then
        state.wings = place(state, r.mirror and "wings_l" or "wings_r", r.origin, 0.50, nil, 1.15)
        place(state, "sigil", r.palm2, 0, 1.78)
    elseif n == 5 then
        state.crown = place(state, "crown", r.origin, 5.7, nil, 1.03)
        place(state, "cold_star", r.origin, 5.75, 0.62, 0.32)
        line(state, "sigil", r.palm2, r.lane2, 4, 1.28, 0.63)
    elseif n == 6 then
        sound(inst, "arm")
    elseif n == 7 then
        convene(state)
        place(state, "sigil", r.from, 0, 1.16, 0.90)
    elseif n == 8 then
        sound(inst, "arm")
    elseif n == 10 then
        place(state, "sigil", r.to, 0, 1.38, 1.22)
    elseif n == 12 then
        fold_wings(state, "wings_strain")
        place(state, "ichor_fan", r.to, 0.70, 0.80, 0.79)
    elseif n == 13 then
        visual.Tear(inst, state.register, r.to, r.exit, true)
        place(state, "portal_lip", r.rip, 0.85, 2.03, 0.82)
        line(state, "sigil", r.to, r.rip, 3, 1.57, 0.68)
        open_lips(state, 0, 3)
    elseif n == 14 then
        place(state, "feather", r.rip, 1.6, 1.02, 1.6)
        sound(inst, "arm")
    elseif n == 15 then
        open_lips(state, 4, 6)
        place(state, "rift_dust", r.rip, 0.06, 1.38, 2.1)
    elseif n == 16 then
        state.plinths = supports(state, "knee", "stone_plinth", -4.8, 2.75, 0.94)
        place(state, "groundlight", r.center, 0, 0.95, 1.4)
        place(state, "sigil", r.center, 0, 1.42, 1.3)
        sound(inst, "death3/stretch")
    elseif n == 18 then
        state.vaults = supports(state, "shoulder", "vault_ribs", 2.8, 3.45, 1.32)
    elseif n == 19 then
        local mask = field.Mask(r, "peak")
        local d = r.depth
        for _, side in ipairs({ -1, 1 }) do
            for i = -2, 2 do
                local a = field.Point(r, d + (side < 0 and -mask.back or mask.front), mask.half * i / 2)
                local b = field.Point(
                    r,
                    d + (mask.front - mask.back) / 2 + (mask.front + mask.back) * i / 4,
                    side * mask.half
                )
                if field.Band(r, "peak", a) then
                    place(state, "border", a, 0, 2.1, 1.06)
                end
                if field.Band(r, "peak", b) then
                    place(state, "border", b, 0, 2.1, 1.06)
                end
            end
        end
        for i = -2, 2 do
            local p = field.Point(r, d - 1.8 + i * 4.8, -0.9 + 0.95 * (i % 2))
            if field.Band(r, "peak", p) then
                place(state, "bedrock_mark", p, 0, 1.8, 0.94)
            end
        end
        place(state, "cold_star", r.origin, 3.9, 0.75, 0.33)
    elseif n == 20 then
        sound(inst, "attack1_pbaoe_pre")
    elseif n == 21 then
        sound(inst, "death3/fwump")
    end
end

function S.Shatter(inst, state, pulse)
    local r = state.route
    if pulse == "rip" then
        fold_wings(state, "wings_torn")
        line(state, "rift_dust", r.to, r.rip, 4, 0.82, 0.95)
        place(state, "portal_lip", r.rip, 0.40, 1.43, 1.65)
        place(state, "nightmare_burst", r.rip, 0.76, 1.21, 1.32)
        place(state, "ichor_burst", r.rip, 0.14, 1.29, 1.39)
        place(state, "ink_stain", r.rip, 0, 1.51, 1.24)
        sound(inst, "bone_drop")
        return
    end
    if pulse == "tail1" or pulse == "tail2" then
        local p = field.Mix(r.seam, r.out, pulse == "tail1" and 0.43 or 0.55)
        local last = pulse == "tail1" and 2 or 3
        for _, lip in ipairs(state.lips or {}) do
            if not lip.closed and lip.index <= last then
                visual.Retire(lip.fx, "close_1", 0.46)
                lip.closed = true
            end
        end
        place(state, "afterfire", p, 0, 0.61, 1.18)
        local splash = { x = p.x + r.ez * 2.25, z = p.z - r.ex * 2.25 }
        place(state, "ichor_fan", splash, 0, 0.79, 1.04)
        return
    end
    if pulse == "knee" then
        for i, item in ipairs(state.plinths or {}) do
            visual.Retire(item.fx, "asc_stalker_m7_plinth_fall", 0.83)
            if i % 2 == 1 then
                place(state, "impact", item.position, 0, 1.38, 1.38)
                place(state, "ichor_fan", item.position, 0.06, 0.79, 0.83)
            end
        end
    elseif pulse == "shoulder" then
        for i, item in ipairs(state.vaults or {}) do
            visual.Retire(item.fx, "asc_stalker_m7_vault_fall", 0.92)
            if i % 2 == 1 then
                place(state, "cave_fall", item.position, 1.25, 1.39, 1.07)
                place(state, "high_dust", item.position, 0, 1.62, 1.34)
                place(state, "ichor_fan", item.position, 0.56, 0.79, 1.27)
                place(state, "nightmare_burst", item.position, 1.27, 1.24, 1.10)
            end
        end
    else
        place(state, "peak_marker", r.center, 0, 0.66)
        local impacts = {}
        for i = -2, 2 do
            for j = -2, 2 do
                local p = field.Point(
                    r,
                    r.depth - 4.1 + i * 8.8 + (((j + 2) % 3) - 1) * 1.46,
                    j * 9.2 + (((i + 2) % 3) - 1) * 1.64
                )
                if field.Band(r, "peak", p) then
                    local across = math.abs((p.x - r.seam.x) * r.ez - (p.z - r.seam.z) * r.ex)
                    local scale = across < 3.1 and 0.64 or 0.91 + 0.11 * ((i - j) % 3)
                    place(state, "shadow_thorns_" .. (1 + (i - j) % 3), p, 0, 1.19, scale)
                    if (i - j) % 3 == 0 then
                        place(state, "bedrock_break", p, 0, 1.32, 1.10)
                    end
                    impacts[#impacts + 1] = { p = p, i = i, j = j }
                end
            end
        end
        for _, impact in ipairs(impacts) do
            local p, i, j = impact.p, impact.i, impact.j
            if (i + j) % 3 == 0 then
                place(state, "ichor_burst", p, 0.18, 1.27, 1.85)
                place(state, "impact", p, 0, 1.50, 1.68)
            end
            if math.abs(i) + math.abs(j) <= 1 then
                place(state, "ink_stain", p, 0, 1.50, 1.45)
            end
            if (i - j) % 3 == 0 then
                place(state, "feather", p, 2.9, 1.40, 2.24)
            end
        end
        for i, p in ipairs({ r.palm, r.palm2, field.Point(r, r.depth + 4.2, 5.3) }) do
            if field.Band(r, "peak", p) then
                place(state, "shadow_thorns_" .. i, p, 0, 1.19, 1.29)
                place(state, "nightmare_burst", p, 1.55, 1.24, i == 3 and 1.65 or 1.38)
                place(state, "ichor_burst", p, 0.04, 1.28, 1.63)
            end
        end
        place(state, "sparks", r.palm, 1.25, 0.47, 1.57)
        for _, fx in ipairs(state.court or {}) do
            visual.Retire(fx, "disappear", 1.58)
        end
        visual.Retire(state.wings, wing_name(state, "dead_wings"), 1.43)
        visual.Retire(state.crown, "asc_stalker_m7_crown_close", 0.61)
        place(state, "crown_break", r.origin, 2.5, 1.31, 1.8)
        sound(inst, "death3/orchhits")
    end
    sound(inst, "attack1_pbaoe")
end

function S.RecoveryCue(inst, state)
    local r = state.route
    state.recovery_fx = {}
    for i = 0, 5 do
        local p = field.Mix(r.seam, r.out, i / 5)
        local fx = SpawnPrefab("asc_stalker_m7_return")
        if fx then
            fx.Transform:SetPosition(p.x, 0, p.z)
            fx.AnimState:SetMultColour(0.76, 0.87, 1, 0.72)
            state.recovery_fx[#state.recovery_fx + 1] = fx
        end
    end
end

function S.Track(inst, state, kind, at)
    local cue = state.contact
    if not cue or not cue:IsValid() then
        return false
    end
    local target = kind == "rip" and state.route.rip or state.route.palm
    local from = kind == "rip" and state.route.to or target
    local frame = visual.PoseTime(inst)
    if not inst.AnimState:IsCurrentAnimation(state.animation) then
        return false
    end
    local fraction = math.min(1, frame / at)
    local p = field.Mix(from, target, fraction)
    cue.Transform:SetPosition(p.x, 1.4 * (1 - fraction), p.z)
    local left = state.left_contact
    if kind == "peak" then
        if not left or not left:IsValid() then
            return false
        end
        local palm = state.route.palm2
        left.Transform:SetPosition(palm.x, 1.4 * (1 - fraction), palm.z)
    end
    if fraction < 1 then
        return nil
    end
    return field.Contact(inst, cue, target) and (kind ~= "peak" or field.Contact(inst, left, state.route.palm2))
end

function S.Late(inst, state, now)
    if not state.late_at then
        state.late_at = now
    end
    local elapsed = now - state.late_at
    local index = state.late or 0
    local next_beat = LATE[index + 1]
    if next_beat and elapsed >= next_beat[1] then
        if state.late_due then
            return false, "contact_missed"
        end
        if not field.OutboundClear(inst, state.route) then
            return false, "exit_blocked"
        end
        index = index + 1
        state.late, state.late_due = index, CONTACTS[index + 12]
        state.animation = visual.Body(inst, next_beat[2], state.route.mirror)
        S.Shot(inst, state, index + 12)
    end
    if state.late_due then
        local beat = state.late_due
        local contact = S.Track(inst, state, beat.part, beat.frame)
        if contact == false then
            return false, "pose_lost"
        end
        if contact then
            if not field.OutboundClear(inst, state.route) then
                return false, "exit_blocked"
            end
            if beat.part == "peak" then
                local x, y, z = state.contact.Transform:GetWorldPosition()
                local lx, ly, lz = state.left_contact.Transform:GetWorldPosition()
                state.trace(
                    "dual_palm_contact",
                    { right_x = x, right_y = y, right_z = z, left_x = lx, left_y = ly, left_z = lz }
                )
            end
            local hits
            if beat.part == "rip" then
                hits = ground.Strike(inst, state.route.to, state.route.rip, 1.10, 260, {})
            else
                hits = field.Strike(inst, state.route, beat.part, beat.part == "peak" and state.peak_seen or nil)
            end
            state.late_due = nil
            state.trace("land", {
                part = beat.part,
                hits = hits,
                pose = inst.AnimState:GetCurrentAnimationFrame(),
                shape = beat.part ~= "rip" and field.Mask(state.route, beat.part) or nil,
            })
            S.Shatter(inst, state, beat.part)
        end
    end
    if index == 9 then
        local tail = elapsed >= 12.06 and 2 or elapsed >= 11.28 and 1 or 0
        if tail > (state.tail or 0) then
            local hits = field.Strike(inst, state.route, "tail" .. tail, state.peak_seen)
            state.trace("tail", { n = tail, hits = hits, shape = field.Mask(state.route, "tail" .. tail) })
            S.Shatter(inst, state, "tail" .. tail)
            state.tail = tail
        end
    end
    return elapsed >= 12.80 and "done" or nil
end

return S
