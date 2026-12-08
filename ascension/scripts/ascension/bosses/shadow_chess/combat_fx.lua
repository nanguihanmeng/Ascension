local M = {}

function M.Emit(h, round, name, p, dx, dz)
    local live = round.sample_fx
    if not live then
        live = {}
        round.sample_fx = live
    end
    for i = #live, 1, -1 do
        if not live[i]:IsValid() then
            table.remove(live, i)
        end
    end
    if #live >= 9 then
        table.remove(live, 1):Remove()
    end
    local fx = h.effect(round, live, "sample_" .. name, p)
    if fx then
        fx._asc_chess_sample_name = name
        if dx then
            h.face(fx, dx, dz)
        end
    end
    return fx
end

function M.Clear(h, round)
    if round.sample_fx then
        h.clear(round.sample_fx)
    end
end

function M.EndFront(round, name)
    local live = round.sample_fx
    if not live then
        return
    end
    for i = #live, 1, -1 do
        if live[i]._asc_chess_sample_name == name then
            local fx = table.remove(live, i)
            if fx:IsValid() then
                fx:Remove()
            end
        end
    end
end

return M
