-- check_targeting.lua (r17f, lane "targeting"): run.lua's "targeting check (r17f)" block. Each state of
-- scenarios_targeting.lua in all four shapes (and the left-handed ones mirrored):
--   chips   on the thumb's wall, inside the zone (45-75% of the height upright, 35-80% turned) unless the drawer or
--           the band pushes them up, 40 high, at least 150 wide, 8 apart, claimed by you first then the nearest from
--           the foot; no overlap with the party, band, drawer, chat, plate (and F.Slots.overlaps() empty)
--   capsule beside the target's chip: its X presses Escape, Attack sends "/attack <t>"
--   fan     nothing targeted: Menu / Magic / Abilities / Items + X; a monster: Attack / Check / X; an NPC: Talk / Check
--           / X; a player: Tell / Check / X; the spec's sizes, none touching, on screen, mirrored on the left; a tap
--           on the empty picture closes it, its X presses Escape
--   always  a visible X / Cancel reachable whenever a target exists (inside the frame's touch areas; it presses Escape)
--   follow  a fake scene camera: a known point lands where it should, a point behind the camera and one off the side
--           give no chip, five at most, no two finger areas sharing a point, no overlaps; a tap targets; the marker
-- Returns the summary line; failures go to ERRORS (run.lua's).
return function (E)
    local frame_float, SCREENS, SC, MOCK, REG, K, F = E.frame_float, E.SCREENS, E.SC, E.MOCK, E.REG, E.K, E.F;
    local Fl = require('xi_ui_float');
    local Fo = require('xi_ui_follow');
    local Sl = Fl.Slots;
    local TG = package.loaded['scenarios_targeting_TG'];
    local n_states, n_chips, n_caps, n_fans, n_x, n_follow, n_taps = 0, 0, 0, 0, 0, 0, 0;
    local function err(t) ERRORS[#ERRORS + 1] = 'targeting: ' .. t; end
    local function over(a, b, m) m = m or 0; return a[1] < b[1] + b[3] - m and b[1] < a[1] + a[3] - m and a[2] < b[2] + b[4] - m and b[2] < a[2] + a[4] - m; end
    local list = {};
    for _, sc in ipairs(SC(MOCK, F, REG, K)) do if (sc.tg and (E.FILTER == nil or sc.name:find(E.FILTER, 1, true))) then list[#list + 1] = sc; end end
    if (TG == nil) then err('scenarios_targeting.lua not loaded'); return 'targeting check (r17f): not run'; end
    local function start(sc, scr)
        if (sc.teardown) then sc.teardown(scr); end
        sc.setup(scr);
        K.frame(scr.W - 12);
        local c;
        for _ = 1, (E.FRAMES or 6) do c = frame_float(scr, sc); end   -- (from another state: the fan and the chips read each other's last frame, settled in a few)
        return c;
    end
    -- a finger down and up at x, y: the host's commands it sent
    local function tap(sc, scr, x, y)
        local n0 = #REG.cmds;
        frame_float(scr, setmetatable({ press = { x, y } }, { __index = sc }));
        frame_float(scr, setmetatable({ keep_touch = true }, { __index = sc }));
        local out = {};
        for k = n0 + 1, #REG.cmds do out[#out + 1] = REG.cmds[k]; end
        n_taps = n_taps + 1;
        return out;
    end
    local function has(cmds, want) for _, c in ipairs(cmds) do if (c == want) then return true; end end return false; end
    local function listed(x, y)
        for _, r in ipairs(REG.hits or {}) do if (x >= r[1] and y >= r[2] and x < r[1] + r[3] and y < r[2] + r[4]) then return true; end end
        return false;
    end
    local function find_x()
        for _, b in ipairs(Fl.capsule_btns or {}) do if (b[5] == 'X' or b[5] == 'X Disengage') then return b, 'capsule'; end end
        for _, b in ipairs(Fl.fan_rects or {}) do if (b.x) then return b, 'fan'; end end
        return nil;
    end
    local function labels()
        local t = {};
        for _, b in ipairs(Fl.fan_rects or {}) do t[b[5]] = b; end
        return t;
    end
    local FAN_WANT = {
        fan_none = { 'Menu', 'Magic', 'Abilities', 'Items', 'Cancel' }, fan_left = { 'Menu', 'Magic', 'Abilities', 'Items', 'Cancel' },
        fan_mob = { 'Attack', 'Cancel', 'Menu', 'Items' }, fan_mob_light = { 'Attack', 'Cancel', 'Menu', 'Items' },
        fan_engaged = { 'Attack', 'Disengage', 'Menu', 'Items' },
        fan_npc = { 'Talk', 'Check', 'Cancel' }, fan_player = { 'Tell', 'Check', 'Cancel' } };
    local FAN_NOT = { fan_npc = { 'Attack' }, fan_player = { 'Attack', 'Talk' }, fan_none = { 'Attack', 'Check' } };
    -- (hotfix tgt) the column is the target plus what fights you or your party: the mock's two claims (Apex Toad yours,
    -- Apex Eft Torvin's), and the Apex Bat when it is the target
    local CHIP_STATES = { idle = 2, selected = 3, band = 1, drawer = 1, left = 3, engaged = 1, engaged_other = 1, fan_npc = 1, selected_ffxi = 3, selected_light = 3 };
    for _, sc in ipairs(list) do
        local stem = sc.name:match('tg_(.*)$');
        local o = sc.tg;
        for sname, scr in pairs(SCREENS) do
            local where = sc.name .. ' ' .. sname;
            local cmds = start(sc, scr);
            n_states = n_states + 1;
            local W, HF = scr.W, scr.H;
            local side = scr.land and (scr.side or 0) or 0;
            local left = o.left == true;
            -- ---------------------------------------------------------------- the overlap registry
            for _, b in ipairs(Sl and Sl.overlaps() or {}) do
                err(('%s: %s %d,%d %dx%d over %s %d,%d %dx%d'):format(where, b[1], b[3][1], b[3][2], b[3][3], b[3][4], b[2], b[4][1], b[4][2], b[4][3], b[4][4]));
            end
            -- ---------------------------------------------------------------- chips
            local chips = Fl.chip_rects or {};
            local want_n = CHIP_STATES[stem];
            if (stem == 'fan_npc' and scr.land) then want_n = nil; end   -- (turned, the NPC's fan takes the column: no room is right)
            if (want_n and #chips < want_n) then err(('%s: %d chips, %d at least wanted'):format(where, #chips, want_n)); end
            if (stem == 'idle' and #chips ~= 2) then err(('%s: %d chips, 2 wanted'):format(where, #chips)); end
            -- (visuals, Onzozo 8 Dec: out of the camera thumb's rest) high on the side; the old thumb zone only past a long party
            local z0 = Fl.Targeting.zone(scr.land);
            local _, z1 = Fl.Targeting.zone(scr.land, true);
            if (Fl.chip_zone) then z0, z1 = math.min(z0, Fl.chip_zone[1]), math.max(z1, Fl.chip_zone[2]); end   -- (r17r3: below iOS's items, turned)
            local pushed = o.drawer or o.band or #(Fl.fan_rects or {}) > 0;
            local fr = Fl.frame_rects or {};
            local others = {};
            for _, k in ipairs({ 'party', 'job', 'chat', 'home', 'vitals', 'buffs', 'cast' }) do if (fr[k]) then others[#others + 1] = { k, fr[k] }; end end
            if (Fl.plate_rect) then others[#others + 1] = { 'plate', Fl.plate_rect }; end
            if (REG.drawer and REG.drawer.open) then others[#others + 1] = { 'drawer', { REG.drawer.x, REG.drawer.y, REG.drawer.w, REG.drawer.h } }; end
            for _, b in ipairs(Fl.bubbles or {}) do if (b.rect and b.rect[3] > 0) then others[#others + 1] = { 'chat bubble', b.rect }; end end
            for i, c in ipairs(chips) do
                n_chips = n_chips + 1;
                if (c[4] ~= 40) then err(('%s: chip %s %d high, 40 wanted'):format(where, c[6], c[4])); end
                if (c[3] < Fl.Targeting.CHIP_W - 0.5) then err(('%s: chip %s %d wide, %d wanted'):format(where, c[6], c[3], Fl.Targeting.CHIP_W)); end
                local wall = left and c[1] or (W - (c[1] + c[3]));
                -- (r17r1) the column in from iOS's status items (F.keepout, the inner screen turned): its wall is theirs
                local tr = fr.targets;
                for _, k in ipairs(Fl.keepout or {}) do
                    if (not left and tr and tr[2] < k[2] + k[4] and tr[2] + tr[4] > k[2]) then wall = math.min(wall, math.max(0, k[1] - 6 - (c[1] + c[3]))); end
                end
                if (wall > 8 + side + 0.5) then err(('%s: chip %s %d pt off the %s wall'):format(where, c[6], wall, left and 'left' or 'right')); end
                if (not pushed and (c[2] < HF * z0 - 0.5 or c[2] + c[4] > HF * z1 + 0.5)) then
                    err(('%s: chip %s at %d..%d, outside the thumb zone %d..%d'):format(where, c[6], c[2], c[2] + c[4], HF * z0, HF * z1));
                end
                for _, q in ipairs(others) do if (over(c, q[2], 0.5)) then err(('%s: chip %s over the %s'):format(where, c[6], q[1])); end end
                if (i > 1) then
                    local p = chips[i - 1];   -- (the one under it)
                    if (p[2] - (c[2] + c[4]) < 8 - 0.5) then err(('%s: chips %s and %s %d apart, 8 wanted'):format(where, p[6], c[6], p[2] - (c[2] + c[4]))); end
                    local mp, mc = MOCK.mobs[p[5]], MOCK.mobs[c[5]];
                    local cp, cc = mp and Fl.Targeting and (mp.claim == 0x10001 or mp.claim == 0x10003), mc and (mc.claim == 0x10001 or mc.claim == 0x10003);
                    if (mp and mc and ((cc and not cp) or (cp == cc and mc.dist < mp.dist))) then
                        err(('%s: chip %s above %s (yours first, then the nearest from the foot)'):format(where, c[6], p[6]));
                    end
                end
                if (c.on and o.target ~= c[5]) then err(('%s: chip %s marked the target'):format(where, c[6])); end
            end
            -- ---------------------------------------------------------------- the capsule (fix2, the phone gate: none turned with the pad open, the pad attacks)
            local tgt_chip;
            for _, c in ipairs(chips) do if (c.on) then tgt_chip = c; end end
            if (tgt_chip and Fl.pad_low_band == nil and stem ~= 'fan_mob' and stem ~= 'fan_mob_light' and stem ~= 'fan_engaged') then
                n_caps = n_caps + 1;
                local cr = Fl.capsule_rect;
                if (cr == nil) then err(where .. ': no capsule beside the target\'s chip');
                else
                    if (left and cr[1] < tgt_chip[1] + tgt_chip[3]) then err(where .. ': the capsule not right of the chip (left-handed)'); end
                    if (not left and cr[1] + cr[3] > tgt_chip[1]) then err(where .. ': the capsule not left of the chip'); end
                    for _, q in ipairs(others) do if (over(cr, q[2], 0.5)) then err(('%s: the capsule over the %s'):format(where, q[1])); end end
                end
                local btn = {};
                for _, b in ipairs(Fl.capsule_btns or {}) do btn[b[5]] = b; end
                if (btn.Attack == nil) then err(where .. ': no Attack in the capsule'); end
                -- (r17r1, Onzozo: "The disengagement should be the x button next to attack when actively engaged")
                if (o.status == 1 and btn['X Disengage'] == nil) then err(where .. ': (r17r1) the X is not Disengage while fighting'); end
                if (o.status ~= 1 and btn['X Disengage']) then err(where .. ': the X is Disengage while not fighting'); end
                if (btn.Disengage) then err(where .. ': a Disengage button of its own (r17r1: the X only)'); end
                if (btn['X Disengage']) then
                    local b = btn['X Disengage'];
                    Fl.dis_sent = nil;
                    local got = tap(sc, scr, b[1] + b[3] * 0.5, b[2] + b[4] * 0.5);
                    if (not has(got, '/attack off')) then err(where .. ': the X (Disengage) sent ' .. table.concat(got, ',') .. ', not /attack off'); end
                    start(sc, scr);
                    btn.X = b;   -- (its place: next to Attack, as the X)
                end
                if (btn.X == nil) then err(where .. ': no X in the capsule'); end
                -- the main action is the one next to the chip
                if (btn.Attack and btn.X) then
                    local da = left and (btn.Attack[1] - (tgt_chip[1] + tgt_chip[3])) or (tgt_chip[1] - (btn.Attack[1] + btn.Attack[3]));
                    local dx = left and (btn.X[1] - (tgt_chip[1] + tgt_chip[3])) or (tgt_chip[1] - (btn.X[1] + btn.X[3]));
                    if (da > dx) then err(where .. ': Attack is not the one next to the chip'); end
                end
                if (btn.X) then
                    local b = btn.X;
                    local got = tap(sc, scr, b[1] + b[3] * 0.5, b[2] + b[4] * 0.5);
                    if (o.status ~= 1 and not has(got, 'press:escape')) then err(where .. ': the capsule\'s X sent ' .. table.concat(got, ',') .. ', not press:escape'); end
                    start(sc, scr);
                end
                if (btn.Attack) then
                    local b;
                    for _, q in ipairs(Fl.capsule_btns or {}) do if (q[5] == 'Attack') then b = q; end end
                    local got = b and tap(sc, scr, b[1] + b[3] * 0.5, b[2] + b[4] * 0.5) or {};
                    local fought = o.status == 1 and (o.battle or o.target) == o.target;
                    if (fought and #got > 0 and table.concat(got, ','):find('/attack')) then err(where .. ': Attack on the monster fought sent ' .. table.concat(got, ',')); end
                    if (not fought and not has(got, '/attack <t>')) then err(where .. ': the capsule\'s Attack sent ' .. table.concat(got, ',') .. ', not /attack <t>'); end
                    start(sc, scr);
                end
            end
            -- ---------------------------------------------------------------- the fan
            local want = FAN_WANT[stem];
            if (want) then
                n_fans = n_fans + 1;
                local L = labels();
                for _, w in ipairs(want) do if (L[w] == nil) then err(('%s: no %s in the fan'):format(where, w)); end end
                for _, w in ipairs(FAN_NOT[stem] or {}) do if (L[w]) then err(('%s: %s in the fan'):format(where, w)); end end
                if (stem == 'fan_none' or stem == 'fan_left') then
                    local n = 0; for _ in pairs(L) do n = n + 1; end
                    if (n ~= 5) then err(('%s: %d buttons in the fan, 5 wanted'):format(where, n)); end
                end
                if (#(Fl.fan_rects or {}) > 6) then err(where .. ': more than six in the fan'); end
                for i, a in ipairs(Fl.fan_rects or {}) do
                    local d = a.d;
                    local wd = a.x and 38 or (i == 1 and 68 or 54);
                    if (d ~= wd) then err(('%s: fan %s %d pt, %d wanted'):format(where, a[5], d, wd)); end
                    if (a[3] < 44) then err(('%s: fan %s finger area %d'):format(where, a[5], a[3])); end
                    local bx = a.box;
                    if (bx[1] < side + 8 - 0.5 or bx[3] > W - side - 8 + 0.5 or bx[2] < 0 or bx[4] > HF) then err(('%s: fan %s off the screen'):format(where, a[5])); end
                    if (left and bx[3] > W * 0.5) then err(('%s: fan %s past the middle (left-handed)'):format(where, a[5])); end
                    if (not left and bx[1] < W * 0.5 - 40) then err(('%s: fan %s far from the thumb'):format(where, a[5])); end
                    for j, b in ipairs(Fl.fan_rects or {}) do
                        if (j > i and over({ bx[1], bx[2], bx[3] - bx[1], bx[4] - bx[2] }, { b.box[1], b.box[2], b.box[3] - b.box[1], b.box[4] - b.box[2] })) then
                            err(('%s: fan %s and %s touch'):format(where, a[5], b[5]));
                        end
                    end
                    if (not listed(a[1] + a[3] * 0.5, a[2] + a[4] * 0.5)) then err(('%s: fan %s outside the touch areas'):format(where, a[5])); end
                    local seen = false;
                    for _, c in ipairs(cmds) do if (c[1] == 'text' and c[5] == a[5]) then seen = true; end end
                    if (not seen and Fl.Targeting.FAN.labels) then err(('%s: fan %s has no label'):format(where, a[5])); end   -- (visuals: icons alone, Onzozo)
                end
                -- a tap on the empty picture closes the open fan (nothing sent); its X presses Escape
                if (Fl.fan_open) then
                    -- (an empty point of the picture: under no touch area but the screen-wide catcher's)
                    local px, py;
                    for gy = 0.30, 0.7, 0.04 do
                        for gx = 0.2, 0.8, 0.04 do
                            local x, y = W * gx, HF * gy;
                            local free = true;
                            for _, r in ipairs(REG.hits or {}) do
                                if (r[3] < W * 0.9 and x >= r[1] - 4 and y >= r[2] - 4 and x < r[1] + r[3] + 4 and y < r[2] + r[4] + 4) then free = false; end
                            end
                            if (free and px == nil) then px, py = x, y; end
                        end
                    end
                    if (px == nil) then err(where .. ': no empty picture to tap'); px, py = 0, 0; end
                    local got = tap(sc, scr, px, py);
                    if (Fl.fan_open) then err(('%s: a tap on the picture at %d,%d left the fan open'):format(where, px, py)); end
                    if (#got > 0) then err(('%s: a tap on the picture sent %s'):format(where, table.concat(got, ','))); end
                    start(sc, scr);
                end
                local X = L.Cancel;
                if (X) then
                    local got = tap(sc, scr, X[1] + X[3] * 0.5, X[2] + X[4] * 0.5);
                    if (not has(got, 'press:escape')) then err(where .. ': the fan\'s X sent ' .. table.concat(got, ',') .. ', not press:escape'); end
                    if (Fl.fan_open) then err(where .. ': the fan stayed open after its X'); end
                    start(sc, scr);
                end
                if (L.Menu) then
                    local m = L.Menu;
                    tap(sc, scr, m[1] + m[3] * 0.5, m[2] + m[4] * 0.5);
                    if (Fl.pop ~= 'Menu') then err(where .. ': the fan\'s Menu opened ' .. tostring(Fl.pop)); end
                    Fl.pop = nil;
                    start(sc, scr);
                end
                if (L.Attack) then
                    local m = L.Attack;
                    local got = tap(sc, scr, m[1] + m[3] * 0.5, m[2] + m[4] * 0.5);
                    local fought = o.status == 1 and (o.battle or o.target) == o.target;
                    if (fought and table.concat(got, ','):find('/attack')) then err(where .. ': the fan\'s Attack on the one fought sent ' .. table.concat(got, ','));
                    elseif (not fought and not has(got, '/attack <t>')) then err(where .. ': the fan\'s Attack sent ' .. table.concat(got, ',')); end
                    start(sc, scr);
                end
            end
            -- ---------------------------------------------------------------- an X whenever a target exists
            if ((o.target or 0) ~= 0) then
                local b, from = find_x();
                -- (fix2, the phone gate) turned with the pad open the pad's own Cancel disc (the host's) is the X: no capsule
                if (b == nil and Fl.pad_low_band ~= nil and Fl.drawer and Fl.drawer.open) then n_x = n_x + 1;
                elseif (b == nil) then err(where .. ': a target and no X / Cancel on screen');
                else
                    n_x = n_x + 1;
                    local cx, cy = b[1] + b[3] * 0.5, b[2] + b[4] * 0.5;
                    if (cx < 0 or cx > W or cy < 0 or cy > HF) then err(where .. ': the X is off the screen'); end
                    if (not listed(cx, cy)) then err(where .. ': the X (' .. from .. ') is outside the touch areas'); end
                    Fl.dis_sent = nil;
                    local got = tap(sc, scr, cx, cy);
                    local want = (o.status == 1) and '/attack off' or 'press:escape';   -- (r17r1: fighting, the X is Disengage)
                    if (not has(got, want)) then err(where .. ': the X (' .. from .. ') sent ' .. table.concat(got, ',') .. ', not ' .. want); end
                    start(sc, scr);
                end
                if (scr.W > 0 and not o.camera and Fl.plate_rect == nil) then err(where .. ': a target and no plate'); end
            end
            -- ---------------------------------------------------------------- follow
            if (o.camera) then
                n_follow = n_follow + 1;
                local ord = Fo.order;
                if (not (ord and ord[1] == 1 and ord[2] == 3 and ord[3] == 2 and ord[4] == 1)) then err(where .. ': the axes not learned from the player'); end
                if (TG.project(100, 0, TG.CAM_Y - 1) ~= nil) then err('the fake camera projects a point behind it'); end
                local fchips = Fo.chips or {};
                if (#fchips > 5) then err(('%s: %d follow chips, 5 at most'):format(where, #fchips)); end
                if (#fchips == 0) then err(where .. ': no follow chips'); end
                local by = {};
                for _, r in ipairs(fchips) do by[r[5].idx] = r; end
                if (by[251]) then err(where .. ': a chip for the monster behind the camera'); end
                if (by[262]) then err(where .. ': a chip for the monster off the side'); end
                -- the known point: the Apex Toad's head (the nearest: placed first, never nudged)
                local H = (Fl.drawer and Fl.drawer.open) and (Fl.drawer.y - 2) or (HF - (scr.land and 21 or 34));
                local p = TG.POS[210];
                local u, v = TG.project(p[1], 0 - Fo.HEAD, p[2]);   -- (x, up, depth: the learned order 1,3,2 with up's sign +)
                local r = by[210];
                if (r) then
                    local ex, ey = u * W, v * H;
                    if (math.abs(r[1] + r[3] * 0.5 - ex) > 1.5 and r[1] > 8.5 and r[1] + r[3] < W - 8.5) then err(('%s: the Apex Toad\'s chip at x %d, %d wanted'):format(where, r[1] + r[3] * 0.5, ex)); end
                    if (math.abs(r[2] + r[4] - ey) > 1.5 and o.extra ~= 'alike') then err(('%s: the Apex Toad\'s chip foot at %d, %d wanted (its head)'):format(where, r[2] + r[4], ey)); end
                    -- a tap on it targets it
                    local got = tap(sc, scr, r[1] + r[3] * 0.5, r[2] + r[4] * 0.5);
                    if (not has(got, 'target:210')) then err(where .. ': a tap on the Apex Toad\'s chip sent ' .. table.concat(got, ',')); end
                    start(sc, scr);
                elseif (o.extra == nil) then
                    -- (hidden only where a panel of ours is: say which)
                    local ok = false;
                    local spot = { u * W - 85, v * H - 36, 170, 48 };   -- (its widest chip and finger area)
                    for _, a in ipairs(Fl.follow_avoid or {}) do if (a[3] and over(spot, a)) then ok = true; end end
                    if (not ok) then err(where .. ': no chip for the Apex Toad in plain view'); end
                end
                for i, a in ipairs(fchips) do
                    local fa = Fo.finger(a);
                    for j, b in ipairs(fchips) do if (j > i and over(fa, Fo.finger(b))) then err(('%s: follow chips %s and %s share a finger'):format(where, a[5].name, b[5].name)); end end
                    for _, q in ipairs(others) do if (over(fa, q[2], 0.5)) then err(('%s: follow chip %s over the %s'):format(where, a[5].name, q[1])); end end
                    for _, c in ipairs(chips) do if (over(fa, c)) then err(('%s: follow chip %s over the side chip %s'):format(where, a[5].name, c[6])); end end
                end
                if ((o.target or 0) ~= 0 and Fo.mark == nil and Fl.capsule_rect == nil) then err(where .. ': no marker over the target'); end   -- (visuals: the actions' few seconds beside the chip may cover it)
            end
            sc.teardown(scr);
        end
    end
    return ('targeting check (r17f): %d states, %d chips, %d capsules, %d fans, %d X checks, %d follow states, %d taps'):format(
        n_states, n_chips, n_caps, n_fans, n_x, n_follow, n_taps);
end
