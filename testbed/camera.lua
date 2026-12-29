-- centre the camera on the busiest group of citizens
local best, score
local units = dfhack.units.getCitizens(true)
for _, a in ipairs(units) do
    local n = 0
    for _, b in ipairs(units) do
        if a.pos.z == b.pos.z and math.abs(a.pos.x - b.pos.x) <= 9 and math.abs(a.pos.y - b.pos.y) <= 6 then n = n + 1 end
    end
    if not score or n > score then best, score = a, n end
end
dfhack.gui.revealInDwarfmodeMap(best.pos, true)
print('dwarves in view', score)
