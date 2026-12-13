-- check_holds.lua (hot-chat2, the rule: "no function may be reachable ONLY by a hold. A hold may exist only as a shortcut
-- to something that's also reachable by taps"): every hold gesture in Full UI's Lua - a K.long(...) and the long press
-- menu's handle(z, ...) (xi_ui_float: Pin / Unpin, Move) - is in HOLDS below with its tap twin, and the twin's code is
-- there. A new hold with no row here fails, a row whose hold is gone fails (keep the table true), a twin whose code is
-- gone fails.
--   build/luajit tools/fullui_preview/check_holds.lua [kraken-ui/ashita]
local STAGE = arg and arg[1] or 'kraken-ui/ashita';
local LIBS = STAGE .. '/addons/libs/';

-- { file, a piece of the hold's line, what the hold does, its tap twin, twin's file, a piece of the twin's code }
local HOLDS = {
    { 'xi_ui_log.lua', 'K.long(zk, zx, zy, zw, zh)', 'the feather: an empty "/" command line',
      'a tap on the feather (a chat line), then "/" typed or the compose bar\'s "/" key', 'xi_ui_log.lua', "env.flog('feather: typing" },
    { 'xi_ui_float.lua', "flog('chat button: a command line (/)')", 'the old round chat button (Combined log off): a "/" line',
      'the "/" key beside it, a tap', 'xi_ui_float.lua', "'##fu_f_slashkey'" },
    { 'xi_ui_float.lua', 'Pp.open_member and K.long(', 'a party chip: the member on the Party page',
      'Menu > Party, the member row\'s chevron', 'xi_pg_party.lua', 'r.chev and K.inside(z.tap' },
    { 'xi_pg_party.lua', 'K.long(z, pg.x, row._y', 'a Party page row: the member',
      'the row\'s chevron, a tap', 'xi_pg_party.lua', 'r.chev and K.inside(z.tap' },
    { 'xi_ui_actions.lua', 'K.long(z, x0, row._y, w, 60)) then Magic.open', 'a Magic family: its tiers and its star',
      'the family\'s chevron, a tap', 'xi_ui_actions.lua', 'Magic.toggle = f.name' },
    { 'xi_ui_actions.lua', 'K.long(z, x0, row._y, w, 60)) then Abil.info', 'an ability: its card',
      'the row\'s (i), a tap', 'xi_ui_actions.lua', 'row.ab and row.ab.id)) then Abil.info = row' },
    { 'xi_ui_equip.lua', 'K.long(z, x0, row._y, w, E.ROW_H)', 'a gear row: its card',
      'the row\'s (i), a tap', 'xi_ui_equip.lua', 'r._ibx and z.tap' },
    { 'xi_ui_gearbuilder.lua', 'K.long(zl, x - 10, row._y', 'a Gear Builder pick: the compare',
      'the row\'s (i), a tap', 'xi_ui_gearbuilder.lua', 'tapped._ibx and zl.tap' },
    { 'xi_ui_float.lua', "flog('exp bar: the numbers')", 'the EXP bar: its numbers',
      'a tap on the HP / MP / TP capsule', 'xi_ui_float.lua', "flog('vitals: the EXP numbers')" },
    { 'xi_ui_dock.lua', 'K.long(z, tx, ty, tw, h)', 'a tray tile: its callout, the lift its card',
      'the tile\'s name under it (Names on tiles, on by default); the card from the Magic / Abilities row\'s (i)', 'xi_ui_actions.lua', 'then Magic.info = sp; end' },
    { 'xi_ui_dock.lua', 'K.long(z, tx, ty, cw, ch)', 'an open-tray tile: its callout, the lift its card',
      'the tile\'s name under it; the card from the Magic / Abilities row\'s (i)', 'xi_ui_actions.lua', 'then Magic.info = sp; end' },
    { 'xi_ui_petbar.lua', 'K.long(z, tx, y, tw, h)', 'a pet bar button: its callout (name, recast)',
      'its name under it and its recast on it (Names on tiles); the card from the Abilities row\'s (i)', 'xi_ui_petbar.lua', 'icon(dl, it, cx, cy, r, labels' },
    { 'xi_ui_float.lua', 'K.long(z, x - 2, y - 2, s + 4, s + 4)) then dir = -1', 'the next-target button: the previous target',
      'a swipe right on the target plate (cycle_target -1); a tap on its chip in the targets column; taps on the button go round (Edge.cycle wraps)', 'xi_ui_float.lua', "local d = (z.swipe == 'left') and 1 or -1;" },
    -- the long press menu (Pin / Unpin, Move): Layout > Move and pin
    { 'xi_ui_float.lua', "handle(z, 'party',", 'the party list: Pin / Move', 'Layout > Move and pin', 'xi_ui_layout.lua', 'f.start_move(id, ctx)' },
    { 'xi_ui_float.lua', "handle(z, 'targets',", 'the target chips: Pin / Move', 'Layout > Move and pin', 'xi_ui_layout.lua', 'f.start_move(id, ctx)' },
    { 'xi_ui_float.lua', "handle(z, 'vitals',", 'HP / MP / TP: Pin / Move', 'Layout > Move and pin', 'xi_ui_layout.lua', 'f.start_move(id, ctx)' },
    { 'xi_ui_float.lua', "handle(z, 'buffs',", 'the status icons: Pin / Move', 'Layout > Move and pin', 'xi_ui_layout.lua', 'f.start_move(id, ctx)' },
    { 'xi_ui_float.lua', "handle(z, 'job',", 'the band handle: Pin / Move', 'Layout > Move and pin', 'xi_ui_layout.lua', 'f.start_move(id, ctx)' },
    { 'xi_ui_float.lua', "handle(z, 'cast',", 'the cast bar: Pin / Move', 'Layout > Move and pin', 'xi_ui_layout.lua', 'f.start_move(id, ctx)' },
    { 'xi_ui_float.lua', 'handle(z, id, x, y, cw, chh)', 'a pinned page\'s chip: Unpin / Move', 'Layout > Move and pin: Unpin <page>', 'xi_ui_layout.lua', "'unpin_' .. pid" },
};
-- every element the long press menu takes is in Layout's list too
local MOVABLE = { 'party', 'targets', 'vitals', 'buffs', 'job', 'cast' };

local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; io.stdout:write('FAIL ', what, '\n'); end end
local function read(f) local h = io.open(f, 'rb'); if (not h) then return nil; end local s = h:read('*a'); h:close(); return s; end

local files = {};
local p = io.popen('ls "' .. LIBS .. '"');
for n in p:lines() do if (n:match('^xi_.*%.lua$')) then files[#files + 1] = LIBS .. n; end end
p:close();
files[#files + 1] = STAGE .. '/addons/fullui/fullui.lua';
local used = {};
local holds = 0;
for _, path in ipairs(files) do
    local src = read(path) or '';
    local base = path:match('([^/]+)$');
    local ln = 0;
    for line in (src .. '\n'):gmatch('([^\n]*)\n') do
        ln = ln + 1;
        local is_hold = (line:find('K.long(', 1, true) and not line:find('function K.long', 1, true) and not line:match('^%s*%-%-'))
            or (base == 'xi_ui_float.lua' and line:match('handle%(z, ') and not line:find('local function handle', 1, true));
        if (is_hold) then
            holds = holds + 1;
            local hit = nil;
            for i, h in ipairs(HOLDS) do if (h[1] == base and line:find(h[2], 1, true)) then hit = i; end end
            ok(hit ~= nil, ('%s:%d: a hold with no tap twin in check_holds HOLDS: %s'):format(base, ln, line:gsub('^%s+', ''):sub(1, 120)));
            if (hit) then used[hit] = true; end
        end
    end
end
for i, h in ipairs(HOLDS) do
    ok(used[i], ('HOLDS row %d (%s: %s) matches no hold any more'):format(i, h[1], h[2]));
    local twin = read(LIBS .. h[5]) or '';
    ok(twin:find(h[6], 1, true) ~= nil, ('%s (%s): its tap twin "%s" is gone from %s'):format(h[1], h[3], h[6], h[5]));
end
local fl = read(LIBS .. 'xi_ui_float.lua') or '';
for _, id in ipairs(MOVABLE) do ok(fl:find("{ '" .. id .. "', ", 1, true) ~= nil, 'F.MOVABLE lacks ' .. id .. ' (Layout > Move and pin)'); end
-- the next-target button's taps go round: from the first, taps reach the last (the previous) too
do
    package.path = LIBS .. '?.lua;' .. package.path;
    local okE, E = pcall(require, 'xi_ui_edge');
    ok(okE and type(E) == 'table' and E.cycle ~= nil, 'xi_ui_edge (Edge.cycle) does not load: ' .. tostring(E));
    if (okE and type(E) == 'table' and E.cycle) then
        local pool = { { idx = 1 }, { idx = 2 }, { idx = 3 } };
        local cur, seen = 1, {};
        for _ = 1, #pool - 1 do local nx = E.cycle(pool, cur, 1); if (nx) then cur = nx.idx; seen[cur] = true; end end
        ok(cur == (E.cycle(pool, 1, -1) or {}).idx and seen[3], 'next-target taps do not go round to the previous target');
    end
end
if (os.getenv('HOLDS_LIST')) then
    for _, h in ipairs(HOLDS) do io.stdout:write(('  %-22s %-45s -> %s\n'):format(h[1], h[3], h[4])); end
end
io.stdout:write(('check_holds: %d holds, %d rows, %d checks, %d failed\n'):format(holds, #HOLDS, checks, bad));
os.exit(bad == 0 and 0 or 1);
