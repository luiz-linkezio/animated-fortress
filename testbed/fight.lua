-- make one armed citizen berserk and look at them (test copy only, never save)
local who
for _, u in ipairs(dfhack.units.getCitizens(true)) do
    if dfhack.units.isAdult(u) then
        who = who or u
        for _, it in ipairs(u.inventory) do if it.mode == df.inv_item_role_type.Weapon then who = u end end
    end
end
who.mood = df.mood_type.Berserk
dfhack.gui.revealInDwarfmodeMap(who.pos, true)
df.global.pause_state = false
print('berserk', who.id)
