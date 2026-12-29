-- count which animations the engine picks on its own (wraps the motions module)
local motions = reqscript('internal/animated/motions')
motions.orig = motions.orig or {attack=motions.attack, work=motions.work, shake=motions.shake, walk=motions.walk}
local orig = motions.orig
local counts = {}
motions.counts = counts
for name, fn in pairs(orig) do
    motions[name] = function(a, b)
        local key = name == 'work' and 'work ' .. a or name
        local pose, frame = fn(a, b)
        if pose then counts[key] = (counts[key] or 0) + 1 end
        return pose, frame
    end
end

-- every frame: which unit actions exist at all, over every active unit
local actions, frames_left = {}, 900
motions.actions = actions
local function watch()
    for _, u in ipairs(df.global.world.units.active) do
        for _, a in ipairs(u.actions) do
            local k = df.unit_action_type[a.type] or a.type
            actions[k] = actions[k] or {}
            actions[k][a.id .. ':' .. u.id] = true
        end
    end
    frames_left = frames_left - 1
    if frames_left > 0 then dfhack.timeout(1, 'frames', watch) end
end
watch()
