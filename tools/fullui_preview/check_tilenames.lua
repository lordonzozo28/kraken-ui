-- check_tilenames.lua (r17r, Onzozo 9 Dec: "In the small menu, if I have the 4 axe weapon skills laid out, there's no way
-- to tell between them visually"): on the real band (run.lua's fake game, the real font widths).
--   D.shorts: every label fits the tile (9 pt in the cell less 2), is never empty, and is unique in its tray, over: every
--   weapon type's weapon skills (the phone's xi_ws, by its weapon headers), every job's first page (JOB_FIRST, all
--   alternatives), the tiered spell families (Fire I-VI ... Cure I-VI, -ga, Utsusemi / elemental ninjutsu Ichi-San,
--   Minuet I-V), trusts with variants, and all of them in one tray
--   the marks: a weapon skill with properties draws its dots, a tiered spell its badge
--   previews: r17r/tiles_<set>_<shape>_<theme> (BST axes, a BLM tier row, NIN), the band row at the compact size
local STAGE = arg and arg[1] or 'kraken-ui/ashita';
local HERE = (arg and arg[0] or ''):match('^(.*)/') or 'tools/fullui_preview';
local f = assert(io.open(HERE .. '/run.lua', 'rb'));
local src = f:read('*a'); f:close();
local cut = src:find('\n%-+ scenarios\nlocal SC0');
assert(cut, 'check_tilenames: run.lua has no scenarios marker to cut at');
local body = [==[
ERRORS = {};
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; io.stdout:write('FAIL ', what, '\n'); end end
local Fl = require('xi_ui_float');
local D = require('xi_ui_dock');
-- the phone's weapon skill data (read only, from the phone mirror)
local WSP = os.getenv('XI_WS') or (os.getenv('HOME') .. '/Git/xoa-phone-push/ashita/addons/libs/xi_ws.lua');
local fh = io.open(WSP, 'rb');
local groups, order = {}, {};
if (fh) then
    local txt = fh:read('*a'); fh:close();
    package.loaded['xi_ws'] = assert(loadstring(txt))();
    local cur = nil;
    for line in txt:gmatch('[^\n]+') do
        local h = line:match('^%s*%-%-%s*([%a%- ]+)%s*$');
        if (h and not h:find('unverified')) then cur = h; if (groups[cur] == nil) then groups[cur] = {}; order[#order + 1] = cur; end end
        local n = line:match("^%s*%[['\"](.-)['\"]%]%s*=");
        if (n and cur) then table.insert(groups[cur], n); end
    end
end
ok(#order >= 10, 'xi_ws read: ' .. #order .. ' weapon groups');
local function tray_ok(tag, names, cw)
    local maxw = cw - 2;
    local L = D.shorts(names, maxw, 9);
    local seen, clash = {}, {};
    for _, n in ipairs(names) do
        local l = L[n];
        ok(l ~= nil and l ~= '', tag .. ': ' .. n .. ' has a label');
        if (l) then
            ok(K.tw(l, 9, 'semibold') <= maxw + 0.01, ('%s: %s -> "%s" fits (%.1f of %.1f)'):format(tag, n, l, K.tw(l, 9, 'semibold'), maxw));
            if (seen[l] and seen[l] ~= n) then clash[#clash + 1] = seen[l] .. ' / ' .. n .. ' -> ' .. l; end
            seen[l] = n;
        end
    end
    ok(#clash == 0, tag .. ': labels unique in the tray (' .. table.concat(clash, '; ') .. ')');
    return L;
end
local CW = { D.ICON.cover.pitch, D.ICON.inner.pitch };
local all = {};
local function add_all(ns) for _, n in ipairs(ns) do all[#all + 1] = n; end end
local sample = {};
for ci, cw in ipairs(CW) do
    K.frame(((ci == 1) and SCREENS.cover or SCREENS.inner).W - 12);
    for _, g in ipairs(order) do
        local L = tray_ok('WS ' .. g .. ' @' .. cw, groups[g], cw);
        if (cw == CW[1]) then add_all(groups[g]); if (g == 'Axe') then sample.axe = L; end end
    end
    for job, list in pairs(D.JOB_FIRST) do
        local ns = {};
        for _, spec in ipairs(list) do for n in spec:gsub('^%a+:', ''):gmatch('[^|]+') do ns[#ns + 1] = n; end end
        tray_ok('job ' .. job .. ' first page @' .. cw, ns, cw);
        if (cw == CW[1]) then add_all(ns); end
    end
    local RN = { '', ' II', ' III', ' IV', ' V', ' VI' };
    for _, fam in ipairs({ 'Fire', 'Blizzard', 'Aero', 'Stone', 'Thunder', 'Water', 'Cure', 'Firaga', 'Blizzaga', 'Thundaga', 'Curaga', 'Valor Minuet', 'Mage\'s Ballad', 'Knight\'s Minne' }) do
        local ns = {};
        for _, t in ipairs(RN) do ns[#ns + 1] = fam .. t; end
        tray_ok('tiers ' .. fam .. ' @' .. cw, ns, cw);
        if (cw == CW[1]) then add_all(ns); end
    end
    local nin = {};
    for _, fam in ipairs({ 'Utsusemi', 'Katon', 'Hyoton', 'Huton', 'Doton', 'Raiton', 'Suiton', 'Kurayami', 'Hojo', 'Jubaku', 'Migawari' }) do
        for _, t in ipairs({ 'Ichi', 'Ni', 'San' }) do nin[#nin + 1] = fam .. ': ' .. t; end
    end
    tray_ok('ninjutsu @' .. cw, nin, cw);
    if (cw == CW[1]) then add_all(nin); end
    local tr = { 'Shantotto', 'Shantotto II', 'D. Shantotto', 'Ayame', 'Ayame (UC)', 'Lion', 'Lion II', 'Prishe', 'Prishe II', 'Zeid', 'Zeid II', 'Apururu (UC)', 'Sakura (S)' };
    tray_ok('trusts @' .. cw, tr, cw);
    if (cw == CW[1]) then add_all(tr); end
end
-- one tray holding everything (no two alike across sections)
local uniq, seen = {}, {};
for _, n in ipairs(all) do if (not seen[n]) then seen[n] = true; uniq[#uniq + 1] = n; end end
K.frame(SCREENS.cover.W - 12);
tray_ok('everything in one tray', uniq, CW[1]);
local ax = sample.axe or {};
io.stdout:write('axe labels: ');
for _, n in ipairs(groups['Axe'] or {}) do io.stdout:write(n, '=', tostring(ax[n]), '  '); end
io.stdout:write('\n');
-- the marks
ok(D.ws_props('Rampage') ~= nil, 'Rampage has skillchain properties (xi_ws)');
ok(select(2, D.tier('Utsusemi: Ni')) == 'Ni' and select(2, D.tier('Fire IV')) == 'IV' and select(2, D.tier('Rampage')) == nil, 'tiers read');

-------------------------------------------------------------------------------- previews: the band row, compact
local SETS = {
    bst = { job = 9, items = { 'Rampage', 'Calamity', 'Mistral Axe', 'Decimation', 'Raging Axe', 'Smash Axe' }, k = 'ws' },
    blm = { job = 4, items = { 'Fire', 'Fire II', 'Fire III', 'Fire IV', 'Fire V', 'Fire VI' }, k = 'ma' },
    nin = { job = 13, items = { 'Utsusemi: Ichi', 'Utsusemi: Ni', 'Utsusemi: San', 'Katon: Ichi', 'Katon: Ni', 'Blade: Hi' }, k = 'ma' },
};
local job0 = MOCK.members[0].job;
local th0 = Fl.cfg.theme;
local n_prev = 0;
for _, setn in ipairs({ 'bst', 'blm', 'nin' }) do
    local S = SETS[setn];
    MOCK.members[0].job = S.job;
    for _, sname in ipairs({ 'cover', 'inner' }) do
        for _, th in ipairs({ 'dark', 'ffxi', 'light' }) do
            local scr = SCREENS[sname];
            Fl.cfg.theme = th;
            D.favs, D.books, D.alias, D.board.uses = {}, {}, {}, {};
            MOCK.my_status, MOCK.target_index = 1, 210;
            Fl.pop = nil; Fl.band_full = false; Fl.cfg.drawer_open = false; Fl.cfg.band_pin = true;
            local o = { name = 'tiles', float = true, drawer_model = true };
            Fl.cfg.drawer_open = true;
            frame_float(scr, o);
            local key = (D.me and D.me.name or 'Rinna') .. ':' .. (D.me and D.me.job or '?');
            local fav = {};
            for _, n in ipairs(S.items) do fav[#fav + 1] = { k = (n == 'Blade: Hi') and 'ws' or S.k, name = n }; end
            D.favs[key] = fav;
            frame_float(scr, o);
            local cmds, g = frame_float(scr, o);
            local found = 0;
            local got = {};
            -- (hud review) a name is whole on up to two lines (D.label), the short form only where it cannot fit
            local texts = {};
            for _, c in ipairs(cmds) do if (c[1] == 'text' and type(c[5]) == 'string') then texts[c[5]] = true; end end
            for _, n in ipairs(S.items) do
                for key, v in pairs(D.labels_kept or {}) do
                    if (not got[n] and key:sub(1, #n + 1) == n .. '|') then
                        local all = true; for _, l in ipairs(v[1]) do if (not texts[l]) then all = false; end end
                        if (all) then got[n] = true; found = found + 1; end
                    end
                end
                if (not got[n] and D.SHORT[n] and texts[D.SHORT[n]]) then got[n] = true; found = found + 1; end
            end
            ok(found >= #S.items, ('%s %s %s: every tile\'s name under it (%d of %d)'):format(setn, sname, th, found, #S.items));
            pcall(save, ('r17r/tiles_%s_%s_%s'):format(setn, sname, th), scr, cmds, g);
            n_prev = n_prev + 1;
        end
    end
end
MOCK.members[0].job = job0; Fl.cfg.theme = th0; D.favs, D.books = {}, {};
ok(#ERRORS == 0, 'no guarded errors: ' .. table.concat(ERRORS, ' | '));
io.stdout:write(('check_tilenames: %d checks, %d failed (%d previews)\n'):format(checks, bad, n_prev));
os.exit(bad == 0 and 0 or 1);
]==];
local chunk = assert(loadstring(src:sub(1, cut) .. body, '=check_tilenames'));
arg = { [0] = HERE .. '/run.lua', STAGE, (os.getenv('TN_OUT') or '/private/tmp/claude-501/s/734544694241/scratchpad/tiles') };
chunk();
