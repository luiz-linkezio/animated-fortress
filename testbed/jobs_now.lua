-- what each citizen is doing right now, and centre on one who is at a workshop job we animate
local jobs = reqscript('internal/animated/jobs')
local seen, pick, choice = {}, nil, nil
for _, u in ipairs(dfhack.units.getCitizens(true)) do
    local job = u.job.current_job
    if job then
        local name = df.job_type[job.job_type]
        local h, p = dfhack.job.getHolder(job), u.pos
        local here = h and p.z == h.z and p.x >= h.x1 - 1 and p.x <= h.x2 + 1 and p.y >= h.y1 - 1 and p.y <= h.y2 + 1
            or not h and p.z == job.pos.z and math.abs(p.x - job.pos.x) <= 1 and math.abs(p.y - job.pos.y) <= 1
        local shop = h and (h:getType() == df.building_type.Workshop and df.workshop_type[h.type]
            or h:getType() == df.building_type.Furnace and df.furnace_type[h.type]) or nil
        local motion = jobs.lookup(name, shop)
        local key = ('%s | at site %s | %s'):format(name, here and 'yes' or 'no', tostring(motion))
        seen[key] = (seen[key] or 0) + 1
        if here and motion and motion ~= 'still' and (not pick or shop and not choice) then pick, choice = u, shop end
    end
end
for k, n in pairs(seen) do print(n, k) end
if pick then
    dfhack.gui.revealInDwarfmodeMap(pick.pos, true)
    local vp, r = df.global.gps.main_viewport, df.global.enabler.renderer
    local size = 32 * df.global.gps.viewport_zoom_factor // 128
    print('PICK', pick.id, df.job_type[pick.job.current_job.job_type], choice)
    dfhack.timeout(5, 'frames', function()
        local f = io.open('/t/pick.txt', 'w')
        f:write(('%d %d\n'):format(r.origin_x + (pick.pos.x - df.global.window_x - 1) * size, r.origin_y + (pick.pos.y - df.global.window_y - 1) * size))
        f:close()
    end)
end
