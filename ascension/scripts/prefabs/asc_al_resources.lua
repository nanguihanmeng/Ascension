-- Original resource objects: native artwork, bounded ownership, no native
-- environment destruction, item launch, glass conversion, loot or extra damage.
local assets = {
    Asset("ANIM", "anim/sand_block.zip"),
    Asset("ANIM", "anim/sand_spike.zip"),
    Asset("ANIM", "anim/sand_splash_fx.zip"),
    Asset("ANIM", "anim/cavein_boulder.zip"),
    Asset("ANIM", "anim/swap_cavein_boulder.zip"),
    Asset("ANIM", "anim/cavein_dust_fx.zip"),
    Asset("ANIM", "anim/antlion_sinkhole.zip"),
}
local function visual(bank, build, animation)
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddAnimState()
    inst.entity:AddSoundEmitter()
    inst.entity:AddNetwork()
    inst.AnimState:SetBank(bank)
    inst.AnimState:SetBuild(build)
    inst.AnimState:PlayAnimation(animation)
    inst:AddTag("asc_al_resource")
    inst.persists = false
    return inst
end
local function finish(inst, animation)
    if inst._asc_al_closed then
        return
    end
    inst._asc_al_closed = true
    if inst.Physics then
        inst.Physics:SetActive(false)
    end
    inst:AddTag("NOCLICK")
    inst:AddTag("notarget")
    inst.AnimState:SetLayer(LAYER_WORLD)
    inst.AnimState:SetSortOrder(0)
    inst.AnimState:PlayAnimation(animation)
    inst:ListenForEvent("animover", inst.Remove)
    inst:DoTaskInTime(1.1, inst.Remove)
end
local function bankfn()
    local inst = visual("sand_block", "sand_block", "block_pre")
    inst.AnimState:SetScale(0.65, 0.65)
    inst.AnimState:OverrideSymbol("sand_splash", "sand_splash_fx", "sand_splash")
    MakeObstaclePhysics(inst, 0.72)
    inst.Physics:SetActive(false)
    inst.AnimState:SetLayer(LAYER_BACKGROUND)
    inst.AnimState:SetSortOrder(3)
    inst:AddTag("stone")
    inst:AddTag("object")
    inst:AddTag("groundspike")
    inst:AddTag("notarget")
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end
    inst:AddComponent("inspectable")
    inst:AddComponent("health")
    inst:AddComponent("combat")
    inst.components.health:SetMaxHealth(68)
    inst.components.health.nofadeout = true
    inst.components.health.canheal = false
    inst.components.health:SetInvincible(true)
    inst.components.combat:SetDefaultDamage(0)
    inst.Raise = function(self)
        if self._asc_al_closed then
            return false
        end
        self.AnimState:SetLayer(LAYER_WORLD)
        self.AnimState:SetSortOrder(0)
        self.AnimState:PlayAnimation("block_pst")
        self.SoundEmitter:PlaySound("dontstarve/creatures/together/antlion/sfx/block")
        self:DoTaskInTime(2 * FRAMES, function()
            if self._asc_al_closed then
                return
            end
            if self._asc_al_can_activate and not self._asc_al_can_activate(self) then
                self:Close()
                return
            end
            self.Physics:SetActive(true)
            self:RemoveTag("notarget")
            self.components.health:SetInvincible(false)
            self._asc_al_ready = true
            if self._asc_al_activated then
                self._asc_al_activated(self)
            end
        end)
        return true
    end
    inst.Close = function(self)
        finish(self, "block_break")
    end
    inst:ListenForEvent("animover", function(self)
        if not self._asc_al_closed then
            if self._asc_al_ready then
                self.AnimState:PlayAnimation("block", true)
            else
                self.AnimState:PlayAnimation("block_pre")
            end
        end
    end)
    inst:ListenForEvent("attacked", function(self)
        if not self._asc_al_closed and not self.components.health:IsDead() then
            self.AnimState:PlayAnimation("block_hit")
        end
    end)
    inst:ListenForEvent("death", function(self)
        if self._asc_al_broken then
            self._asc_al_broken(self)
        end
        self:Close()
    end)
    inst:DoTaskInTime(14, function(self)
        self:Close()
    end)
    return inst
end
local function fxfn(kind)
    return function()
        local inst
        if kind == "ridge" or kind == "short" then
            local prefix = kind == "short" and "short" or "med"
            inst = visual("sand_spike", "sand_spike", prefix .. "_pre")
            inst._asc_al_anim_prefix = prefix
            inst.AnimState:SetScale(0.8, 0.8)
            inst.AnimState:OverrideSymbol("sand_splash", "sand_splash_fx", "sand_splash")
            inst.AnimState:SetLayer(LAYER_BACKGROUND)
            inst.AnimState:SetSortOrder(3)
        elseif kind == "fall" then
            inst = visual("cavein_boulder", "swap_cavein_boulder", "idle_raised")
        else
            inst = visual("cavein_dust_fx", "cavein_dust_fx", "dust_low")
        end
        inst:AddTag("FX")
        inst:AddTag("NOCLICK")
        inst.entity:SetPristine()
        if not TheWorld.ismastersim then
            return inst
        end
        inst.Break = function(self)
            if kind == "ridge" or kind == "short" then
                finish(self, self._asc_al_anim_prefix .. "_break")
            else
                self:Remove()
            end
        end
        inst:DoTaskInTime(kind == "dust" and 1.7 or 8, inst.Remove)
        return inst
    end
end
local function bedfn()
    local inst = visual("sinkhole", "antlion_sinkhole", "idle")
    inst.Transform:SetEightFaced()
    inst.AnimState:SetOrientation(ANIM_ORIENTATION.OnGround)
    inst.AnimState:SetLayer(LAYER_BACKGROUND)
    inst.AnimState:SetSortOrder(2)
    inst.AnimState:SetScale(0.38, 0.38)
    inst.AnimState:OverrideSymbol("cracks1", "antlion_sinkhole", "cracks_pre1")
    inst:AddTag("object")
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end
    inst:AddComponent("inspectable")
    inst:AddComponent("health")
    inst:AddComponent("combat")
    inst.components.health:SetMaxHealth(68)
    inst.components.health.nofadeout = true
    inst.components.health.canheal = false
    inst.components.combat:SetDefaultDamage(0)
    inst._asc_al_ready = true
    inst.Close = function(self)
        if self._asc_al_closed then
            return
        end
        self._asc_al_closed = true
        self:AddTag("NOCLICK")
        self:AddTag("notarget")
        local started = GetTime()
        local fading
        fading = self:DoPeriodicTask(FRAMES, function()
            local alpha = math.max(0, 1 - (GetTime() - started) / 0.4)
            self.AnimState:SetMultColour(1, 1, 1, alpha)
            if alpha <= 0 then
                fading:Cancel()
                self:Remove()
            end
        end)
    end
    inst:ListenForEvent("death", function(self)
        if self._asc_al_broken then
            self._asc_al_broken(self)
        end
        self:Close()
    end)
    inst:DoTaskInTime(14, function(self)
        self:Close()
    end)
    return inst
end
local function rockfn()
    local inst = visual("cavein_boulder", "swap_cavein_boulder", "idle")
    inst.AnimState:SetScale(0.65, 0.65)
    inst.AnimState:PlayAnimation("idle", true)
    inst:AddTag("object")
    inst:AddTag("stone")
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then
        return inst
    end
    inst:AddComponent("inspectable")
    inst:AddComponent("health")
    inst:AddComponent("combat")
    inst.components.health:SetMaxHealth(68)
    inst.components.health.nofadeout = true
    inst.components.health.canheal = false
    inst.components.combat:SetDefaultDamage(0)
    inst._asc_al_ready = true
    inst.Close = function(self)
        if self._asc_al_closed then
            return
        end
        self._asc_al_closed = true
        self:AddTag("NOCLICK")
        self:AddTag("notarget")
        local started = GetTime()
        local fading
        fading = self:DoPeriodicTask(FRAMES, function()
            local alpha = math.max(0, 1 - (GetTime() - started) / 0.4)
            self.AnimState:SetMultColour(1, 1, 1, alpha)
            if alpha <= 0 then
                fading:Cancel()
                self:Remove()
            end
        end)
    end
    inst:ListenForEvent("attacked", function(self)
        if self._asc_al_closed then
            return
        end
        self.AnimState:PlayAnimation("wobble_less")
        self:DoTaskInTime(10 * FRAMES, function()
            if not self._asc_al_closed then
                self.AnimState:PlayAnimation(self._asc_al_unloading and "wobble_less" or "idle", true)
            end
        end)
    end)
    inst:ListenForEvent("death", function(self)
        if self._asc_al_broken then
            self._asc_al_broken(self)
        end
        self:Close()
    end)
    inst:DoTaskInTime(14, function(self)
        self:Close()
    end)
    return inst
end
return Prefab("asc_al_bank", bankfn, assets),
    Prefab("asc_al_ridge", fxfn("ridge"), assets),
    Prefab("asc_al_fall", fxfn("fall"), assets),
    Prefab("asc_al_dust", fxfn("dust"), assets),
    Prefab("asc_al_short", fxfn("short"), assets),
    Prefab("asc_al_bed", bedfn, assets),
    Prefab("asc_al_rock", rockfn, assets)
