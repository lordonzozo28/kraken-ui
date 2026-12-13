-- check_perf.lua (hot-heat lane, Onzozo: "the game is starting to HOT"): Full UI's per-frame Lua cost on a busy scene, the
-- JIT off (as on the phone). The REAL floating layer (run.lua's fake game) driven the way gui.cpp drives it each frame
-- (d3d_present, then the strip's callback), nothing of the preview's checks in the loop:
--   the scene   an alliance of 18, 36 monsters and 10 players near (target chips, the "+N" pill), engaged, the 0x028
--               action packets one every 2 frames and the game's battle / chat lines one every 3 (the combat and chat
--               stacks full), the float icons, the RoE tracker on with three pins, the game's log and two windows kept
--   the budget  steady state (after a warm-up): the median Lua time per frame (best of three batches), the KB allocated
--               per frame (the GC stopped while counting) and the VM instructions per frame (a count hook) at most
--               BUDGET_MS / BUDGET_KB / BUDGET_KINS (the hot-heat lane's after-numbers + 30%), fighting and idle
-- The draw list and the text sizes are the host's (C on the phone): stubbed to nothing / memoized here so the numbers are
-- the addon's own. PROFILE=1 adds a sampling profile (an instruction-count hook): the top functions and files.
-- FRAMES (default 2400), BUDGET_MS / BUDGET_KB / BUDGET_KINS override the budget. PCOUNT=1: xi_ui_game's reads a frame;
-- PDL=1: draw-list calls a frame; PROFILE=1 PINCL=1: inclusive; PALLOC=1: the samples weighed by KB allocated.
--   build/luajit -joff tools/fullui_preview/check_perf.lua [kraken-ui/ashita]
local STAGE = arg and arg[1] or 'kraken-ui/ashita';
local HERE = (arg and arg[0] or ''):match('^(.*)/') or 'tools/fullui_preview';
local f = assert(io.open(HERE .. '/run.lua', 'rb'));
local src = f:read('*a'); f:close();
local cut = src:find('\n%-+ scenarios\nlocal SC0');
assert(cut, 'check_perf: run.lua has no scenarios marker to cut at');
local body = [==[
-- the hot-heat lane's after-numbers + 30% (M-series Mac, the JIT off): 0.48 ms, 109 KB, 107k VM instructions a frame in
-- the busy fight (before it: 0.86 ms, 266 KB, 230k; the 12-11d install 0.74 ms, 237 KB, 208k without the packets)
-- the time is gated loosely (twice the after-number): the suite runs ~60 parts at once on the same cores, and a clock
-- moves with the load; the VM instructions (the interpreter's work, the JIT off as on the phone) carry the +30% gate
local BUDGET_MS = tonumber(os.getenv('BUDGET_MS') or '') or 1.0;
local BUDGET_KB = tonumber(os.getenv('BUDGET_KB') or '') or 142;
local BUDGET_KINS = tonumber(os.getenv('BUDGET_KINS') or '') or 140;
local NF = tonumber(os.getenv('FRAMES') or '') or 2400;
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; io.stdout:write('FAIL ', what, '\n'); end end
local out = io.stdout;
ERRORS = {};
local Fl = require('xi_ui_float');
local okG, G = pcall(require, 'xi_ui_game');
-- the host's side: the draw list records nothing (C on the phone), the text sizes memoized (C on the phone)
emit = function () end;
local function nop() end
DLN = {};
for k, v in pairs(dl) do if (type(v) == 'function') then if (os.getenv('PDL')) then dl[k] = function () DLN[k] = (DLN[k] or 0) + 1; end else dl[k] = nop; end end end
imgui.InvisibleButton = function () last_active = false; return false; end
do
    local memo = {};
    local tw0 = textw;
    textw = function (s, w) local k = (w or 'bold'); local m = memo[k]; if (m == nil) then m = {}; memo[k] = m; end local v = m[s]; if (v == nil) then v = tw0(s, w); m[s] = v; end return v; end
end
-------------------------------------------------------------------------------- the busy scene
local scr = SCREENS.inner;
K.frame(scr.W - 12);
local ok10, v10 = pcall(dofile, HERE .. '/scenarios10.lua');
for _, sc in ipairs(ok10 and v10(MOCK, F, REG, K, STAGE) or {}) do if (sc.name == 'v13/fight') then sc.setup(); end end
MOCK.alliance_on, MOCK.solo = true, false;
for i = 15, 17 do MOCK.members[i] = { name = 'Ally' .. i, job = i % 22 + 1, lvl = 99, sub = 1, slvl = 49, hp = 1800, hpp = 60 + i, mp = 300, mpp = 40, tp = i * 100, zone = 133, sid = 0x20000 + i, tidx = 1100 + i }; end
local NAMES = { 'Apex Toad', 'Apex Bat', 'Locus Ghost Crab', 'Craklaw', 'Apex Eft', 'Desert Dhalmel', 'Belabori Wasp', 'Ruby Quadav' };
for k = 1, 36 do MOCK.mobs[300 + k] = { name = NAMES[k % #NAMES + 1], dist = 3 + (k * 0.71) % 26, hpp = 100 - (k * 7) % 90, claim = (k % 4 == 0) and 0x10003 or ((k % 5 == 0) and 0x99999 or 0) }; end
for k = 1, 10 do MOCK.pcs[1300 + k] = { name = 'Passer' .. k, dist = 4 + k * 1.3, sid = 0x30001 + k }; end
MOCK.my_status, MOCK.target_index, MOCK.battle_index = 1, 210, 210;
if (okG and G.mobs_invalidate) then G.mobs_invalidate(); end
Fl.pop = nil;
Fl.cfg.drawer_open = false;
-- the RoE tracker, three pins (roe3); the RoE packets as the host keeps them
do
    local okH, HP = pcall(dofile, HERE .. '/roe_packets.lua');
    local okS, ST = pcall(function () return dofile(HERE .. '/roe_states.lua')(HP); end);
    local okR, RL = pcall(require, 'xi_ui_roelive');
    if (okH and okS and okR) then xi.game.roe, xi.game.currencies = HP.host(ST.early); RL.reset(); end
    Fl.cfg.roe_tracker, Fl.cfg.roe_pins = true, { 12, 488, 16 };
end
-- the game's log kept on (12-11d game parts) and two of the game's windows open under it
Fl.cfg.game_parts = Fl.cfg.game_parts or {}; Fl.cfg.game_parts.log = true;
xi.ui.menu_map = function () return { x0 = 0, y0 = 0, x1 = 1, y1 = 1, u0 = 0, v0 = 0, u1 = 1, v1 = 1, mw = scr.W, mh = scr.H, seen = true }; end
REG.windows = { { name = 'menu    logwindo', x0 = 8, y0 = scr.H - 260, x1 = 300, y1 = scr.H - 120 },
    { name = 'menu    inventor', x0 = 520, y0 = 120, x1 = 760, y1 = 420 }, { name = 'menu    itemctrl', x0 = 520, y0 = 430, x1 = 760, y1 = 470 } };
-- the fight's packets (pkt028, built once, outside the timing) and its lines
local Fs = {};
local okSt, St = pcall(function () return dofile(HERE .. '/scenarios_stacks.lua')(MOCK, F, REG, K, STAGE); end);
local FIGHT = STACKS and STACKS.FIGHT or {};
local PKTS = {};
do
    local okP, pkt = pcall(dofile, HERE .. '/pkt028.lua');
    if (okP and STACKS and STACKS.PK) then
        for i = 1, #FIGHT do
            local d = STACKS.PK[i];
            if (d) then
                local ts = {};
                for _, t in ipairs(d[4]) do ts[#ts + 1] = { id = t[1], r = { { reaction = 8, animation = 0, message_id = t[2], damage = t[3] or 0,
                    add_effect = t[4] and { animation = 3, effect = 0, param = t[5], message_id = t[4] } or nil } } }; end
                PKTS[#PKTS + 1] = pkt(d[1], d[2], d[3], ts);
            end
        end
    end
end
local LINES = {};
for _, l in ipairs(FIGHT) do
    local msg = l[4] and (l[3] .. ' : ' .. l[4]) or l[3];
    if (l[1] == 'party') then msg = '(' .. l[3] .. ') ' .. l[4]; elseif (l[1] == 'tell') then msg = l[3] .. '>> ' .. l[4]; elseif (l[1] == 'ls1') then msg = '<' .. l[3] .. '> ' .. l[4]; end
    LINES[#LINES + 1] = { mode = l[2], message = msg };
end
-------------------------------------------------------------------------------- one frame as gui.cpp runs it
local function H(ev, name) return REG.events[ev] and REG.events[ev][name]; end
local function lean(n, events)
    new_frame();
    MOCK.clock = MOCK.clock + 1 / 60;
    REG.floating = true;
    if (events) then
        if (n % 2 == 0 and #PKTS > 0) then
            local d = PKTS[(n / 2) % #PKTS + 1];
            for _, fn in pairs(REG.events.packet_in or {}) do fn({ id = 0x028, size = #d, data = d, data_raw = d }); end
        end
        if (n % 3 == 0 and #LINES > 0) then
            local l = LINES[(n / 3) % #LINES + 1];
            for _, fn in pairs(REG.events.text_in or {}) do fn({ mode = l.mode, message = l.message, message_modified = l.message, injected = false, blocked = false }); end
        end
    end
    fire('d3d_present');
    if (REG.strip) then REG.strip(scr.W, scr.H); end
end
-- warm-up through the harness's own frame (lays the drawer out, the stacks fill)
local O = { name = 'perf', float = true, drawer_model = true };
for _ = 1, 30 do frame_float(scr, O); end
local cr = Fl.chip_rects or {};
for n = 1, 300 do lean(n, true); end
-------------------------------------------------------------------------------- measure
local function run(nf, events)
    local times, allocs = {}, {};
    local gc_on = os.getenv('GCON') ~= nil;   -- (GCON=1: the collector running, as on the phone: its share in the time)
    collectgarbage('collect');
    if (not gc_on) then collectgarbage('stop'); end
    for n = 1, nf do
        local k0 = collectgarbage('count');
        local t0 = os.clock();
        lean(n, events);
        local t1 = os.clock();
        times[n] = (t1 - t0) * 1000;
        allocs[n] = collectgarbage('count') - k0;
        if (n % 100 == 0 and not gc_on) then collectgarbage('restart'); collectgarbage('collect'); collectgarbage('stop'); end
    end
    collectgarbage('restart');
    local function stats(t)
        local s = {}; local sum = 0; for i, v in ipairs(t) do s[i] = v; sum = sum + v; end
        table.sort(s);
        return sum / #s, s[math.floor(#s * 0.5)], s[math.floor(#s * 0.95)], s[#s];
    end
    local tm, tmed, t95, tmax = stats(times);
    local am, amed = stats(allocs);
    return { mean = tm, med = tmed, p95 = t95, max = tmax, kb = am, kbmed = amed };
end
-- (the Mac shares its cores with the suite's other parts: the time is the best of three batches' medians; the VM
-- instructions a frame, counted by a hook, are the load-free measure of the same work)
local function best(nf, events)
    local r;
    for _ = 1, 3 do local x = run(math.floor(nf / 3), events); if (r == nil or x.med < r.med) then r = x; end end
    local cnt = 0;
    debug.sethook(function () cnt = cnt + 1; end, '', 1000);
    for n = 1, 200 do lean(n, events); end
    debug.sethook();
    r.kins = cnt / 200;
    return r;
end
local fight = best(NF, true);
local idle = best(math.floor(NF / 2), false);
out:write(('check_perf: busy fight (%d frames, JIT %s, %d chips, %d alliance, %d packets/%d lines cycled):\n'):format(NF,
    (jit and jit.status and jit.status()) and 'on' or 'off', #(Fl.chip_rects or cr), 18, #PKTS, #LINES));
out:write(('  fight: %.3f ms mean, %.3f median, %.3f p95, %.3f max; %.2f KB allocated a frame (median %.2f); %.0fk VM instructions\n'):format(fight.mean, fight.med, fight.p95, fight.max, fight.kb, fight.kbmed, fight.kins));
out:write(('  idle:  %.3f ms mean, %.3f median, %.3f p95, %.3f max; %.2f KB allocated a frame (median %.2f); %.0fk VM instructions\n'):format(idle.mean, idle.med, idle.p95, idle.max, idle.kb, idle.kbmed, idle.kins));
-- PCOUNT=1: how often each of xi_ui_game's reads runs a frame
if (os.getenv('PCOUNT') and okG) then
    local cnt = {};
    for k, fn in pairs(G) do if (type(fn) == 'function' and k ~= 'call') then G[k] = function (...) cnt[k] = (cnt[k] or 0) + 1; return fn(...); end end end
    local pf = 300;
    for n = 1, pf do lean(n, true); end
    local l = {}; for k, v in pairs(cnt) do l[#l + 1] = { k, v / pf }; end
    table.sort(l, function (a, b) return a[2] > b[2]; end);
    for i = 1, math.min(30, #l) do out:write(('    %8.1f a frame  G.%s\n'):format(l[i][2], l[i][1])); end
end
if (os.getenv('PDL')) then for k in pairs(DLN) do DLN[k] = 0; end for n = 1, 100 do lean(n, true); end for k, v in pairs(DLN) do out:write(('    %7.1f a frame  dl:%s\n'):format(v / 100, k)); end end
-------------------------------------------------------------------------------- the profile (PROFILE=1)
if (os.getenv('PROFILE')) then
    local byfn, byfile, total = {}, {}, 0;
    local incl = {};
    INCL = os.getenv('PINCL') ~= nil;
    local getinfo = debug.getinfo;
    local akb, lastkb = {}, nil;
    local ALLOC = os.getenv('PALLOC') ~= nil;
    local function hook()
        local i = getinfo(2, 'S');
        if (i) then
            local k = i.short_src .. ':' .. i.linedefined;
            local w = 1;
            if (ALLOC) then
                local c = collectgarbage('count');
                w = lastkb and math.max(0, c - lastkb) or 0;
                lastkb = collectgarbage('count');
            end
            byfn[k] = (byfn[k] or 0) + w;
            local fl = i.short_src:match('([^/]+)$') or i.short_src;
            byfile[fl] = (byfile[fl] or 0) + w;
            total = total + w;
            if (INCL) then
                local seen = {};
                for lv = 2, 40 do
                    local j = getinfo(lv, 'S');
                    if (j == nil) then break; end
                    local kk = j.short_src .. ':' .. j.linedefined;
                    if (not seen[kk]) then seen[kk] = true; incl[kk] = (incl[kk] or 0) + w; end
                end
            end
        end
    end
    local pf = tonumber(os.getenv('PFRAMES') or '') or NF;
    if (ALLOC) then collectgarbage('collect'); collectgarbage('stop'); end
    debug.sethook(hook, '', ALLOC and 97 or 997);
    for n = 1, pf do lean(n, os.getenv('PIDLE') == nil); if (ALLOC and n % 50 == 0) then debug.sethook(); collectgarbage('restart'); collectgarbage('collect'); collectgarbage('stop'); lastkb = nil; debug.sethook(hook, '', 97); end end
    debug.sethook();
    collectgarbage('restart');
    local function top(t, n, what)
        local l = {}; for k, v in pairs(t) do l[#l + 1] = { k, v }; end
        table.sort(l, function (a, b) return a[2] > b[2]; end);
        out:write(('  top %s (%d samples, one per ~1000 VM instructions):\n'):format(what, total));
        for i = 1, math.min(n, #l) do out:write(('    %5.1f%%  %s\n'):format(100 * l[i][2] / total, l[i][1])); end
    end
    top(byfile, tonumber(os.getenv('PTOPF') or '') or 25, 'files');
    top(byfn, tonumber(os.getenv('PTOP') or '') or 40, 'functions');
    if (INCL) then top(incl, tonumber(os.getenv('PTOP') or '') or 40, 'functions, inclusive'); end
end
ok(#ERRORS == 0, 'no guarded failure while running (' .. tostring(ERRORS[1]) .. ')');
ok(fight.med <= BUDGET_MS, ('busy fight: %.3f ms a frame (median) over the budget %.2f'):format(fight.med, BUDGET_MS));
ok(fight.kb <= BUDGET_KB, ('busy fight: %.2f KB a frame allocated over the budget %.2f'):format(fight.kb, BUDGET_KB));
ok(idle.med <= BUDGET_MS, ('busy, nothing arriving: %.3f ms a frame (median) over the budget %.2f'):format(idle.med, BUDGET_MS));
ok(idle.kb <= BUDGET_KB, ('busy, nothing arriving: %.2f KB a frame over the budget %.2f'):format(idle.kb, BUDGET_KB));
ok(fight.kins <= BUDGET_KINS and idle.kins <= BUDGET_KINS, ('VM instructions a frame: %.0fk fight, %.0fk idle, over the budget %.0fk'):format(fight.kins, idle.kins, BUDGET_KINS));
out:write(('check_perf: %d checks, %d failed\n'):format(checks, bad));
os.exit(bad == 0 and 0 or 1);
]==];
arg = { [0] = HERE .. '/run.lua', STAGE, (os.getenv('TMPDIR') or '/tmp') .. '/fullui_perf' };
local chunk = assert(loadstring(src:sub(1, cut) .. body, '=run.lua+check_perf'));
chunk();
