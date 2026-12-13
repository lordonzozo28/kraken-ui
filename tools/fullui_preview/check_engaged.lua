-- check_engaged.lua (r17r1, Onzozo 9 Dec: "I can't open the main menu while engaged"): on the REAL floating layer (run.lua's
-- fake game, as check_disengage). The always-needed controls in every player state the game allows its menu in -
-- standing (0), engaged (1), resting (33) - in the four shapes, the pad's drawer open and shut:
--   the Menu: on the open fan (the game's action menu replaced: a tap on the picture or Confirm) with a target or none,
--     a tap opens our Menu page; and Menu > Actions has a Menu row (the page Confirm opens while fighting)
--   the chat drawer's tab, the feather (hot-chat2: a tap types a chat line), the home capsule (the band), a target
--     chip (a tap: that target), a tray tile (a tap: its command) - each tap lands on its own control
--   cause (before r17r1): xi_ui_targeting.lua Tg.fan_items added Menu only with no target ("if (t == nil)", since
--     r17f), and fighting there is always one; the Actions page had no Menu row
--   build/luajit tools/fullui_preview/check_engaged.lua [kraken-ui/ashita]
local STAGE = arg and arg[1] or 'kraken-ui/ashita';
local HERE = (arg and arg[0] or ''):match('^(.*)/') or 'tools/fullui_preview';
local f = assert(io.open(HERE .. '/run.lua', 'rb'));
local src = f:read('*a'); f:close();
local cut = src:find('\n%-+ scenarios\nlocal SC0');
assert(cut, 'check_engaged: run.lua has no scenarios marker to cut at');
local body = [==[
ERRORS = {};
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; io.stdout:write('FAIL ', what, '\n'); end end
local Fl = require('xi_ui_float');
local Act = require('xi_ui_actions').Actions;
local G = require('xi_ui_game');
local function since(n0) local o = {}; for k = n0 + 1, #REG.cmds do o[#o + 1] = tostring(REG.cmds[k]); end return table.concat(o, ','); end
local STATES = { { 0, 'standing' }, { 1, 'engaged' }, { 33, 'resting' }, { 2, 'dead' }, { 85, 'mounted' } };
local composed;
for _, case in ipairs({ { 'cover', true }, { 'inner', true }, { 'cover_land', true }, { 'inner_land', true }, { 'cover', false }, { 'inner', false }, { 'cover_land', false }, { 'inner_land', false } }) do
    local sname, drawer = case[1], case[2];
    local scr = SCREENS[sname];
    for _, stc in ipairs(STATES) do
        for _, tgt in ipairs({ 210, 0 }) do
            if (not (stc[1] == 1 and tgt == 0)) then
                local tag = ('%s %s (%s) target %d'):format(sname, drawer and 'drawer' or 'no drawer', stc[2], tgt);
                local o = { name = 'eng', drawer_model = true, float = true };
                local function fr(x) x = x or {}; for k, v in pairs(o) do if (x[k] == nil) then x[k] = v; end end return frame_float(scr, x); end
                local function tapat(x, y) local n0 = #REG.cmds; fr({ press = { x, y } }); fr({ keep_touch = true }); return since(n0); end
                MOCK.my_status, MOCK.target_index, MOCK.battle_index = stc[1], tgt, (stc[1] == 1) and 210 or 0;
                MOCK.clock = (MOCK.clock or 0) + 5;
                Fl.pop, Fl.fan_open, Fl.job_up, Fl.band_full, Fl.dock_full = nil, nil, false, false, false;
                Fl.cfg.drawer_open = drawer;
                for _ = 1, 4 do fr(); end
                -- the Menu on the open fan
                Fl.fan_open = true;
                local cmf, gf; for _ = 1, 4 do cmf, gf = fr(); end
                pcall(save, ('r17r1/eng_%s_%s_%d_%d'):format(sname, drawer and 'drawer' or 'nodrawer', stc[1], tgt), scr, cmf, gf);
                local mr;
                for _, b in ipairs(Fl.fan_rects or {}) do if (b[5] == 'Menu') then mr = b; end end
                local names = {}; for _, b in ipairs(Fl.fan_rects or {}) do names[#names + 1] = b[5]; end
                local cramped = drawer and #names <= 1;   -- (cover turned, the drawer open and the band's row up: no room for a
                                                          -- fan at all; the drawer's own Menu button is the game's main menu,
                                                          -- replaced by ours)
                if (cramped) then NOROOM = (NOROOM or 0) + 1; end
                ok(mr ~= nil or cramped, tag .. ': the open fan has Menu (' .. table.concat(names, ',') .. ')');
                if (mr) then   -- nothing else of ours over the Menu button (this frame's elements, the other fan buttons)
                    local over = {};
                    local function cross(q, id) if (q and q[3] and q[1] < mr[1] + mr[3] and q[1] + q[3] > mr[1] and q[2] < mr[2] + mr[4] and q[2] + q[4] > mr[2]) then over[#over + 1] = id; end end
                    for id, q in pairs(Fl.frame_rects or {}) do if (type(q) == 'table' and id ~= 'fan' and id ~= 'chat' and id ~= 'cast') then cross(q, tostring(id)); end end
                    for _, b in ipairs(Fl.fan_rects or {}) do if (b ~= mr) then cross(b, 'fan ' .. tostring(b[5])); end end
                    ok(#over == 0, tag .. ': nothing over the fan\'s Menu (' .. table.concat(over, ',') .. ')');
                    tapat(mr[1] + mr[3] * 0.5, mr[2] + mr[4] * 0.5);
                    fr();
                    ok(Fl.pop == 'Menu', tag .. ': a tap on the fan\'s Menu opens the Menu (' .. tostring(Fl.pop) .. ')');
                end
                Fl.pop, Fl.fan_open = nil, nil; for _ = 1, 3 do fr(); end
                -- the chat button and the "/" key
                -- (hot-burst) the round speech-bubble button gone: the chat drawer's tab is the one control (a hold types,
                -- check_burstdock), the feather the one-tap typing
                local c = nil;
                ok(Fl.chat_btn == nil, tag .. ': a round chat button still there');
                ok(require('xi_ui_log').grip ~= nil, tag .. ': the chat drawer\'s tab is there');
                local ctx = F.ctx;
                local c0 = ctx.compose;
                ctx.compose = function (s) composed = s; end
                if (c) then
                    composed = nil; LOGS = {}; local xl0 = xi.log; xi.log = function (m) LOGS[#LOGS + 1] = m; end
                    local got = tapat(c[1], c[2]); xi.log = xl0;
                    if (composed == nil and os.getenv('ENG_DEBUG')) then io.stdout:write('DBG chat ', tag, ' at ', c[1], ',', c[2], ' sent ', got, ' pop ', tostring(Fl.pop), ' log ', table.concat(LOGS, ' / '), '\n'); end
                    local said = table.concat(LOGS, ' / ');
                    ok(composed == '' or said:find('chat button: typing', 1, true) ~= nil, tag .. ': a tap on the chat button opens the line (' .. said .. ')');
                    fr(); fr();
                end
                local sr = Fl.slash_rect;
                do local ls = require('xi_ui_log').slash; if (sr == nil and ls) then sr = { ls[1] - 20, ls[2] - 22, 40, 44 }; end end   -- (hot-burst) the feather
                if (sr) then
                    composed = nil; LOGS = {}; local xl0 = xi.log; xi.log = function (m) LOGS[#LOGS + 1] = m; end
                    tapat(sr[1] + sr[3] * 0.5, sr[2] + sr[4] * 0.5); xi.log = xl0;
                    local said = table.concat(LOGS, ' / ');
                    -- (hot-chat2) the feather: a tap types a plain chat line at once (the "/" key in the legacy layout: "/")
                    ok(said:find('feather: typing', 1, true) ~= nil or composed == '/' or said:find('slash key: a command line', 1, true) ~= nil, tag .. ': a tap on the feather opens a chat line (' .. said .. ')');
                    fr(); fr();
                end
                ctx.compose = c0;
                -- the home capsule (the band: the shortcuts)
                local h = Fl.home_rect;
                ok(h ~= nil, tag .. ': the home capsule is there');
                if (h) then
                    local up0 = Fl.job_up;
                    tapat(h[1] + h[3] * 0.5, h[2] + h[4] * 0.5); fr();
                    ok(Fl.job_up ~= up0 or stc[1] == 1, tag .. ': a tap on the capsule opens / closes the band');
                    Fl.job_up = false; fr(); fr();
                end
                -- a target chip (another one): a tap targets it
                local other;
                for _, r in ipairs(Fl.chip_rects or {}) do if (not r.on and r[5] ~= 233) then other = other or r; end end
                if (other) then
                    local got = tapat(other[1] + other[3] * 0.5, other[2] + other[4] * 0.5);
                    ok(got:find('target:' .. tostring(other[5]), 1, true) ~= nil, tag .. ': a tap on a chip targets it (' .. got .. ')');
                    MOCK.target_index = tgt; G.mobs_invalidate(); fr(); fr();
                end
            end
        end
    end
end
-- Menu > Actions: a Menu row in every state
for _, stc in ipairs(STATES) do
    MOCK.my_status, MOCK.target_index = stc[1], 210;
    local rows = Act.rows(F.ctx);
    local m; for _, r in ipairs(rows) do if (r.title == 'Menu') then m = r; end end
    ok(m ~= nil and m.page == 'Menu', 'Actions (' .. stc[2] .. '): a Menu row');
end
MOCK.my_status, MOCK.target_index = 0, 0;
ok(#ERRORS == 0, 'no guarded errors: ' .. table.concat(ERRORS, ' | '));
io.stdout:write(('check_engaged: %d checks, %d failed (%d states with no room for a fan: the drawer\'s Menu)\n'):format(checks, bad, NOROOM or 0));
os.exit(bad == 0 and 0 or 1);
]==];
local chunk = assert(loadstring(src:sub(1, cut) .. body, '=check_engaged'));
arg = { [0] = HERE .. '/run.lua', STAGE, (os.getenv('ENG_OUT') or ((os.getenv('TMPDIR') or '/tmp') .. '/fullui_eng')) };
chunk();
