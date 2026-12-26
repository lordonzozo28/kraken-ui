-- check_trusts.lua (pg-social): headless checks of the Trusts page's logic (xi_ui_trusts), no drawing. From the repo root:
--   ~/Git/xoa-fullui/build/luajit tools/fullui_preview/check_trusts.lua
-- Data: trustsets' shapes, and broken entries that must be skipped, never an error. The summoning queue: one /ma at a
-- time, the next only after a join or a failure (no cast bar, no join after the cast, the cap), skipped trusts (out,
-- not learned, on recast), the party full, two refusals in a row stop it, Stop. Every command is a real slash command.
package.path = 'kraken-ui/ashita/addons/libs/?.lua;' .. package.path;
local zero = setmetatable({}, { __index = function () return 0; end });
local K = setmetatable({ C = zero, T = zero, R = zero, compact = true, frame_no = 1 }, { __index = function () return function () return nil; end end });
K.rgba = function () return 0; end
package.loaded['xi_ui_ios'] = K;
package.loaded['imgui'] = {};
local G = require('xi_ui_game');
local clock = 1000;
G.now = function () return clock; end
local sent = {};
G.cmd = function (s) sent[#sent + 1] = s; end
local PARTY = { { slot = 0, name = 'Rinna', sid = 0x10001 } };
G.party = function () return PARTY; end
local casting = false;
G.castbar = function () return casting and 0.5 or nil; end
local SPELL = { Shantotto = 896, Kupipi = 898, Joachim = 952, Valaineral = 954, ['Apururu (UC)'] = 1018 };
local KNOWN = { [896] = true, [898] = true, [952] = true, [1018] = true };   -- Valaineral not learned
local CD = {};
AshitaCore = {
    GetResourceManager = function () return { GetSpellByName = function (_, n) local id = SPELL[n]; return id and { Index = id } or nil; end }; end,
    GetMemoryManager = function () return {
        GetPlayer = function () return { HasSpell = function (_, id) return KNOWN[id] == true; end }; end,
        GetRecast = function () return { GetSpellTimer = function (_, id) return (CD[id] or 0) * 60; end }; end }; end,
    GetInstallPath = function () return nil; end,
};
local T = require('xi_ui_trusts');

local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; print('FAIL ' .. what); end end

-------------------------------------------------------------------------------- data
T.DATA = { trusts = {
    { name = 'Shantotto', job = 'BLM', role = 'nuker' }, { name = 'Kupipi', job = 'WHM', role = 'healer' },
    { name = 'Joachim', job = 'BRD', role = 'support' }, { name = 'Valaineral', job = 'PLD', role = 'tank' },
    { name = 'Apururu (UC)', job = 'WHM', role = 'healer' },
    { job = 'WAR' }, 'junk', { name = '', role = 'tank' }, { name = 'Oddity', role = 'wizardry' } },
    default_sets = { { name = 'Default', trusts = { 'Kupipi' } } } };
T.STORE = { sets = { { name = 'Exp', trusts = { 'Kupipi', 'Shantotto', 'Valaineral', 'Joachim' } }, { trusts = { 'Kupipi' } }, 'junk',
    { name = 'Odd', trusts = { 'Kupipi', 7, '' } } } };
T.flush();
local okd, d = pcall(T.data);
ok(okd and d and #d.list == 6, 'broken trusts skipped (' .. tostring(okd and #d.list) .. ' kept)');
ok(okd and d.by.oddity and d.by.oddity.role == 'other', 'an unknown role is "other"');
ok(okd and d.by['apururu (uc)'] and d.by['apururu (uc)'].pkey == 'apururu', 'the party name drops "(UC)"');
ok(okd and #d.sets == 2 and d.sets[1].name == 'Exp' and #d.sets[2].trusts == 1, 'only well-formed sets, names only');
ok(type(T.spec({})) == 'table' and T.spec({}).title == 'Trusts' and T.spec({}).back == 'Menu', 'a v2 page: spec');
ok(type(T.handle) == 'function' and T.handle({}, { close = true }) == 'close' and T.handle({}, { back = true }) == 'menu'
    and T.handle({}, {}) == nil, 'handle: Close closes, Back is the Menu');

-------------------------------------------------------------------------------- the queue
local function tick(n, dt) for _ = 1, n or 1 do clock = clock + (dt or 0.1); T.tick(); end end
local function join(name, sid) PARTY[#PARTY + 1] = { slot = #PARTY, name = name, sid = sid }; end
CD[952] = 2;   -- Joachim on recast
ok(T.start(d.sets[1]) == true and T.busy(), 'Summon starts the queue');
tick(1);
ok(#sent == 1 and sent[1] == '/ma "Kupipi" <me>', 'the first trust: /ma "Kupipi" <me> (' .. tostring(sent[1]) .. ')');
casting = true; tick(20);
ok(#sent == 1, 'nothing else while it casts');
casting = false; tick(10);
ok(#sent == 1, 'nothing else after the cast until it joins (or fails)');
join('Kupipi', 0x01000101); tick(1);
ok(#sent == 1, 'a short gap after the join');
tick(20);
ok(#sent == 2 and sent[2] == '/ma "Shantotto" <me>', 'then the next: Shantotto');
-- Shantotto's cast ends and she never joins: a failure 8 s after the cast bar went
casting = true; tick(10); casting = false; tick(70);
ok(#sent == 2, 'no next one before the no-join timeout');
tick(40);
ok(T.q == nil, 'Valaineral (not learned) and Joachim (recast) skipped: the queue ends');
ok(T.last and T.last.text:find('1 trust joined') and T.last.text:find('failed: Shantotto'), 'the summary: ' .. tostring(T.last and T.last.text));
for _, s in ipairs(sent) do ok(s:match('^/ma "[^"]+" <me>$') ~= nil, 'a real command: ' .. s); end

-- refused twice (no cast bar at all): stops
sent = {}; PARTY = { PARTY[1] }; CD[952] = nil;
T.start({ name = 'x', trusts = { 'Shantotto', 'Joachim', 'Apururu (UC)' } });
tick(1); tick(60); tick(20); tick(60);
ok(T.q == nil and #sent == 2 and T.last.text:find('refused'), 'two refusals in a row stop it (' .. #sent .. ' sent)');

-- out already: skipped; the party full: stops
sent = {}; PARTY = { PARTY[1] }; join('Shantotto', 0x01000201);
T.start({ name = 'y', trusts = { 'Shantotto', 'Kupipi' } });
tick(1);
ok(#sent == 1 and sent[1] == '/ma "Kupipi" <me>', 'out already: skipped');
T.stop();
ok(T.q == nil and T.last.text:find('stopped'), 'Stop ends it');
tick(50);
ok(#sent == 1, 'nothing after Stop');
sent = {}; PARTY = { PARTY[1] }; for i = 1, 5 do join('Mob' .. i, 0x01000300 + i); end
T.start({ name = 'z', trusts = { 'Kupipi' } }); tick(1);
ok(#sent == 0 and T.q == nil and T.last.text:find('full'), 'the party full: nothing sent');
-- a cast of the player's own: wait
sent = {}; PARTY = { PARTY[1] }; casting = true;
T.start({ name = 'w', trusts = { 'Kupipi' } }); tick(5);
ok(#sent == 0 and T.q ~= nil, 'waits while the player casts');
casting = false; tick(1);
ok(#sent == 1, 'then sends');
T.stop();
ok(T.start({ name = 'empty', trusts = {} }) == false and T.q == nil, 'an empty set does not start');

-------------------------------------------------------------------------------- the page's source: real commands only
local src = io.open('kraken-ui/ashita/addons/libs/xi_ui_trusts.lua'):read('*a');
ok(not src:find('/trusts summon'), 'no /trusts summon (our own queue)');
ok(not src:find('menu_open'), 'never xi.ui.menu_open');
ok(not src:find('packet'), 'no packets');
for c in src:gmatch("cmd = '([^']+)'") do ok(c == '/returnfaith all' or c == '/trusts save' or c == '/trusts pick ', 'a known command: ' .. c); end   -- ((r17r1) pick: + the trust's exact name)
ok(src:find("confirm = 'release'"), 'Release all is armed first');

-------------------------------------------------------------------------------- (r17r2) the id map
do
    T.DATA = { trusts = {
        { name = 'Shantotto', job = 'BLM', role = 'nuker' }, { name = 'Shantotto II', job = 'BLM', role = 'nuker' },
        { name = 'D. Shantotto', job = 'BLM', role = 'nuker' }, { name = 'Kupipi', job = 'WHM', role = 'healer' } } };
    SPELL['Shantotto II'], SPELL['D. Shantotto'] = 1019, 1016;
    KNOWN[1019], KNOWN[1016] = true, true;
    T.flush(); T.cast_at = {};
    T.ident = { by_sid = {}, seen = {} };
    PARTY = { { slot = 0, name = 'Rinna', sid = 0x10001 } };
    clock = clock + 100;
    T.out_names();
    T.on_cast(1019, clock);                         -- Shantotto II cast (finished) ...
    clock = clock + 2;
    PARTY[2] = { slot = 1, name = 'Shantotto', sid = 0x01000501 };   -- ... then she joins
    local n = T.out_names();
    ok(T.ident.by_sid[0x01000501] == 1019, 'id map: the member that joined after our cast is that spell');
    ok(n.res['Shantotto II'] == true and n.res['D. Shantotto'] == nil and n.res['Shantotto'] == nil, 'id map: only Shantotto II marked out');
    -- joined just before the cast's finish packet (within 5 s): the same
    clock = clock + 2;
    PARTY[3] = { slot = 2, name = 'Shantotto', sid = 0x01000502 };
    T.out_names();
    clock = clock + 1;
    T.on_cast(1016, clock);
    n = T.out_names();
    ok(T.ident.by_sid[0x01000502] == 1016, 'id map: a member that joined just before the cast packet');
    ok(n.res['D. Shantotto'] == true and n.res['Shantotto II'] == true and n.res['Shantotto'] == nil, 'id map: both marked, never plain Shantotto');
    -- leaving clears it
    PARTY[3] = nil; T.out_names();
    ok(T.ident.by_sid[0x01000502] == nil, 'id map: a member that left is forgotten');
    -- a non-trust spell: nothing
    T.on_cast(144, clock); ok(T.ident.pending == nil or T.ident.pending.id ~= 144, 'id map: a non-trust spell is no trust');
    ok(T.job_of('Shantotto') == 'BLM', 'job_of: every Shantotto is BLM');
end
-------------------------------------------------------------------------------- (1211d polish) each trust its own picture
-- the spell's name -> trustsets' portrait file (their names, as in trustsets/assets/portraits)
for nm, want in pairs({ ["Selh'teus"] = 'selh_teus', ['Aldo (UC)'] = 'aldo_uc', ['D. Shantotto'] = 'd_shantotto', ['Excenmille [S]'] = 'excenmille_s',
    ['Shantotto II'] = 'shantotto_ii', ['Ajido-Marujido'] = 'ajido_marujido', ['I. Shield (UC)'] = 'i_shield_uc', ['Matsui-P'] = 'matsui_p',
    ['King of Hearts'] = 'king_of_hearts', ['Yoran-Oran (UC)'] = 'yoran_oran_uc' }) do
    ok(T.file_key(nm) == want, ('file_key: %s -> %s (got %s)'):format(nm, want, tostring(T.file_key(nm))));
end
ok(T.file_key('') == nil and T.file_key(nil) == nil, 'file_key: no name, no file');
do   -- the picture: data.lua's icon first, then the spell's own file, then the person's (dkey); none: nil
    local have = { ['trustsets/assets/portraits/kupipi'] = 'K', ['trustsets/assets/portraits/selh_teus'] = 'S', ['trustsets/assets/portraits/shantotto'] = 'SH' };
    package.loaded['xi_ui_art'] = { png = function (rel) return have[rel]; end, image = function () end, job = function () end };
    ok(T.portrait({ name = 'Kupipi', icon = 'kupipi' }) == 'K', 'portrait: data.lua\'s icon');
    ok(T.portrait({ name = "Selh'teus" }) == 'S', 'portrait: the file named after the spell');
    ok(T.portrait({ name = 'Shantotto III', dkey = 'shantotto' }) == 'SH', 'portrait: the person\'s, for a self with none');
    ok(T.portrait({ name = 'Noillurie' }) == nil, 'portrait: none known, nil (the caller: job badge, else the role\'s)');
end
print(('check_trusts: %d checks, %d failed'):format(checks, bad));
os.exit(bad == 0 and 0 or 1);
