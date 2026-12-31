-- Module: ascension.bosses.moose.rain_placement
-- Responsibility: Plan the three ordered feather landing points on valid ground.
-- Context: server
-- Exports: plan

local M = {}
local POINT_COUNT = 3
local ALONG_SPACING = 0.7
local SIDE_SPACING = 1.05

--- The forward vector is normalized. Return nil as soon as a ground check fails.
function M.plan(x, z, u, v, distance, ground)
    local points = {}
    for index = 1, POINT_COUNT do
        local offset = index - 2
        local along = distance + offset * ALONG_SPACING
        local side = offset * SIDE_SPACING
        local px, pz = x + along * u - side * v, z + along * v + side * u
        if not ground(px, pz) then
            return nil
        end
        points[index] = { x = px, z = pz }
    end
    return points
end

return M
