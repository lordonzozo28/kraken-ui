-- check_parts: (toggles) xi_ui_parts' registry: every row reads a boolean, every switchable row round-trips and
-- leaves the settings as it found them, greyed rows say why, ids are unique, "all game" then "all ours" is the start
-- again, a calm row waits while fighting, and the old commands' settings are the rows' own
package.path = 'kraken-ui/ashita/addons/libs/?.lua;' .. package.path;
local cfgsrc = io.open('kraken-ui/ashita/addons/libs/xi_ui_float.lua'):read('*a');
local saves = 0;
package.loaded['xi_ui_float'] = { cfg = {
    bubble = true, caps = true, game_pages = {}, game_parts = {}, expbar = true, warps = false, menus = 'auto',
    confirm = 'attack', chat = 'float', pad = 'drawer', dock = true, follow = nil, hide_names = true, loot_float = true,
    no_moments = false, no_map = false, no_art = false, no_motion = false, no_haptics = false, native_keyboard = true,
    petbar = true, log_combined = true, tile_names = true, fan_icons = 'painted', my_name = true, chip_names = 'ours', log_stacks = 'side', log_combine_hits = false, log_actor = 3 }, save = function () saves = saves + 1; end };
local status = 0;
package.loaded['xi_ui_game'] = { my_status = function () return status; end };
local P = require('xi_ui_parts');
local F = package.loaded['xi_ui_float'];
local bad = 0;
local function fail(m) print('FAIL ' .. m); bad = bad + 1; end
local seen = {};
for _, p in ipairs(P.LIST) do
    if (seen[p.id]) then fail('duplicate id ' .. p.id); end
    seen[p.id] = true;
    if (not (p.name and p.group and p.ours and p.game and (p.kind == 'swap' or p.kind == 'add'))) then fail(p.id .. ': a field missing'); end
    local g = false; for _, x in ipairs(P.GROUPS) do if (x == p.group) then g = true; end end
    if (not g) then fail(p.id .. ': group ' .. tostring(p.group)); end
end
for _, b in ipairs(P.check(F.cfg)) do fail(b); end
-- the defaults each key's own (every cfg key a row reads is in xi_ui_float's defaults: else lost at a restart)
for _, k in ipairs({ 'game_pages', 'game_parts', 'expbar', 'warps', 'menus', 'bubble', 'caps', 'fan_icons', 'my_name', 'chip_names', 'log_stacks', 'log_combine_hits', 'log_actor' }) do
    if (not cfgsrc:find(k .. ' = ', 1, true)) then fail('default missing in xi_ui_float: ' .. k); end
end
-- (12-11 nofl) the flurry is gone: no row, no default, and the load reads only keys with a default, so an old file's
-- flurry, flurry_full, flurry_ws, flurry_party, flurry_haptics are ignored (and dropped at the next save)
for _, p in ipairs(P.LIST) do if (p.id:match('^flurry')) then fail('a flurry row is back: ' .. p.id); end end
if (cfgsrc:find('flurry%s*=')) then fail('a flurry default is back in xi_ui_float'); end
if (not cfgsrc:find('if (F.cfg[k] ~= nil and type(v) == type(F.cfg[k])) then F.cfg[k] = v; end', 1, true)) then fail('the cfg load no longer reads only known keys (old flurry keys would load)'); end
local function snap() local t = {}; for k, v in pairs(F.cfg) do t[k] = type(v) == 'table' and next(v) or v; end return t; end
local before = snap();
local n1 = P.all('game');
if (n1 < 10) then fail('all game switched only ' .. n1); end
for _, p in ipairs(P.LIST) do if (not P.why_not(p, F.cfg) and P.is_ours(p, F.cfg)) then fail('all game left ' .. p.id); end end
-- names: with the chips off its row greys (the plates are the game's anyway): never both hidden
if (not P.why_not(P.BY.names, F.cfg)) then fail('names switchable with the chips off'); end
P.all('ours');
for k, v in pairs(before) do local now = snap()[k]; if (now ~= v) then fail('all game + all ours changed ' .. k .. ': ' .. tostring(v) .. ' -> ' .. tostring(now)); end end
-- a calm row waits while fighting
status = 1;
if (P.set('pad', false) == nil) then fail('pad switched while fighting'); end
status = 0;
if (P.set('pad', false) ~= nil or F.cfg.pad ~= 'classic') then fail('pad not switched when calm'); end
P.set('pad', true);
-- greyed rows refuse and say why
for _, id in ipairs({ 'band', 'sticks', 'toasts', 'pg_items' }) do
    local w = P.set(id, false);
    if (type(w) ~= 'string' or #w < 8) then fail(id .. ' switched or no reason'); end
end
-- (12-11d) an app that hands the target bar and status icons over: the two rows switch (ours steps aside), and back
F.game_parts_ok = function (bit) return true; end
for _, k in ipairs({ { 'game_target', 'target' }, { 'game_buffs', 'buffs' } }) do
    if (P.set(k[1], false) ~= nil or not (F.cfg.game_parts or {})[k[2]]) then fail(k[1] .. ' not switched to the game\'s with a new app'); end
    if (P.set(k[1], true) ~= nil or (F.cfg.game_parts or {})[k[2]]) then fail(k[1] .. ' not switched back'); end
end
F.game_parts_ok = nil;
-- the old commands' settings: menus native, warps on, bubble off read by the rows
F.cfg.menus = 'native'; if (P.is_ours(P.BY.menus)) then fail('menus native not read'); end; F.cfg.menus = 'auto';
F.cfg.bubble = false; if (P.is_ours(P.BY.bubble)) then fail('bubble off not read'); end; F.cfg.bubble = true;
-- (12-11e) the stacks: side by side by default, one above the other reachable; repeated hits never combined by default
if (not P.is_ours(P.BY.log_side) or P.is_ours(P.BY.log_combine)) then fail('12-11e defaults: side by side, hits not combined'); end
if (P.set('log_side', false) ~= nil or F.cfg.log_stacks ~= 'stacked') then fail('log_side: one above the other not reachable'); end
P.set('log_side', true);
if (P.set('log_combine', true) ~= nil or F.cfg.log_combine_hits ~= true) then fail('log_combine not switched on'); end
P.set('log_combine', false);
P.all('ours'); if (F.cfg.log_combine_hits == true) then fail('Reset all to Full UI combined the hits (off by default)'); end
P.set('pg_magic', false); if (not P.game_page('Magic')) then fail('Magic as the game\'s'); end
P.set('pg_magic', true); if (P.game_page('Magic')) then fail('Magic back'); end
if (#P.lines() ~= #P.LIST) then fail('lines'); end
-- (hot-burst) the chat's round speech-bubble button went (the chat drawer's tab is the one control); the NPC talk's
-- "Speech bubble" row is another thing and stays
if (not (P.BY.bubble and tostring(P.BY.bubble.ours):find('NPC', 1, true))) then fail('the NPC speech bubble row gone or renamed'); end
for _, p in ipairs(P.LIST) do if (p.id == 'chat_button' or tostring(p.name):lower():find('chat button', 1, true)) then fail('a chat button row: ' .. p.id); end end
-- (hot-strip) Job pad skins: kept by the app, off by default. No xi.panel.pad_skins (an older app): off, greyed, why;
-- with one (a mock of gui.cpp's: no file saved reads off): off, switches on and back, Reset all to Full UI leaves it off,
-- and a saved setup from before (the phone's, fixtures/phone_rinna.lua: no skin key anywhere) reads off, its cfg untouched
do
    local row = P.BY.pad_skins;
    if (not row) then fail('no Job pad skins row');
    else
        local oldxi = xi;
        xi = nil;
        if (P.is_ours(row, F.cfg) or P.why_not(row, F.cfg) ~= 'Needs the 12-11h app') then fail('pad_skins without the call: not off / greyed with the 12-11h reason'); end
        local host = nil;   -- gui.cpp's g_pad_skins: nil = no Documents/pad-skins.txt (fu_skins_parse(NULL) == 0)
        xi = { panel = { pad_skins = function (v) if (v ~= nil) then host = v and true or false; end return host == true; end } };
        if (P.why_not(row, F.cfg) ~= nil) then fail('pad_skins greyed with the call'); end
        if (P.is_ours(row, F.cfg)) then fail('pad_skins on with nothing saved (the default is off)'); end
        if (P.set('pad_skins', true) ~= nil or host ~= true or not P.is_ours(row, F.cfg)) then fail('pad_skins not switched on'); end
        if (P.set('pad_skins', false) ~= nil or host ~= false or P.is_ours(row, F.cfg)) then fail('pad_skins not switched off'); end
        P.all('ours'); if (host == true) then fail('Reset all to Full UI turned the job skins on (off by default)'); end
        host = true; P.all('game'); if (host ~= false) then fail('all game left the job skins on'); end
        -- the phone's saved setup (12-11f, before the switch): nothing in it names a skin; the row reads the app's off
        local okx, fx = pcall(dofile, 'tools/fullui_preview/fixtures/phone_rinna.lua');
        if (not okx or type(fx) ~= 'table' or type(fx.cfg) ~= 'table') then fail('phone_rinna fixture: ' .. tostring(fx));
        else
            local function has_skin(t, d) for k, v in pairs(t) do if (tostring(k):lower():find('skin', 1, true)) then return true; end
                if (type(v) == 'table' and d < 4 and has_skin(v, d + 1)) then return true; end end return false; end
            if (has_skin(fx, 0)) then fail('phone_rinna names a skin: the migration assumption (no Lua key) is wrong'); end
            host = nil;
            local before = 0; for _ in pairs(fx.cfg) do before = before + 1; end
            local okg, v = pcall(row.get, fx.cfg);
            if (not okg or v ~= false) then fail('phone_rinna: Job pad skins not off (' .. tostring(v) .. ')'); end
            if (P.why_not(row, fx.cfg) ~= nil) then fail('phone_rinna: the row greyed'); end
            local after = 0; for _ in pairs(fx.cfg) do after = after + 1; end
            if (after ~= before or fx.cfg.pad_skins ~= nil) then fail('phone_rinna: reading the row changed the saved settings'); end
        end
        xi = oldxi;
    end
end
-- (hot-flap) Transition: Zoom (default) / Fade / None, kept by the app (xi.panel.transition, Documents/transition.txt).
-- No call (an older app): greyed 'Needs the 12-11j app', reads Zoom; with one: each choice set and read back, Reset all
-- leaves it alone (not a switch row), nothing in the character's settings
do
    local T = P.TRANSITION;
    if (not T) then fail('no Transition choice');
    else
        local oldxi = xi;
        xi = nil;
        if (T.avail() ~= 'Needs the 12-11j app' or T.get() ~= 'zoom') then fail('transition without the call: not greyed with the 12-11j reason / not zoom'); end
        local host = nil;   -- modern.c's transition.txt: nil = no file (zoom)
        xi = { panel = { transition = function (v) if (v ~= nil) then host = v; end return host or 'zoom'; end } };
        if (T.avail() ~= nil) then fail('transition greyed with the call'); end
        if (T.get() ~= 'zoom') then fail('transition default not zoom'); end
        local ids = {};
        for _, ch in ipairs(T.choices) do ids[#ids + 1] = ch.id; T.set(ch.id); if (host ~= ch.id or T.get() ~= ch.id) then fail('transition ' .. ch.id .. ' not set'); end end
        if (table.concat(ids, ',') ~= 'zoom,fade,none') then fail('transition choices: ' .. table.concat(ids, ',')); end
        T.set('slide'); if (host ~= 'none') then fail('transition: an unknown choice was sent'); end
        P.all('ours'); P.all('game'); if (host ~= 'none') then fail('Reset all changed the transition'); end
        for _, p in ipairs(P.LIST) do if (p.id == 'transition') then fail('transition in the switch rows'); end end
        if (F.cfg.transition ~= nil) then fail('transition saved in the character\'s settings'); end
        xi = oldxi;
    end
end
if (saves == 0) then fail('never saved'); end
print(bad == 0 and ('check_parts: ok (' .. #P.LIST .. ' parts)') or ('check_parts: ' .. bad .. ' failed'));
os.exit(bad == 0 and 0 or 1);
