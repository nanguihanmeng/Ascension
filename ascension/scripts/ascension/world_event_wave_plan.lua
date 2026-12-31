-- Module: ascension.world_event_wave_plan
-- Responsibility: Build fresh spawn descriptors for each world event wave.
-- Context: pure
-- Exports: fullmoon, invasion

local M = {}

local function make_entry(prefab, mode, label)
    return { prefab = prefab, mode = mode, label = label or prefab }
end

local function cycle_count(list, count)
    local out = {}
    for i = 1, count do
        out[i] = make_entry(list[((i - 1) % #list) + 1])
    end
    return out
end

--- Use the official pigman prefab. The spawn adapter applies the werebeast mode.
function M.fullmoon(prefab, mode)
    local function were()
        return make_entry(prefab, mode, "werepig")
    end
    return { { were(), were() }, { were() } }
end

--- Each wave starts at the first entry of the nonempty prefab list.
function M.invasion(prefabs)
    return {
        cycle_count(prefabs, 4),
        cycle_count(prefabs, 4),
    }
end

return M
