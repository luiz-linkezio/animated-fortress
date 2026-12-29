-- Offline checks of the pure modules. Run from the repo root: lua mod/tests/run.lua
local function load(name)
    local env = setmetatable({}, {__index=_G})
    assert(loadfile('mod/scripts_modinstalled/internal/animated/' .. name .. '.lua', 't', env))()
    return env
end
local poses, motions, jobs, creatures, effects = load('poses'), load('motions'), load('jobs'), load('creatures'), load('effects')

local missing, used = {}, {}
for name in io.lines('mod/tests/job_names.txt') do
    local motion, tool = jobs.lookup(name)
    if not motion then missing[#missing+1] = name
    elseif motion ~= 'still' then
        assert(motions.work(motion, 0), 'no motion ' .. motion)
        assert(not tool or poses.PROPS[tool], 'no prop ' .. tostring(tool))
        used[motion .. '+' .. (tool or '-')] = true
    end
end
assert(#missing == 0, 'jobs without animation: ' .. table.concat(missing, ' '))
for name, p in pairs(poses.PROPS) do  -- every row of a prop has the same width
    for _, row in ipairs(p) do assert(#row == #p[1], name) end
end
assert(jobs.lookup('SomethingFromTheFuture') == nil and jobs.lookup('UNUSED_31') == nil)
assert(jobs.lookup('Sleep') == 'still')
assert(motions.shake(0) and not motions.shake(16))

-- cutting a sprite and moving nothing gives the same sprite back
local src = {}
for i = 1, poses.W * poses.H do src[i] = 0 end
for y = 0, 31 do for x = 4, 27 do src[(poses.OY + y) * poses.W + poses.OX + x + 1] = 0xFF000000 + y * 256 + x end end
local parts = poses.cut(src)
local out = poses.compose(parts, {})
for i = 1, #src do assert(out[i] == src[i], 'rest pose differs at ' .. i) end
local moved, diff = poses.compose(parts, motions.walk(1)), 0
for i = 1, #src do if moved[i] ~= src[i] then diff = diff + 1 end end
assert(diff > 0)
assert(poses.mirror(poses.mirror(src))[2000] == src[2000])

local n = 0 for _ in pairs(used) do n = n + 1 end
-- a weapon image matches itself wearing the game's outline, and not an unrelated shape
local blade = {}
for y = 10, 17 do for x = 28, 31 do blade[y * 32 + x] = true end end
local outlined = poses.grow(blade)
assert(poses.weapon_score(outlined, blade, outlined) > 0.99, 'outlined weapon must match')
local beard = {}
for y = 19, 26 do for x = 25, 31 do beard[y * 32 + x] = true end end
assert(poses.weapon_score(beard, blade, outlined) < 0.2, 'unrelated pixels must not match')

-- the actions that have their own handling are never in the quiet list by mistake
assert(not jobs.QUIET_ACTIONS.Attack and jobs.QUIET_ACTIONS.Move and jobs.QUIET_ACTIONS.None)

-- body plans
assert(creatures.plan(4, 0, false) == 'legged' and creatures.plan(0, 0, false) == 'legless')
assert(creatures.plan(2, 2, false) == 'humanoid' and creatures.plan(2, 2, true, true) == 'humanoid')
assert(creatures.plan(2, 2, true, false) == 'flier' and creatures.plan(2, 0, false) == 'legged')

-- every tile a glide can reach has its own key
local keys = {}
for tx = -3, 3 do for ty = -3, 2 do
    local k = creatures.tile_key(tx, ty)
    assert(not keys[k], 'tile key collision') keys[k] = true
end end

-- each body moves when it walks and attacks, and stays itself at rest
local beast = {}
for i = 1, poses.W * poses.H do beast[i] = 0 end
local function paint(x0, y0, x1, y1)
    for y = y0, y1 do for x = x0, x1 do beast[y * poses.W + x + 1] = 0xFF000000 + y * 256 + x end end
end
paint(34, 40, 62, 55) paint(36, 56, 40, 63) paint(54, 56, 58, 63)
local PAD, PW = creatures.PAD, creatures.PW
local function at(img, x, y) return img[(y + PAD) * PW + x + PAD + 1] end
local rest = creatures.warp(beast, 'legged', 'shift', nil, 0, 0)
for y = 0, poses.H - 1 do for x = 0, poses.W - 1 do
    assert(at(rest, x, y) == beast[y * poses.W + x + 1], 'creature rest pose differs')
end end
for _, body in ipairs{'legged', 'flier', 'legless', 'humanoid'} do
    for _, case in ipairs{{'walk', 0}, {'attack', 6}} do
        local img, changed = creatures.warp(beast, body, case[1], case[2], 0, 0), 0
        for i = 1, #img do if img[i] ~= rest[i] then changed = changed + 1 end end
        assert(changed > 20, body .. ' does not ' .. case[1])
    end
end
local bug, flutter = creatures.vermin(beast, 0), 0
local still = creatures.vermin(beast, 1)
for i = 1, #bug do if bug[i] ~= still[i] then flutter = flutter + 1 end end
assert(flutter > 0)

-- another humanoid's limbs are found by stretching the dwarf rectangles over its own outline
local tall = poses.cut(beast, nil, {34, 40, 62, 63})
assert(next(tall.head) and next(tall.foot_l) and next(tall.foot_r))

-- every effect tile is a full 32x32, has something to show and changes from frame to frame
local smoke = {}
for i = 1, 1024 do smoke[i] = (i % 32 > 8 and i % 32 < 24 and i > 300 and i < 700) and 0xFF404040 + i % 7 or 0 end
for name, make in pairs{
    still=function(f) return effects.water(f, 0, 0) end, east=function(f) return effects.water(f, 1, 0) end,
    south=function(f) return effects.water(f, 0, 1) end, magma=effects.magma,
    rain=function(f) return effects.rain(f, 1) end, snow=function(f) return effects.snow(f, 2) end,
    debris=effects.debris, billow=function(f) return effects.billow(smoke, f) end,
} do
    local shown, changes, last = 0, 0, nil
    for f = 0, effects.FRAMES - 1 do
        local tile = make(f)
        assert(#tile == 1024, name)
        for i = 1, 1024 do if tile[i] ~= 0 then shown = shown + 1 end end
        for i = 1, 1024 do if last and tile[i] ~= last[i] then changes = changes + 1 break end end
        last = tile
    end
    assert(shown > 0 and changes >= effects.FRAMES - 2, name .. ' does not move')
end

print(('ok: %d distinct motion+tool animations'):format(n))
