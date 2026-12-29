--@ module = true
-- What moves on the map besides creatures: liquids, rain and snow, smoke and dust, cave-ins.
-- The game draws liquids from flags and no weather at all, so those get tiles of our own on layers
-- under or over the units; its smoke-like sprites are churned in place. Fire it animates itself.
local effects = reqscript('internal/animated/effects')
local floor, abs = math.floor, math.abs
local FRAMES = effects.FRAMES

local UNDER_UNITS, ABOVE = 'screentexpos_building_one', 'screentexpos_high_flow'
local DEBRIS = 'screentexpos_signpost'  -- over the dust a real cave-in raises in ABOVE
local COLLAPSE_TICKS, COLLAPSE_RADIUS = 96, 4
-- game ticks each frame lasts: the game runs up to 100 a second, so rain is quick and water calm
local TICKS = {water=10, current=6, magma=8, billow=8, rain=2, snow=6, debris=6}
-- df.tile_liquid_flow_dir: south, east, northeast, west, northwest, southeast, southwest, north
local CURRENT = {[1]={0, 1}, [2]={1, 0}, [3]={1, -1}, [4]={-1, 0}, [5]={-1, -1}, [6]={1, 1}, [7]={-1, 1}, [10]={0, -1}}

handles = handles or {}   -- effect key -> texture handle
ours = ours or {}         -- texpos we made -> the game's texpos it replaced, or 0
cells = cells or {}       -- what to draw where, rebuilt a few times a second
seen_view = seen_view or nil
age = age or 0
collapses = collapses or {}
last_report = last_report or nil

function reset()
    for _, h in pairs(handles) do dfhack.textures.deleteHandle(h) end
    handles, ours, cells, seen_view, collapses, last_report = {}, {}, {}, nil, {}, nil
end

local function texture(key, pixels_of, original)
    local handle = handles[key]
    if not handle then
        local pixels = pixels_of()
        if not pixels then return nil end
        handle = dfhack.textures.createTile(pixels, 32, 32)
        handles[key] = handle
    end
    local t = dfhack.textures.getTexposByHandle(handle)
    ours[t] = original or 0
    return t
end

-- new cave-in reports since the last look; returns their positions
local function new_collapses(tick)
    local reports = df.global.world.status.reports
    local fresh = {}
    if #reports == 0 then return fresh end
    local newest = reports[#reports - 1].id
    if last_report then
        for i = #reports - 1, 0, -1 do
            local r = reports[i]
            if r.id <= last_report then break end
            if r.type == df.announcement_type.CAVE_COLLAPSE and r.pos.x >= 0 then
                local at = {x=r.pos.x, y=r.pos.y, z=r.pos.z, tick=tick}
                collapses[#collapses+1] = at
                fresh[#fresh+1] = at
            end
        end
    end
    last_report = newest
    return fresh
end

local function rebuild(vp, tick)
    cells = {}
    local x0, y0, z = df.global.window_x, df.global.window_y, df.global.window_z
    local weather = df.global.current_weather[2][2]
    local sky = weather == df.weather_type.Rain and 'rain' or weather == df.weather_type.Snow and 'snow' or nil
    local liquid, flow = vp.screentexpos_liquid_flag, vp.screentexpos_high_flow
    for i = 0, vp.dim_x * vp.dim_y - 1 do
        local x, y = x0 + floor(i / vp.dim_y), y0 + i % vp.dim_y
        local wet = liquid[i] ~= 0
        local shown = flow[i]
        if ours[shown] then shown = ours[shown] end  -- still holding our frame from last time
        local d
        if wet or sky then d = dfhack.maps.getTileFlags(x, y, z) end
        if wet and d and d.flow_size > 0 then
            local phase = (x * 3 + y * 5) % FRAMES
            if d.liquid_type == true or d.liquid_type == 1 then
                cells[#cells+1] = {i=i, layer=UNDER_UNITS, kind='magma', pace='magma', group='m', phase=phase}
            else
                local current = dfhack.maps.getTileBlock(x, y, z).liquid_flow[x % 16][y % 16]
                local dir = CURRENT[current.perm_flow_dir] or CURRENT[current.temp_dir]
                -- a current keeps one phase so crests join up; still water twinkles tile by tile
                cells[#cells+1] = {i=i, layer=UNDER_UNITS, kind='water', phase=dir and 0 or phase,
                    dx=dir and dir[1] or 0, dy=dir and dir[2] or 0}
                cells[#cells].group = 'w' .. cells[#cells].dx .. ',' .. cells[#cells].dy .. ':'
                cells[#cells].pace = dir and 'current' or 'water'
            end
        end
        if shown ~= 0 then
            cells[#cells+1] = {i=i, layer=ABOVE, kind='billow', source=shown, phase=(x + y) % FRAMES}
        elseif sky and d and d.outside and not d.hidden then
            local variant = (x * 7 + y * 13) % 5  -- two tiles in five stay clear
            if variant >= 1 and variant <= 3 then
                cells[#cells+1] = {i=i, layer=ABOVE, kind=sky, pace=sky, group=sky .. variant, variant=variant, phase=(x + y * 3) % 2}
            end
        end
    end
    for n = #collapses, 1, -1 do
        local c = collapses[n]
        if tick - c.tick >= COLLAPSE_TICKS or tick < c.tick then table.remove(collapses, n)
        elseif c.z == z then
            for x = c.x - COLLAPSE_RADIUS, c.x + COLLAPSE_RADIUS do
                for y = c.y - COLLAPSE_RADIUS, c.y + COLLAPSE_RADIUS do
                    local wx, wy = x - x0, y - y0
                    -- not every tile, or it reads as wallpaper; the rest falls in a wave outwards
                    if wx >= 0 and wy >= 0 and wx < vp.dim_x and wy < vp.dim_y and (x * 7 + y * 11) % 3 ~= 0 then
                        local away = math.max(abs(x - c.x), abs(y - c.y))
                        cells[#cells+1] = {i=wx * vp.dim_y + wy, layer=DEBRIS, kind='debris', group='d',
                            start=c.tick + away * 4 + (x + y * 2) % 3}
                    end
                end
            end
        end
    end
end

-- the pixels of one frame of a look
local function make(cell, f)
    local kind = cell.kind
    if kind == 'water' then return effects.water(f, cell.dx, cell.dy) end
    if kind == 'magma' then return effects.magma(f) end
    if kind == 'debris' then return effects.debris(f) end
    return effects[kind](f, cell.variant)
end

-- if the game does not repaint a layer every frame: take back the cells no longer wanted
local function release(vp, old)
    local keep = {}
    for _, cell in ipairs(cells) do keep[cell.layer .. cell.i] = true end
    for _, cell in ipairs(old) do
        if not keep[cell.layer .. cell.i] and cell.i < vp.dim_x * vp.dim_y then
            local layer = vp[cell.layer]
            if ours[layer[cell.i]] then layer[cell.i] = ours[layer[cell.i]] end
        end
    end
end

-- read(texpos) returns the 1024 pixels of a game tile, or nil. Returns the cave-ins just reported.
function draw(vp, tick, read)
    local fresh = new_collapses(tick)
    local view = table.concat({df.global.window_x, df.global.window_y, df.global.window_z, vp.dim_x, vp.dim_y}, ',')
    age = age + 1
    if view ~= seen_view or #fresh > 0 or age >= 10 then
        local old = cells
        rebuild(vp, tick)
        release(vp, old)
        seen_view, age = view, 0
    end

    -- zoomed out in the rain this loop runs thousands of times: look each texture up once a frame
    local layers = {[UNDER_UNITS]=vp[UNDER_UNITS], [ABOVE]=vp[ABOVE], [DEBRIS]=vp[DEBRIS]}
    local frames, memo, billows = {}, {}, {}
    for name, ticks in pairs(TICKS) do frames[name] = floor(tick / ticks) end
    for _, cell in ipairs(cells) do
        local layer, i = layers[cell.layer], cell.i
        local held = layer[i]
        local kind, t = cell.kind, nil
        if kind == 'billow' then
            local source = ours[held] or held
            if source ~= 0 then
                local f = (frames.billow + cell.phase) % FRAMES
                local key = source * FRAMES + f
                t = billows[key]
                if not t then
                    t = texture('b' .. source .. ':' .. f, function()
                        local pixels = read(source)
                        return pixels and effects.billow(pixels, f)
                    end, source)
                    billows[key] = t
                end
            end
        elseif held == 0 or ours[held] then  -- never cover something the game put there
            local f
            if kind == 'debris' then  -- falls once, timed from the cave-in
                f = floor((tick - cell.start) / TICKS.debris)
                if f < 0 or f >= FRAMES then f = nil end
            else
                f = (frames[cell.pace] + cell.phase) % FRAMES
            end
            if f then
                local group = memo[cell.group]
                if not group then group = {} memo[cell.group] = group end
                t = group[f]
                if not t then
                    t = texture(cell.group .. f, function() return make(cell, f) end)
                    group[f] = t
                end
            elseif held ~= 0 then
                layer[i] = 0
            end
        end
        if t and t ~= held then layer[i] = t end
    end
    return fresh
end
