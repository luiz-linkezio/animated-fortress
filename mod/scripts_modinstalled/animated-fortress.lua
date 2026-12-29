-- Limb animation for units. Visual only: rewrites the map's sprite cells just before they are drawn.
--@ module = true
--[====[
animated-fortress
===============
Tags: fort | graphics

Animates every creature on the map, and liquids, weather, smoke and cave-ins. Usage: animated-fortress [status|on|off|demo]
``demo`` toggles a showcase: every creature in view performs an animation.
]====]
local overlay = require('plugins.overlay')
local poses = reqscript('internal/animated/poses')
local motions = reqscript('internal/animated/motions')
local jobs = reqscript('internal/animated/jobs')
local creatures = reqscript('internal/animated/creatures')
local environment = reqscript('internal/animated/environment')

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
local tile_key = creatures.tile_key
local CELL_AT = {}
for c, cell in ipairs(CELLS) do CELL_AT[tile_key(cell[1], cell[2])] = c end
local PAD, PW, PH = creatures.PAD, creatures.PW, creatures.PH

enabled = enabled == nil and true or enabled
state = state or {}           -- unit id -> movement and action memory
frames = frames or {}         -- key -> {handles per cell}
sources = sources or {}       -- signature -> source
contents = contents or {}     -- sprite pixels -> {id, canvas, parts, images per pose}
content_count = content_count or 0
shapes = shapes or nil        -- weapon images
tile_count = tile_count or 0
stats = stats or {frames=0, baked=0, drawn=0, ms=0, worst=0}
failed = failed or nil
demo = demo or false          -- every visible creature performs an animation
species = species or {}       -- race:caste -> {plan, swims, images the species is drawn with}
unmatched = unmatched or {}   -- creature id -> true: on screen but its sprite was not recognised
warned = warned or nil
vermin_seen = vermin_seen or {}  -- map position and image -> tick it appeared there
vermin_view = vermin_view or nil -- camera of the last frame: what a scroll reveals did not just arrive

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

local function demo_pose(index, plan)
    local t = math.floor(dfhack.getTickCount() / 40)  -- its own clock, so it plays while paused
    -- bodies without hands only walk, attack and tremble
    local name = plan == 'humanoid' and DEMO[(index - 1) % #DEMO + 1] or ({'walk', 'attack', 'shake'})[(index - 1) % 3 + 1]
    if name == 'walk' then
        local i = floor(t / 6) % 4
        return motions.walk(i), 'w' .. i
    end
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

-- the tiles are rebuilt cheaply from the posed images, which stay
local function drop_tiles()
    for _, f in pairs(frames) do
        for _, tile in ipairs(f) do dfhack.textures.deleteHandle(tile[3]) end
    end
    frames, tile_count = {}, 0
end

local function drop_cache()
    drop_tiles()
    sources, contents = {}, {}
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

---------------------------------------------------------------- what kind of body

-- Animals without a per unit sprite are drawn straight from their species' images.
local function add_images(set, value)
    if type(value) == 'number' then
        if value > 0 then set[value] = true end
        return
    end
    for i = 0, #value - 1 do add_images(set, value[i]) end
end

local function species_of(u)
    local key = u.race .. ':' .. u.caste
    local known = species[key]
    if known then return known end
    local raw = df.creature_raw.find(u.race)
    local caste = raw.caste[u.caste]
    local stance, grasp = 0, 0
    for _, part in ipairs(caste.body_info.body_parts) do
        if part.flags.STANCE then stance = stance + 1 end
        if part.flags.GRASP then grasp = grasp + 1 end
    end
    known = {
        id = raw.creature_id,
        plan = creatures.plan(stance, grasp, caste.flags.FLIER, caste.flags.CAN_LEARN),
        swims = caste.flags.CAN_SWIM or caste.flags.CAN_SWIM_INNATE or caste.flags.AQUATIC_UNDERSWIM,
        images = {},
    }
    for _, holder in ipairs{raw, caste} do
        -- a renamed field in a future version loses these images, not the mod
        for _, field in ipairs{'graphics', 'caste_graphics'} do
            for _, name in ipairs{'creature_texture_texpos', 'layer_unitless_texpos'} do
                pcall(function() add_images(known.images, holder[field][name]) end)
            end
        end
    end
    species[key] = known
    return known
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

-- A posed sprite is kept as x, y, pixel triples relative to the unit tile: posing is the slow
-- part and happens once per pose; cutting it into tiles at a glide offset is cheap.
local function sparse(img, w, h, ox, oy)
    local list, n = {}, 0
    for i = 0, w * h - 1 do
        local p = img[i + 1]
        if p ~= 0 then
            list[n + 1], list[n + 2], list[n + 3] = i % w - ox, floor(i / w) - oy, p
            n = n + 3
        end
    end
    return list
end

local function bake(list, key, off_x, off_y)
    local tiles = {}  -- tile key -> {tx, ty, pixels}, only for tiles with something in them
    for n = 1, #list, 3 do
        local x, y = list[n] + off_x, list[n + 1] + off_y
        local tx, ty = floor(x / 32), floor(y / 32)
        local k = tile_key(tx, ty)
        local tile = tiles[k]
        if not tile then
            local pixels = {}
            for i = 1, 1024 do pixels[i] = 0 end
            tile = {tx, ty, pixels}
            tiles[k] = tile
        end
        tile[3][(y - ty * 32) * 32 + (x - tx * 32) + 1] = list[n + 2]
    end
    local frame = {}
    for _, tile in pairs(tiles) do
        frame[#frame+1] = {tile[1], tile[2], dfhack.textures.createTile(tile[3], 32, 32)}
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

    local kind = species_of(u)
    local own, composed = {}, false
    for i = 0, 2 do for j = 0, 1 do
        local t = u.texpos[i][j]
        if t > 0 then own[t], composed = true, true end
    end end
    if not composed then own = kind.images end
    if not own[vp.screentexpos[wx * dim_y + wy]] then  -- hidden, covered, or an image we do not know
        unmatched[kind.id] = true
        return
    end
    unmatched[kind.id] = nil

    local pose, pose_id, off_x, off_y, ax, ay = nil, nil, 0, 0, wx, wy
    -- units are clicked while paused: draw them on their real tile, and do not resume that step afterwards
    if df.global.pause_state then s.settled = s.moved_at end
    local moving = not index and s.moved_at and s.moved_at ~= s.settled and tick - s.moved_at < s.len
    local step, strike  -- the walk and attack frame numbers, for bodies without the limb rig
    if index then
        pose, pose_id = demo_pose(index, kind.plan)
    elseif moving then
        local progress = (tick - s.moved_at) / s.len
        local dx, dy = s.from_x - u.pos.x, s.from_y - u.pos.y
        -- anchor on the southern of the two tiles: there is no layer below a unit
        local south = max(0, dy)
        ax, ay = wx, wy + south
        off_x = quantize(dx * (1 - progress) * 32)
        off_y = quantize((dy * (1 - progress) - south) * 32)
        step = (s.steps * 2 + floor(progress * 2)) % 4
        pose, pose_id = motions.walk(step), 'w' .. step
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
    sig = kind.plan .. ':' .. table.concat(sig, ',')

    -- the anchor must be free before we clear anything
    if ax ~= wx or ay ~= wy then
        if not inside(ax, ay) or vp.screentexpos[ax * dim_y + ay] ~= 0 then
            ax, ay, off_x, off_y = wx, wy, 0, 0
        end
    end

    -- only the dwarves and other humanoids have limbs; the rest move by regions of the sprite
    local rig = kind.plan == 'humanoid'
    if not rig then
        step = step or (pose_id:match('^w%d') and tonumber(pose_id:sub(2)))
        strike = pose_id:match('^a%d') and tonumber(pose_id:sub(2))
    end

    local source = sources[sig]
    if not source then
        local canvas = {}
        for i = 1, W * H do canvas[i] = 0 end
        for c, cell in pairs(cells) do
            read_tile(cell.address, canvas, OX + CELLS[c][1] * 32, OY + CELLS[c][2] * 32)
        end
        -- identical sprites (a herd) share their poses, whatever texture they sit in
        local packed = {kind.plan}
        for i = 1, W * H do packed[i + 1] = string.pack('<I4', canvas[i]) end
        packed = table.concat(packed)
        source = contents[packed]
        if not source then
            content_count = content_count + 1
            source = {id=content_count, canvas=canvas, images={}, wide=(cells[2] or cells[6]) ~= nil}
            contents[packed] = source
        end
        sources[sig] = source
    end

    local name = pose_id .. (mirrored and '>' or '<')
    local image = source.images[name]
    if not image and os.clock() <= deadline then
        local img, w, h, ox, oy
        if rig then
            if not source.parts then
                local mask = not source.wide and weapon_mask(source.canvas) or nil
                local box
                if not (kind.id == 'DWARF' and dfhack.units.isAdult(u)) then
                    local x0, y0, x1, y1 = creatures.bbox(source.canvas,
                        not source.wide and OX or nil, not source.wide and OX + 31 or nil, mask)
                    box = x0 and {x0, y0, x1, y1}
                end
                source.parts = poses.cut(source.canvas, mask, box)
            end
            img, w, h, ox, oy = poses.compose(source.parts, pose), W, H, OX, OY
        else
            local root = pose.root or {0, 0}
            img = creatures.warp(source.canvas, kind.plan, step and 'walk' or strike and 'attack' or 'shift',
                step or strike, root[1], root[2], kind.swims)
            w, h, ox, oy = PW, PH, OX + PAD, OY + PAD
        end
        if mirrored then img = poses.mirror(img, w, h) end
        image = {source=source, name=name, pixels=sparse(img, w, h, ox, oy)}
        source.images[name] = image
    end
    -- never drop back to the game's sprite mid motion (it may face the other way): keep the last pose
    if not image and s.image and s.image.source == source then image = s.image end
    if not image then
        stats.late = (stats.late or 0) + 1
        return
    end
    s.image = image

    local key = table.concat({source.id, image.name, off_x, off_y}, '|')
    local frame = frames[key] or bake(image.pixels, key, off_x, off_y)

    for _, cell in pairs(cells) do vp[cell.layer][cell.index] = 0 end
    for _, tile in ipairs(frame) do
        local x, y = ax + tile[1], ay + tile[2]
        if inside(x, y) then
            -- the tile's own layer first; a glide can leave the six of them, then any free one serves
            local at, c = x * dim_y + y, CELL_AT[tile_key(tile[1], tile[2])]
            local layer = c and vp[CELLS[c][3]]
            if not layer or layer[at] ~= 0 then
                layer = nil
                for _, cell in ipairs(CELLS) do
                    if vp[cell[3]][at] == 0 then layer = vp[cell[3]] break end
                end
            end
            if layer then layer[at] = dfhack.textures.getTexposByHandle(tile[3]) end
        end
    end
    stats.drawn = stats.drawn + 1
end

---------------------------------------------------------------- liquids, weather, smoke, cave-ins

local function tile_pixels(texpos)
    local address = surface(texpos)
    if not address then return nil end
    local first, pixels = df.reinterpret_cast('uint32_t', address), {}
    for i = 0, 1023 do pixels[i + 1] = first:_displace(i).value end
    return pixels
end

---------------------------------------------------------------- vermin

-- Vermin are not units: one that has just shown up on a tile has moved, and flutters for a moment.
-- Like any creature, one that stays put stays still.
local VERMIN_TICKS = 16
local function draw_vermin(vp, tick, deadline)
    local layer, now = vp.screentexpos_vermin, {}
    local x0, y0, z = df.global.window_x, df.global.window_y, df.global.window_z
    local view = table.concat({x0, y0, z, vp.dim_x, vp.dim_y}, ',')
    for i = 0, vp.dim_x * vp.dim_y - 1 do
        local t = layer[i]
        if t > 0 then
            -- keyed by map position, so scrolling the camera is not movement
            local at = (x0 + floor(i / vp.dim_y)) .. ',' .. (y0 + i % vp.dim_y) .. ',' .. z .. ',' .. t
            local since = vermin_seen[at]
            if not since then since = view == vermin_view and tick or -VERMIN_TICKS end
            now[at] = since
            local age = tick - since
            if age < VERMIN_TICKS then
                local frame = floor(age / 4) % 4
                local key = 'v' .. t .. ':' .. frame
                local baked = frames[key]
                if not baked and os.clock() <= deadline then
                    local address = surface(t)
                    if address then
                        local canvas = {}
                        for n = 1, W * H do canvas[n] = 0 end
                        read_tile(address, canvas, OX, OY)
                        baked = bake(sparse(creatures.vermin(canvas, frame), W, H, OX, OY), key, 0, 0)
                    end
                end
                for _, tile in ipairs(baked or {}) do
                    if tile[1] == 0 and tile[2] == 0 then layer[i] = dfhack.textures.getTexposByHandle(tile[3]) end
                end
            end
        end
    end
    vermin_seen, vermin_view = now, view
end

local function render()
    local vp = df.global.gps.main_viewport
    if not vp.flag.active then return end
    if tile_count > MAX_TILES then drop_tiles() end
    if content_count % 500 == 499 then content_count = content_count + 1; drop_cache() end  -- long sessions
    local tick = df.global.cur_year * 403200 + df.global.cur_year_tick
    local x, y, z = df.global.window_x, df.global.window_y, df.global.window_z
    local units = dfhack.units.getUnitsInBox(x, y, z, x + vp.dim_x - 1, y + vp.dim_y - 1, z)
    local deadline = os.clock() + BAKE_SECONDS
    local index = 0
    for _, u in ipairs(units) do
        if dfhack.units.isActive(u) and not dfhack.units.isHidden(u) then
            if demo then index = index + 1 end
            draw_unit(u, vp, tick, deadline, demo and index or nil)
        end
    end
    draw_vermin(vp, tick, deadline)
    -- a cave-in makes everyone near it tremble
    for _, c in ipairs(environment.draw(vp, tick, tile_pixels)) do
        for _, u in ipairs(units) do
            if abs(u.pos.x - c.x) <= 6 and abs(u.pos.y - c.y) <= 6 and u.pos.z == c.z then shake_unit(u.id, tick) end
        end
    end
end

---------------------------------------------------------------- overlay and command

AnimatedOverlay = defclass(AnimatedOverlay, overlay.OverlayWidget)
AnimatedOverlay.ATTRS{
    desc='Animates every creature: walking, fighting and working.',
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
        state, shapes, species, unmatched, vermin_seen = {}, nil, {}, {}, {}
        drop_cache()
        environment.reset()
    end
end

if dfhack_flags.module then return end

local command = ...
if command == 'on' then enabled, failed = true, nil
elseif command == 'off' then enabled = false
elseif command == 'demo' then demo = not demo
end
print(('animated-fortress: %s | frames %d, sprites drawn %d, late %d, tiles baked %d, tiles %d, %.2f ms/frame (worst %.1f)'):format(
    failed and 'stopped by an error' or (enabled and 'on' or 'off'),
    stats.frames, stats.drawn, stats.late or 0, stats.baked, tile_count, stats.frames > 0 and stats.ms / stats.frames or 0, stats.worst))
local names = {}
for id in pairs(unmatched) do names[#names+1] = id end
if #names > 0 then
    table.sort(names)
    print('on screen but not animated (covered by something, or unknown image): ' .. table.concat(names, ' '))
end
if failed then print(failed) end
