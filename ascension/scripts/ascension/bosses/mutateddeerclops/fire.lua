-- Main-authored native flame composition: fixed ground root, screen-upright
-- independent native tongues in one ANIM clip, no particle API or world-Y drift.
local G = rawget(_G, "GLOBAL") or _G
local M = {}
function M.attach(inst)
    if G.TheNet:IsDedicated() then
        return
    end
    local volume = G.CreateEntity()
    volume.entity:AddTransform()
    volume.entity:AddAnimState()
    volume.entity:SetParent(inst.entity)
    volume.entity:SetCanSleep(false)
    volume:AddTag("FX")
    volume:AddTag("NOCLICK")
    volume.persists = false
    volume.AnimState:SetBank("coldfire_fire")
    volume.AnimState:SetBuild("coldfire_fire")
    volume.AnimState:SetLayer(G.LAYER_WORLD_DEBUG)
    volume.AnimState:SetSortOrder(3)
    volume.AnimState:SetBloomEffectHandle("shaders/anim.ksh")
    volume.AnimState:SetFinalOffset(7)
    volume.AnimState:PlayAnimation("asc_md_firecolumn")
    volume.AnimState:SetMultColour(1, 1, 1, 0.8)
    local born = G.GetTime()
    local first = false
    local removed = false
    local task
    local frame = 0
    local function audit(event)
        local x, y, z = inst.Transform:GetWorldPosition()
        print("[ASC_MD_FIRE] " .. G.json.encode({
            event = event,
            source = inst.GUID,
            at = G.GetTime(),
            age = G.GetTime() - born,
            root = { x, y, z },
            local_volumes = volume:IsValid() and 1 or 0,
            animation_frame = frame,
            mode = "native-composed-flame-volume",
            maximum_tongues = 36,
        }))
    end
    audit("attach")
    inst:ListenForEvent("onremove", function()
        if removed then
            return
        end
        removed = true
        if task then
            task:Cancel()
        end
        if volume:IsValid() then
            volume:Remove()
        end
        audit("remove")
    end)
    task = inst:DoPeriodicTask(G.FRAMES, function()
        local t = G.GetTime() - born
        if removed or t < 0 then
            return
        end
        if t >= 0.65 or not volume:IsValid() then
            if volume:IsValid() then
                volume:Remove()
            end
            if task then
                task:Cancel()
            end
            return
        end
        frame = math.floor(volume.AnimState:GetCurrentAnimationTime() / G.FRAMES + 0.001)
        local rise = math.min(1, t / 0.09)
        local fade = math.min(1, math.max(0, (0.65 - t) / 0.12))
        inst.AnimState:SetScale(2.4 * (0.25 + 0.75 * rise), 0.85 * (0.3 + 0.7 * rise))
        inst.AnimState:SetMultColour(1, 1, 1, fade)
        volume.AnimState:SetMultColour(1, 1, 1, 0.8 * fade)
        if not first and t >= G.FRAMES then
            first = true
            audit("first-volume")
        end
    end, 0)
end
return M
