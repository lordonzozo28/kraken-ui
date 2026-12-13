-- check_hoticons.lua (hot-chat icons, Onzozo: "allow an icon mode instead of names in the log, like based on the job in the
-- party. Or if it's a trust just the icon of the trust"): Customize's Names in log: Icons (cfg.log_names_mode 'icons').
--   unambiguous  a party of six with two jobs held twice, plus three trusts: every member mapped, no two alike (an
--                emblem and a letter, or a portrait); you your own job
--   fallback     a member with no job and no portrait keeps the name (never a blank); an enemy keeps its name
--   job change   the map is read from the party data each frame: a new job shows at once
--   drawn        the busy fight (scenarios_stacks) in icon mode: the combat column's names drawn as emblems, the drawer's
--                Communication and Combat columns too; names mode draws none
--   RENDER=<dir> also writes the render's recording there (render.py draws it)
--   build/luajit tools/fullui_preview/check_hoticons.lua [kraken-ui/ashita]
local STAGE = arg and arg[1] or 'kraken-ui/ashita';
local HERE = (arg and arg[0] or ''):match('^(.*)/') or 'tools/fullui_preview';
local f = assert(io.open(HERE .. '/run.lua', 'rb'));
local src = f:read('*a'); f:close();
local cut = src:find('\n%-+ scenarios\nlocal SC0');
assert(cut, 'check_hoticons: run.lua has no scenarios marker to cut at');
local body = [==[
ERRORS = ERRORS or {};
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; io.stdout:write('FAIL ', what, '\n'); end end
local Fl = require('xi_ui_float');
local Lg = require('xi_ui_log');
local RENDER = os.getenv('RENDER');
-- the map: six in the party (WAR twice, BLM twice: you and Mirabelle), three trusts (slots 1-5 with a trust's server id)
local TR = 0x1000000;
local party = {
    { name = 'Rinna', job = 'BLM' }, { name = 'Torvin', job = 'WAR' }, { name = 'Taru', job = 'WAR' },
    { name = 'Lyralinde', job = 'WHM' }, { name = 'Mirabelle', job = 'BLM' }, { name = 'Brakk', job = 'NON' },
    { name = 'Shantotto', slot = 1, sid = TR + 1, trust = true, job = 'BLM' }, { name = 'Apururu', slot = 2, sid = TR + 2, trust = true, job = 'WHM' },
    { name = 'Zeid', slot = 3, sid = TR + 3, trust = true, job = 'DRK' },
};
local m = Lg.icon_map(Fl, party);
local sig = {};
for _, p in ipairs(party) do
    local i = m[p.name];
    if (p.name == 'Brakk') then
        ok(i == nil, 'Brakk (no job, no portrait) mapped: the name must stay');
    else
        ok(i ~= nil, p.name .. ': not mapped to an icon');
        if (i) then
            local key = (i.pic and ('pic:' .. tostring(i.pic)) or ('job:' .. tostring(i.job))) .. '/' .. tostring(i.letter or '');
            ok(sig[key] == nil, ('%s and %s look alike (%s)'):format(p.name, tostring(sig[key]), key));
            sig[key] = p.name;
        end
    end
end
ok(m.Rinna and m.Rinna.job == 'BLM' and m.Rinna.me, 'you: not your own job');
ok(m.Torvin and m.Taru and m.Torvin.letter == 'To' and m.Taru.letter == 'Ta', ('two WAR with one first letter: %s / %s'):format(tostring(m.Torvin and m.Torvin.letter), tostring(m.Taru and m.Taru.letter)));
ok(m.Lyralinde and ((m.Apururu and m.Apururu.pic) and m.Lyralinde.letter == nil or m.Lyralinde.letter ~= nil), 'a WHM letter wrong (held once: none; with a trust WHM shown by its job: lettered)');
ok(m.Zeid and (m.Zeid.pic or m.Zeid.letter == nil), 'a job held once has a letter');
io.stdout:write('  trust portraits here: ', tostring(m.Shantotto and m.Shantotto.pic ~= nil), ' ', tostring(m.Apururu and m.Apururu.pic ~= nil), ' ', tostring(m.Zeid and m.Zeid.pic ~= nil), '\n');
-- a trust: its portrait when there is one, else its job (lettered if shared)
for _, n in ipairs({ 'Shantotto', 'Apururu', 'Zeid' }) do ok(m[n] and m[n].trust, n .. ': not a trust'); end
-- job change
party[4].job = 'RDM';
local m2 = Lg.icon_map(Fl, party);
ok(m2.Lyralinde and m2.Lyralinde.job == 'RDM', 'a job change not read');
-- fallback: no job anywhere
local m3 = Lg.icon_map(Fl, { { name = 'Nobody', job = '' }, { name = 'Odd', job = 'NON' } });
ok(next(m3) == nil, 'a member with no job got an icon');

-- drawn: the busy fight
dofile(HERE .. '/scenarios_stacks.lua')(MOCK, F, REG, K, STAGE);
local O = { name = 'hoticons', float = true, drawer_model = true, real_band = true };
local cmds, geo;
local function frames(scr, n) for _ = 1, n or 1 do cmds, geo = frame_float(scr, O); end end
local function icons_in(c) local n = 0; for _, x in ipairs(c or {}) do if (x[1] == 'image' or x[1] == 'img') then n = n + 1; end end return n; end
for _, sn in ipairs({ 'inner_land', 'inner', 'cover', 'cover_land' }) do
    local scr = SCREENS[sn];
    K.frame(scr.W - 12);
    Fl.cfg.log_stacks, Fl.cfg.log_merge, Fl.cfg.log_names_mode = 'side', nil, nil;
    STACKS.busy({});
    frames(scr, 3);
    local w = Lg.who(Fl, Fl.ctx or {});
    ok(w.icons == nil, sn .. ': names mode built icons');
    Fl.cfg.log_names_mode = 'icons';
    frames(scr, 3);
    local w2 = Lg.who(Fl, Fl.ctx or {});
    local nmap = 0; for _ in pairs(w2.icons or {}) do nmap = nmap + 1; end
    ok(nmap >= 1, sn .. ': icon mode mapped no party member');
    local nicon = 0;
    for _, d in ipairs(Lg.drawn or {}) do
        if (d.stack == 'combat') then
            local pcs = Lg.pieces({ kind = d.kind, g = d.g, s = d.s, b = d.b }, w2);
            for _, pc in ipairs(pcs or {}) do if (pc.t == 'icon') then nicon = nicon + 1; ok(pc.info and (pc.info.job or pc.info.pic), sn .. ': an icon piece with nothing to draw'); end end
        end
    end
    ok(nicon >= 1, sn .. ': no combat row names drawn as icons in a party fight');
    if (sn == 'inner_land' and RENDER) then save('hotchat/chat_icons', scr, cmds, geo); end
    Fl.combat_out = true; frames(scr, 3);
    ok(#(Lg.icons_drawn or {}) >= 1, sn .. ': the drawer drew no emblems in icon mode');
    if (sn == 'inner_land' and RENDER) then save('hotchat/chat_icons_drawer', scr, cmds, geo); end
    Fl.combat_out = false; Fl.cfg.log_names_mode = nil;
end
io.stdout:write(('check_hoticons: %d checks, %d failed\n'):format(checks, bad));
os.exit(bad == 0 and 0 or 1);
]==];
arg = { [0] = HERE .. '/run.lua', STAGE, os.getenv('RENDER') or ((os.getenv('TMPDIR') or '/tmp') .. '/fullui_hoticons') };
local chunk = assert(loadstring(src:sub(1, cut) .. body, '=run.lua+check_hoticons'));
chunk();
