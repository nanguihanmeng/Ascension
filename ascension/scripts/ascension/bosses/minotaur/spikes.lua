local G = rawget(_G, "GLOBAL") or _G
local M = {}
local R = 0.84 -- same short sprite, scale .64; doubled audited footprint/margin
function M.points(origin, gap)
    local result = {}
    local function add(pulse, r, a)
        r = r * 2
        result[#result + 1] = { pulse = pulse, x = origin.x + r * math.cos(a), z = origin.z + r * math.sin(a) }
    end
    add("inner", 0, 0)
    for _, r in ipairs({ 0.9, 1.9, 2.75 }) do
        local n = math.max(6, math.floor(2 * math.pi * r / 1.15))
        for i = 0, n - 1 do
            add("inner", r, i * 2 * math.pi / n)
        end
    end
    for _, r in ipairs({ 3.65, 4.65, 5.65, 6.55 }) do
        local margin = math.asin(R / (r * 2))
        local lo = gap + math.pi / 6 + margin
        local span = 5 * math.pi / 3 - 2 * margin
        local n = math.ceil(r * span / 1.15)
        for i = 0, n do
            add("outer", r, lo + span * i / n)
        end
    end
    return result
end
function M.prepare(c)
    c.spike_sets = { inner = {}, outer = {} }
    c.spike_phase = { inner = "prepare", outer = "prepare" }
    local points = M.points(c.origin, c.gap)
    for i, p in ipairs(points) do
        local v = G.SpawnPrefab("asc_mino_g2_spike_fx")
        if not v then
            return false
        end
        local key = "m4_spike_" .. i
        c.cues[key] = v
        c.spike_sets[p.pulse][#c.spike_sets[p.pulse] + 1] = key
        v.Transform:SetPosition(p.x, 0, p.z)
        v:SetPhase("prepare", p.pulse)
        v._m4_boss = c.inst.GUID
        v._m4_cast = c.seq
    end
    -- Engine log lines truncate at4095 bytes. Deterministic point mapping is
    -- audited offline against origin/gap; keep the live identity record whole.
    c:Trace("spike-plan", {
        count = #points,
        inner_count = #c.spike_sets.inner,
        outer_count = #c.spike_sets.outer,
        footprint_radius = R,
        visual_only = true,
    })
    return true
end
function M.clear(c, pulse)
    local errors = {}
    for _, name in ipairs(pulse and { pulse } or { "inner", "outer" }) do
        for _, key in ipairs(c.spike_sets and c.spike_sets[name] or {}) do
            local ok, err = pcall(function()
                c:ClearCue(key)
            end)
            if not ok then
                errors[#errors + 1] = tostring(err)
            end
        end
    end
    return errors
end
function M.update(c, t)
    for _, row in ipairs({ { "inner", 1.4, 1.55 }, { "outer", 2.2, 2.5 } }) do
        local pulse, start, finish = row[1], row[2], row[3]
        if t >= start and t <= finish and c.spike_phase[pulse] == "prepare" then
            c.spike_phase[pulse] = "active"
            local n = 0
            for _, key in ipairs(c.spike_sets[pulse]) do
                local v = c.cues[key]
                if v and v:IsValid() then
                    v:SetPhase("active", pulse)
                    n = n + 1
                end
            end
            c:Trace("spike-phase", { pulse = pulse, phase = "active", count = n, m4_elapsed = t })
        elseif t > finish and c.spike_phase[pulse] ~= "gone" then
            local errors = M.clear(c, pulse)
            if #errors > 0 then
                error(table.concat(errors, ";"))
            end
            c.spike_phase[pulse] = "gone"
            c:Trace("spike-phase", { pulse = pulse, phase = "gone", count = 0, m4_elapsed = t })
        end
    end
end
return M
