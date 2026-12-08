return {
    cooldown = 14,
    stone_distance = 8,
    stone_angles = { -50, 30, 60 }, -- fixed fan, in degrees from initial player axis
    stone_radius = 0.8,
    stone_work = 3,
    stone_ttl = 16,
    lift_release_frame = 24,
    flight_seconds = 0.8,
    pre_seconds = 3.3, -- two hoof scrapes, weight transfer, visible launch loading
    lock_seconds = 1.9,
    identity_reveal_seconds = 0.8, -- fan release; filled vs hollow ground imprint
    nominal_lock_seconds = 3.5, -- 48-frame M3 + 57-frame aim
    nominal_charge_seconds = 4.9,
    accelerate_seconds = 0.45,
    brake_seconds = 0.45,
    recovery_seconds = 1.5, -- native minotaur minimum stun is the reference floor; provisional miss reward
    max_distance = 14,
    max_charge_seconds = 2.0,
    body_radius = 2.2,
    player_radius = 0.5,
}
