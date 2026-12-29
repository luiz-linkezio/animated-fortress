--@ module = true
-- Poses over time. `t` is in game ticks, so pausing freezes everything.
local floor = math.floor

local function pick(frames, t)
    local total = 0
    for _, f in ipairs(frames) do total = total + f[1] end
    t = t % total
    for i, f in ipairs(frames) do
        if t < f[1] then return f[2], i end
        t = t - f[1]
    end
end

-- four poses, one step per tile (contact, pass, contact, pass)
function walk(i)
    local side = (i % 4 < 2) and -1 or 1
    if i % 2 == 0 then
        return {foot_r={side * 3, 0}, foot_l={-side * 3, 0}, hand_r={-side * 2, 0},
                hand_l={side * 2, 0}, weapon=-side * 8}
    end
    local p = {root={0, -2}, hand_r={0, -1}, hand_l={0, -1}, head={0, 1}}
    p[side < 0 and 'foot_l' or 'foot_r'] = {0, -3}
    return p
end

local ATTACK = {
    {4, {}}, {2, {root={1,0}, hand_r={0,-4}, weapon=-12}},
    {2, {root={2,0}, hand_r={0,-7}, weapon=-24, head={1,0}, hand_l={-1,0}}},
    {6, {root={2,-1}, hand_r={0,-9}, weapon=-32, head={1,0}, hand_l={-1,0}}},
    {2, {root={0,-1}, hand_r={0,-6}, weapon=-5, foot_r={-1,0}}},
    {2, {root={-3,1}, hand_r={-3,0}, weapon=65, head={-1,1}, hand_l={2,0}, smear=255}},
    {2, {root={-3,1}, hand_r={-3,1}, weapon=75, head={-1,1}, hand_l={2,0}, smear=110}},
    {4, {root={-3,1}, hand_r={-3,1}, weapon=72, head={-1,1}, hand_l={2,0}}},
    {3, {root={-2,0}, hand_r={-2,0}, weapon=40, foot_r={-2,0}}},
    {3, {root={-1,0}, hand_r={-1,0}, weapon=15}},
}
function attack(t) return pick(ATTACK, t) end

-- Work motions. Each returns a pose without the tool; the job table picks the tool.
local M = {}
M.hammer = {{6, {hand_r={0,-7}, prop_deg=-35, head={0,0}}}, {2, {hand_r={-1,-3}, prop_deg=20}},
            {5, {hand_r={-2,1}, prop_deg=80, root={-1,1}, head={0,1}}}, {4, {hand_r={-1,-2}, prop_deg=30}}}
M.tap    = {{3, {hand_r={0,-3}, prop_deg=30}}, {3, {hand_r={-1,0}, prop_deg=60, hand_l={-6,-1}}},
            {3, {hand_r={0,-3}, prop_deg=30, hand_l={-6,-1}}}, {3, {hand_r={-1,0}, prop_deg=60, hand_l={-6,-1}}}}
M.chop   = {{7, {hand_r={1,-8}, weapon=-30, prop_deg=-45, root={1,0}}}, {3, {hand_r={-3,-2}, weapon=40, prop_deg=50, root={-2,0}}},
            {6, {hand_r={-4,0}, weapon=70, prop_deg=90, root={-3,1}}}, {4, {hand_r={-1,-4}, weapon=0, prop_deg=0}}}
M.saw    = {{4, {hand_r={-4,0}, prop_deg=90, root={-1,1}}}, {4, {hand_r={2,0}, prop_deg=90, root={1,0}}}}
M.stir   = {{4, {hand_r={-2,-2}, head={-1,1}}}, {4, {hand_r={0,-3}, head={0,1}}},
            {4, {hand_r={2,-2}, head={1,1}}}, {4, {hand_r={0,-1}, head={0,1}}}}
M.stitch = {{3, {hand_r={3,-1}, hand_l={-3,-1}, head={0,1}}}, {3, {hand_r={2,-3}, hand_l={-3,-1}, head={0,1}}}}
M.knead  = {{5, {hand_r={3,1}, hand_l={-3,1}, root={0,1}, head={0,1}}}, {5, {hand_r={3,-2}, hand_l={-3,-2}}}}
M.pluck  = {{8, {root={-1,4}, hand_r={-3,1}, head={-1,1}, prop_deg=40}}, {4, {root={0,2}, hand_r={-1,-2}}},
            {8, {root={1,4}, hand_r={-2,2}, head={-1,1}, prop_deg=70}}, {4, {root={0,0}, hand_r={1,-3}}}}
M.scrub  = {{4, {hand_r={-4,1}, prop_deg=-25, root={-1,1}}}, {4, {hand_r={1,1}, prop_deg=25, root={1,1}}}}
M.pour   = {{8, {hand_r={-2,-4}, prop_deg=0}}, {10, {hand_r={-4,-3}, prop_deg=75, head={-1,1}}}, {6, {hand_r={-2,-3}, prop_deg=20}}}
M.write  = {{2, {hand_r={2,-1}, head={0,1}, prop_deg=0}}, {2, {hand_r={3,-1}, head={0,1}}},
            {2, {hand_r={4,-1}, head={0,1}}}, {6, {hand_r={1,-1}}}}
M.pump   = {{8, {hand_r={2,-6}, hand_l={-2,-6}, root={0,-1}}}, {8, {hand_r={2,2}, hand_l={-2,2}, root={0,3}}}}
M.pull   = {{8, {hand_r={-3,-6}, hand_l={-8,-6}, root={-1,0}}}, {6, {hand_r={1,0}, hand_l={-5,0}, root={2,2}}}, {8, {}}}
M.cast   = {{10, {hand_r={1,-3}, prop_deg=-30, root={1,0}}}, {4, {hand_r={-3,-2}, prop_deg=35, root={-1,0}}}, {30, {hand_r={-2,-1}, prop_deg=15}}}
M.consume= {{8, {hand_r={5,-2}, head={0,0}}}, {8, {hand_r={8,-8}, head={-1,1}}}, {4, {hand_r={8,-7}, head={0,0}}}}
M.present= {{10, {hand_r={-2,-5}, hand_l={2,-5}, root={0,-1}}}, {10, {hand_r={-2,-3}, hand_l={2,-3}}}}
M.pet    = {{6, {hand_r={-4,2}, root={-1,3}, head={-1,1}}}, {6, {hand_r={-2,2}, root={-1,3}, head={-1,1}}}, {8, {hand_r={-1,-1}}}}
M.heave  = {{10, {hand_r={1,2}, hand_l={-1,2}, root={0,4}, head={0,1}}}, {8, {hand_r={1,-7}, hand_l={-1,-7}, root={0,-2}}}, {8, {}}}

function work(name, t)
    local frames = M[name]
    if not frames then return nil end
    return pick(frames, t)
end

-- unknown action: tremble once when it starts, never in a loop
function shake(age, side)
    if age >= 16 then return nil end
    return {rigid=true, root={(side or 1) * (floor(age / 2) % 2 == 0 and -1 or 1), 0}}, 1 + floor(age / 2) % 2
end
