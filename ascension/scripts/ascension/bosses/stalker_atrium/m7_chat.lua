local UIAnim = require("widgets/uianim")
local M = {}
local messages = setmetatable({}, { __mode = "k" })
local last_flash = 2.2
local flash_length = 0.85

function M.Bind(line)
    local history = ChatHistory
    local chatter, generate = history.OnChatterMessage, history.GenerateChatMessage
    history.OnChatterMessage = function(self, inst, name_colour, message, colour, icon, background, priority, silent)
        if inst.prefab == "stalker_atrium" and message == line and icon == "npcchatflair_stalker" then
            silent = false
        end
        return chatter(self, inst, name_colour, message, colour, icon, background, priority, silent)
    end
    history.GenerateChatMessage = function(self, kind, ...)
        local message = generate(self, kind, ...)
        if
            kind == ChatTypes.ChatterMessage
            and message.message == line
            and message.icondata == "npcchatflair_stalker"
        then
            messages[message] = GetStaticTime()
        end
        return message
    end
end

local function rune(row, key, clip)
    local icon = row[key]
    if not icon then
        icon = row.root:AddChild(UIAnim())
        icon:SetClickable(false)
        icon:SetScale(0.085)
        local anim = icon:GetAnimState()
        anim:SetBank("archive_rune")
        anim:SetBuild("archive_runes")
        anim:PlayAnimation(clip, true)
        row[key] = icon
    end
    return icon
end

local function pulse(icon, alpha, age)
    local flash = age >= 0 and age < flash_length and math.sin(age * 18) ^ 2 or 0
    icon:GetAnimState():SetMultColour(1, 0.26 + flash * 0.4, 0.54 + flash * 0.4, alpha * (0.65 + 0.35 * flash))
end

function M.Attach(row)
    local set_data, update_alpha = row.SetChatData, row.UpdateAlpha
    local first, last, bound, alpha, running
    local function refresh()
        if not bound then
            return
        end
        local age = GetStaticTime() - messages[bound]
        if first then
            pulse(first, alpha, age)
        end
        if last then
            pulse(last, alpha, age - last_flash)
        end
        if alpha > 0 and age < last_flash + flash_length then
            if not running then
                row:StartUpdating()
                running = true
            end
        elseif running then
            row:StopUpdating()
            running = nil
        end
    end
    row.OnUpdate = refresh
    row.UpdateAlpha = function(self, value)
        update_alpha(self, value)
        alpha = value
        refresh()
    end
    row.SetChatData = function(self, kind, value, fragment, colour, sender, ...)
        set_data(self, kind, value, fragment, colour, sender, ...)
        if first then
            first:Hide()
        end
        if last then
            last:Hide()
        end
        if running then
            self:StopUpdating()
            running = nil
        end
        first, last, bound, alpha = nil, nil, nil, value
        local index = self.history_index
        local message = kind == ChatTypes.ChatterMessage and index and ChatHistory:GetChatMessageAtIndex(index)
        if value <= 0 or not message or not messages[message] or not fragment or fragment == "" then
            return
        end
        bound = message
        local width = self.message:GetRegionSize()
        local start = -290
        if sender then
            first = rune(self, "asc_rune_first", "idle2")
            start = -262
            self.message:SetPosition(width * 0.5 + start, 0)
            first:SetPosition(-278, -5)
            first:Show()
        end
        local trimmed = fragment:gsub("%s+$", "")
        if #trimmed > 0 and message.message:sub(-#trimmed) == trimmed then
            last = rune(self, "asc_rune_last", "idle3")
            last:SetPosition(start + width + 16, -5)
            last:Show()
        end
        refresh()
    end
end

return M
