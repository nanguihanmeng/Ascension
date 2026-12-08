-- M2-only art. The controller owns all damage and the finite polar sweep.
local assets = {
    Asset("ANIM", "anim/minotaur/asc_mino_g2_sweep_ground.zip"),
    Asset("ANIM", "anim/ground_chunks_breaking.zip"),
    Asset("ANIM", "anim/rock_flintless.zip"),
    Asset("ANIM", "anim/minotaur/asc_mino_g2_wave.zip"),
}
local function base()
    local i = CreateEntity()
    i.entity:AddTransform()
    i.entity:AddAnimState()
    i.entity:AddNetwork()
    i:AddTag("FX")
    i:AddTag("NOCLICK")
    i.persists = false
    return i
end
local function crest()
    local i = base()
    i.AnimState:SetBank("rock_flintless")
    i.AnimState:SetBuild("rock_flintless")
    i.AnimState:PlayAnimation("asc_mino_g2_wave_crest")
    i.Transform:SetScale(0.45, 0.825, 0.45)
    -- Match the installed debris FX draw contract; avoid burying a pure art
    -- entity below grass/ground. This does not create collision or damage.
    i.AnimState:SetFinalOffset(3)
    i.entity:SetPristine()
    i:DoTaskInTime(0.08, function(v)
        local x, _, z = v.Transform:GetWorldPosition()
        print(
            "[ASC_M2_CREST_RESOURCE]",
            TheWorld.ismastersim and "server" or "client",
            v.GUID,
            x,
            z,
            v.AnimState:GetCurrentAnimationNumFrames(),
            v.AnimState:IsCurrentAnimation("asc_mino_g2_wave_crest")
        )
    end)
    if not TheWorld.ismastersim then
        return i
    end
    i:DoTaskInTime(1, i.Remove)
    return i
end
local function dust()
    local i = base()
    i.AnimState:SetBank("ground_breaking")
    i.AnimState:SetBuild("ground_chunks_breaking")
    i.AnimState:PlayAnimation("idle")
    i.Transform:SetScale(0.65, 0.5, 0.65)
    i.AnimState:SetFinalOffset(3)
    i.entity:SetPristine()
    if not TheWorld.ismastersim then
        return i
    end
    i:DoTaskInTime(1, i.Remove)
    return i
end
local function fn()
    -- Invisible, finite cast owner. Only independent native stone/debris parts
    -- render; no AnimState/ground outline on the wave owner at either client.
    local i = CreateEntity()
    i.entity:AddTransform()
    i.entity:AddNetwork()
    i:AddTag("FX")
    i:AddTag("NOCLICK")
    i.persists = false
    i.entity:SetPristine()
    if not TheWorld.ismastersim then
        return i
    end
    i._parts = {}
    i:ListenForEvent("onremove", function()
        for _, v in ipairs(i._parts) do
            if v:IsValid() then
                v:Remove()
            end
        end
    end)
    function i:StartWave(owner, cast, origin, axis)
        self._m2_owner = owner
        self._m2_cast = cast
        for _, r in ipairs({ 1.9, 3.1, 4.3, 5.5 }) do
            local v = SpawnPrefab("asc_mino_g2_sweep_crest")
            if not v then
                self:Remove()
                return false
            end
            v._m2_owner = owner
            v._m2_cast = cast
            v._radius = r
            self._parts[#self._parts + 1] = v
            local q = SpawnPrefab("asc_mino_g2_sweep_dust")
            if not q then
                self:Remove()
                return false
            end
            q._m2_owner = owner
            q._m2_cast = cast
            q._radius = r
            q._dust = true
            self._parts[#self._parts + 1] = q
        end
        self:AdvanceWave(origin, axis, axis)
        return true
    end
    function i:AdvanceWave(origin, angle, previous)
        -- Centre the visible crest over THIS damage slice, never the future fan.
        local a = (angle + previous) * 0.5
        local n = 0
        for _, v in ipairs(self._parts) do
            if v:IsValid() then
                n = n + 1
                v.Transform:SetPosition(
                    origin.x + v._radius * math.cos(a),
                    v._dust and 0.02 or 0.18,
                    origin.z + v._radius * math.sin(a)
                )
            end
        end
        return n
    end
    i:DoTaskInTime(5, i.Remove)
    return i
end
return Prefab("asc_mino_g2_sweep_fx", fn, assets),
    Prefab("asc_mino_g2_sweep_crest", crest, assets),
    Prefab("asc_mino_g2_sweep_dust", dust, assets)
