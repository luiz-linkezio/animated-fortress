-- Offline checks of the pure modules. Run from the repo root: lua mod/tests/run.lua
local function load(name)
    local env = setmetatable({}, {__index=_G})
    assert(loadfile('mod/scripts_modinstalled/internal/animated/' .. name .. '.lua', 't', env))()
    return env
end
local poses, motions, jobs = load('poses'), load('motions'), load('jobs')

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

print(('ok: %d distinct motion+tool animations'):format(n))
