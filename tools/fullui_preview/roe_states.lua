-- roe_states.lua (12-11e roe2): the made-up RoE states the checks and the previews share (ids, goals and gates are the
-- game's own, from xi_pg_roe_names; the progress and the sparks are made up). -> { early, late, bad, EPOCH }
return function (P)
    local N = require('xi_pg_roe_names');
    local S = { EPOCH = 1765400000 + 3600 };   -- (a fixed clock: the limited-time block's countdown stays put)
    local function a(id, p) return { id, p }; end
    -- a level 75 Beastmaster alt levelling: 9 set, the tutorial's first steps done
    S.early = { sparks = 12480, accolades = 2150, timed = a(4020, 7),
        done = { [1] = true, [2] = true, [499] = true, [512] = true, [1232] = true, [1233] = true, [1234] = true, [100] = true },
        active = { a(12, 87), a(71, 6), a(241, 4), a(302, 2), a(488, 33), a(16, 120), a(1235, 0), a(4082, 12), a(57, 3) } };
    -- late game: all 30 slots, sparks at the cap, Unity
    local act = { a(4082, 30), a(4083, 11), a(4084, 22), a(3055, 6), a(3704, 4), a(817, 0), a(818, 1), a(3778, 0), a(1444, 312400),
        a(1445, 0), a(12, 199), a(16, 64), a(488, 100), a(700, 41), a(71, 9), a(72, 2), a(241, 10), a(557, 3), a(302, 7), a(57, 14) };
    local used = {};
    for _, x in ipairs(act) do used[x[1]] = true; end
    local ids = {};
    for id, o in pairs(N.obj) do if (o[3][1] == 1 and o[2] ~= 0 and not used[id] and o[3][2] >= 3) then ids[#ids + 1] = id; end end
    table.sort(ids);
    for _, id in ipairs(ids) do if (#act >= 30) then break; end act[#act + 1] = a(id, math.floor(N.obj[id][3][2] / 3)); used[id] = true; end
    local done = {};
    for id, o in pairs(N.obj) do
        if (id < 1500 and id ~= 1066 and id ~= 1445 and not (used[id] and o[3][1] == 0)) then done[id] = true; end
    end
    S.late = { sparks = 99999, accolades = 39163, timed = a(4020, 18), done = done, active = act };
    -- a malformed 0x111 (a progress over its goal), everything else good
    S.bad = { sparks = 12480, accolades = 2150, done = S.early.done, p111 = P.p111({ a(12, 87), a(71, 600) }) };
    return S;
end
