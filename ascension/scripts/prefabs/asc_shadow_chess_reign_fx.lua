local assets = {
    Asset("ANIM", "anim/forcefield.zip"),
    Asset("ANIM", "anim/antlion_sinkhole.zip"),
    Asset("ANIM", "anim/shadow_pillar_fx.zip"),
    Asset("ANIM", "anim/shadowrift_portal.zip"),
    Asset("ANIM", "anim/shadow_bishop_fx.zip"),
    Asset("ANIM", "anim/shadow_fire_fx.zip"),
    Asset("ANIM", "anim/cavein_debris_fx.zip"),
    Asset("ANIM", "anim/statue_ruins_fx.zip"),
    Asset("ANIM", "anim/nightmare_crack_ruins_fx.zip"),
    Asset("ANIM", "anim/shadow_thrall_projectile_fx.zip"),
    Asset("ANIM", "anim/ground_chunks_breaking.zip"),
    Asset("ANIM", "anim/daywalker_swipe_fx.zip"),
    Asset("ANIM", "anim/shadow_breath.zip"),
    Asset("ATLAS", "images/global.xml"),
    Asset("ATLAS", "images/overlays_moonstorm.xml"),
}

local function base()
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddNetwork()
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst:AddTag("asc_shadow_chess_fx")
    inst.entity:SetCanSleep(false)
    return inst
end

local function native_shape(name, bank, clip, lifetime, ground, build, loop)
    return Prefab("asc_reign_" .. name, function()
        local inst = base()
        inst.entity:AddAnimState()
        inst.entity:AddSoundEmitter()
        inst.AnimState:SetBank(bank)
        inst.AnimState:SetBuild(build or bank)
        inst.AnimState:PlayAnimation(clip, loop == true)
        if ground then
            inst.AnimState:SetOrientation(ANIM_ORIENTATION.OnGround)
            inst.AnimState:SetLayer(LAYER_BACKGROUND)
            inst.AnimState:SetSortOrder(3)
        else
            inst.AnimState:SetFinalOffset(1)
        end
        inst.AnimState:SetLightOverride(0.78)
        inst.entity:SetPristine()
        if not TheWorld.ismastersim then
            return inst
        end
        inst.persists = false
        if name == "sink" then
            inst:AddComponent("unevenground")
            inst.components.unevenground.radius = 2.85
        end
        inst:DoTaskInTime(lifetime, inst.Remove)
        return inst
    end, assets)
end

local function overlay()
    local inst = base()
    local owner = net_entity(inst.GUID, "asc_reign_veil.owner", "asc_reign_veil_dirty")
    local probe, fade
    local function clear()
        if probe then
            probe:Cancel()
            probe = nil
        end
        if fade then
            fade:Cancel()
            fade = nil
        end
        if inst._veil then
            inst._veil:Kill()
            inst._veil = nil
        end
        if inst._smoke then
            inst._smoke:Kill()
            inst._smoke = nil
        end
    end
    local function show()
        local player = owner:value()
        if inst._shown or player == nil or player ~= ThePlayer or not player.HUD or not player.HUD.controls then
            return
        end
        inst._shown = true
        if probe then
            probe:Cancel()
            probe = nil
        end
        local Image = require("widgets/image")
        local function layer(atlas, texture)
            local widget = player.HUD.controls:AddChild(Image(atlas, texture))
            widget:SetVRegPoint(ANCHOR_MIDDLE)
            widget:SetHRegPoint(ANCHOR_MIDDLE)
            widget:SetVAnchor(ANCHOR_MIDDLE)
            widget:SetHAnchor(ANCHOR_MIDDLE)
            widget:SetScaleMode(SCALEMODE_FILLSCREEN)
            widget:SetClickable(false)
            widget:MoveToFront()
            return widget
        end
        inst._veil = layer("images/global.xml", "square.tex")
        inst._smoke = layer("images/overlays_moonstorm.xml", "moonstorm.tex")
        inst._veil:SetTint(0.018, 0.008, 0.035, 0.74)
        inst._smoke:SetTint(0.08, 0.035, 0.19, 0.92)
        local at = GetTime()
        fade = inst:DoPeriodicTask(FRAMES, function()
            local t = GetTime() - at
            if t >= 0.85 then
                clear()
                return
            end
            local remaining = math.min(1, (0.85 - t) / 0.62)
            inst._veil:SetTint(0.018, 0.008, 0.035, 0.74 * remaining)
            inst._smoke:SetTint(0.08, 0.035, 0.19, 0.92 * remaining)
        end)
    end
    inst:ListenForEvent("onremove", clear)
    inst:ListenForEvent("asc_reign_veil_dirty", show)
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        probe = inst:DoPeriodicTask(2 * FRAMES, show, 0)
        return inst
    end
    inst.SetOwner = function(_, player)
        owner:set(player)
        show()
    end
    inst.persists = false
    inst:DoTaskInTime(1, inst.Remove)
    return inst
end

return native_shape("sink", "sinkhole", "idle", 4.25, true, "antlion_sinkhole", true),
    native_shape("pillar", "shadow_pillar_fx", "pre", 1.25, true),
    native_shape("rift", "shadowrift_portal", "stage_2_pre", 1.35, true),
    native_shape("feathers", "shadow_bishop_fx", "feather_loop", 1.55),
    native_shape("flame", "shadow_fire_fx", "anim2", 1.35),
    native_shape("rock", "cavein_debris_fx", "anim", 0.85),
    native_shape("debris", "statue_ruins_fx", "transform_nightmare", 1.2),
    native_shape("riftcrack", "nightmare_crack_ruins_fx", "open_1", 1.3, true),
    native_shape("impact", "shadow_thrall_projectile_fx", "projectile_impact", 0.66),
    native_shape("fall", "ground_breaking", "idle", 0.7, false, "ground_chunks_breaking"),
    native_shape("swipe", "daywalker_swipe_fx", "atk1", 0.65),
    native_shape("ink", "shadow_breath", "idle2", 0.73),
    Prefab("asc_reign_veil", overlay, assets)
