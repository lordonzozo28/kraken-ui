-- check_lootfloat.lua (pg-loot lane, Onzozo 8 Dec: loot "like floating icons that float up like ... World of Warcraft does
-- combat text from either the left or right hand side of a character"): drives the REAL floating layer on the preview's
-- fake game. In the four shapes: a single pool drop (the item's icon, never a banner), five at once and two more (at
-- most 5 up, none overlapping, the rest queued then shown: nothing skipped), the same item twice in 1 s (one row, x2),
-- a key item (the key glyph, 6 s), gil (a coin, the amount), the chat lines parsed, the player's projection the anchor
-- and the left side when the right is covered, rising over its life (still under Animations off), clear of the target
-- bar / band / map panel, no finger taken, /fullui loot float off -> the old banner, on -> back.
--   build/luajit tools/fullui_preview/check_lootfloat.lua [kraken-ui/ashita]
local STAGE = arg and arg[1] or 'kraken-ui/ashita';
local HERE = (arg and arg[0] or ''):match('^(.*)/') or 'tools/fullui_preview';
local f = assert(io.open(HERE .. '/run.lua', 'rb'));
local src = f:read('*a'); f:close();
local cut = src:find('\n%-+ scenarios\nlocal SC0');
assert(cut, 'check_lootfloat: run.lua has no scenarios marker to cut at');
local body = [==[
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; io.stdout:write('FAIL ', what, '\n'); end end
local Fl = require('xi_ui_float');
Fl.cfg.log_stacks = 'stacked';   -- (hot-stacks C) the floats' own lane (LF.draw): the old arrangement keeps it; side by side they
-- enter the chat column (check_stacks)
local LF = require('xi_ui_lootfloat');
local Toast = require('xi_ui_toast');
local Fo = require('xi_ui_follow');
local O = { name = 'lootfloat', drawer_model = true };
local function frames(scr, n) for _ = 1, n or 1 do frame_float(scr, O); end end
local function over(a, b) return a[1] < b[1] + b[3] and b[1] < a[1] + a[3] and a[2] < b[2] + b[4] and b[2] < a[2] + a[4]; end
local function no_overlap(list) for i = 1, #list do for j = i + 1, #list do if (over(list[i], list[j])) then return false; end end end return true; end
local function command(line) local e = { command = line }; for _, fn in pairs(REG.events.command or {}) do fn(e); end return e; end
local function d2(id)   -- 0x0D2: an item into the pool (id at 0x10, "already in the pool" at 0x15 zero)
    local data = string.rep('\0', 0x10) .. string.char(id % 256, math.floor(id / 256)) .. string.rep('\0', 0x20);
    F.on_packet({ id = 0x0D2, data = data });
end
local function hits_touch(rs)
    for _, h in ipairs(REG.hits or {}) do for _, r in ipairs(rs) do
        if (math.abs(h[1] - r[1]) < 0.5 and math.abs(h[2] - r[2]) < 0.5 and math.abs(h[3] - r[3]) < 0.5) then return true; end
    end end
    return false;
end
-- the host's projection (xi.ui.project(x, y, z) -> u, v, depth, age): the player where PU, PV say; nil: none (fixed spot)
local PU, PV, AGE = nil, nil, 0;
local proj0 = xi.ui.project;
xi.ui.project = function () if (PU == nil) then return nil; end return PU, PV, 0.3, AGE; end
Fo.order, Fo.votes = Fo.ORDERS[1], 20;
local function reset() LF.clear(); if (Toast) then Toast.queue = {}; end Fl.cfg.no_motion = false; PU, PV, AGE = nil, nil, 0; end
for _, sn in ipairs({ 'cover', 'inner', 'cover_land', 'inner_land' }) do
    local scr = SCREENS[sn];
    Fl.bubbles = {}; Fl.pins = {}; Fl.pop = nil; Fl.band_full = false; Fl.cfg.drawer_open = false;
    MOCK.target_index, MOCK.my_status = 0, 0;
    reset();
    frames(scr, 2);
    -- 1. a single pool drop: a float, not the top-middle banner; the item's icon; never a finger
    d2(786);
    frames(scr, 3);
    ok(#LF.rects == 1, sn .. ': one pool drop, one row (' .. #LF.rects .. ')');
    ok(Toast.current() == nil, sn .. ': no treasure banner while the loot float is on');
    local e1 = LF.live[1];
    ok(e1 and e1.kind == 'pool' and e1.id == 786, sn .. ': the pool row has the item id (its icon)');
    ok(LF.anchor_kind == 'fixed', sn .. ': no projection: the fixed spot');
    ok(not hits_touch(LF.rects), sn .. ': the loot rows take no finger');
    -- it rises over its life
    local y0 = LF.rects[1] and LF.rects[1][2];
    MOCK.clock = MOCK.clock + 1.5; frames(scr, 1);
    local y1 = LF.rects[1] and LF.rects[1][2];
    ok(y0 and y1 and y0 - y1 > 20, sn .. ': it rises (' .. tostring(y0) .. ' -> ' .. tostring(y1) .. ')');
    MOCK.clock = MOCK.clock + 3; frames(scr, 2);
    ok(#LF.rects == 0 and #LF.live == 0, sn .. ': gone after ~4 s');
    -- 2. five at once and two more: 5 up, the rest wait, nothing skipped
    reset();
    local names = { 'Beehive Chip', 'Bat Wing', 'Orichalcum Ingot', 'Dragon Heart', 'Ancient Beastcoin', 'Hide', 'Pebble' };
    for i, n in ipairs(names) do LF.push({ kind = (i % 2 == 0) and 'obtain' or 'pool', name = n, id = 700 + i }); end
    frames(scr, 2);
    ok(#LF.live == 5 and #LF.queue == 2, sn .. ': five up, two waiting (' .. #LF.live .. '/' .. #LF.queue .. ')');
    ok(#LF.rects == 5, sn .. ': five rows drawn (' .. #LF.rects .. ')');
    ok(no_overlap(LF.rects), sn .. ': the rows do not overlap');
    local seen = {};
    local still0 = K.still; K.still = false;   -- (the slots eased as on the phone)
    for _ = 1, 400 do
        for _, r in ipairs(LF.rects) do seen[r.e.name] = true; end
        if (#LF.live == 0 and #LF.queue == 0) then break; end
        MOCK.clock = MOCK.clock + 0.05; frames(scr, 1);
        if (not no_overlap(LF.rects)) then ok(false, sn .. ': rows overlap mid-flight'); break; end
    end
    K.still = still0;
    local all = true;
    for _, n in ipairs(names) do if (not seen[n]) then all = false; ok(false, sn .. ': ' .. n .. ' never shown'); end end
    ok(all, sn .. ': all seven shown');
    -- 3. the same item twice within 1 s: one row, x2
    reset();
    LF.push({ kind = 'obtain', name = 'Beehive Chip', id = 786 }); MOCK.clock = MOCK.clock + 0.4;
    LF.push({ kind = 'obtain', name = 'Beehive Chip', id = 786 });
    frames(scr, 2);
    ok(#LF.rects == 1 and LF.live[1] and LF.live[1].count == 2, sn .. ': merged within 1 s (x2)');
    -- 4. a key item and gil from the chat lines (GUESSed wording), the key glyph and a coin, the key 6 s
    reset();
    ok(LF.text('Obtained key item: Mog Pell (Red).', 'Rinna') == true, sn .. ': key item line parsed');
    ok(LF.text('Obtained 1,200 gil.', 'Rinna') == true, sn .. ': gil line parsed');
    ok(LF.text('Rinna obtains 3 beehive chips.', 'Rinna') == true, sn .. ': own obtain line parsed');
    ok(LF.text('Torvin obtains a Bat Wing.', 'Rinna') == true, sn .. ': someone else\'s win parsed');
    ok(LF.text('Kaito says hello', 'Rinna') == false, sn .. ': a non-loot line ignored');
    ok(LF.text('Torvin obtains 300 gil.', 'Rinna') == false, sn .. ': someone else\'s gil not yours');
    frames(scr, 2);
    local k, g, o, w;
    for _, e in ipairs(LF.live) do if (e.kind == 'key') then k = e; elseif (e.kind == 'gil') then g = e; elseif (e.kind == 'obtain') then o = e; elseif (e.kind == 'won') then w = e; end end
    ok(k and k.life == 6 and k.name == 'Mog Pell (Red)', sn .. ': the key item, 6 s');
    ok(g and g.count == 1200, sn .. ': gil 1200');
    ok(o and o.count == 3 and o.name == 'Beehive chips', sn .. ': own obtain x3 (' .. tostring(o and o.name) .. ')');
    ok(w and w.who == 'Torvin', sn .. ': the win names who');
    ok(LF.GLYPH.key == 'key' and LF.GLYPH.gil == 'coin', sn .. ': key glyph, coin glyph');
    -- 5. the player's projection the anchor; the right covered -> the left
    reset();
    PU, PV = 0.45, 0.55;
    LF.push({ kind = 'pool', name = 'Beehive Chip', id = 786 });
    frames(scr, 2);
    ok(LF.anchor_kind == 'player', sn .. ': the player anchor');
    local ax = 0.45 * scr.W;
    ok(LF.rects[1] and (LF.rects[1][1] > ax or LF.rects[1][1] + LF.rects[1][3] < ax), sn .. ': beside the player, not over him');
    PU = 0.93;   -- (the right is the screen edge)
    frames(scr, 2);
    ok(LF.side == 'left' and LF.rects[1] and LF.rects[1][1] + LF.rects[1][3] < 0.93 * scr.W, sn .. ': the right off the screen: the left (' .. LF.side .. ')');
    AGE = 1; frames(scr, 1);
    ok(LF.anchor_kind == 'fixed', sn .. ': a stale projection: the fixed spot');
    AGE = 0;
    -- 6. clear of the target bar, the band / tray and the map panel
    PU, PV = 0.5, 0.5;
    MOCK.target_index, MOCK.my_status = 210, 1;
    frames(scr, 3);
    local av = {};
    if (Fl.plate_rect) then av[#av + 1] = Fl.plate_rect; end
    if (Fl.home_rect) then av[#av + 1] = Fl.home_rect; end
    local fr = Fl.frame_rects or {};
    if (fr.job) then av[#av + 1] = fr.job; end
    local hit_any = false;
    for _, r in ipairs(LF.rects) do for _, a in ipairs(av) do if (over(r, a)) then hit_any = true; end end end
    ok(#LF.rects == 1 and not hit_any, sn .. ': clear of the target bar and the band');
    MOCK.target_index, MOCK.my_status = 0, 0;
    -- 7. Animations off / Reduce Motion: no rise, a fading stack
    reset();
    Fl.cfg.no_motion = true;
    LF.push({ kind = 'pool', name = 'Beehive Chip', id = 786 });
    frames(scr, 2);
    local s0 = LF.rects[1] and LF.rects[1][2];
    MOCK.clock = MOCK.clock + 2; frames(scr, 1);
    ok(s0 and LF.rects[1] and math.abs(LF.rects[1][2] - s0) < 0.5, sn .. ': still: no rise');
    Fl.cfg.no_motion = false;
    -- 8. /fullui loot float off: the old banner; on: back, both answered
    reset();
    local e = command('/fullui loot float off');
    ok(e.blocked == true and Fl.cfg.loot_float == false, sn .. ': /fullui loot float off taken');
    ok(Toast.queue[#Toast.queue] and tostring(Toast.queue[#Toast.queue].text):find('off', 1, true), sn .. ': off answered');
    Toast.queue = {};
    d2(786); frames(scr, 2);
    ok(#LF.rects == 0 and Toast.current() and Toast.current().kind == 'treasure', sn .. ': off: the treasure banner as before');
    command('/fullui loot float on');
    ok(Fl.cfg.loot_float == true, sn .. ': /fullui loot float on');
    reset();
end
xi.ui.project = proj0;
LF.clear();
-- (r17p1) the kill message 0x02D through fullui's own packet handler: ours (actor = the player's id) floats once, its
-- line after it does not float again; someone else's does nothing
do
    reset(); frames(SCREENS.cover, 2);
    local function m2d(actor, msg, p1)
        local function le(v, n) local t = {}; for i = 1, n do t[i] = string.char(v % 256); v = math.floor(v / 256); end return table.concat(t); end
        return string.rep('\0', 4) .. le(actor, 4) .. le(actor, 4) .. string.rep('\0', 4) .. le(p1, 4) .. le(0, 4) .. le(msg, 2) .. '\0\0';
    end
    local n0 = #LF.live + #LF.queue;
    F.on_packet({ id = 0x02D, data = m2d(0x10001, 8, 640) });
    local n1 = #LF.live + #LF.queue;
    ok(n1 == n0 + 1, '0x02D message 8 for the player (fullui handler): one EXP float (' .. n0 .. ' -> ' .. n1 .. ')');
    F.on_text({ mode = 131, message = 'Rinna gains 640 experience points.' });
    ok(#LF.live + #LF.queue == n1, 'its line after it: no second float');
    F.on_packet({ id = 0x02D, data = m2d(0x10002, 8, 500) });
    ok(#LF.live + #LF.queue == n1, '0x02D for a party member: no float');
    LF.clear();
end
io.stdout:write(('check_lootfloat: %d checks, %d failed\n'):format(checks, bad));
os.exit(bad == 0 and 0 or 1);
]==];
arg = { [0] = HERE .. '/run.lua', STAGE, (os.getenv('TMPDIR') or '/tmp') .. '/fullui_lootfloat' };
local chunk = assert(loadstring(src:sub(1, cut) .. body, '=run.lua+check_lootfloat'));
chunk();
