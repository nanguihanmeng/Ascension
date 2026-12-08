local V = {}

local function position(inst, p, y)
    inst.Transform:SetPosition(p.x, y or 0, p.z)
end

local function along(a, b, t)
    return { x = a.x + (b.x - a.x) * t, z = a.z + (b.z - a.z) * t }
end

function V.Body(inst, stage, mirror)
    inst.components.locomotor:StopMoving()
    inst.Physics:Stop()
    inst.AnimState:AddOverrideBuild("alterguardian_laser_hit_sparks_fx")
    local animation = "asc_stalker_m7_" .. stage .. (mirror and "_l" or "_r")
    inst.AnimState:PlayAnimation(animation)
    return animation
end

function V.WrapBody(inst)
    if inst:IsValid() then
        inst.AnimState:ClearOverrideBuild("alterguardian_laser_hit_sparks_fx")
    end
end

function V.PoseTime(inst)
    return inst.AnimState:GetCurrentAnimationTime() / FRAMES
end

function V.Spawn(register, name, p, y, lifespan)
    local fx = SpawnPrefab("asc_stalker_m7_" .. name)
    if not fx then
        return
    end
    if not register(fx) then
        fx:Remove()
        return
    end
    position(fx, p, y)
    if lifespan then
        fx:DoTaskInTime(lifespan, fx.Remove)
    end
    return fx
end

function V.Retire(fx, animation, limit)
    if not fx or not fx:IsValid() then
        return
    end
    fx.AnimState:PlayAnimation(animation)
    fx:ListenForEvent("animover", fx.Remove)
    fx:DoTaskInTime(limit, fx.Remove)
end

function V.StandWarp(inst, register, palm, near_bone, far_bone, full)
    local rows = {}
    for i = 1, 4 do
        local progress = i / 5
        local p = along(near_bone, far_bone, progress)
        local bone = V.Spawn(register, full and "obelisk" or "warp", p)
        if bone then
            bone.AnimState:SetScale(0.58, full and 0.51 or 0.68)
            bone.AnimState:SetLightOverride(0.56)
            rows[#rows + 1] = { entity = bone, progress = progress }
        end
        if i >= 2 then
            local mark = V.Spawn(register, "sigil", p, 0, 1.36)
            if mark then
                mark.AnimState:SetMultColour(0.91, 0.78, 1, 0.62)
            end
        end
    end
    for _, p in ipairs({ palm, along(near_bone, far_bone, 0.28), along(near_bone, far_bone, 0.58) }) do
        V.Spawn(register, "impact", p, 0, 0.8)
    end
    V.Spawn(register, "sparks", palm, 0.1, 0.38)
    inst.SoundEmitter:PlaySound("dontstarve/creatures/together/stalker/bone_drop")
    return rows
end

function V.MoveFront(front, core, shadow, from, to, progress)
    local p = along(from, to, progress)
    position(front, p)
    if core and core:IsValid() then
        position(core, p, 1.06)
    end
    if shadow and shadow:IsValid() then
        position(shadow, p)
    end
end

function V.ClearWake(rows, register, from, to, previous, progress, full)
    for _, row in ipairs(rows) do
        if not row.cleared and row.progress <= progress and row.entity:IsValid() then
            row.cleared = true
            if full then
                V.Retire(row.entity, "asc_stalker_m7_obelisk_sink", 0.62)
            else
                row.entity:Remove()
            end
        end
    end
    local current = math.floor(progress * 6)
    if current > math.floor(previous * 6) then
        local p = along(from, to, previous)
        V.Spawn(register, "feather", p, 0.18, 0.49)
    end
end

function V.ArmCurtain(inst, register, curtain, full)
    if not full then
        V.Spawn(register, "hinge", curtain.from, 0, 2.25)
    end
    V.Spawn(register, "sparks", curtain.from, 0.65, 0.46)
    for i = 1, 3 do
        local mark = V.Spawn(register, "sigil", along(curtain.from, curtain.to, i / 3), 0, 2.15)
        if mark then
            mark.AnimState:SetMultColour(0.82, 0.76, 0.96, 0.62)
        end
    end
    inst.SoundEmitter:PlaySound("dontstarve/creatures/together/stalker/bone_drop")
end

function V.MoveCurtain(edge, from, to, progress)
    position(edge, along(from, to, progress), 0.95 * (1 - progress))
end

function V.CurtainImpact(inst, register, curtain, full)
    for i = 0, 5 do
        local p = along(curtain.from, curtain.to, i / 5)
        if not full then
            V.Spawn(register, "seam", p, 0, 0.79)
        end
        local smoke = V.Spawn(register, "afterfire", p, 0, 0.44)
        if smoke then
            smoke.AnimState:SetMultColour(0.47, 0.32, 0.67, 0.56)
        end
        if i % 2 == 0 then
            V.Spawn(register, "impact", p, 0, 0.61)
        end
        if full and i % 2 == 1 then
            V.Spawn(register, "ichor_fan", p, 0.08, 0.78)
        end
    end
    if full then
        V.Spawn(register, "ink_stain", curtain.to, 0, 1.50)
    end
    inst.SoundEmitter:PlaySound("dontstarve/creatures/together/stalker/bone_drop")
end

function V.Tear(inst, register, p, exit, full)
    local dx, dz = exit.x - p.x, exit.z - p.z
    local len = math.sqrt(dx * dx + dz * dz)
    if len == 0 then
        return
    end
    local lateral = { x = -dz / len, z = dx / len }
    V.Spawn(register, "sparks", p, 0.3, 0.38)
    for _, side in ipairs({ -1, 1 }) do
        local lip = { x = p.x + lateral.x * side * 1.75, z = p.z + lateral.z * side * 1.75 }
        local prefix = full and "full_lip_" or "lip_"
        V.Spawn(register, prefix .. (side < 0 and "l" or "r"), lip, 0, 1.08)
        if not full then
            V.Spawn(register, "seam", lip)
        end
        V.Spawn(register, "afterfire", lip, 0.05, 0.77)
        local end_lip = { x = lip.x + dx * 0.28, z = lip.z + dz * 0.28 }
        V.Spawn(register, "tear", end_lip, 0.1, 1.1)
        V.Spawn(register, "feather", end_lip, 0.9, 0.85)
    end
    inst.SoundEmitter:PlaySound("dontstarve/creatures/together/stalker/arm")
end

return V
