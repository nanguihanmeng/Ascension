-- Native sand/stone artwork, sequenced at committed danger locations.
-- These finite objects never deal damage or authorize a gameplay successor.
local G = rawget(_G, "GLOBAL") or _G
local M = {}
local function valid(e)
    return e and e:IsValid()
end
function M.install(C)
    function C:Visual(kind, x, z, scale, alpha, source, field)
        local count = 0
        for _, e in ipairs(self.objects) do
            if valid(e) and e._asc_al_visual then
                count = count + 1
            end
        end
        -- Keep at least sixteen total slots available for real attack resources.
        if count >= 48 or self:Count() >= 432 then
            return
        end
        if field then
            local v = -(x - self.x) * self.uz + (z - self.z) * self.ux
            local clearance = math.abs(v - 4.5) - 2.1
            if clearance < 1.5 then
                return
            end
            scale = math.min(scale, clearance / (kind == "ring" and 9 or 4))
        end
        local e = self:FX("m7_" .. kind, x, z)
        if not e then
            return
        end
        e._asc_al_visual = true
        e._asc_al_issued = true
        e._asc_al_impact_done = true
        e._asc_al_source = source
        if field and not self.field_issued and (kind == "slab" or kind == "spall") then
            e._asc_al_source = self.source
            e._asc_al_issued = false
        end
        e.AnimState:SetScale(scale, scale)
        e.AnimState:SetMultColour(1, 1, 1, alpha or 0.7)
        self.visual_total = (self.visual_total or 0) + 1
        self.visual_peak = math.max(self.visual_peak or 0, count + 1)
        return e
    end
    function C:VisualPhase(name, s)
        local x, _, z = s.Transform:GetWorldPosition()
        self:Visual(name == "relay" and "portal_in" or "portal_out", x, z, 1.05, 0.86, s)
        self:Visual("ring", x, z, 0.48, 0.7, s)
        if name ~= "sand-push" then
            local animation = name == "relay" and "cast_pre" or "cast_sandcastle"
            local duration = name == "relay" and 37 * G.FRAMES or 66 * G.FRAMES
            self:Body(animation)
            self:After(duration, function()
                if self.phase == name then
                    self:Body("cast_loop_active", true)
                end
            end, s)
        end
        self:Trace("visual-stage", { stage = name, palette = "native-sand-stone", visual_cap = 48 })
    end
    function C:VisualWave(s, u, v, end_u, end_v, warning, scale)
        local x, z = self:At(u, v)
        self:Visual("burst" .. (math.floor(math.abs(u + v)) % 3 + 1), x, z, scale * 0.7, 0.6, s)
        -- Previews describe this fixed route, never a new target or a new hazard.
        if self.phase == "relay" then
            for n = 1, 3 do
                local f = n / 3
                local px, pz = self:At(u + (end_u - u) * f, v + (end_v - v) * f)
                self:After((n - 1) * warning / 3, function()
                    self:Visual("burst" .. n, px, pz, 0.38, 0.6, s)
                end, s)
            end
        end
        local last = -1
        local chunks = -1
        return function(e, t)
            if not e._asc_al_issued then
                return
            end
            local px, _, pz = e.Transform:GetWorldPosition()
            local elapsed = t * (self.phase == "wall-close" and 2.4 or 2)
            local tick = math.floor(elapsed / 0.32)
            if tick ~= last then
                last = tick
                self:Visual("puff", px, pz, scale * 1.55, 0.7, s)
            end
            local chip = math.floor(elapsed / 0.64)
            if chip ~= chunks then
                chunks = chip
                self:Visual("chunks", px, pz, scale, 0.9, s)
            end
            if t >= 1 then
                self:Visual("debris", px, pz, scale, 0.78, s)
            end
        end
    end
    function C:VisualField(pulse, warning)
        local cells = self.field_cells or {}
        -- Sample the entire committed plate in interleaved bands. The clear seam
        -- is excluded geometrically; near-seam art has a conservative scale cap.
        local sites = {}
        for index, cell in ipairs(cells) do
            if (index + pulse) % 4 == 0 and not self:SafeSeam(cell.x, cell.z) then
                sites[#sites + 1] = { cell = cell, index = index }
            end
        end
        local count = math.min(12, #sites)
        for n = 1, count do
            local site = sites[math.floor((n - 0.5) * #sites / count) + 1]
            local cell, index = site.cell, site.index
            local kind = warning and "ring" or (index % 2 == 0 and "debris" or "burst" .. (index % 3 + 1))
            self:Visual(kind, cell.x, cell.z, warning and 0.7 or 1.05, warning and 0.65 or 0.82, nil, true)
            if not warning then
                self:Visual("chunks", cell.x, cell.z, 0.8, 0.9, nil, true)
                if n <= 8 then
                    self:Visual(index % 2 == 0 and "slab" or "spall", cell.x, cell.z, 0.8, 1, nil, true)
                end
            end
        end
    end
end
return M
