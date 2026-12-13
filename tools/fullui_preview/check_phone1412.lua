-- check_phone1412.lua (hotfix fix2, "phone reality": Onzozo's 14:11-14:12 phone, ENGAGED with three trusts, his own saved
-- settings - fixtures/cfg_1412.lua, the 12-11f Curated profile with menus = "native" - and the log's real window list:
-- the battle menu playermo (7 rows, game_draws), logwindo, buff (36 "rows"), helpwind, gaugewin, casttime ...). On the
-- phone: the cluster up with no window to drive, no target buttons, no HP capsule, no action bar, the party list under
-- iOS's clock. Here, the real floating layer (run.lua's fake game) in every shape, the pad's drawer open and shut,
-- with playermo / logwindo / buff each "in front" as the host said, asserts:
--   * his profile upgraded (hot-fuback, Onzozo 12 Dec "Game window.": NPC menus stay "native", the game's own), Curated still on
--   * NO cluster, ever; nothing of ours hidden for a HUD window
--   * our own bars top-left; the party list under them (turned) - never under iOS's status items (any shape)
--   * the target bar top-centre; the target / Attack buttons on the right edge; the X is Disengage while engaged
--   * the action bar (tray) up, above the bottom bar; no moves (Rest / Run / Mount) on the bar in combat
--   build/luajit tools/fullui_preview/check_phone1412.lua [kraken-ui/ashita]
local STAGE = arg and arg[1] or 'kraken-ui/ashita';
local HERE = (arg and arg[0] or ''):match('^(.*)/') or 'tools/fullui_preview';
local f = assert(io.open(HERE .. '/run.lua', 'rb'));
local src = f:read('*a'); f:close();
local cut = src:find('\n%-+ scenarios\nlocal SC0');
assert(cut, 'check_phone: run.lua has no scenarios marker to cut at');
local body = [==[
ERRORS = {};
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; if (bad <= 40) then io.stdout:write('FAIL ', what, '\n'); end end end
local Fl = require('xi_ui_float');
local P = require('xi_ui_parts');
local Tg = require('xi_ui_targeting');
local LOG = {};
xi.log = function (s) LOG[#LOG + 1] = tostring(s); end
-- Onzozo's saved settings, applied as F.load does (a key known, the same type)
local saved = dofile(HERE .. '/fixtures/cfg_1412.lua');
ok(type(saved) == 'table' and type(saved.cfg) == 'table' and saved.cfg.menus == 'native' and saved.cfg.curated_v == 1, 'the fixture: the 12-11f profile (menus native, curated_v 1)');
for k, v in pairs(saved.cfg) do if (Fl.cfg[k] ~= nil and type(v) == type(Fl.cfg[k])) then Fl.cfg[k] = v; end end
P.first_run(Fl.ctx, nil);
ok(Fl.cfg.menus == 'native' and Fl.cfg.curated_v == P.CURATED_V and P.curated(Fl.cfg) and Fl.cfg.menu_curated == true, 'his profile upgraded: NPC menus the game\'s own ("native"), Curated on (' .. tostring(Fl.cfg.menus) .. ')');
ok(Fl.cfg.windows == 'game' and Fl.cfg.pad == 'drawer', 'the rest of his choices kept (windows game, the pad drawer)');
local MW, MH = 950, 668;
local MM = { x0 = 0, y0 = 0, x1 = 1, y1 = 1, u0 = 0, v0 = 0, u1 = 1, v1 = 1, mw = MW, mh = MH, seen = true };
xi.ui.menu_map = function () return MM; end
xi.ui.row_tap = function () return true; end
-- the log's "hud windows:" line (14:12:29), plus the cast bar
local WINS = {
    { name = 'menu    helpwind', x0 = 130, y0 = 16, x1 = 820, y1 = 46 }, { name = 'menu    titlewin', x0 = 16, y0 = 16, x1 = 128, y1 = 46 },
    { name = 'menu    partywin', x0 = 822, y0 = 558, x1 = 934, y1 = 652 }, { name = 'menu    netstat ', x0 = 822, y0 = 16, x1 = 934, y1 = 46 },
    { name = 'menu    gaugewin', x0 = 16, y0 = 48, x1 = 144, y1 = 92 }, { name = 'menu    targetwi', x0 = 822, y0 = 512, x1 = 934, y1 = 556 },
    { name = 'menu    logwindo', x0 = 16, y0 = 550, x1 = 382, y1 = 652 }, { name = 'menu    buff    ', x0 = 142, y0 = 48, x1 = 382, y1 = 52 },
    { name = 'menu    casttime', x0 = 300, y0 = 300, x1 = 650, y1 = 320 },
    { name = 'menu    playermo', x0 = 16, y0 = 428, x1 = 128, y1 = 548 } };
local FRONTS = { { 'playermo', 7 }, { 'logwindo', 1 }, { 'buff', 36 }, { 'casttime', 0 }, { 'gaugewin', 0 } };
local function setup(front, rows)
    local w = {};
    for _, x in ipairs(WINS) do local c = {}; for k, v in pairs(x) do c[k] = v; end c.front = (x.name:match('^menu%s+(%S+)') == front) or nil; w[#w + 1] = c; end
    REG.windows = w;
    local nm = 'menu    ' .. front .. string.rep(' ', math.max(0, 8 - #front));
    local t = { name = nm, kind = 0, pager = false, game_draws = true };
    for i = 1, rows do t[i] = { item = i, cap = '', x0 = 37, y0 = 433 + (i - 1) * 16, x1 = 125, y1 = 449 + (i - 1) * 16, cursor = i == 1 }; end
    REG.items, REG.front = t, nm;
end
local function over(a, b) return a and b and a[1] < b[1] + b[3] and b[1] < a[1] + a[3] and a[2] < b[2] + b[4] and b[2] < a[2] + a[4]; end
local Rg = dofile(HERE .. '/gm_rules.lua');
MOCK.solo, MOCK.alliance_on, MOCK.my_status, MOCK.target_index, MOCK.battle_index = false, false, 1, 210, 210;
require('xi_ui_game').mobs_invalidate();
local states, cl = 0, 0;
for _, sname in ipairs({ 'inner_land', 'cover_land', 'inner', 'cover' }) do
    for _, open in ipairs({ true, false }) do
        Fl.cfg.drawer_open = open;
        local scr = SCREENS[sname];
        for _, fr in ipairs(FRONTS) do
            local tag = ('%s, the pad %s, %s in front'):format(sname, open and 'open' or 'shut', fr[1]);
            REG.windows, REG.front, REG.items = nil, nil, nil;
            Fl.fan_open, Fl.pop = nil, nil;
            for _ = 1, 3 do frame_float(scr, { name = 'phone', drawer_model = true }); end
            setup(fr[1], fr[2]);
            for _ = 1, 4 do frame_float(scr, { name = 'phone', drawer_model = true }); if (Fl.gm_on() or Fl.gm_front ~= nil) then cl = cl + 1; end end
            states = states + 1;
            local W, H = scr.W, (Fl.drawer and Fl.pad_top) or scr.H;
            local R = Fl.frame_rects or {};
            ok(not Fl.gm_on() and Fl.gm_front == nil and Fl.game_own == nil, tag .. ': no cluster');
            ok(#(Fl.gm_keep or {}) == 0, tag .. ': no cluster keep-off');
            for _, k in ipairs(Fl.game_keep or {}) do if (k.name ~= 'logwindo' and require('xi_ui_keep').HUD[k.name]) then ok(false, tag .. ': a HUD window kept (' .. k.name .. ')'); end end
            local v = R.vitals;
            ok(v ~= nil and v[1] < W * 0.3 and v[2] < H * 0.3, tag .. ': our own bars top-left (' .. (v and (math.floor(v[1]) .. ',' .. math.floor(v[2])) or 'none') .. ')');
            local pr = R.party;
            if (scr.land) then ok(pr ~= nil and v ~= nil and pr[1] < W * 0.3 and pr[2] >= v[2] + v[4], tag .. ': the party list under them (' .. (pr and (math.floor(pr[1]) .. ',' .. math.floor(pr[2])) or 'none') .. ')'); end
            for id, r in pairs(R) do if (pr and id ~= 'party' and type(r) == 'table' and r[3] and over(pr, r) and id ~= 'chat' and id ~= 'job') then ok(false, tag .. ': the party list on our ' .. tostring(id)); end end
            local pl = Fl.plate_rect;
            ok(pl ~= nil and pl[1] + pl[3] * 0.5 > W * 0.25 and pl[1] + pl[3] * 0.5 < W * 0.75 and pl[2] < H * 0.35, tag .. ': the target bar top-centre');
            local low = Fl.pad_low_band ~= nil;   -- (fix2, the phone gate) turned with the pad open: the low band only, the pad the controls
            local tb = Fl.fan_rect or Fl.capsule_rect or (low and R.targets) or nil;
            ok(tb ~= nil and tb[1] + tb[3] * 0.5 > W * 0.5, tag .. ': the target / Attack buttons on the right');
            -- (fix2, Onzozo 19:18Z) no bottom bar: the tray at the foot, the side pair beside it in the bottom-right corner
            local jb, sr = R.job or Fl.mem_rects.job, Fl.side_rect;
            ok(Fl.bar_rect == nil, tag .. ': no bottom bar');
            ok(low or (jb ~= nil and jb[2] + jb[4] > H * 0.8), tag .. ': the action bar at the foot');
            -- (the corner is the target buttons' when there is no room for both: the cover turned with the pad open, a 307 pt
            -- layer; the pair yields, back when the fan goes)
            local yielded = sr == nil and Fl.home_hidden and scr.land and Fl.drawer ~= nil and Fl.drawer.open == true;
            ok(yielded or (sr ~= nil and sr[1] + sr[3] > W * 0.75 and sr[2] + sr[4] > H * 0.8), tag .. ': the side pair low right (' .. (sr and table.concat(sr, ',', 1, 4) or (yielded and 'yielded to the target buttons' or 'none')) .. ')');
            if (sr) then
                for _, r in ipairs({ jb or false, Fl.fan_rect or false, Fl.cluster_rect or false }) do if (r and r[3]) then ok(not over(sr, r), tag .. ': the side pair clear of our pieces'); end end
                for _, b in ipairs(Fl.fan_boxes or {}) do ok(not over(sr, { b[1], b[2], b[3] - b[1], b[4] - b[2] }), tag .. ': the side pair clear of the target buttons'); end
            end
            for _, r in ipairs(require('xi_ui_side').rows(require('xi_ui_bar').moves({ zone = 102, combat = true }), 'touch')) do
                if (r.group == 'moves') then ok(false, tag .. ': no ' .. r.key .. ' in the card in combat'); end
            end
            local ko = Fl.keepout_for(scr.W, H, scr.land, nil) or {};
            for _, p in ipairs(Rg.pieces(Fl)) do for _, k in ipairs(ko) do if (over(p[2], k)) then ok(false, tag .. ': our ' .. p[1] .. ' under iOS\'s status items'); end end end
            if (pr and scr.land) then ok(pr[2] >= (scr.sy or 0), tag .. ': the party list in the safe area'); end
        end
    end
end
-- the fan while engaged on the monster fought: Attack lit, the X is Disengage (never a bare blue x)
do
    local items = Fl.fan_items(Fl.ctx or {}, 'lifted');
    local x;
    for _, it in ipairs(items) do if (it.x) then x = it; end if (it.label == 'Menu' or it.label == 'Items') then ok(false, 'no ' .. it.label .. ' on the fan under Curated'); end end
    ok(x ~= nil and x.label == 'Disengage' and x.disengage ~= nil, 'engaged (whatever the situation says): the X is Disengage (' .. tostring(x and x.label) .. ')');
end
ok(cl == 0, 'no cluster frame (' .. cl .. ')');
local seen = {};
for _, l in ipairs(LOG) do if (l:find('gamemenu: %S+ in front')) then seen[#seen + 1] = l; end end
ok(#seen == 0, 'no "in front ... the cluster" line: ' .. table.concat(seen, ' | '):sub(1, 300));
ok(#ERRORS == 0, 'no guarded errors: ' .. table.concat(ERRORS, ' | '));
MOCK.solo, MOCK.my_status, MOCK.target_index, MOCK.battle_index = true, 0, 0, 0;
io.stdout:write(('check_phone1412: %d states, %d checks, %d failed\n'):format(states, checks, bad));
os.exit(bad == 0 and 0 or 1);
]==];
arg = { [0] = HERE .. '/run.lua', STAGE, (os.getenv('TMPDIR') or '/tmp') .. '/fullui_phone' };
local chunk = assert(loadstring(src:sub(1, cut) .. body, '=run.lua+check_phone'));
chunk();
