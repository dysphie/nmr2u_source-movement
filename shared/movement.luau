-- Source engine movement (gamemovement.cpp): friction, acceleration, air strafing, bunnyhopping, and a KZ-style display.
-- The game works in centimetres, Source in units: UnitScale is the size of one.
local c, jump = {}, { air = 0, gain = 0, strafes = 0, side = 0, count = 0, pre = 0, ground = 99 }
local last, shown, seen = 0, 0, nil

local function Setting(name, fallback)
    local v = GetSetting(name)
    return if v == nil then fallback else v
end
local function Hide()
    seen = nil
    for _, n in { "speed", "pre", "stats", "w", "a", "s", "d", "duck", "jump" } do
        SetHudText(n, nil)
    end
end
local function Load()
    local u = Setting("UnitScale", 1.905)
    c = {
        unit = u,
        accelerate = Setting("sv_accelerate", 10),
        airaccelerate = Setting("sv_airaccelerate", 10),
        friction = Setting("sv_friction", 4),
        stop = Setting("sv_stopspeed", 100) * u,
        cap = Setting("AirSpeedCap", 30) * u,
        most = Setting("sv_maxvelocity", 3500) * u,
        jump = Setting("JumpSpeed", 268.328) * u,
        scale = Setting("SpeedScale", 1),
        hop = Setting("AutoBhop", 1) ~= 0,
        hud = Setting("ShowHud", 1) ~= 0,
        y = Setting("HudY", 0.66),
        size = Setting("HudScale", 1),
    }
    SetGravity(Setting("sv_gravity", 800) * u)
    SetAutoJump(c.hop)
    if not c.hud then
        Hide()
    end
end

local function Friction(x, y, dt)
    local speed = math.sqrt(x * x + y * y)
    if speed < 0.1 then
        return 0, 0
    end
    local k = math.max(speed - math.max(speed, c.stop) * c.friction * dt, 0) / speed
    return x * k, y * k
end
-- In the air the cap limits what we compare and leaves what we add alone. That makes air strafing gain speed.
local function Accelerate(x, y, wish, speed, cap, accel, dt)
    local room = math.min(speed, cap) - (x * wish.x + y * wish.y)
    if room <= 0 then
        return x, y
    end
    local add = math.min(accel * speed * dt, room)
    return x + add * wish.x, y + add * wish.y
end

local function Count(m, now, before) -- sync is the share of time in the air that gained speed
    if m.ground then
        jump.ground += 1
        return
    end
    jump.ground = 0
    jump.air += 1
    if now > before + 0.001 then
        jump.gain += 1
    end
    local side = if m.side > 0.1 then 1 elseif m.side < -0.1 then -1 else 0
    if side ~= 0 and side ~= jump.side then
        jump.side = side
        jump.strafes += 1
    end
end
local function Key(name, text, x, y, on)
    SetHudText(name, text, 0.5 + x * c.size, c.y + y * c.size, 0.95 * c.size, if on then "ffffff" else "5a5450")
end
local function Show(m, now)
    shown += m.dt
    if shown < 0.03 then
        return
    end
    shown = 0
    if GetShared("player.replay") or GetShared("kz.hud") then
        return
    end
    seen = GetTime()
    local z, y = c.size, c.y
    SetHudText(
        "speed",
        string.format("%.0f", now / c.unit),
        0.5,
        y,
        2.6 * z,
        if now > last + 1 then "8fe39a" elseif now < last - 1 then "ff6f61" else "ffffff"
    )
    last = now
    SetHudText("pre", string.format("pre %.0f", jump.pre / c.unit), 0.5, y + 0.038 * z, 0.9 * z, "b4aca4")
    SetHudText(
        "stats",
        string.format(
            "sync %d%%   strafes %d   jumps %d",
            if jump.air > 0 then 100 * jump.gain // jump.air else 0,
            jump.strafes,
            jump.count
        ),
        0.5,
        y + 0.062 * z,
        0.9 * z
    )
    Key("w", "W", 0, 0.095, m.forward > 0.3)
    Key("a", "A", -0.018, 0.122, m.side < -0.3)
    Key("s", "S", 0, 0.122, m.forward < -0.3)
    Key("d", "D", 0.018, 0.122, m.side > 0.3)
    Key("duck", "DUCK", -0.055, 0.122, m.duck)
    Key("jump", "JUMP", 0.055, 0.122, m.jump)
end

On("player_move", function(m)
    local x, y, dt, speed, wish = m.velocity.x, m.velocity.y, m.dt, m.speed * c.scale, m.wish
    local before = math.sqrt(x * x + y * y)
    -- Landing leaves a sliver of the step on the ground; a held jump should not pay friction for it.
    if m.ground and not (m.landed and m.jump and c.hop) then
        x, y = Friction(x, y, dt)
    end
    if speed > 0 and (wish.x ~= 0 or wish.y ~= 0) then
        if m.ground then
            x, y = Accelerate(x, y, wish, speed, speed, c.accelerate, dt)
        else
            x, y = Accelerate(x, y, wish, speed, c.cap, c.airaccelerate, dt)
        end
    end
    local now = math.sqrt(x * x + y * y)
    if c.most > 0 and now > c.most then
        x *= c.most / now
        y *= c.most / now
        now = c.most
    end
    m.velocity = Vector(x, y, m.velocity.z)
    if m.mine and c.hud then
        Count(m, now, before)
        Show(m, now)
    end
    return true
end)
On("player_jump", function(j) -- the game sets a fixed speed on every jump: keep ours
    local b = j.before
    j.velocity = Vector(b.x, b.y, if c.jump > 0 then math.max(b.z, c.jump) else j.velocity.z)
    if j.mine then
        jump = {
            air = 0,
            gain = 0,
            strafes = 0,
            side = 0,
            count = if jump.ground > 20 then 1 else jump.count + 1,
            pre = b:Length2D(),
            ground = 0,
        }
    end
    return true
end)
Every(0.2, function()
    if seen and (GetTime() - seen > 0.3 or GetShared("player.replay") or GetShared("kz.hud")) then
        Hide()
    end
end) -- nobody is walking
On("settings_changed", Load)
Load()
