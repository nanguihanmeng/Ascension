-- One server-side health allocation per owned column. No combat or visual policy.
local G = rawget(_G, "GLOBAL") or _G
local M = {}

local function finite(v)
    return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function object(v)
    return type(v) == "table" or type(v) == "userdata"
end

local function valid(v)
    return object(v) and type(v.IsValid) == "function" and v:IsValid()
end

local function live_health(v)
    if not valid(v) or not object(v.components) then
        return nil
    end
    local h = v.components.health
    if
        not object(h)
        or type(h.IsDead) ~= "function"
        or not finite(h.currenthealth)
        or h.currenthealth <= 0
        or not finite(h.maxhealth)
        or h.maxhealth <= 0
        or h:IsDead()
    then
        return nil
    end
    return h
end

local function living_players()
    local count = 0
    local seen, guids = {}, {}
    for _, player in pairs(type(G.AllPlayers) == "table" and G.AllPlayers or {}) do
        if
            valid(player)
            and not seen[player]
            and type(player.HasTag) == "function"
            and player:HasTag("player")
            and not player:HasTag("playerghost")
            and not player:HasTag("INLIMBO")
            and not (type(player.IsInLimbo) == "function" and player:IsInLimbo())
            and live_health(player)
        then
            seen[player] = true
            local guid = player.GUID
            if not finite(guid) or guid <= 0 or not guids[guid] then
                count = count + 1
                if finite(guid) and guid > 0 then
                    guids[guid] = true
                end
            end
        end
    end
    return math.max(1, count)
end

function M.Configure(column, owner)
    if not G.TheWorld or not G.TheWorld.ismastersim then
        return nil, "not-master-sim"
    end
    if not valid(column) then
        return nil, "invalid-column"
    end
    if not valid(owner) or not finite(owner.GUID) or owner.GUID <= 0 then
        return nil, "invalid-owner"
    end
    local previous = column._asc_md_column_health
    if previous then
        if column._asc_md_column_health_owner ~= owner then
            return nil, "different-owner"
        end
        -- A damaged/dead column, changed player roster, or changed Boss health
        -- must never turn repeated ownership into another SetMaxHealth call.
        return previous
    end
    local health = live_health(column)
    if not health or type(health.SetMaxHealth) ~= "function" then
        return nil, "invalid-column-health"
    end
    local bosshealth = live_health(owner)
    if not bosshealth then
        return nil, "invalid-owner-health"
    end
    local players = living_players()
    local amount = 0.05 * bosshealth.maxhealth + 68 * players
    if not finite(amount) or amount <= 0 then
        return nil, "invalid-health-result"
    end
    local snapshot =
        { boss_guid = owner.GUID, boss_maxhealth = bosshealth.maxhealth, players = players, maxhealth = amount }
    -- All input checks precede the only mutating health call.
    health:SetMaxHealth(amount)
    column._asc_md_column_health_owner = owner
    column._asc_md_column_health = snapshot
    return snapshot
end

function M.IsDamaged(column)
    local health = live_health(column)
    return health ~= nil and health.currenthealth < health.maxhealth
end

return M
