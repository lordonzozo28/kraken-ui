-- check_rest.lua (r17n2, Onzozo: "I can't heal without typing anymore"): the one-tap Rest pill left of the home capsule, on
-- the REAL floating layer (run.lua's fake game, as check_hptree). Every shape: shown standing ("Rest") and resting
-- ("Stand"), (r17q) Disengage engaged, never in an event or dead; a tap sends one /heal (a second within 1 s none); it covers no window of
-- the game's, nor the cluster, the chat button or the pad's handle; and the Menu has a Rest row sending /heal.
--   build/luajit tools/fullui_preview/check_rest.lua [kraken-ui/ashita]
local STAGE = arg and arg[1] or 'kraken-ui/ashita';
local HERE = (arg and arg[0] or ''):match('^(.*)/') or 'tools/fullui_preview';
local f = assert(io.open(HERE .. '/run.lua', 'rb'));
local src = f:read('*a'); f:close();
local cut = src:find('\n%-+ scenarios\nlocal SC0');
assert(cut, 'check_rest: run.lua has no scenarios marker to cut at');
local body = [==[
ERRORS = {};
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; io.stdout:write('FAIL ', what, '\n'); end end
local Fl = require('xi_ui_float');
local function over(a, b) return a and b and a[3] and b[3] and a[1] < b[1] + b[3] and b[1] < a[1] + a[3] and a[2] < b[2] + b[4] and b[2] < a[2] + a[4]; end
local function heals(n0) local n = 0; for i = n0 + 1, #REG.cmds do if (REG.cmds[i] == '/heal') then n = n + 1; end end return n; end
for _, case in ipairs({ { 'cover', true }, { 'inner', true }, { 'cover_land', true }, { 'inner_land', true }, { 'cover', false }, { 'inner_land', false } }) do
    local sname, drawer = case[1], case[2];
    local scr = SCREENS[sname];
    local DM = drawer;
    sname = sname .. (drawer and ' (pad drawer)' or ' (no drawer)');
    local frame_float0 = frame_float;
    local function frame_float(s_, o) o.drawer_model = DM; o.float = true; return frame_float0(s_, o); end
    REG.front = ''; REG.items = nil;
    MOCK.target_index = 0;
    for _, st in ipairs({ 0, 33, 1, 4, 2 }) do
        MOCK.my_status = st;
        frame_float(scr, { name = 'rest' }); frame_float(scr, { name = 'rest' });
        local cmv, gv = frame_float(scr, { name = 'rest' });
        local r = Fl.rest_rect;
        if (st == 0 or st == 33) then pcall(save, ('r17n2/rest_%s_%s_%d'):format(case[1], drawer and 'drawer' or 'nodrawer', st), scr, cmv, gv); end
        if (st == 0 or st == 33) then
            ok(r ~= nil and r.label == ((st == 0) and 'Rest' or 'Stand'), ('%s status %d: the pill (%s)'):format(sname, st, tostring(r and r.label)));
            if (r) then
                ok(r[1] >= 0 and r[2] >= 0 and r[1] + r[3] <= scr.W and r[2] + r[4] <= scr.H, sname .. ': on screen');
                ok(not over(r, Fl.pad_handle), sname .. ': off the pad\'s handle');
                local hx, hy, hw, hh = Fl.home_rect_of();
                if (DM) then ok(not over(r, { hx, hy, hw, hh }), sname .. ': off the home capsule'); end
                ok(not over(r, Fl.cluster_rect), sname .. ': off the cluster');
                local n0 = #REG.cmds;
                frame_float(scr, { name = 'rest', press = { r[1] + r[3] * 0.5, r[2] + r[4] * 0.5 } }); frame_float(scr, { name = 'rest', keep_touch = true });
                ok(heals(n0) == 1, ('%s status %d: a tap sends one /heal (%d)'):format(sname, st, heals(n0)));
                local n1 = #REG.cmds;
                frame_float(scr, { name = 'rest', press = { r[1] + r[3] * 0.5, r[2] + r[4] * 0.5 } }); frame_float(scr, { name = 'rest', keep_touch = true });
                ok(heals(n1) == 0, sname .. ': a second tap within 1 s sends none');
                MOCK.clock = (MOCK.clock or 0) + 2; Fl.rest_sent = nil;
            end
        else
            if (st == 1) then ok(r == nil, sname .. ': engaged, no Rest-slot pill (r17r1: Disengage is the X beside Attack; check_disengage)');
            else ok(r == nil, ('%s status %d: no pill (%s)'):format(sname, st, tostring(r and r.label))); end
        end
    end
    -- a game window in front (the talk window, an event's menu): the capsule and the pill are gone
    MOCK.my_status = 0;
    REG.front = 'menu    rem4li2'; REG.items = { name = 'menu    rem4li2', kind = 2 }; REG.talk_say = 'Hello.';
    frame_float(scr, { name = 'rest', lifted = { kind = 2, items = {} } }); frame_float(scr, { name = 'rest', lifted = { kind = 2, items = {} } });
    ok(Fl.rest_rect == nil, sname .. ': no pill while an NPC talks');
    REG.front = ''; REG.items = nil; REG.talk_say = nil;
    frame_float(scr, { name = 'rest' });
end
local Menu = require('xi_ui_menu');
local found = false;
for _, e in ipairs(Menu.ENTRIES) do if (e.label == 'Rest' and e.cmd == '/heal') then found = true; end end
ok(found, 'the Menu has a Rest row sending /heal');
ok(#ERRORS == 0, 'no guarded errors: ' .. table.concat(ERRORS, ' | '));
io.stdout:write(('check_rest: %d checks, %d failed\n'):format(checks, bad));
os.exit(bad == 0 and 0 or 1);
]==];
local chunk = assert(loadstring(src:sub(1, cut) .. body, '=check_rest'));
arg = { [0] = HERE .. '/run.lua', STAGE, (os.getenv('REST_OUT') or ((os.getenv('TMPDIR') or '/tmp') .. '/fullui_rest')) };
chunk();
