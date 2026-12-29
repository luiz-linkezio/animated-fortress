--@ module = true
-- Pure pixel work: cut a finished sprite into limbs and re-pose it. No game access here.
-- A canvas is 96x64 (3x2 tiles) with the unit's own tile at (32,32). Pixels are ABGR, 0 = empty.
local floor, cos, sin, rad = math.floor, math.cos, math.sin, math.rad
W, H, OX, OY = 96, 64, 32, 32

-- Dwarf rest rectangles inside the unit tile {x0,y0,x1,y1}, first match wins, the rest is torso.
local BOXES = {
    {'foot_r', 0, 27, 16, 32}, {'foot_l', 16, 27, 32, 32}, {'head', 0, 0, 32, 18},
    {'hand_r', 0, 18, 11, 27}, {'hand_l', 22, 18, 32, 27},
    {'leg_r', 11, 24, 16, 27}, {'leg_l', 16, 24, 21, 27},
}
local ORDER = {'hand_r', 'leg_r', 'foot_r', 'leg_l', 'foot_l', 'torso', 'head', 'hand_l'}

local function alpha(p) return floor(p / 0x1000000) end

-- Held weapons. A shape is a 32x32 alpha mask (keys 0..1023). `grow` adds the one-pixel
-- outline the game draws around a composed sprite.
function grow(shape)
    local near = {}
    for i in pairs(shape) do
        local x, y = i % 32, math.floor(i / 32)
        for ny = math.max(0, y - 1), math.min(31, y + 1) do
            for nx = math.max(0, x - 1), math.min(31, x + 1) do near[ny * 32 + nx] = true end
        end
    end
    return near
end

-- 0..1: how much of the weapon image is on screen, times how much of the screen it explains
function weapon_score(seen, shape, near)
    local total, found, count, explained = 0, 0, 0, 0
    for i in pairs(shape) do total = total + 1; if seen[i] then found = found + 1 end end
    for i in pairs(seen) do count = count + 1; if near[i] then explained = explained + 1 end end
    if total == 0 or count == 0 then return 0 end
    return found / total * explained / count
end

-- where an adult dwarf's solid pixels sit inside the unit tile: the BOXES above were drawn for it
local REF = {x=7, y=2, w=19, h=30}

-- weapon_mask: set of canvas indexes (0-based) that belong to the held weapon, or nil.
-- box: {x0,y0,x1,y1} of another humanoid's body, to stretch the dwarf rectangles over it.
function cut(src, weapon_mask, box)
    local function place(i)  -- position in dwarf terms
        local x, y = i % W - OX, floor(i / W) - OY
        if box then
            x = floor((i % W - box[1]) * REF.w / (box[3] - box[1] + 1)) + REF.x
            y = floor((floor(i / W) - box[2]) * REF.h / (box[4] - box[2] + 1)) + REF.y
        end
        return x, y
    end
    local parts = {ground={}, weapon={}, fill=box ~= nil}  -- a stretched rig fills its seams
    for _, n in ipairs(ORDER) do parts[n] = {} end
    local hair = {}
    for i = 0, W * H - 1 do
        local p = src[i + 1]
        if p ~= 0 then
            local x, y = place(i)
            local name = 'torso'
            if alpha(p) < 255 then name = 'ground'
            elseif weapon_mask and weapon_mask[i] then name = 'weapon'
            elseif x < 0 then name = 'hand_r'
            elseif x >= 32 then name = 'hand_l'
            elseif y < 0 then name = 'head'
            else
                for _, b in ipairs(BOXES) do
                    if x >= b[2] and x < b[4] and y >= b[3] and y < b[5] then name = b[1] break end
                end
            end
            if name == 'head' and y >= 4 then hair[p] = true end
            parts[name][i] = p
        end
    end
    -- long beards reach the feet: pixels in the leg boxes with a head colour stay with the head
    for _, n in ipairs{'foot_r', 'foot_l', 'leg_r', 'leg_l'} do
        for i, p in pairs(parts[n]) do
            local _, y = place(i)
            if hair[p] and y < 30 then parts.head[i], parts[n][i] = p, nil end
        end
    end
    return parts
end

local function stamp(out, part, dx, dy)
    for i, p in pairs(part) do
        local x, y = i % W + dx, floor(i / W) + dy
        if x >= 0 and x < W and y >= 0 and y < H then out[y * W + x + 1] = p end
    end
end

local function centre(part, fallback_x, fallback_y)
    local sx, sy, n = 0, 0, 0
    for i in pairs(part) do sx, sy, n = sx + i % W, sy + floor(i / W), n + 1 end
    if n == 0 then return fallback_x, fallback_y end
    return floor(sx / n), floor(sy / n)
end

-- Nearest neighbour rotation around (cx,cy); positive is counter-clockwise on screen.
local function rotate(part, deg, cx, cy)
    if deg == 0 or not next(part) then return part end
    local out, c, s = {}, cos(rad(deg)), sin(rad(deg))
    for y = 0, H - 1 do
        for x = 0, W - 1 do
            local u, v = x - cx, y - cy
            local sx, sy = floor(cx + u * c - v * s + .5), floor(cy + u * s + v * c + .5)
            if sx >= 0 and sx < W and sy >= 0 and sy < H then
                local p = part[sy * W + sx]
                if p then out[y * W + x] = p end
            end
        end
    end
    return out
end

local function smear(out, cx, cy, strength)
    for step, r in ipairs{13, 12, 11} do
        local a = floor(strength * ({230, 170, 90})[step] / 255)
        for deg = 92, 195, 3 do  -- from straight above the hand round to the strike
            local x, y = floor(cx + r * cos(rad(deg)) + .5), floor(cy - r * sin(rad(deg)) + .5)
            if x >= 0 and x < W and y >= 0 and y < H then out[y * W + x + 1] = a * 0x1000000 + 0xE1FAFF end
        end
    end
end

-- Original tool art (ours, shippable). '.' empty; drawn with the grip on the hand.
local INK = {k=0xFF2E2A2A, m=0xFFB8B0AC, M=0xFFE6E2E0, w=0xFF2F5A8C, W=0xFF4578B0,
             r=0xFF3A3AA8, g=0xFF3E8C4A, y=0xFF3CC8E6, b=0xFFC87840, c=0xFFC8DCE6}
PROPS = {
    hammer   = {grip={2,7}, 'kkkkk', 'kMmmk', 'kkwkk', '..w..', '..w..', '..W..', '..W..', '..k..'},
    mallet   = {grip={2,6}, 'kkkkk', 'kWWWk', 'kwwwk', 'kkwkk', '..w..', '..w..', '..k..'},
    chisel   = {grip={1,4}, '.M.', '.m.', '.m.', 'kwk', 'kwk', '.k.'},
    saw      = {grip={1,8}, '.M.', '.Mk', '.M.', '.Mk', '.M.', '.Mk', '.M.', 'kwk', 'kwk'},
    cleaver  = {grip={1,6}, 'kMMk', 'kMmk', 'kMmk', 'kkmk', '.kw.', '.kw.', '..k.'},
    knife    = {grip={1,4}, '.M.', '.M.', '.m.', 'kkk', '.w.'},
    needle   = {grip={1,3}, 'M..', '.m.', '.mr', '..r'},
    ladle    = {grip={1,0}, '.k.', '.w.', '.w.', '.w.', '.w.', '.w.', 'kmk', 'kMk'},
    sickle   = {grip={3,6}, '.kkk.', 'kMMmk', 'kM..k', 'kk...', '..w..', '...w.', '...w.'},
    seeds    = {grip={2,3}, '.kkk.', 'kwWwk', 'kWyWk', 'kwwwk', '.kkk.'},
    broom    = {grip={2,1}, '..w..', '..w..', '..w..', '..w..', '..w..', '.kyk.', 'kyyyk', 'yyyyy'},
    jug      = {grip={2,3}, '.kkk.', '.kck.', 'kccck', 'kcbck', 'kcbck', '.kkk.'},
    quill    = {grip={0,5}, '....M', '...MM', '..MM.', '.MM..', '.M...', 'k....'},
    rod      = {grip={8,8}, 'c........', 'cw.......', 'c.w......', 'c..w.....', 'c...w....', 'c....w...', '......w..', '.......w.', '........k'},
    tongs    = {grip={2,6}, 'k...k', 'm...m', '.m.m.', '..m..', '.m.m.', '.k.k.', '.k.k.'},
    bandage  = {grip={2,2}, '.kkk.', 'kMMMk', 'kMrMk', 'kMMMk', '.kkk.'},
    brush    = {grip={1,5}, 'rrr', 'rrr', 'kmk', '.w.', '.w.', '.w.'},
    wrench   = {grip={2,6}, 'm...m', 'mm.mm', '.mmm.', '..m..', '..m..', '..m..', '..k..'},
    shears   = {grip={2,5}, 'M...M', '.M.M.', '..m..', '.k.k.', 'k.k.k', '.k.k.'},
    bucket   = {grip={3,0}, '..kkk..', '.k...k.', 'kbbbbbk', 'kwwwwwk', 'kmmmmmk', '.kwwwk.', '.kkkkk.'},
    gem      = {grip={2,2}, '..y..', '.yMy.', 'ybMby', '.yby.', '..y..'},
    bowl     = {grip={3,1}, 'g.g.g.g', 'kkkkkkk', 'kWWWWWk', '.kwwwk.', '..kkk..'},
    lead     = {grip={1,1}, 'kkk', 'k.k', 'kkk', '.w.', '..w', '..w'},
}

local function prop_part(name, hx, hy)
    local art, part = PROPS[name], {}
    if not art then return part end
    for row, line in ipairs(art) do
        for col = 1, #line do
            local ink = INK[line:sub(col, col)]
            local x, y = hx - art.grip[1] + col - 1, hy - art.grip[2] + row - 1
            if ink and x >= 0 and x < W and y >= 0 and y < H then part[y * W + x] = ink end
        end
    end
    return part
end

local function half(v) return v >= 0 and floor(v / 2) or -floor(-v / 2) end

-- pose: root={x,y} hand_r hand_l head foot_r foot_l, weapon=degrees, prop=name, prop_deg, smear, rigid
function compose(parts, pose)
    local out = {}
    for i = 1, W * H do out[i] = 0 end
    local rx, ry = table.unpack(pose.root or {0, 0})
    stamp(out, parts.ground, rx, 0)
    if pose.rigid then
        for _, n in ipairs(ORDER) do stamp(out, parts[n], rx, ry) end
        stamp(out, parts.weapon, rx, ry)
        return out
    end
    local function offset(n)
        local v = pose[n]
        if n == 'foot_r' or n == 'foot_l' then return rx + (v and v[1] or 0), v and v[2] or 0 end
        if n == 'leg_r' or n == 'leg_l' then
            local f = pose[n == 'leg_r' and 'foot_r' or 'foot_l']
            return rx + (f and half(f[1]) or 0), f and half(f[2]) or 0
        end
        return rx + (v and v[1] or 0), ry + (v and v[2] or 0)
    end
    local hx, hy = centre(parts.hand_r, OX + 8, OY + 22)
    local hdx, hdy = offset('hand_r')
    local armed = next(parts.weapon) ~= nil
    local deg = pose.weapon or 0
    local tool
    if pose.prop and not armed then
        tool = rotate(prop_part(pose.prop, hx, hy), pose.prop_deg or 0, hx, hy)
    end
    local blade = armed and rotate(parts.weapon, deg, hx, hy) or nil
    local raised = deg < -20
    for _, n in ipairs(ORDER) do
        local dx, dy = offset(n)
        if parts.fill then stamp(out, parts[n], half(dx), half(dy)) end
        stamp(out, parts[n], dx, dy)
        if n == 'hand_r' and blade and not raised then stamp(out, blade, hdx, hdy) end
    end
    if blade and raised then stamp(out, blade, hdx, hdy) end
    if tool then stamp(out, tool, hdx, hdy) end
    if pose.smear and (armed or tool) then smear(out, hx + hdx, hy + hdy, pose.smear) end
    return out
end

function mirror(img, w, h)
    w, h = w or W, h or H
    local out = {}
    for y = 0, h - 1 do
        for x = 0, w - 1 do out[y * w + x + 1] = img[y * w + (w - 1 - x) + 1] end
    end
    return out
end
