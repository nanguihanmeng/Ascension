-- Viewport transport and geometry only. No entities, damage, targeting or fallback radius.
local G = rawget(_G, "GLOBAL") or _G
local M = {}
local snapshots = setmetatable({}, { __mode = "k" })
local attempts = setmetatable({}, { __mode = "k" })
local server_reports = setmetatable({}, { __mode = "k" })
local local_reports = setmetatable({}, { __mode = "k" })
local EPS = 1e-7
local MAX_SCAN_CELLS = 1000000
local function finite(v)
    return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end
local function report(prefix, reports, player, ok, reason)
    if not player then
        return
    end
    local previous = reports[player]
    if previous and previous.ok == ok and previous.reason == reason then
        return
    end
    reports[player] = { ok = ok, reason = reason }
    -- Diagnostics alone are protected; protocol validation keeps its normal errors.
    pcall(function()
        print(prefix .. " " .. G.json.encode({ playerGUID = player.GUID, ok = ok, reason = reason, at = G.GetTime() }))
    end)
end
local function local_result(player, ok, reason)
    player._asc_al_viewport_reject = reason
    report("[ASC_AL_VIEWPORT_LOCAL]", local_reports, player, ok, reason)
end
local function valid_player(player, client)
    if
        not player
        or not player.IsValid
        or not player:IsValid()
        or not player.HasTag
        or not player:HasTag("player")
        or player:HasTag("playerghost")
    then
        return false, "invalid-player"
    end
    if type(player.userid) ~= "string" or player.userid == "" then
        return false, "missing-userid"
    end
    local health = player.components and player.components.health
    if client and not health then
        health = player.replica and player.replica.health
    end
    if not health or not health.IsDead or health:IsDead() then
        return false, "dead-player"
    end
    if not player.Transform or not player.Transform.GetWorldPosition then
        return false, "missing-transform"
    end
    return true
end
local function clone(value)
    if type(value) ~= "table" then
        return value
    end
    local result = {}
    for k, v in pairs(value) do
        result[k] = clone(v)
    end
    return result
end
local function quad_info(points)
    if type(points) ~= "table" or #points ~= 4 then
        return nil, "invalid-quad"
    end
    local sign, area = 0, 0
    local bounds = { min_x = math.huge, min_z = math.huge, max_x = -math.huge, max_z = -math.huge }
    for i = 1, 4 do
        local p = points[i]
        if type(p) ~= "table" or not finite(p.x) or not finite(p.z) then
            return nil, "nonfinite-point"
        end
        bounds.min_x = math.min(bounds.min_x, p.x)
        bounds.max_x = math.max(bounds.max_x, p.x)
        bounds.min_z = math.min(bounds.min_z, p.z)
        bounds.max_z = math.max(bounds.max_z, p.z)
    end
    local ox, oz = points[1].x, points[1].z
    for i = 1, 4 do
        local a, b, c = points[i], points[i % 4 + 1], points[(i + 1) % 4 + 1]
        local cross = (b.x - a.x) * (c.z - b.z) - (b.z - a.z) * (c.x - b.x)
        if not finite(cross) or math.abs(cross) <= EPS then
            return nil, "non-convex-quad"
        end
        local current = cross > 0 and 1 or -1
        if sign ~= 0 and current ~= sign then
            return nil, "non-convex-quad"
        end
        sign = current
        area = area + (a.x - ox) * (b.z - oz) - (a.z - oz) * (b.x - ox)
    end
    area = math.abs(area) / 2
    if not finite(area) then
        return nil, "nonfinite-area"
    end
    return { area = area, bounds = bounds, sign = sign }
end
local function inside(points, x, z, sign)
    for i = 1, 4 do
        local a, b = points[i], points[i % 4 + 1]
        local cross = (b.x - a.x) * (z - a.z) - (b.z - a.z) * (x - a.x)
        if not finite(cross) or sign * cross < -EPS then
            return false
        end
    end
    return true
end
function M.polygon_inside(points, x, z)
    if not finite(x) or not finite(z) then
        return false
    end
    local info = quad_info(points)
    return info ~= nil and inside(points, x, z, info.sign)
end
function M.bounds(points)
    local info, reason = quad_info(points)
    if not info then
        return nil, reason
    end
    return info.bounds
end
local function payload(player, client, w, h, distance, pitch, heading, fov, x1, z1, x2, z2, x3, z3, x4, z4)
    local ok, reason = valid_player(player, client)
    if not ok then
        return nil, reason
    end
    for _, v in ipairs({ w, h, distance, pitch, heading, fov, x1, z1, x2, z2, x3, z3, x4, z4 }) do
        if not finite(v) then
            return nil, "nonfinite-payload"
        end
    end
    -- Explicit checks also reject missing fields, which ipairs cannot enumerate.
    if
        not finite(w)
        or not finite(h)
        or not finite(distance)
        or not finite(pitch)
        or not finite(heading)
        or not finite(fov)
    then
        return nil, "nonfinite-payload"
    end
    if w < 320 or w > 7680 or h < 240 or h > 4320 or w / h < 0.8 or w / h > 4 then
        return nil, "invalid-resolution"
    end
    if
        distance < 15
        or distance > 50
        or pitch < 30
        or pitch > 60
        or fov < 34
        or fov > 36
        or heading < -720
        or heading > 720
    then
        return nil, "invalid-camera"
    end
    local points = { { x = x1, z = z1 }, { x = x2, z = z2 }, { x = x3, z = z3 }, { x = x4, z = z4 } }
    local info
    info, reason = quad_info(points)
    if not info then
        return nil, reason
    end
    if info.area < 100 or info.area > 4000 then
        return nil, "invalid-area"
    end
    local px, _, pz = player.Transform:GetWorldPosition()
    if not finite(px) or not finite(pz) then
        return nil, "invalid-player-position"
    end
    local cx, cz = 0, 0
    for i, p in ipairs(points) do
        local dx, dz = p.x - px, p.z - pz
        if dx * dx + dz * dz > 75 * 75 then
            return nil, "point-too-far"
        end
        local other = points[i % 4 + 1]
        local ex, ez = other.x - p.x, other.z - p.z
        local edge = ex * ex + ez * ez
        if edge < 2 * 2 or edge > 120 * 120 then
            return nil, "invalid-edge"
        end
        cx = cx + dx
        cz = cz + dz
    end
    if (cx / 4) ^ 2 + (cz / 4) ^ 2 > 30 * 30 then
        return nil, "center-too-far"
    end
    return {
        playerGUID = player.GUID,
        userid = player.userid,
        width = w,
        height = h,
        distance = distance,
        pitch = pitch,
        heading = heading,
        fov = fov,
        points = points,
        area = info.area,
    }
end
function M.receive(player, w, h, distance, pitch, heading, fov, x1, z1, x2, z2, x3, z3, x4, z4)
    local ok, reason = valid_player(player, false)
    if not ok then
        return false, reason
    end
    local now = G.GetTime()
    if not finite(now) then
        return false, "invalid-server-time"
    end
    local previous = attempts[player]
    if previous and now - previous < 0.4 - EPS then
        return false, "rate-limited"
    end
    attempts[player] = now
    local row
    row, reason = payload(player, false, w, h, distance, pitch, heading, fov, x1, z1, x2, z2, x3, z3, x4, z4)
    if not row then
        return false, reason
    end
    row.received_at = now
    snapshots[player] = row
    return true
end
function M.get(player, max_age)
    local ok, reason = valid_player(player, false)
    if not ok then
        return nil, reason
    end
    max_age = max_age == nil and 2 or max_age
    if not finite(max_age) or max_age < 0 then
        return nil, "invalid-max-age"
    end
    local row = snapshots[player]
    if not row then
        return nil, "missing-viewport"
    end
    if row.userid ~= player.userid or row.playerGUID ~= player.GUID then
        return nil, "player-identity-changed"
    end
    local now = G.GetTime()
    if not finite(now) then
        return nil, "invalid-server-time"
    end
    local age = now - row.received_at
    if age < 0 or age > max_age then
        return nil, "stale-viewport"
    end
    return clone(row)
end
function M.project_local(player)
    if player ~= G.ThePlayer then
        return nil, "not-local-player"
    end
    local ok, reason = valid_player(player, true)
    if not ok then
        return nil, reason
    end
    local sim, camera = G.TheSim, G.TheCamera
    if not sim or not sim.GetScreenSize or not sim.ProjectScreenPos or not camera then
        return nil, "projection-unavailable"
    end
    local success, w, h = pcall(sim.GetScreenSize, sim)
    if not success or not finite(w) or not finite(h) then
        return nil, "invalid-screen-size"
    end
    local coordinates = {}
    for _, corner in ipairs({ { 0.02, 0.02 }, { 0.98, 0.02 }, { 0.98, 0.98 }, { 0.02, 0.98 } }) do
        local projected, x, y, z = pcall(sim.ProjectScreenPos, sim, w * corner[1], h * corner[2])
        if not projected or not finite(x) or not finite(y) or not finite(z) then
            return nil, "projection-failed"
        end
        if math.abs(y) > 0.2 then
            return nil, "projection-not-ground"
        end
        coordinates[#coordinates + 1] = x
        coordinates[#coordinates + 1] = z
    end
    return payload(player, true, w, h, camera.distance, camera.pitch, camera.heading, camera.fov, unpack(coordinates))
end
function M.sample_cells(views, spacing, max_cells)
    if type(views) ~= "table" then
        return nil, "invalid-views"
    end
    if not finite(spacing) or spacing <= 0 then
        return nil, "invalid-spacing"
    end
    if not finite(max_cells) or max_cells < 1 or max_cells ~= math.floor(max_cells) then
        return nil, "invalid-max-cells"
    end
    local prepared = {}
    local scan = 0
    for _, view in ipairs(views) do
        local points = type(view) == "table" and (view.points or view) or nil
        local info, reason = quad_info(points)
        if not info then
            return nil, reason
        end
        local b = info.bounds
        local minx, maxx = math.ceil(b.min_x / spacing - 0.5), math.floor(b.max_x / spacing - 0.5)
        local minz, maxz = math.ceil(b.min_z / spacing - 0.5), math.floor(b.max_z / spacing - 0.5)
        for _, index in ipairs({ minx, maxx, minz, maxz }) do
            if not finite(index) or math.abs(index) > 4503599627370495 then
                return nil, "grid-range-too-large"
            end
        end
        scan = scan + math.max(0, maxx - minx + 1) * math.max(0, maxz - minz + 1)
        if scan > MAX_SCAN_CELLS then
            return nil, "grid-scan-limit"
        end
        prepared[#prepared + 1] =
            { points = points, sign = info.sign, minx = minx, maxx = maxx, minz = minz, maxz = maxz }
    end
    local result, seen = {}, {}
    for _, view in ipairs(prepared) do
        for ix = view.minx, view.maxx do
            for iz = view.minz, view.maxz do
                local x, z = (ix + 0.5) * spacing, (iz + 0.5) * spacing
                if inside(view.points, x, z, view.sign) then
                    local key = string.format("%.0f:%.0f", ix, iz)
                    if not seen[key] then
                        seen[key] = true
                        result[#result + 1] = { ix = ix, iz = iz, x = x, z = z }
                        if #result > max_cells then
                            return nil, "max-cells-exceeded"
                        end
                    end
                end
            end
        end
    end
    table.sort(result, function(a, b)
        return a.ix == b.ix and a.iz < b.iz or a.ix < b.ix
    end)
    return result
end
-- install({AddModRPCHandler,AddPlayerPostInit,sendRPC=function(rpc,...),rpc=function()return rpc end})
-- The mod environment supplies its own RPC functions; GLOBAL need not expose them.
function M.install(api)
    assert(
        type(api) == "table"
            and type(api.AddModRPCHandler) == "function"
            and type(api.AddPlayerPostInit) == "function"
            and type(api.sendRPC) == "function"
            and type(api.rpc) == "function",
        "viewport API injection required"
    )
    api.AddModRPCHandler("ascension_antlion", "viewport", function(player, ...)
        local ok, reason = M.receive(player, ...)
        report("[ASC_AL_VIEWPORT_SERVER]", server_reports, player, ok, reason)
        return ok, reason
    end)
    api.AddPlayerPostInit(function(inst)
        if inst._asc_al_viewport_sampler then
            return
        end
        if G.TheNet and G.TheNet.IsDedicated and G.TheNet:IsDedicated() then
            return
        end
        local task
        task = inst:DoPeriodicTask(0.5, function()
            if inst ~= G.ThePlayer then
                if G.ThePlayer then
                    task:Cancel()
                end
                return
            end
            local row, reason = M.project_local(inst)
            if not row then
                local_result(inst, false, reason)
                return
            end
            local available, rpc = pcall(api.rpc)
            if not available or not rpc then
                local_result(inst, false, "rpc-unavailable")
                return
            end
            local p = row.points
            local sent = pcall(
                api.sendRPC,
                rpc,
                row.width,
                row.height,
                row.distance,
                row.pitch,
                row.heading,
                row.fov,
                p[1].x,
                p[1].z,
                p[2].x,
                p[2].z,
                p[3].x,
                p[3].z,
                p[4].x,
                p[4].z
            )
            if sent then
                local_result(inst, true, nil)
            else
                local_result(inst, false, "rpc-send-failed")
            end
        end)
        inst._asc_al_viewport_sampler = task
    end)
end
return M
