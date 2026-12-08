local geo = require("ascension.bosses.shadow_chess.geometry")
local M = {}
local VIOLET = { 0.68, 0.27, 0.93 }
local PEARL = { 0.73, 0.58, 0.96 }
local RUBY = { 0.82, 0.21, 0.56 }

local function paint(fx, scale, colour, opacity, glow)
    if fx == nil then
        return
    end
    fx.Transform:SetScale(scale, scale, scale)
    fx.AnimState:SetMultColour(colour[1], colour[2], colour[3], opacity)
    fx.AnimState:SetAddColour(colour[1] * glow, colour[2] * glow, colour[3] * glow, 0)
    return fx
end

local function add(h, round, list, name, point, scale, colour, opacity, glow, dx, dz)
    local fx = paint(h.effect(round, list, name, point), scale, colour, opacity, glow)
    if fx and dx then
        h.face(fx, dx, dz)
    end
    return fx
end

function M.New(round)
    round.show = { bishop = {}, rook = {}, wake = {}, aftermath = {} }
end

function M.Forecast(h, round)
    local p, list = round.plan, round.show.bishop
    local shore = add(h, round, list, "rift", p.b, 0.54, VIOLET, 0.8, 0.24)
    add(h, round, list, "vortex", p.a, 0.72, VIOLET, 0.85, 0.22, p.dx, p.dz)
    return shore
end

function M.Lock(h, round)
    local p, list = round.plan, round.show.bishop
    for side = -1, 1, 2 do
        local wing = geo.Offset(p.a, p.nx, p.nz, side * 1.05)
        add(h, round, list, "ink", wing, 0.8, VIOLET, 0.9, 0.2, p.dx, p.dz)
        add(h, round, list, "blackflame", wing, 0.76, RUBY, 0.88, 0.20)
    end
end

function M.Release(h, round, head)
    h.clear(round.show.bishop)
    paint(head, 1.06, PEARL, 1, 0.64)
    round.show.spark = add(h, round, round.show.bishop, "spark", round.plan.a, 0.72, VIOLET, 0.92, 0.35)
    round.show.next_plume = 0
end

local function trim(list)
    for index = #list, 1, -1 do
        if not list[index]:IsValid() then
            table.remove(list, index)
        end
    end
end

function M.Front(h, round, point)
    local show = round.show
    if show.spark and show.spark:IsValid() then
        show.spark.Transform:SetPosition(point.x, 0, point.z)
    end
    if GetTime() < show.next_plume then
        return
    end
    show.next_plume = GetTime() + 0.12
    trim(show.wake)
    if #show.wake < 3 then
        add(h, round, show.wake, "plume", point, 0.59, VIOLET, 0.39, 0.10)
    end
end

function M.EndFront(h, round)
    h.clear(round.show.bishop)
    h.clear(round.show.wake)
    round.show.spark = nil
end

function M.Shore(h, round, marker, point)
    local list = round.shorefx
    paint(marker, 1.10, PEARL, 0.93, 0.45)
    add(h, round, list, "rift_close", point, 0.7, VIOLET, 0.88, 0.32)
    add(h, round, list, "impact", point, 0.76, PEARL, 0.92, 0.3)
end

local function outside(round, point, offset)
    local p = round.lip
    return geo.Offset(point, p.nx, p.nz, p.side * offset)
end

function M.Shoulder(h, round)
    local p, list = round.lip, round.show.rook
    local side = outside(round, p.a, 0.50)
    local mark = add(h, round, list, "crack", side, 0.75, VIOLET, 0.98, 0.29, p.dx, p.dz)
    add(h, round, list, "vortex", side, 0.65, PEARL, 0.79, 0.27, p.dx, p.dz)
    add(h, round, list, "ink", outside(round, p.a, 1.15), 0.82, VIOLET, 0.78, 0.26)
    return mark
end

function M.Rush(h, round)
    h.clear(round.show.rook)
    local p = round.lip
    add(h, round, round.show.rook, "shatter", outside(round, p.a, 0.94), 0.86, RUBY, 0.86, 0.3)
    round.show.next_ink = 0
end

function M.Lip(h, round, point)
    local show, p = round.show, round.lip
    if GetTime() < show.next_ink then
        return
    end
    show.next_ink = GetTime() + 0.12
    trim(show.rook)
    if #show.rook <= 9 then
        add(h, round, show.rook, "outer_spray", outside(round, point, 0.52), 0.57, PEARL, 0.93, 0.47, p.dx, p.dz)
        add(h, round, show.rook, "blackflame", outside(round, point, 1.05), 0.78, RUBY, 0.92, 0.32)
    end
end

function M.Brake(h, round, point)
    local stop = outside(round, point, 1.05)
    local list = round.show.aftermath
    local stones = add(h, round, list, "stone", outside(round, point, 1.85), 0.86, VIOLET, 0.9, 0.27)
    if stones then
        stones.Transform:SetScale(0.86, 0.48, 0.86)
    end
    add(h, round, list, "impact", stop, 0.95, PEARL, 0.91, 0.36)
    add(h, round, list, "rift_close", stop, 0.64, RUBY, 0.8, 0.23)
end

function M.EndRook(h, round)
    h.clear(round.show.rook)
end

function M.Clear(h, round)
    M.EndFront(h, round)
    M.EndRook(h, round)
    h.clear(round.show.aftermath)
end

return M
