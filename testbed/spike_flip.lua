--@module = true
local overlay = require('plugins.overlay')
local cache = {}
local function pixels(texpos)
    local p = df.reinterpret_cast('uint8_t', df.global.enabler.textures.raws[texpos])
    local addr = df.reinterpret_cast('uint64_t', p:_displace(32)).value
    local first = df.reinterpret_cast('uint32_t', addr)
    local out = {}
    for i = 0, 1023 do out[i + 1] = first:_displace(i).value end
    return out
end
local function flipped(texpos)
    if not cache[texpos] then
        local src, out = pixels(texpos), {}
        for y = 0, 31 do for x = 0, 31 do out[y * 32 + x + 1] = src[(31 - y) * 32 + x + 1] end end
        cache[texpos] = dfhack.textures.createTile(out, 32, 32)
    end
    return dfhack.textures.getTexposByHandle(cache[texpos])
end
Spike = defclass(Spike, overlay.OverlayWidget)
Spike.ATTRS{default_enabled=true, viewscreens='dwarfmode', default_pos={x=1,y=1}, frame={w=1,h=1}, fullscreen=true}
function Spike:onRenderFrame()
    local vp = df.global.gps.main_viewport
    frames = (frames or 0) + 1
    for i = 0, vp.dim_x * vp.dim_y - 1 do
        local t = vp.screentexpos[i]
        if t > 0 then vp.screentexpos[i] = flipped(t) end
    end
end
OVERLAY_WIDGETS = {flip=Spike}
