--@ module = true
-- Original art for liquids, weather and falling rock, and a slow billow for the game's smoke and
-- dust sprites. Pure pixel work on 32x32 ABGR tiles.
local floor, sin, pi, abs = math.floor, math.sin, math.pi, math.abs
FRAMES = 8

local function blank()
    local p = {}
    for i = 1, 1024 do p[i] = 0 end
    return p
end

local function rgba(r, g, b, a) return a * 0x1000000 + b * 0x10000 + g * 0x100 + r end

-- coordinates wrap, so a pattern carries over into the next tile
local function put(p, x, y, color) p[floor(y) % 32 * 32 + floor(x) % 32 + 1] = color end

local RIPPLES = {{3, 4, 6}, {19, 9, 5}, {9, 15, 7}, {25, 20, 5}, {4, 25, 6}, {17, 29, 5}}

-- Short wave crests. They travel with the current (dx, dy), crest across it; still water twinkles.
function water(frame, dx, dy)
    local p = blank()
    local upright = dx ~= 0 and dy == 0  -- flowing sideways: the crests stand up
    for n, r in ipairs(RIPPLES) do
        local x, y, len, alpha = r[1], r[2], r[3], 120
        if dx == 0 and dy == 0 then
            local phase = (frame + n * 3) % FRAMES
            alpha = ({0, 45, 90, 135, 90, 45, 0, 0})[phase + 1]
            x = x + floor(phase / 3)
        else
            x, y = x + dx * frame * 32 / FRAMES, y + dy * frame * 32 / FRAMES
        end
        if alpha > 0 then
            for i = 0, len - 1 do
                local middle = i > 0 and i < len - 1
                local bend = middle and 1 or 0
                local color = rgba(190, 235, 255, middle and alpha or floor(alpha / 2))
                if upright then put(p, x - bend * dx, y + i, color) else put(p, x + i, y - bend, color) end
            end
        end
    end
    return p
end

local BUBBLES = {{7, 8, 0}, {23, 13, 3}, {12, 24, 5}, {27, 28, 2}}

-- Bubbles that swell and burst on magma.
function magma(frame)
    local p = blank()
    for _, b in ipairs(BUBBLES) do
        local age = (frame + b[3]) % FRAMES
        local r = ({0, 1, 2, 3, 3, 4})[age + 1]
        if r then
            for y = -r, r do
                for x = -r, r do
                    local d = x * x + y * y
                    local burst = age == 5
                    if d <= r * r + 1 and (not burst or d >= (r - 1) * (r - 1) + 1) then
                        local edge = burst or d > (r - 1) * (r - 1)
                        put(p, b[1] + x, b[2] + y, edge and rgba(255, 170, 40, burst and 150 or 230) or rgba(255, 235, 120, 235))
                    end
                end
            end
        end
    end
    return p
end

local DROPS = {{{5, 2}, {17, 19}, {27, 9}}, {{10, 12}, {22, 27}, {2, 23}}, {{14, 5}, {29, 17}, {7, 29}}}

-- Slanted streaks that fall fast; variant 1..3 keeps neighbouring tiles apart.
function rain(frame, variant)
    local p = blank()
    for _, d in ipairs(DROPS[variant]) do
        local x, y = d[1] - frame * 4, d[2] + frame * 8
        for i = 0, 8 do
            put(p, x - floor(i / 3), y + i, rgba(190, 215, 255, 80 + i * 20))
            put(p, x - floor(i / 3) + 1, y + i, rgba(150, 190, 240, 40 + i * 12))
        end
    end
    return p
end

function snow(frame, variant)
    local p = blank()
    for n, d in ipairs(DROPS[variant]) do
        local x = d[1] + floor(2 * sin(2 * pi * (frame + n * 2) / FRAMES) + .5)
        local y = d[2] + frame * 4
        for dy = 0, 1 do for dx = 0, 1 do put(p, x + dx, y + dy, rgba(255, 255, 255, 250)) end end
        for _, arm in ipairs{{-1, 0}, {2, 1}, {1, -1}, {0, 2}} do put(p, x + arm[1], y + arm[2], rgba(225, 235, 255, 150)) end
    end
    return p
end

local ROCKS = {{2, 0, 8}, {18, 2, 10}, {10, 9, 6}}

-- clipped to the tile, unlike put: a cloud that wrapped would show as a bar
local function disc(p, cx, cy, r, color)
    for y = math.max(0, cy - r), math.min(31, cy + r) do
        for x = math.max(0, cx - r), math.min(31, cx + r) do
            if (x - cx) * (x - cx) + (y - cy) * (y - cy) <= r * r then p[y * 32 + x + 1] = color end
        end
    end
end

local PUFFS = {{9, 25, 3}, {22, 22, 4}, {15, 19, 2}, {26, 28, 2}, {6, 18, 1}}

-- A cave-in: rocks drop once through the tile and burst into dust where they land.
function debris(frame)
    local p = blank()
    local fall = floor(frame * frame * 20 / 16)
    for _, r in ipairs(ROCKS) do
        local x, y, size = r[1], r[2] + fall, r[3]
        if frame <= 4 and y + size <= 32 then
            for dy = 0, size - 1 do
                for dx = 0, size - 1 do
                    local corner = (dx == 0 or dx == size - 1) and (dy == 0 or dy == size - 1)
                    local rim = dx == 0 or dy == 0 or dx == size - 1 or dy == size - 1
                    local lit = dx + dy < size - 1
                    if not corner then
                        put(p, x + dx, y + dy, rim and rgba(45, 38, 36, 255) or lit and rgba(170, 154, 138, 255) or rgba(120, 106, 96, 255))
                    end
                end
            end
        else
        end
    end
    local spread = frame - 3  -- the dust rises and thins once the rocks have landed
    if spread > 0 then
        for _, q in ipairs(PUFFS) do
            disc(p, q[1], q[2] - spread, q[3] + math.min(spread, 2), rgba(188, 172, 150, 230 - spread * 45))
            disc(p, q[1] - 1, q[2] - spread - 1, q[3], rgba(214, 202, 182, 230 - spread * 45))
        end
    end
    return p
end

-- The game's own smoke, miasma, mist or dust sprite, slowly churning. src: 32x32 pixels, 1-based.
function billow(src, frame)
    local out, t = blank(), 2 * pi * frame / FRAMES
    for y = 0, 31 do
        for x = 0, 31 do
            local sx = x - floor(2 * sin(t + y / 5) + .5)
            local sy = y - floor(1.5 * sin(t + x / 6 + 2) + .5)
            if sx >= 0 and sx < 32 and sy >= 0 and sy < 32 then out[y * 32 + x + 1] = src[sy * 32 + sx + 1] end
        end
    end
    return out
end
