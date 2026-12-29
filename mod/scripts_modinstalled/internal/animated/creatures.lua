--@ module = true
-- Motion for bodies without the limb rig: whole regions of the sprite move. Pure pixel work.
-- The body plan comes from what the game says the creature has, so modded and future ones work too.
local floor, max, min, abs, sin, pi = math.floor, math.max, math.min, math.abs, math.sin, math.pi
local W, H = 96, 64  -- the canvas of poses.lua
local SOLID = 0x80000000  -- half opaque: bodies, including translucent ones; fainter is shadow
-- the result has a margin, so a lunge or a flap of a three tile creature is not clipped
PAD = 24
PW, PH = W + 2 * PAD, H + 2 * PAD

-- learns tells a winged person, who walks on limbs, from a bat, whose "hands" are its wings
function plan(stance, grasp, flies, learns)
    if stance == 0 then return 'legless' end
    if stance <= 2 then
        if grasp >= 2 and (learns or not flies) then return 'humanoid' end
        if flies then return 'flier' end
    end
    return 'legged'
end

-- a gliding sprite reaches tiles further out than the six cells: a key that never collides
function tile_key(tx, ty) return (ty + 8) * 16 + tx + 8 end

-- solid pixels only (the soft ground shadow does not count): x0, y0, x1, y1 inclusive, or nil
function bbox(canvas, from_x, to_x, skip)
    local x0, y0, x1, y1
    for y = 0, H - 1 do
        for x = from_x or 0, to_x or W - 1 do
            if canvas[y * W + x + 1] >= SOLID and not (skip and skip[y * W + x]) then
                if not x0 then x0, y0, x1, y1 = x, y, x, y
                else x0, x1, y1 = min(x0, x), max(x1, x), y end
            end
        end
    end
    return x0, y0, x1, y1
end

-- middle column of each foot touching the ground; two made-up ones if the sprite shows fewer
local function legs(canvas, x0, x1, y1)
    local centres, start = {}, nil
    for x = x0, x1 + 1 do
        local solid = false
        if x <= x1 then
            for y = max(0, y1 - 2), y1 do solid = solid or canvas[y * W + x + 1] >= SOLID end
        end
        if solid then start = start or x
        elseif start then centres[#centres+1], start = (start + x - 1) / 2, nil end
    end
    if #centres < 2 then
        local w = x1 - x0 + 1
        centres = {x0 + w * .25, x0 + w * .75}
    end
    return centres
end

local ATTACK_REACH = {0, .25, .4, .5, 0, -1, -1, -.85, -.5, -.2}  -- follows motions.ATTACK
local ATTACK_RISE = {0, .4, .7, 1, 0, -.6, -.6, -.4, -.2, 0}
local CYCLE = {1, 0, -1, 0}

-- Each motion answers, for a pixel of the result, which pixel of the rest sprite shows there.
local MOTION = {}

function MOTION.legged(s, i)
    local band = max(4, floor(s.h * .3))
    local top = s.y1 - band + 1
    local lift, swing = max(3, floor(s.h / 8)), max(2, floor(s.w / 12))
    local bob = i % 2 == 1 and -1 or 0
    local nod = i % 2
    return function(x, y)
        if y >= top then
            local near, best = 1, 1e9
            for n, c in ipairs(s.legs) do
                if abs(x - c) < best then near, best = n, abs(x - c) end
            end
            local group = near % 2  -- neighbouring legs step in turn
            local up = (i == 1 and group == 0 or i == 3 and group == 1) and lift or 0
            local forward = (i == 0 and (group == 1 and -swing or swing))
                or (i == 2 and (group == 1 and swing or -swing)) or 0
            local from = (y * band - up * top) / (band - up)
            if from > s.y1 + .5 then return -1, -1 end
            return x - floor(forward * (from - top) / band + .5), from
        end
        local head = x < s.x0 + s.w / 3 and nod or 0
        return x, y - bob - head
    end
end

function MOTION.flier(s, i)
    local flap, reach = CYCLE[i + 1], max(3, floor(s.h / 6))
    local cx = (s.x0 + s.x1) / 2
    return function(x, y)
        local wing = max(0, min(1, (abs(x - cx) / (s.w / 2) - .2) / .6))
        return x, y + floor(flap * reach * wing + .5) - flap
    end
end

function MOTION.legless(s, i, swims)
    if swims or s.w >= s.h * 1.3 then  -- a wave that travels towards the tail
        local reach = max(2, floor(s.h / 10))
        return function(x, y)
            local t = max(0, min(1, (x - s.x0) / s.w))
            return x, y - floor(reach * sin(2 * pi * t - i * pi / 2) * (.35 + .65 * t) + .5)
        end
    end
    local p, cx = CYCLE[i + 1], (s.x0 + s.x1) / 2  -- squash and stretch
    return function(x, y)
        return cx + (x - cx) / (1 + .1 * p), s.y1 - (s.y1 - y) / (1 - .14 * p)
    end
end

local function attack(s, frame)
    local reach = ATTACK_REACH[frame] * max(7, floor(s.w / 5))
    local rise = ATTACK_RISE[frame] * max(2, floor(s.h / 8))
    return function(x, y)
        local front = max(0, min(1, (s.x1 - (x - reach * .75)) / s.w))  -- sprites face left
        local grounded = max(0, min(1, (s.y1 - y) / s.h * 2))
        return x - floor(reach * (.5 + .5 * front) + .5), y + floor(rise * front * grounded + .5)
    end
end

-- kind: 'walk' (frame 0..3), 'attack' (frame 1..10), 'shift' (dx, dy). Returns a PW x PH image.
function warp(canvas, body, kind, frame, dx, dy, swims)
    local out = {}
    for i = 1, PW * PH do out[i] = 0 end
    local x0, y0, x1, y1 = bbox(canvas)
    if not x0 then return out end
    local s = {x0=x0, y0=y0, x1=x1, y1=y1, w=x1 - x0 + 1, h=y1 - y0 + 1}
    -- the shadow stays on the ground
    for y = 0, H - 1 do
        for x = 0, W - 1 do
            local p = canvas[y * W + x + 1]
            if p > 0 and p < SOLID then out[(y + PAD) * PW + x + PAD + 1] = p end
        end
    end
    local map
    if kind == 'walk' then
        if body == 'legged' or body == 'humanoid' then
            s.legs = legs(canvas, x0, x1, y1)
            map = MOTION.legged(s, frame)
        elseif body == 'flier' then map = MOTION.flier(s, frame)
        else map = MOTION.legless(s, frame, swims) end
    elseif kind == 'attack' then
        map = attack(s, frame)
    else
        map = function(x, y) return x - (dx or 0), y - (dy or 0) end
    end
    for y = max(-PAD, y0 - PAD), min(H + PAD - 1, y1 + PAD) do
        for x = max(-PAD, x0 - PAD), min(W + PAD - 1, x1 + PAD) do
            local fx, fy = map(x, y)
            fx, fy = floor(fx + .5), floor(fy + .5)
            if fx >= 0 and fx < W and fy >= 0 and fy < H then
                local p = canvas[fy * W + fx + 1]
                if p >= SOLID then out[(y + PAD) * PW + x + PAD + 1] = p end
            end
        end
    end
    return out
end

-- Vermin are a single tiny sprite on their own layer: flutter and twitch in place (frame 0..3).
function vermin(canvas, frame)
    local x0, y0, x1, y1 = bbox(canvas)
    local out = {}
    for i = 1, W * H do out[i] = 0 end
    if not x0 then return out end
    local cx, half = (x0 + x1) / 2, (x1 - x0 + 1) / 2
    local flap = CYCLE[frame + 1]
    for y = 0, H - 1 do
        for x = 0, W - 1 do
            local fx = x - flap
            local wing = max(0, min(1, (abs(fx - cx) / half - .3) / .5))
            local fy = y + floor(2 * flap * wing + .5) + frame % 2
            if fx >= 0 and fx < W and fy >= 0 and fy < H then out[y * W + x + 1] = canvas[fy * W + fx + 1] end
        end
    end
    return out
end
