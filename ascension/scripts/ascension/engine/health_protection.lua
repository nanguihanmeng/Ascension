-- The native DoDelta redirect runs before both the invincibility and absorption flags.
local M = {}
local windows = setmetatable({}, { __mode = "k" })

function M.Begin(inst)
    if windows[inst] then
        windows[inst]()
    end
    local health = inst.components.health
    local previous_redirect, previous_setter = health.redirect, health.SetInvincible
    local previous_ban = inst.legiontag_ban_undefended
    local native_invincible = health.invincible
    local token = {}
    local active = true

    local function redirect(owner, amount, ...)
        if active and owner == inst and amount < 0 then
            return true
        end
        if previous_redirect then
            return previous_redirect(owner, amount, ...)
        end
    end

    local function setter(component, enabled)
        if active and component == health then
            native_invincible = enabled
            enabled = true
        end
        return previous_setter(component, enabled)
    end

    health.redirect = redirect
    health.SetInvincible = setter
    if not previous_ban then
        inst.legiontag_ban_undefended = token
    end
    previous_setter(health, true)

    local function release()
        if not active then
            return
        end
        active = false
        windows[inst] = nil
        if health.redirect == redirect then
            health.redirect = previous_redirect
        end
        if health.SetInvincible == setter then
            health.SetInvincible = previous_setter
        end
        if inst.legiontag_ban_undefended == token then
            inst.legiontag_ban_undefended = previous_ban
        end
        if health.invincible then
            health:SetInvincible(native_invincible == true)
        end
        inst:RemoveEventCallback("onremove", release)
    end

    windows[inst] = release
    inst:ListenForEvent("onremove", release)
    return release
end

return M
