-- Limb animation for units. Visual only: rewrites the map's sprite cells just before they are drawn.
--@ module = true
--[====[
animated-fortress
===============
Tags: fort | graphics

Animates walking, fighting and working. Usage: animated-fortress [status|on|off|demo]
``demo`` toggles a showcase: every dwarf in view performs a different animation.
]====]
local overlay = require('plugins.overlay')
local poses = reqscript('internal/animated/poses')
local motions = reqscript('internal/animated/motions')
local jobs = reqscript('internal/animated/jobs')

local floor, max, min, abs = math.floor, math.max, math.min, math.abs
local W, H, OX, OY = poses.W, poses.H, poses.OX, poses.OY
local ABGR8888 = 0x16762004
-- new poses are generated on a time budget, so a crowd entering the screen never stalls the game
local BAKE_SECONDS, MAX_TILES = 0.003, 12000
-- canvas tile -> viewport layer, as offsets from the unit's own tile
local CELLS = {
    {0, 0, 'screentexpos'}, {1, 0, 'screentexpos_right_creature'}, {-1, 0, 'screentexpos_left_creature'},
    {0, -1, 'screentexpos_up_creature'}, {-1, -1, 'screentexpos_upleft_creature'}, {1, -1, 'screentexpos_upright_creature'},
}
local CELL_AT = {}  -- ty*3+tx -> cell
for c, cell in ipairs(CELLS) do CELL_AT[cell[2] * 3 + cell[1]] = c end

enabled = enabled == nil and true or enabled
state = state or {}           -- unit id -> movement and action memory
frames = frames or {}         -- key -> {handles per cell}
sources = sources or {}       -- signature -> {parts}
shapes = shapes or nil        -- weapon images
tile_count = tile_count or 0
stats = stats or {frames=0, baked=0, drawn=0, ms=0, worst=0}
failed = failed or nil
demo = demo or false          -- every visible dwarf performs a different animation
warned = warned or nil

local function demo_list()
    local seen, list = {}, {'attack', 'shake'}
    for _, j in pairs(jobs.JOBS) do
        local key = j[1] .. ' ' .. (j[2] or '')
        if not seen[key] then seen[key] = true; list[#list+1] = key end
    end
    table.sort(list)
    return list
end
local DEMO = demo_list()

local function demo_pose(index)
    local name = DEMO[(index - 1) % #DEMO + 1]
    local t = math.floor(dfhack.getTickCount() / 40)  -- its own clock, so it plays while paused
    if name == 'attack' then
        local pose, frame = motions.attack(t)
        return pose, 'a' .. frame
    end
    if name == 'shake' then
        local pose, frame = motions.shake(t % 48)
        return pose, pose and 'u' .. frame
    end
    local motion, tool = name:match('(%S+) (%S*)')
    local pose, frame = motions.work(motion, t)
    local copy = {prop=tool ~= '' and tool or nil}
    for k, v in pairs(pose) do copy[k] = v end
    return copy, motion .. tool .. frame
end

local function drop_cache()
    for _, f in pairs(frames) do
        for _, h in pairs(f) do dfhack.textures.deleteHandle(h) end
    end
    frames, sources, tile_count = {}, {}, 0
end

---------------------------------------------------------------- pixels

-- address of a 32x32 ABGR surface's pixels, or nil for anything unexpected (never read blind)
local function surface(texpos)
    local raws = df.global.enabler.textures.raws
    if texpos <= 0 or texpos >= #raws then return nil end
    local s = raws[texpos]
    if s == nil then return nil end
    local bytes = df.reinterpret_cast('uint8_t', s)
    local function i32(off) return df.reinterpret_cast('int32_t', bytes:_displace(off)).value end
    local function ptr(off) return df.reinterpret_cast('uint64_t', bytes:_displace(off)).value end
    if i32(16) ~= 32 or i32(20) ~= 32 or i32(24) ~= 128 then return nil end
    local format = ptr(8)
    if format == 0 or df.reinterpret_cast('uint32_t', format).value ~= ABGR8888 then return nil end
    local pixels = ptr(32)
    if pixels == 0 then return nil end
    return pixels
end

local function read_tile(address, canvas, tx, ty)
    local first = df.reinterpret_cast('uint32_t', address)
    for y = 0, 31 do
        local row = (ty + y) * W + tx
        for x = 0, 31 do canvas[row + x + 1] = first:_displace(y * 32 + x).value end
    end
end

---------------------------------------------------------------- held weapon or tool

local function wield_page()
    for _, page in ipairs(df.global.texture.page) do
        if page.token == 'WIELDABLES' then return page end
    end
end

local function alpha_of(address)
    local first, shape = df.reinterpret_cast('uint32_t', address), {}
    for i = 0, 1023 do
        if first:_displace(i).value >= 0xFF000000 then shape[i] = true end
    end
    return shape
end

-- right-hand weapon images, read once: the left half sits beside the unit, the right half on it
local function weapon_shapes()
    if shapes then return shapes end
    local page = wield_page()
    if not page then return {} end
    shapes = {}
    local columns = page.page_dim_x
    for index = 0, #page.texpos - 2 do
        -- shortcut: right hand only (columns 0-5), add the left-hand columns if lefties matter
        local column = index % columns
        if column < 6 and column % 2 == 0 then
            local a, b = surface(page.texpos[index]), surface(page.texpos[index + 1])
            if a and b then
                local left, right = alpha_of(a), alpha_of(b)
                if next(left) then
                    shapes[#shapes+1] = {{left, poses.grow(left)}, {right, poses.grow(right)}}
                end
            end
        end
    end
    return shapes
end

local function dark(p) return p % 256 < 70 and floor(p / 256) % 256 < 70 and floor(p / 65536) % 256 < 70 end

-- The held weapon is baked into the sprite. Its far half sits in the tile left of the unit:
-- find the image whose shape matches it, and claim the near half's pixels too.
local function weapon_mask(canvas)
    local seen, count = {}, 0
    for y = 0, 31 do
        for x = 0, 31 do
            if canvas[(OY + y) * W + x + 1] >= 0xFF000000 then seen[y * 32 + x], count = true, count + 1 end
        end
    end
    if count < 8 then return nil end
    local best, best_score = nil, 0.8
    for _, shape in ipairs(weapon_shapes()) do
        local score = poses.weapon_score(seen, shape[1][1], shape[1][2])
        if score > best_score then best, best_score = shape, score end
    end
    if not best then return nil end
    local mask = {}
    for half = 0, 1 do
        local image, near = best[half + 1][1], best[half + 1][2]
        for i in pairs(near) do
            local at = (OY + floor(i / 32)) * W + half * 32 + i % 32
            local p = canvas[at + 1]
            -- on the body's own tile take only the image and its dark outline
            if p >= 0xFF000000 and (half == 0 or image[i] or dark(p)) then mask[at] = true end
        end
    end
    return mask
end

---------------------------------------------------------------- what is the unit doing

local function sign(v) return v > 0 and 1 or (v < 0 and -1 or 0) end

local function workshop_name(building)
    if not building then return nil end
    if building:getType() == df.building_type.Workshop then return df.workshop_type[building.type] end
    if building:getType() == df.building_type.Furnace then return df.furnace_type[building.type] end
end

local function at_job_site(u, job)
    local holder = dfhack.job.getHolder(job)
    local p = u.pos
    if holder then
        return p.z == holder.z and p.x >= holder.x1 - 1 and p.x <= holder.x2 + 1
            and p.y >= holder.y1 - 1 and p.y <= holder.y2 + 1, holder
    end
    local j = job.pos
    return p.z == j.z and abs(p.x - j.x) <= 1 and abs(p.y - j.y) <= 1
end

local function shake_unit(id, tick)
    if not id or id < 0 then return end
    local s = state[id]
    if not s then s = {} state[id] = s end
    s.shake_at = tick
end

-- an action with no animation of its own: find whom it is aimed at, whatever the field is called
local function action_target(a, type_name)
    local ok, data = pcall(function() return a.data[type_name:lower()] end)
    if not ok then return nil end
    for _, field in ipairs(jobs.TARGET_FIELDS) do
        local found, id = pcall(function() return data[field] end)
        if found and type(id) == 'number' then return id end
    end
end

local function shake_pose(since, tick)
    local pose, frame = motions.shake(tick - since)
    if pose then return pose, 'u' .. frame end
end

-- returns pose, pose id
local function action_pose(u, s, tick)
    if u.flags1.on_ground then return nil end
    local unknown
    for _, a in ipairs(u.actions) do
        local type_name = df.unit_action_type[a.type] or tostring(a.type)
        if a.type == df.unit_action_type.Attack then
            if s.attack_id ~= a.id then s.attack_id, s.strike = a.id, nil end
            local data = a.data.attack
            local t
            if data.timer1 > 0 then t = max(0, 14 - data.timer1)
            else s.strike = s.strike or tick; t = min(31, 14 + tick - s.strike) end
            local target = df.unit.find(data.target_unit_id)
            if target and target.pos.x ~= u.pos.x then s.facing = sign(target.pos.x - u.pos.x) end
            if s.strike and s.hit_id ~= a.id then
                s.hit_id = a.id
                shake_unit(data.target_unit_id, tick)
            end
            local pose, frame = motions.attack(t)
            return pose, 'a' .. frame
        elseif not jobs.QUIET_ACTIONS[type_name] then
            unknown = unknown or {a, type_name}
        end
    end
    if unknown then
        local a, type_name = unknown[1], unknown[2]
        if s.action_id ~= a.id then
            s.action_id, s.shake_at = a.id, tick
            shake_unit(action_target(a, type_name), tick)
        end
        local pose, id = shake_pose(s.shake_at, tick)
        if pose then return pose, id end
    end
    local job = u.job.current_job
    if not job then s.job = nil return nil end
    local name = df.job_type[job.job_type] or '?'
    local here, holder = at_job_site(u, job)
    if not here then return nil end
    local motion, tool = jobs.lookup(name, workshop_name(holder))
    if motion == 'still' then return nil end
    if s.job ~= job.id then s.job, s.job_start = job.id, tick end
    if job.pos.x ~= u.pos.x and job.pos.x >= 0 then s.facing = sign(job.pos.x - u.pos.x) end
    if not motion then
        if s.shook_job ~= job.id then
            s.shook_job = job.id
            for _, ref in ipairs(job.general_refs) do
                local target = ref:getUnit()
                if target and target.id ~= u.id then shake_unit(target.id, tick) end
            end
        end
        return shake_pose(s.job_start, tick)
    end
    local pose, frame = motions.work(motion, tick - s.job_start)
    if not pose then return nil end
    local copy = {prop=tool}
    for k, v in pairs(pose) do copy[k] = v end
    return copy, motion .. (tool or '') .. frame
end

local function update_movement(u, s, tick)
    local p = u.pos
    if s.x == p.x and s.y == p.y and s.z == p.z then return end
    local dx, dy = s.x and p.x - s.x or 0, s.y and p.y - s.y or 0
    if s.z == p.z and abs(dx) <= 1 and abs(dy) <= 1 then
        s.len = max(4, min(16, tick - (s.moved_at or 0)))
        s.from_x, s.from_y, s.moved_at, s.steps = s.x, s.y, tick, (s.steps or 0) + 1
        if dx ~= 0 then s.facing = dx end
    else
        s.moved_at = nil
    end
    s.x, s.y, s.z = p.x, p.y, p.z
end

---------------------------------------------------------------- baking and drawing

local function bake(source, key, pose, mirrored, off_x, off_y)
    local img = poses.compose(source.parts, pose)
    if mirrored then img = poses.mirror(img) end
    local tiles = {}  -- cell index -> pixel array, only for tiles with something in them
    for i = 0, W * H - 1 do
        local p = img[i + 1]
        if p ~= 0 then
            local x, y = i % W + off_x - OX, floor(i / W) + off_y - OY  -- relative to the unit tile
            local tx, ty = floor(x / 32), floor(y / 32)
            local c = CELL_AT[ty * 3 + tx]
            if c then
                local pixels = tiles[c]
                if not pixels then
                    pixels = {}
                    for n = 1, 1024 do pixels[n] = 0 end
                    tiles[c] = pixels
                end
                pixels[(y - ty * 32) * 32 + (x - tx * 32) + 1] = p
            end
        end
    end
    local frame = {}
    for c, pixels in pairs(tiles) do
        frame[c] = dfhack.textures.createTile(pixels, 32, 32)
        tile_count = tile_count + 1
    end
    frames[key] = frame
    stats.baked = stats.baked + 1
    return frame
end

local function quantize(v) return floor(v / 4 + .5) * 4 end

local function draw_unit(u, vp, tick, deadline, index)
    local s = state[u.id]
    if not s then s = {} state[u.id] = s end
    update_movement(u, s, tick)

    local wx, wy = u.pos.x - df.global.window_x, u.pos.y - df.global.window_y
    local dim_x, dim_y = vp.dim_x, vp.dim_y
    local function inside(x, y) return x >= 0 and x < dim_x and y >= 0 and y < dim_y end
    if not inside(wx, wy) then return end

    local own = {}
    for i = 0, 2 do for j = 0, 1 do
        local t = u.texpos[i][j]
        if t > 0 then own[t] = true end
    end end
    if not own[vp.screentexpos[wx * dim_y + wy]] then return end  -- hidden or covered

    local pose, pose_id, off_x, off_y, ax, ay = nil, nil, 0, 0, wx, wy
    local moving = not index and s.moved_at and tick - s.moved_at < s.len
    if index then
        pose, pose_id = demo_pose(index)
    elseif moving then
        local progress = (tick - s.moved_at) / s.len
        local dx, dy = s.from_x - u.pos.x, s.from_y - u.pos.y
        -- anchor on the southern of the two tiles: there is no layer below a unit
        local south = max(0, dy)
        ax, ay = wx, wy + south
        off_x = quantize(dx * (1 - progress) * 32)
        off_y = quantize((dy * (1 - progress) - south) * 32)
        local i = (s.steps * 2 + floor(progress * 2)) % 4
        pose, pose_id = motions.walk(i), 'w' .. i
    else
        -- a field renamed by a future game version costs that one action, not the whole mod
        local ok, p, id = pcall(action_pose, u, s, tick)
        if ok then
            pose, pose_id = p, id
        elseif not warned then
            warned = true
            dfhack.printerr('animated-fortress: an action could not be read and is not animated:\n' .. tostring(p))
        end
        if not pose and s.shake_at then pose, pose_id = shake_pose(s.shake_at, tick) end
    end
    local mirrored = (s.facing or -1) > 0
    if not pose and not mirrored then return end
    pose, pose_id = pose or {}, pose_id or 'r'

    -- which cells hold this unit right now
    local cells, sig = {}, {}
    for c, cell in ipairs(CELLS) do
        local x, y = wx + cell[1], wy + cell[2]
        if inside(x, y) then
            local t = vp[cell[3]][x * dim_y + y]
            if t > 0 and own[t] then
                local address = surface(t)
                if not address then return end
                cells[c] = {index=x * dim_y + y, texpos=t, address=address, layer=cell[3]}
                sig[#sig+1] = c .. ':' .. t .. '@' .. address
            end
        end
    end
    if not cells[1] then return end
    sig = table.concat(sig, ',')

    local race = df.creature_raw.find(u.race)
    if not (race and race.creature_id == 'DWARF' and dfhack.units.isAdult(u)) then
        pose = {rigid=true, root=pose.root}  -- no limb table for this body yet: hop and lunge
        pose_id = 'R' .. pose_id
    end

    -- the anchor must be free before we clear anything
    if ax ~= wx or ay ~= wy then
        if not inside(ax, ay) or vp.screentexpos[ax * dim_y + ay] ~= 0 then
            ax, ay, off_x, off_y = wx, wy, 0, 0
        end
    end

    local key = table.concat({sig, pose_id, mirrored and 1 or 0, off_x, off_y}, '|')
    local frame = frames[key]
    if not frame then
        if os.clock() > deadline then return end  -- the vanilla sprite shows until then
        local source = sources[sig]
        if not source then
            local canvas = {}
            for i = 1, W * H do canvas[i] = 0 end
            for c, cell in pairs(cells) do
                read_tile(cell.address, canvas, OX + CELLS[c][1] * 32, OY + CELLS[c][2] * 32)
            end
            source = {parts=poses.cut(canvas, weapon_mask(canvas))}
            sources[sig] = source
        end
        frame = bake(source, key, pose, mirrored, off_x, off_y)
    end

    for _, cell in pairs(cells) do vp[cell.layer][cell.index] = 0 end
    for c, handle in pairs(frame) do
        local x, y = ax + CELLS[c][1], ay + CELLS[c][2]
        if inside(x, y) then
            local layer = vp[CELLS[c][3]]
            if layer[x * dim_y + y] == 0 then layer[x * dim_y + y] = dfhack.textures.getTexposByHandle(handle) end
        end
    end
    stats.drawn = stats.drawn + 1
end

local function render()
    local vp = df.global.gps.main_viewport
    if not vp.flag.active then return end
    if tile_count > MAX_TILES then drop_cache() end
    local tick = df.global.cur_year * 403200 + df.global.cur_year_tick
    local x, y, z = df.global.window_x, df.global.window_y, df.global.window_z
    local units = dfhack.units.getUnitsInBox(x, y, z, x + vp.dim_x - 1, y + vp.dim_y - 1, z)
    local deadline = os.clock() + BAKE_SECONDS
    local index = 0
    for _, u in ipairs(units) do
        if dfhack.units.isActive(u) and not dfhack.units.isHidden(u) then
            if demo and dfhack.units.isCitizen(u) then index = index + 1 end
            draw_unit(u, vp, tick, deadline, demo and dfhack.units.isCitizen(u) and index or nil)
        end
    end
end

---------------------------------------------------------------- overlay and command

AnimatedOverlay = defclass(AnimatedOverlay, overlay.OverlayWidget)
AnimatedOverlay.ATTRS{
    desc='Animates walking, fighting and working units.',
    default_enabled=true,
    default_pos={x=1, y=1},
    frame={w=1, h=1},
    fullscreen=true,
    viewscreens='dwarfmode',
}

function AnimatedOverlay:onRenderFrame()
    if not enabled or failed then return end
    local start = os.clock()
    local ok, err = xpcall(render, debug.traceback)
    local ms = (os.clock() - start) * 1000
    stats.frames, stats.ms, stats.worst = stats.frames + 1, stats.ms + ms, math.max(stats.worst, ms)
    if not ok then
        failed = err
        dfhack.printerr('animated-fortress turned itself off after an error:\n' .. err)
    end
end

OVERLAY_WIDGETS = {animations=AnimatedOverlay}

dfhack.onStateChange.animated_fortress = function(event)
    if event == SC_MAP_UNLOADED then
        state, shapes = {}, nil
        drop_cache()
    end
end

if dfhack_flags.module then return end

local command = ...
if command == 'on' then enabled, failed = true, nil
elseif command == 'off' then enabled = false
elseif command == 'demo' then demo = not demo
end
print(('animated-fortress: %s | frames %d, sprites drawn %d, poses baked %d, tiles %d, %.2f ms/frame (worst %.1f)'):format(
    failed and 'stopped by an error' or (enabled and 'on' or 'off'),
    stats.frames, stats.drawn, stats.baked, tile_count, stats.frames > 0 and stats.ms / stats.frames or 0, stats.worst))
if failed then print(failed) end
