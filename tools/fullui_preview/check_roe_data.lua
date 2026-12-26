-- check_roe_data.lua (12-11e roe2): Records of Eminence data and actions, headless (no run.lua):
--   the DAT: the run-time reader (xi_pg_roe_dat) equals the generated table entry for entry on this machine's install
--     (skipped without one), the game's own samples (First Step Forward, a prerequisite, a zone gate);
--   decoding synthetic 0x110 / 0x111 / 0x112 / 0x113 in the documented layouts (roe_packets.lua): early game (75 BST),
--     late game with all 30 slots, sparks at the cap, the limited-time objective;
--   the STRICT checks: a malformed packet of each kind falls back (the part not read, the reason logged once);
--   Set / Remove: full slots, done, a prerequisite not done, the limited-time one, the rate limit (1 s), one at a time
--     until the server's 0x111, 5 s without it said, Remove only confirmed and only when set, the kill switch and
--     /fullui packets off open the game's window and send nothing; each packet's exact bytes through the one sender;
--   floats: progress up 'roe', a repeatable done 'roe_done', a one-time done by its completion bit, our own Remove and
--     an expiring limited-time objective float nothing.
--   build/luajit -joff tools/fullui_preview/check_roe_data.lua [kraken-ui/ashita]
local STAGE = arg and arg[1] or 'kraken-ui/ashita';
local HERE = (arg and arg[0] or ''):match('^(.*)/') or 'tools/fullui_preview';
package.path = STAGE .. '/addons/libs/?.lua;' .. package.path;
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; io.stdout:write('FAIL ', what, '\n'); end end

-- the fakes: the clock, the log, a toast, the floats, Step 0, the float layer's cfg, the packet manager
local T = 1000;
local LOG, TOASTS, SENT, OPENED = {}, {}, {}, 0;
xi = { clock = function () return T; end, log = function (s) LOG[#LOG + 1] = s; end, game = {} };
package.loaded['xi_ui_game'] = { now = function () return T; end };
package.loaded['xi_ui_toast'] = { push = function (t) TOASTS[#TOASTS + 1] = t.text; end };
local FLOATS = {};
package.loaded['xi_ui_lootfloat'] = { roe = function (k, n) FLOATS[#FLOATS + 1] = { k, n }; end };
package.loaded['xi_ui_roe'] = { open = function () OPENED = OPENED + 1; return true; end };
package.loaded['xi_ui_float'] = { cfg = { roe_packets = true } };
AshitaCore = { GetPacketManager = function () return { AddOutgoingPacket = function (_, id, bytes) SENT[#SENT + 1] = { id = id, bytes = bytes }; end }; end };
local P = dofile(HERE .. '/roe_packets.lua');
local RD = require('xi_pg_roe_dat');
local RL = require('xi_ui_roelive');
local S = require('xi_ui_send');
local Snames = dofile(HERE .. '/roe_states.lua')(P);
local function logged(pat) local n = 0; for _, l in ipairs(LOG) do if (l:find(pat, 1, true)) then n = n + 1; end end return n; end

-------------------------------------------------------------------------------- the DAT
do
    local G = os.getenv('HOME') .. '/Git/ffxi/FINAL FANTASY XI/ROM/307/';
    local f = io.open(G .. '16.DAT', 'rb');
    if (f) then
        f:close();
        xi.res = { file_path = function (fid) return G .. ({ [55672] = '16.DAT', [55673] = '24.DAT' })[fid]; end };
        local raw, why = RD.raw_file();
        ok(raw ~= nil, 'the DATs read at run time (' .. tostring(why) .. ')');
        local N = RD.raw_table();
        local function eq(a, b) if (type(a) ~= 'table') then return a == b; end for k, v in pairs(a) do if (not eq(v, b and b[k])) then return false; end end for k in pairs(b or {}) do if (a[k] == nil) then return false; end end return true; end
        local diff = 0;
        if (raw) then
            for k, v in pairs(N.obj) do if (not eq(v, raw.obj[k])) then diff = diff + 1; end end
            for k in pairs(raw.obj) do if (N.obj[k] == nil) then diff = diff + 1; end end
            for k, v in pairs(N.cats) do if (not eq(v, raw.cats[k])) then diff = diff + 1; end end
            ok(eq(N.top, raw.top), 'the top categories: the table equals the DAT');
        end
        ok(diff == 0, 'the generated table equals the DATs entry for entry (' .. diff .. ' differ)');
        RD.reset();
        local DB, from = RD.load();
        ok(from == 'file' and DB ~= nil, 'RD.load reads the files when they open (' .. tostring(from) .. ')');
        RD.reset();
        xi.res = nil;
    else
        io.stdout:write('check_roe_data: no local install, the DAT equality skipped\n');
    end
    local DB, from = RD.load();
    ok(from == 'table' and DB ~= nil, 'no file path: the generated table (' .. tostring(from) .. ')');
    local o1, o700, o241, o12 = DB.obj[1], DB.obj[700], DB.obj[241], DB.obj[12];
    ok(o1 and o1.name == 'First Step Forward' and o1.cat[1] == 'Tutorial' and o1.nums[3] == 100, 'id 1 First Step Forward, Tutorial, 100 sparks');
    ok(o700 and o700.pre[1] == 488, 'id 700 needs 488 (Heal for 500+ HP) done first');
    ok(o241 and o241.zone == 105, 'id 241 Conflict: Batallia Downs counts in zone 105');
    ok(o12 and o12.nums[1] == 1 and o12.nums[2] == 200, 'id 12 repeatable, goal 200');
    ok(DB.top[1] == 'Tutorial' and DB.top[9] == 'Unity' and #DB.top == 12, 'the 12 top categories in the game\'s order');
end
local DB = RL.db();

-------------------------------------------------------------------------------- decoding
local function host(st) xi.game.roe, xi.game.currencies = P.host(st); RL.reset(); end
host(Snames.early);
local s = RL.state();
ok(s.parts.active.ok and #s.active == 9 and s.active[1].id == 12 and s.active[1].progress == 87, 'early (75 BST): 9 set, Vanquish Multiple Enemies I 87');
ok(s.timed and s.timed.id == 4020 and s.timed.progress == 7, 'early: the limited-time objective 4020, 7');
ok(s.parts.done.ok and s.done[1] and s.done[1234] and not s.done[12], 'early: the completion bits');
ok(s.sparks == 12480 and s.accolades == 2150, 'early: sparks 12,480, accolades 2,150');
host(Snames.late);
s = RL.state();
ok(s.parts.active.ok and #s.active == 30, 'late: all 30 slots read (' .. tostring(s.active and #s.active) .. ')');
ok(s.sparks == 99999 and s.parts.sparks.ok, 'late: sparks at the cap 99,999 read');
ok(RL.page_ok() == true, 'late: our page');
-- the limited-time block: every 4 hours on the JST clock
ok(RL.timed_ends(0) == 3 * 3600 and RL.timed_ends(3 * 3600) == 7 * 3600, 'the limited-time block ends at 03:00 / 07:00 UTC (JST 12:00 / 16:00)');

-- STRICT: each malformed part falls back; the reason logged once
local function bad111(name, pk, why)
    LOG = {};
    host({ sparks = 100, accolades = 5, done = {}, p111 = pk });
    local st = RL.state();
    ok(not st.parts.active.ok and st.active == nil, name .. ': active not read');
    ok(tostring(st.parts.active.why):find(why, 1, true), name .. ': the reason (' .. tostring(st.parts.active.why) .. ')');
    ok(RL.page_ok() == false, name .. ': the Menu opens the game\'s window');
    ok(RL.why_not_set(72) == 'Not read' and RL.why_not_remove(12) == 'Not read', name .. ': Set / Remove refused');
    RL.next_at = nil; T = T + 1; RL.tick(); RL.next_at = nil; T = T + 1; RL.tick();
    ok(logged('active not read') == 1, name .. ': logged once (' .. logged('active not read') .. ')');
end
bad111('progress over its goal', P.p111({ { 12, 87 }, { 71, 600 } }), 'over its goal');
bad111('an id not in the DAT', P.p111({ { 4095, 1 } }), 'not in the DAT');
bad111('an id twice', P.p111({ { 12, 1 }, { 12, 2 } }), 'set twice');
bad111('a 31st slot', P.put(P.p111({ { 12, 1 } }), 4 + 4 * 30, P.le(13 + 4096, 4)), 'more than 30 slots');
bad111('a short packet', P.p111({ { 12, 1 } }):sub(1, 0x80), 'not 0x104');
bad111('an empty slot with progress', P.put(P.p111({}), 4, P.le(5 * 4096, 4)), 'empty with progress');
bad111('the timed one over its goal', P.p111({ { 12, 1 } }, { 4020, 999 }), 'over its goal');
-- 0x112
do
    local l = P.p112({ [12] = true });
    host({ active = {}, done = {}, l112 = { l[1], l[2], l[3] } });
    ok(not RL.state().parts.done.ok and RL.state().parts.done.why:find('missing: 3', 1, true), '0x112: a part missing, done not read');
    ok(RL.why_not_set(72) == 'Not read', '0x112 missing: Set refused');
    host({ active = {}, l112 = P.p112({ [4095] = true }) });
    ok(not RL.state().parts.done.ok, '0x112: a bit for an id the DAT has not');
    local l2 = P.p112({}); l2[4] = P.put(l2[4], 0x84, P.le(7, 2));
    host({ active = {}, l112 = l2 });
    ok(not RL.state().parts.done.ok, '0x112: a part 7');
    host({ active = {}, l112 = P.p112({ [12] = true, [1025] = true, [3000] = true }) });
    local d = RL.state().done;
    ok(d and d[12] and d[1025] and d[3000] and not d[13], '0x112: bits across the parts');
    -- the newest of each part wins (the ring keeps the last 8, oldest first)
    local older, newer = P.p112({}), P.p112({ [13] = true });
    host({ active = {}, l112 = { older[1], older[2], older[3], older[4], newer[1] } });
    ok(RL.state().done[13], '0x112: the newest part 0 wins');
end
-- sparks / accolades
host({ active = {}, done = {}, sparks = 100000, accolades = 5 });
s = RL.state();
ok(s.sparks == nil and not s.parts.sparks.ok, 'sparks 100,000 (0x110 and 0x113): not read');
host({ active = {}, done = {}, sparks = 99999, accolades = 100000 });
s = RL.state();
ok(s.sparks == 99999 and s.accolades == nil and not s.parts.accolades.ok, 'accolades 100,000: not read; sparks 99,999 read');
host({ active = {}, done = {}, accolades = 7, sparks113 = 4321 });
s = RL.state();
ok(s.sparks == 4321 and s.parts.sparks.ok, 'no 0x110: sparks from 0x113');
host({ active = {}, done = {}, no113 = true });
s = RL.state();
ok(s.sparks == nil and s.accolades == nil and not s.parts.accolades.ok, 'neither: not read, never a number of ours');
ok(RL.decode110(P.p110(70000)) == 70000 and RL.decode110(P.p110(70000 + 0x5000000)) == 70000, '0x110: sparks are its low 24 bits');

-------------------------------------------------------------------------------- Set / Remove
local function reset_send() S.last, S.burst, S.off, S.lanes_off = nil, {}, false, { warp = true }; SENT = {}; T = T + 10; end
host(Snames.late);
ok(RL.why_not_set(3000) == 'All 30 slots in use', 'late: Set refused, all 30 slots (' .. tostring(RL.why_not_set(3000)) .. ')');
host(Snames.early);
ok(RL.why_not_set(1) == 'Done', 'Set refused: done and not repeatable');
ok(RL.why_not_set(700) == 'First: Heal for 500+ HP', 'Set refused: a prerequisite not done (' .. tostring(RL.why_not_set(700)) .. ')');
ok(RL.why_not_set(4020) == 'Limited time: the game sets it', 'Set refused: the limited-time one');
ok(RL.why_not_set(12) == 'Set already', 'Set refused: set already');
ok(RL.why_not_set(72) == nil, 'Set allowed: Spoils (Ice Crystal)');
reset_send();
local r = RL.set(72);
ok(r == true and #SENT == 1 and SENT[1].id == 0x10C, 'Set: one 0x10C');
ok(SENT[1] and table.concat(SENT[1].bytes, ',') == '12,5,0,0,72,0,0,0', 'Set: the bytes 0C 05 00 00 48 00 00 00 (' .. table.concat(SENT[1] and SENT[1].bytes or {}, ',') .. ')');
local r2, w2 = RL.set(73);
ok(r2 == false and w2 == 'Waiting for the game' and #SENT == 1, 'one at a time: the next waits for the server\'s 0x111');
-- the server's answer: 72 set
local st2 = { sparks = 12480, accolades = 2150, timed = Snames.early.timed, done = Snames.early.done, active = {} };
for _, x in ipairs(Snames.early.active) do st2.active[#st2.active + 1] = x; end
st2.active[#st2.active + 1] = { 72, 0 };
xi.game.roe, xi.game.currencies = P.host(st2);
T = T + 0.3; RL.next_at = nil; RL.tick();
ok(RL.pending == nil and TOASTS[#TOASTS] == 'Set: Spoils (Ice Crystal)', 'the 0x111 has it: said (' .. tostring(TOASTS[#TOASTS]) .. ')');
local r3, w3 = RL.set(73);
ok(r3 == false and w3 == 'Too soon', 'the rate limit: 1 s (' .. tostring(w3) .. ')');
T = T + 1.1;
ok(RL.set(73) == true and #SENT == 2, 'after 1 s: sent');
T = T + 5.2; RL.next_at = nil; RL.tick();
ok(RL.pending == nil and tostring(TOASTS[#TOASTS]):find('No update from the game in 5 s', 1, true), '5 s without the 0x111: said');
ok(logged('no 0x111 within 5 s') == 1, '5 s without the 0x111: logged');
-- Remove
reset_send();
local rr, rw = RL.remove(12);
ok(rr == false and rw == 'confirm' and #SENT == 0, 'Remove without the confirm card: nothing');
rr, rw = RL.remove(13, true);
ok(rr == false and rw == 'Not set' and #SENT == 0, 'Remove of one not set: nothing');
rr = RL.remove(12, true);
ok(rr == true and #SENT == 1 and SENT[1].id == 0x10D and table.concat(SENT[1].bytes, ',') == '13,5,0,0,12,0,0,0', 'Remove: one 0x10D, its bytes');
local page = io.open(STAGE .. '/addons/libs/xi_pg_roe.lua'):read('*a');
local n_rm = 0; for _ in page:gmatch('RL%.remove%(') do n_rm = n_rm + 1; end
local conf = page:match('local function draw_confirm(.-)\nend\n') or '';
ok(n_rm == 1 and conf:find('RL.remove(id, true, ctx)', 1, true), 'the page removes only from its confirm card');
-- the kill switch and the global switch: the game's window, no packet
T = T + 6; RL.next_at = nil; RL.tick(); RL.pending = nil;
host(Snames.early);
reset_send();
package.loaded['xi_ui_float'].cfg.roe_packets = false;
local o0 = OPENED;
ok(RL.set(72) == 'game' and #SENT == 0 and OPENED == o0 + 1, '/fullui roe packets off: Set opens the game\'s window');
ok(RL.remove(12, true) == 'game' and #SENT == 0, '/fullui roe packets off: Remove too');
ok(logged('Set / Remove through the game\'s window') == 1, 'the kill switch logged once');
package.loaded['xi_ui_float'].cfg.roe_packets = true;
S.off = true;
ok(RL.set(72) == 'game' and #SENT == 0, '/fullui packets off: the game\'s window');
S.off = false;
-- the sender's own lane rules
reset_send();
ok(S.send('roe', 0x10C, P.le(0, 2) .. '\0\0') == false, 'the sender refuses objective 0');
ok(S.send('roe', 0x10C, P.le(5000, 2) .. '\0\0') == false, 'the sender refuses an id past 4095');
ok(S.send('roe', 0x10C, P.le(12, 2) .. '\1\0') == false, 'the sender refuses a non-zero padding');
ok(S.send('roe', 0x029, P.le(12, 2) .. '\0\0') == false and #SENT == 0, 'the roe lane sends only 0x10C / 0x10D');

-------------------------------------------------------------------------------- floats
local function step(st) xi.game.roe, xi.game.currencies = P.host(st); T = T + 0.3; RL.next_at = nil; RL.tick(); end
host(Snames.early); RL.pending = nil; RL.tick();
FLOATS = {};
local e2 = { sparks = 12480, done = Snames.early.done, timed = { 4020, 8 }, active = {} };
for _, x in ipairs(Snames.early.active) do e2.active[#e2.active + 1] = { x[1], x[2] }; end
e2.active[1][2] = 88;   -- Vanquish Multiple Enemies I 87 -> 88
step(e2);
ok(#FLOATS == 2 and FLOATS[1][1] == 'roe' and FLOATS[1][2] == 'Vanquish Multiple Enemies I 88/200', 'progress up: a roe float (' .. tostring(FLOATS[1] and FLOATS[1][2]) .. ')');
ok(FLOATS[2] and FLOATS[2][1] == 'roe' and FLOATS[2][2]:find('Physical Damage Kills 8/20', 1, true), 'the limited-time one\'s progress: a roe float');
FLOATS = {};
local e3 = { sparks = 12480, done = Snames.early.done, timed = { 4020, 8 }, active = {} };
for _, x in ipairs(e2.active) do e3.active[#e3.active + 1] = { x[1], x[2] }; end
e3.active[2][2] = 0;   -- Spoils (Fire Crystal), repeatable, 6 -> 0: done
step(e3);
ok(#FLOATS == 1 and FLOATS[1][1] == 'roe_done' and FLOATS[1][2] == 'Spoils (Fire Crystal) complete', 'a repeatable back to 0: roe_done');
-- a one-time objective leaves the list; its completion bit follows
FLOATS = {};
local e4 = { sparks = 12480, done = Snames.early.done, timed = { 4020, 8 }, active = {} };
for _, x in ipairs(e3.active) do if (x[1] ~= 1235) then e4.active[#e4.active + 1] = { x[1], x[2] }; end end
step(e4);
ok(#FLOATS == 0, 'left the list: no float before its completion bit');
local d5 = {}; for k in pairs(Snames.early.done) do d5[k] = true; end d5[1235] = true;
e4.done = d5;
step(e4);
ok(#FLOATS == 1 and FLOATS[1][1] == 'roe_done' and FLOATS[1][2] == 'Level 99 Beastmaster complete', 'its completion bit: roe_done');
-- our own Remove: no float
FLOATS = {};
reset_send(); RL.last_send = nil;
ok(RL.remove(57, true) == true, 'Remove 57 sent');
local e6 = { sparks = 12480, done = d5, timed = { 4020, 8 }, active = {} };
for _, x in ipairs(e4.active) do if (x[1] ~= 57) then e6.active[#e6.active + 1] = { x[1], x[2] }; end end
step(e6);
T = T + 6; RL.next_at = nil; RL.tick();
ok(#FLOATS == 0 and RL.pending == nil and TOASTS[#TOASTS] == 'Removed: Total Successful Synthesis Attempts', 'our own Remove: said, no float');
-- the limited-time objective expires (another takes its place): no float, logged
FLOATS = {};
e6.timed = { 4021, 0 };
step(e6);
ok(#FLOATS == 0 and logged('the limited-time objective 4020 ended') == 1, 'the limited-time one expiring: no float, logged');
ok(RL.state().timed.id == 4021, 'the next limited-time objective read');

-------------------------------------------------------------------------------- (roe3) the HUD tracker's rows and pins
do
    package.loaded['xi_ui_ios'] = package.loaded['xi_ui_ios'] or { C = {}, T = {} };   -- (rows and pins only: no drawing here)
    local RT = require('xi_ui_roetrack');
    local cfg = package.loaded['xi_ui_float'].cfg;
    host(Snames.early);
    cfg.roe_tracker, cfg.roe_pins = false, {};
    ok(RT.on() == false, 'the tracker is off by default');
    local rows = RT.rows();
    ok(#rows == 1 and rows[1].timed and rows[1].id == 4020, 'no pins: the limited-time objective alone');
    ok(RT.pin(cfg, 12) == true and RT.pin(cfg, 488) == true and RT.pin(cfg, 16) == true, 'three pinned');
    local p4, w4 = RT.pin(cfg, 57);
    ok(p4 == false and w4 == '3 pinned at most' and #cfg.roe_pins == 3, 'a fourth refused: 3 at most');
    local p5, w5 = RT.pin(cfg, 700);
    ok(p5 == false and w5 == 'Not set', 'an objective not set cannot be pinned');
    rows = RT.rows();
    ok(#rows == 4 and rows[1].timed and rows[2].id == 12 and rows[2].progress == 87 and rows[2].goal == 200 and rows[4].id == 16, 'rows: the limited-time one first, then the pins in order with n / goal');
    RT.unpin(cfg, 488);
    ok(#cfg.roe_pins == 2 and not RT.pinned(cfg, 488), 'unpinned');
    -- a pinned objective no longer set: no row, and its place given back
    local e = { sparks = 1, done = Snames.early.done, timed = { 4020, 7 }, active = {} };
    for _, x in ipairs(Snames.early.active) do if (x[1] ~= 12) then e.active[#e.active + 1] = x; end end
    host(e);
    rows = RT.rows();
    ok(#rows == 2 and rows[2].id == 16, 'a pin no longer set: no row');
    ok(RT.pin(cfg, 488) == true and RT.pin(cfg, 57) == true and #cfg.roe_pins == 3, 'its place given back');
    -- nothing read: no rows at all (never a number of ours)
    host({ sparks = 1, done = {}, p111 = P.p111({ { 71, 600 } }) });
    ok(#RT.rows() == 0, 'the active list not read: the tracker draws nothing');
    ok(RT.countdown(3960) == '1h 06m' and RT.countdown(59 * 60) == '59m', 'the countdown');
    cfg.roe_pins = {};
end

io.stdout:write(('check_roe_data: %d checks, %d failed\n'):format(checks, bad));
os.exit(bad == 0 and 0 or 1);
