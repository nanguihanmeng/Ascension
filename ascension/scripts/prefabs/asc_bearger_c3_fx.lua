-- Pure presentation objects. Combat, physics and world work stay out of FX.
local assets = {
    Asset("ANIM", "anim/bearger_ring_fx.zip"),
    Asset("ANIM", "anim/bearger_ground_fx.zip"),
    Asset("ANIM", "anim/ground_chunks_breaking.zip"),
    Asset("ANIM", "anim/rock.zip"),
    Asset("ANIM", "anim/bearger/asc_bearger_c1.zip"),
    Asset("ANIM", "anim/bearger/asc_bearger_c3.zip"),
}
local function make(bank, build, anim, ttl, ground)
    return function()
        local i = CreateEntity()
        i.entity:AddTransform()
        i.entity:AddAnimState()
        i.entity:AddNetwork()
        i:AddTag("FX")
        i:AddTag("NOCLICK")
        i.persists = false
        i.AnimState:SetBank(bank)
        i.AnimState:SetBuild(build)
        i.AnimState:PlayAnimation(anim)
        if bank == "rock" then
            i.AnimState:SetScale(1, 1)
            i.AnimState:SetAddColour(0.055, 0.035, 0.015, 0)
            i.AnimState:SetFinalOffset(1)
            i.entity:AddDynamicShadow()
            i.DynamicShadow:SetSize(1.65, 0.55)
        end

        i:DoTaskInTime(0.12, function(v)
            if v:IsValid() then
                local x, y, z = v.Transform:GetWorldPosition()
                print(
                    "[ASC_BEARGER_C3_FX_LOAD]",
                    TheWorld.ismastersim and "server" or "client",
                    bank,
                    anim,
                    x,
                    y,
                    z,
                    v.AnimState:GetCurrentAnimationFrame(),
                    v.AnimState:GetCurrentAnimationLength()
                )
            end
        end)
        if ground then
            i.AnimState:SetOrientation(ANIM_ORIENTATION.OnGround)
            i.AnimState:SetLayer(LAYER_BACKGROUND)
            i.AnimState:SetSortOrder(3)
        end
        i.entity:SetPristine()
        if not TheWorld.ismastersim then
            return i
        end
        i:DoTaskInTime(ttl, i.Remove)
        return i
    end
end
return Prefab(
    "asc_bearger_c3_ring",
    make("bearger_ring_fx", "bearger_ring_fx", "asc_bearger_c3_air", 0.65, true),
    assets
),
    Prefab("asc_bearger_c3_heave", make("rock", "rock", "asc_bearger_slam_heave", 0.65, false), assets),
    Prefab("asc_bearger_c3_chunks", make("ground_breaking", "ground_chunks_breaking", "idle", 0.55, false), assets),
    Prefab("asc_bearger_c3_dust", make("bearger_ground_fx", "bearger_ground_fx", "idle", 0.5, false), assets)
