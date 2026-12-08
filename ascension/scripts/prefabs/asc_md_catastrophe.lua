-- Main-owned fixed footprint, with native-art layers and no native prefab AI.
local Palette = require("ascension.bosses.mutateddeerclops.m7_palette")
local Visual = require("ascension.bosses.mutateddeerclops.m7_visual")
local assets = { Asset("ANIM", "anim/mutateddeerclops/asc_md_c1.zip"), Asset("ANIM", "anim/deerclops_mutated.zip") }
for _, name in ipairs(Palette.assets) do
    assets[#assets + 1] = Asset("ANIM", "anim/" .. name .. ".zip")
end
local function fn()
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddSoundEmitter()
    inst.entity:AddNetwork()
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst:AddTag("asc_md_owned")
    inst.persists = false
    inst._radius = net_float(inst.GUID, "asc_md_catastrophe.radius", "mdfielddirty")
    inst._angle = net_float(inst.GUID, "asc_md_catastrophe.angle", "mdfielddirty")
    inst._mask = net_smallbyte(inst.GUID, "asc_md_catastrophe.mask", "mdfielddirty")
    inst._pulse = net_tinybyte(inst.GUID, "asc_md_catastrophe.pulse", "mdpulsedirty")
    inst._boss = net_entity(inst.GUID, "asc_md_catastrophe.boss", "mdfielddirty")
    inst.entity:SetPristine()
    if not TheNet:IsDedicated() then
        Visual.Attach(inst)
    end
    if not TheWorld.ismastersim then
        return inst
    end
    function inst:SetField(radius, angle, mask)
        self._radius:set(radius)
        self._angle:set(angle)
        self._mask:set(mask)
        if self._asc_md_owner then
            self._boss:set(self._asc_md_owner)
        end
        if not TheNet:IsDedicated() then
            Visual.Render(self)
        end
    end
    function inst:Pulse(index, mask)
        self._mask:set(mask)
        self._pulse:set(index)
        self.SoundEmitter:PlaySound("dontstarve_DLC001/common/iceboulder_smash", nil, 0.9)
        if not TheNet:IsDedicated() then
            Visual.Pulse(self)
        end
    end
    inst:DoTaskInTime(24, inst.Remove)
    return inst
end
return Prefab("asc_md_catastrophe", fn, assets)
