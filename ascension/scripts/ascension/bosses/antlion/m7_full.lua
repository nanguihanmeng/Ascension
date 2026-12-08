-- Four stages of the same source-driven ground failure; no forced movement.
local G = rawget(_G, "GLOBAL") or _G
local V = require("ascension.bosses.antlion.viewport")
local M = {}
local function valid(e)
    return e and e:IsValid()
end
local function alive(e)
    return valid(e) and e.components.health and not e.components.health:IsDead()
end
local function point(e)
    local x, _, z = e.Transform:GetWorldPosition()
    return x, z
end
function M.install(C)
    require("ascension.bosses.antlion.m7_visual").install(C)
    function C:Nearby()
        local x, z = point(self.inst)
        local out = {}
        for _, p in ipairs(G.TheSim:FindEntities(x, 0, z, 30, { "player" }, { "INLIMBO", "playerghost" })) do
            if alive(p) and p.userid then
                out[#out + 1] = p
            end
        end
        table.sort(out, function(a, b)
            return a.GUID < b.GUID
        end)
        return out
    end
    function C:HitPlayer(p, raw, token)
        if not alive(self.inst) or not alive(p) or not p.components.combat then
            return
        end
        local seen = self.hits[token] or {}
        self.hits[token] = seen
        if seen[p.GUID] or not self.inst.components.combat:CanTarget(p) then
            return
        end
        seen[p.GUID] = true
        local c = self.inst.components.combat
        local damage, range = c.defaultdamage, c.ignorehitrange
        local before = p.components.health.currenthealth
        c:SetDefaultDamage(raw)
        c.ignorehitrange = true
        local ok, err = pcall(c.DoAttack, c, p)
        c:SetDefaultDamage(damage)
        c.ignorehitrange = range
        self:Trace("damage", {
            target = p.GUID,
            token = token,
            physical = raw,
            before = before,
            after = valid(p) and p.components.health.currenthealth or false,
            ok = ok,
        })
        if not ok then
            error(err)
        end
    end
    function C:FullPhase(name)
        self.phase = name
        self.phase_at = G.GetTime()
        self:Trace("stage", { stage = name })
    end
    function C:FullCleanup(reason)
        if self.phase == "cleanup" or self.phase == "recovery" or self.phase == "quiet" then
            return
        end
        for _, e in ipairs(self.banks) do
            if valid(e) then
                e:Close()
            end
        end
        for _, e in ipairs(self.objects) do
            if valid(e) and not e._asc_al_issued and e.Break then
                e:Break()
            end
        end
        self:FullPhase("cleanup")
        self:Trace("danger-ended", {
            reason = reason,
            remaining = self:Count(),
            visual_total = self.visual_total or 0,
            visual_peak = self.visual_peak or 0,
        })
    end
    function C:FullStart()
        self.visual_total = 0
        self.visual_peak = 0
        self:FullPhase("sand-push")
        local sx, sz = self:At(3.5, 0)
        local s = self:FX("m7_source", sx, sz)
        if not s then
            self:Abort("source-spawn-failed", true)
            return
        end
        self.banks = { s }
        self.source = s
        s._asc_al_broken = function(e)
            self:SourceBroken(e)
            if not self.field_issued then
                self:FullCleanup("source-broken-no-successor")
            end
        end
        self:Trace("source-created", { entity = s.GUID, x = sx, z = sz, health = 68 })
        self:VisualPhase("sand-push", s)
        self.wave = self:Wave(s, 3.5, 0, 7, 0, "M7-push", 100, {
            warning = 1.5,
            duration = 2,
            radius = 0.85,
            move_source = true,
            visual_update = self:VisualWave(s, 3.5, 0, 7, 0, 1.5, 0.72),
            arrival = function()
                if self.active and self:Source(s) then
                    self:Trace("pressure-arrived", { source = s.GUID })
                    self:FullWalls(s)
                elseif self.active then
                    self:FullCleanup("push-without-source")
                end
            end,
        })
        if not self.wave then
            self:FullCleanup("push-spawn-failed")
        end
    end
    function C:FullWalls(s)
        self:FullPhase("wall-close")
        self:VisualPhase("wall-close", s)
        local remaining = 12
        for _, side in ipairs({ -1, 1 }) do
            for index = 0, 5 do
                local u = 3.5 + index * 1.5
                local e = self:Wave(s, u, side * 6, u, side * 2, "M7-wall-" .. side, 120, {
                    warning = 1.2,
                    duration = 2.4,
                    radius = 0.9,
                    visual_update = self:VisualWave(s, u, side * 6, u, side * 2, 1.2, 0.65),
                    arrival = function()
                        remaining = remaining - 1
                        if remaining == 0 and self.active then
                            self:Trace("wall-fronts-arrived", { source = s.GUID, count = 12 })
                            if self:Source(s) then
                                self:FullRelay(s)
                            else
                                self:FullCleanup("walls-without-source")
                            end
                        end
                    end,
                })
                if not e then
                    self:FullCleanup("wall-spawn-failed")
                    return
                end
            end
        end
    end
    function C:FullRelay(s)
        self:FullPhase("relay")
        self:VisualPhase("relay", s)
        local remaining = 3
        for n, d in ipairs({ { 10, -6 }, { 14, 0 }, { 10, 6 } }) do
            local e = self:Wave(s, 7, 0, d[1], d[2], "M7-relay-" .. n, 140, {
                warning = 1.2,
                duration = 2,
                radius = 0.85,
                visual_update = self:VisualWave(s, 7, 0, d[1], d[2], 1.2, 0.8),
                arrival = function()
                    remaining = remaining - 1
                    if remaining == 0 and self.active then
                        self:Trace("relay-arrived", { source = s.GUID, count = 3 })
                        if self:Source(s) then
                            self:FullTerminal(s)
                        else
                            self:FullCleanup("relay-without-source")
                        end
                    end
                end,
            })
            if not e then
                self:FullCleanup("relay-spawn-failed")
                return
            end
        end
    end
    function C:SafeSeam(x, z)
        local v = -(x - self.x) * self.uz + (z - self.z) * self.ux
        return math.abs(v - 4.5) < 2.1
    end
    function C:TargetFall(s, p, n)
        if not self:Source(s) or not alive(p) or p:HasTag("playerghost") then
            return
        end
        local x, z = point(p)
        local bx, bz = point(self.inst)
        if (x - bx) ^ 2 + (z - bz) ^ 2 > 30 * 30 then
            self:Trace("target-fall-cancelled", { target = p.GUID, shot = n, reason = "left-nearby-range" })
            return
        end
        if not self:Ground(x, z, 2.2, false, true) then
            self:Trace("target-fall-rejected", { target = p.GUID, shot = n, reason = "ground" })
            return
        end
        local rock = self:FX("fall", x, z)
        if not rock then
            self:FullCleanup("target-fall-limit")
            return
        end
        local mark = self:FX("m7_mark", x, z)
        if mark then
            mark.AnimState:SetScale(0.98, 0.98)
            mark._asc_al_source = s
        end
        rock._asc_al_source = s
        rock.AnimState:SetScale(1.15, 1.15)
        rock.AnimState:OverrideSymbol("swap_boulder", "swap_cavein_boulder", "swap_boulder" .. (n + 1))
        self:Visual("burst" .. (n % 3 + 1), x, z, 0.48, 0.65, s)
        self:Trace(
            "target-fall-warning",
            { target = p.GUID, shot = n, x = x, z = z, source = s.GUID, seconds = 1.2, radius = 2.2 }
        )
        self:After(1.2, function()
            if not valid(rock) then
                return
            end
            local reason
            if not alive(p) or p:HasTag("playerghost") then
                reason = "target-dead-before-release"
            else
                local px, pz = point(p)
                local ox, oz = point(self.inst)
                if (px - ox) ^ 2 + (pz - oz) ^ 2 > 30 * 30 then
                    reason = "target-left-before-release"
                end
            end
            if reason then
                rock:Remove()
                if valid(mark) then
                    mark:Close()
                end
                self:Trace("target-fall-cancelled", { target = p.GUID, shot = n, reason = reason })
                return
            end
            rock._asc_al_issued = true
            rock.AnimState:PlayAnimation("fall")
            self:Visual("debris", x, z, 0.5, 0.65, s)
            if valid(mark) then
                mark._asc_al_issued = true
            end
            self:Trace("target-fall-issued", { target = p.GUID, shot = n, x = x, z = z })
            self:After(23 * G.FRAMES, function()
                if not valid(rock) then
                    return
                end
                rock._asc_al_impact_done = true
                rock.AnimState:PlayAnimation("idle", true)
                self:Damage(x, z, 2.2, 400, "M7-target-shot-" .. n)
                self:Visual("ring", x, z, 0.62, 0.72)
                self:Visual("chunks", x, z, 0.8, 0.85)
                self:Visual("chips", x, z, 0.85, 0.85)
                rock.SoundEmitter:PlaySound("dontstarve/creatures/together/antlion/sfx/break_spike")
                if valid(mark) then
                    mark._asc_al_impact_done = true
                    mark:Close()
                end
                self:Trace(
                    "target-fall-impact",
                    { target = p.GUID, shot = n, x = x, z = z, radius = 2.2, physical = 400 }
                )
                self:After(0.5, function()
                    if valid(rock) then
                        rock:Remove()
                    end
                end, nil, true)
            end, nil, true)
        end, s)
    end
    function C:FieldArea()
        local poly = {}
        for _, p in ipairs(self.screen.points) do
            poly[#poly + 1] = { x = p.x, z = p.z, v = -(p.x - self.x) * self.uz + (p.z - self.z) * self.ux }
        end
        local function area(points)
            local sum = 0
            if #points < 3 then
                return 0
            end
            local ox, oz = points[1].x, points[1].z
            for i, p in ipairs(points) do
                local q = points[i % #points + 1]
                sum = sum + (p.x - ox) * (q.z - oz) - (p.z - oz) * (q.x - ox)
            end
            return math.abs(sum) / 2
        end
        local function clip(points, bound, lower)
            local out = {}
            if #points == 0 then
                return out
            end
            local a = points[#points]
            local ain = lower and a.v >= bound or not lower and a.v <= bound
            for _, p in ipairs(points) do
                local pin = lower and p.v >= bound or not lower and p.v <= bound
                if pin ~= ain then
                    local t = (bound - a.v) / (p.v - a.v)
                    out[#out + 1] = { x = a.x + (p.x - a.x) * t, z = a.z + (p.z - a.z) * t, v = bound }
                end
                if pin then
                    out[#out + 1] = p
                end
                a = p
                ain = pin
            end
            return out
        end
        local total = area(poly)
        local safe = area(clip(clip(poly, 2.4, true), 6.6, false))
        return total > 0 and (total - safe) / total or 0, total, safe
    end
    function C:FullTerminal(s)
        self:FullPhase("whole-collapse")
        self:VisualPhase("whole-collapse", s)
        self.field_issued = false
        self.field_done = false
        local players = self:Nearby()
        if #players > 16 then
            self:FullCleanup("nearby-capacity-rejected")
            return
        end
        local cells, err = V.sample_cells({ self.screen }, 4, 256)
        if not cells then
            self:Trace("field-rejected", { reason = err })
            self:FullCleanup("field-geometry")
            return
        end
        self.field_marks = {}
        self.field_cells = cells
        local covered = 0
        for _, cell in ipairs(cells) do
            if not self:SafeSeam(cell.x, cell.z) then
                covered = covered + 1
                local e = self:FX("m7_mark", cell.x, cell.z)
                if not e then
                    self:FullCleanup("field-mark-limit")
                    return
                end
                local v = -(cell.x - self.x) * self.uz + (cell.z - self.z) * self.ux
                local clearance = math.abs(v - 4.5) - 2.1
                local scale = math.min(0.9, math.max(0.04, clearance / 4))
                e.AnimState:SetScale(scale, scale)
                e.AnimState:SetMultColour(1, 1, 1, 0.55)
                e._asc_al_source = s
                self.field_marks[#self.field_marks + 1] = e
            end
        end
        local ratio = #cells > 0 and covered / #cells or 0
        local area_ratio, total_area, safe_area = self:FieldArea()
        if area_ratio < 0.72 then
            self:Trace("field-rejected", { reason = "coverage", ratio = ratio })
            self:FullCleanup("insufficient-field-coverage")
            return
        end
        self:Trace("field-warning", {
            polygon = self.screen.points,
            coverage_grid_ratio = ratio,
            coverage_area_ratio = area_ratio,
            ground_area = total_area,
            danger_area = total_area - safe_area,
            grid_cells = #cells,
            danger_cells = covered,
            seam_v = 4.5,
            seam_width = 4.2,
            players = #players,
            seconds = 1.2,
        })
        for band = 1, 3 do
            self:After((band - 1) * 0.3, function()
                self:VisualField(band, false)
            end, s)
        end
        for n = 1, 4 do
            self:After((n - 1) * 0.35, function()
                for _, p in ipairs(players) do
                    self:TargetFall(s, p, n)
                end
            end, s)
        end
        self:After(1.2, function()
            self.field_issued = true
            for _, e in ipairs(self.field_marks) do
                if valid(e) then
                    e._asc_al_issued = true
                    e.AnimState:OverrideSymbol("cracks1", "antlion_sinkhole", "cracks_pre2")
                end
            end
            self:Trace("field-issued", { polygon = self.screen.points, seam_v = 4.5, seam_width = 4.2 })
            for pulse = 1, 4 do
                self:After(23 * G.FRAMES + 0.8 + (pulse - 1) * 1.6 - 0.4, function()
                    self:VisualField(pulse, true)
                end, nil, true)
                self:After(23 * G.FRAMES + 0.8 + (pulse - 1) * 1.6, function()
                    local bounds = V.bounds(self.screen.points)
                    local cx, cz = (bounds.min_x + bounds.max_x) / 2, (bounds.min_z + bounds.max_z) / 2
                    local radius = math.sqrt((bounds.max_x - bounds.min_x) ^ 2 + (bounds.max_z - bounds.min_z) ^ 2) / 2
                        + 1
                    for _, p in
                        ipairs(G.TheSim:FindEntities(cx, 0, cz, radius, { "player" }, { "INLIMBO", "playerghost" }))
                    do
                        local x, z = point(p)
                        if alive(p) and V.polygon_inside(self.screen.points, x, z) and not self:SafeSeam(x, z) then
                            self:HitPlayer(p, 1800, "M7-field-pulse-" .. pulse)
                        end
                    end
                    self:VisualField(pulse, false)
                    self.inst.SoundEmitter:PlaySound("dontstarve/creatures/together/antlion/sfx/ground_break")
                    self:Trace("field-impact", { pulse = pulse, physical = 1800, polygon = self.screen.points })
                    if pulse == 4 then
                        self.field_done = true
                        for _, e in ipairs(self.field_marks) do
                            if valid(e) then
                                e._asc_al_impact_done = true
                                e:Close()
                            end
                        end
                        self:FullCleanup("last-field-pulse-complete")
                    end
                end, nil, true)
            end
        end, s)
        self:After(2.35, function()
            if self:Source(s) then
                s:Close()
            end
        end, s)
    end
    function C:FullUpdate()
        local elapsed = G.GetTime() - self.started
        if elapsed >= 45 then
            self:Abort("bounded-full-watchdog", true)
            return
        end
        if
            self.phase ~= "cleanup"
            and self.phase ~= "recovery"
            and self.phase ~= "quiet"
            and not self.field_issued
            and not self:Source(self.source)
        then
            self:FullCleanup("source-invalid-no-successor")
        end
        if self.phase == "sand-push" and elapsed >= 1.233 and not self.body_loop then
            self.body_loop = true
            self:Body("cast_loop_active", true)
        end
        if self.phase == "cleanup" and self:Count() == 0 and not self:Outstanding() then
            self:Recovery("all-danger-and-resources-ended")
        elseif self.phase == "recovery" and G.GetTime() - self.phase_at >= 8 and self:Count() == 0 then
            self:FullPhase("quiet")
            self:Body("idle", true)
            self:Trace("quiet-begin", { seconds = 1 })
        elseif self.phase == "quiet" and G.GetTime() - self.phase_at >= 1 and self:Count() == 0 then
            self:End("complete")
        end
    end
end
return M
