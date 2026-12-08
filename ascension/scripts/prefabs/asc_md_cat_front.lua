-- Main-authored visible physical crack front. No damage runs on the client.
local Palette = require("ascension.bosses.mutateddeerclops.m7_palette")
local Field = require("ascension.bosses.mutateddeerclops.m7_field")
local assets = {}
for _, name in ipairs(Palette.assets) do
    assets[#assets + 1] = Asset("ANIM", "anim/" .. name .. ".zip")
end
local function clear(inst)
    for _, v in pairs(inst._local_front or {}) do
        if v:IsValid() then
            v:Remove()
        end
    end
end
local function render(inst)
    local cx, _, cz = inst.Transform:GetWorldPosition()
    for i = 0, 95 do
        local angle = inst._angle:value() + (i % 48 + 0.5) * math.pi / 24
        local lead = i >= 48
        local radius = inst._radius:value() + (lead and 4.2 or 0)
        local x, z = cx + math.cos(angle) * radius, cz + math.sin(angle) * radius
        local v = inst._local_front[i]
        if radius > 0 and Field.Contains(x, z, cx, cz, 35, inst._angle:value(), inst._mask:value()) then
            if not v or not v:IsValid() then
                v = CreateEntity()
                v.entity:AddTransform()
                v.entity:AddAnimState()
                v:AddTag("FX")
                v:AddTag("NOCLICK")
                v:AddTag("asc_md_m7_visual")
                v.persists = false
                local spec = lead and Palette.ground[1] or Palette.shards[2]
                v.AnimState:SetBank(spec[2])
                v.AnimState:SetBuild(spec[1])
                v.AnimState:PlayAnimation(spec[3], true)
                v.AnimState:SetScale(lead and 0.65 or 0.85, lead and 0.65 or 0.85)
                v.AnimState:SetMultColour(0.8, 0.95, 1, lead and 0.35 or 0.9)
                v.AnimState:SetOrientation(ANIM_ORIENTATION.OnGround)
                v.AnimState:SetLayer(LAYER_WORLD_BACKGROUND)
                v.AnimState:SetSortOrder(3)
                inst._local_front[i] = v
            end
            v.Transform:SetPosition(x, 0, z)
        elseif v and v:IsValid() then
            v:Remove()
            inst._local_front[i] = nil
        end
    end
end
local function front()
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddNetwork()
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst:AddTag("asc_md_owned")
    inst.persists = false
    inst._radius = net_float(inst.GUID, "asc_md.front.radius", "mdfrontdirty")
    inst._angle = net_float(inst.GUID, "asc_md.front.angle", "mdfrontdirty")
    inst._mask = net_smallbyte(inst.GUID, "asc_md.front.mask", "mdfrontdirty")
    inst.entity:SetPristine()
    if not TheNet:IsDedicated() then
        inst._local_front = {}
        inst:ListenForEvent("mdfrontdirty", render)
        inst:ListenForEvent("onremove", clear)
        inst:DoTaskInTime(0, render)
    end
    if not TheWorld.ismastersim then
        return inst
    end
    function inst:SetFront(radius, angle, mask)
        self._angle:set(angle)
        self._mask:set(mask)
        self._radius:set(radius)
        if self._local_front then
            render(self)
        end
    end
    inst:DoTaskInTime(4, inst.Remove)
    return inst
end
return Prefab("asc_md_cat_front", front, assets)
