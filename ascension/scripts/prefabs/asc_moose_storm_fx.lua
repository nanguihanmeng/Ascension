local function makeFx(name, bank, clip, loop)
    local assets = { Asset("ANIM", "anim/" .. bank .. ".zip") }
    return Prefab(name, function()
        local inst = CreateEntity()
        inst.entity:AddTransform()
        inst.entity:AddAnimState()
        inst.entity:AddNetwork()
        inst:AddTag("FX")
        inst:AddTag("NOCLICK")
        inst:AddTag("asc_moose_resource")
        inst.AnimState:SetBank(bank)
        inst.AnimState:SetBuild(bank)
        inst.AnimState:SetLightOverride(0.8)
        inst.AnimState:PlayAnimation(clip)
        if loop then
            inst.AnimState:PushAnimation(loop, true)
        end
        inst.entity:SetPristine()
        if not TheWorld.ismastersim then
            return inst
        end
        inst.persists = false
        return inst
    end, assets)
end

return makeFx("asc_moose_front", "tornado", "tornado_pre", "tornado_loop"),
    makeFx("asc_moose_bolt", "lightning", "anim")
