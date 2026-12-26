-- check_trustrel.lua (r17r, Onzozo 9 Dec: "I can't just release an individual trust"; "You're also missing trusts in the
-- trust list, and it's not being able to distinguish the alternative versions from each other. So like the S and the
-- 2s."): on the REAL floating layer (run.lua's fake game). A party of you + 3 trusts + 1 player, in the host's shapes
-- (party slots, server ids: a trust's 0x01000000 and up):
--   Party page: "Release <name>" for each trust and only trusts; the first tap arms (red, "Tap again"), the second sends
--   exactly one /returnfaith <name>; Release all trusts; a player's member page has no Release, a trust's has one
--   the Trusts page: one row per trust spell id of the client's resources (variants each their own, labelled by the
--   spell's full name), unlearned only under "Not learned"; out-detection by party name, ambiguity resolved by the
--   last cast, else by the only learned self, else marked OUT?
--   previews: r17r/trel_<shape>, r17r/tlist_<shape>
local STAGE = arg and arg[1] or 'kraken-ui/ashita';
local HERE = (arg and arg[0] or ''):match('^(.*)/') or 'tools/fullui_preview';
local f = assert(io.open(HERE .. '/run.lua', 'rb'));
local src = f:read('*a'); f:close();
local cut = src:find('\n%-+ scenarios\nlocal SC0');
assert(cut, 'check_trustrel: run.lua has no scenarios marker to cut at');
local body = [==[
ERRORS = {};
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; io.stdout:write('FAIL ', what, '\n'); end end
local Fl = require('xi_ui_float');
local G = require('xi_ui_game');
local T = require('xi_ui_trusts');
local Pp = require('xi_pg_party');
local function texts(cmds, want)
    for _, c in ipairs(cmds or {}) do if (c[1] == 'text' and c[5] == want) then return c; end end
    return nil;
end
local function since(n0) local o = {}; for k = n0 + 1, #REG.cmds do o[#o + 1] = tostring(REG.cmds[k]); end return o; end
-- the party: you, Shantotto (II), Kupipi, Ayame (UC) as trusts; Mirabelle a player (slot 4)
local TR = { [1] = { 'Shantotto', 0x01000201 }, [2] = { 'Kupipi', 0x01000202 }, [3] = { 'Ayame', 0x01000203 } };
local save_m = {};
for i, t in pairs(TR) do save_m[i] = { MOCK.members[i].name, MOCK.members[i].sid }; MOCK.members[i].name, MOCK.members[i].sid = t[1], t[2]; end
-- the client's trust spells (Type 8 here, as the mock's): variants side by side, one learned only as (UC), one new
local TS = { [896] = 'Shantotto', [1019] = 'Shantotto II', [1018] = 'D. Shantotto', [898] = 'Kupipi', [913] = 'Ayame', [1012] = 'Ayame (UC)',
    [906] = 'Lion', [1009] = 'Lion II', [1107] = 'Sakura (S)', [1108] = 'Sakura', [952] = 'Joachim', [1150] = 'Newcomer' };
local KNOWN = { [896] = true, [1019] = true, [898] = true, [1012] = true, [906] = true, [1009] = true, [1107] = true, [952] = true, [1150] = true };
for id, n in pairs(TS) do
    local s = { Name = { n, n }, Type = 8, ManaCost = 0, Targets = 1, LevelRequired = {}, Index = id };
    if (not KNOWN[id]) then s.known = false; end
    MOCK.SPELLS[id] = s;
end
T.DATA = { trusts = { { name = 'Shantotto', job = 'BLM', role = 'nuker' }, { name = 'Shantotto II', job = 'BLM', role = 'melee', party = 'Shantotto' },
    { name = 'Kupipi', job = 'WHM', role = 'healer' }, { name = 'Ayame', job = 'SAM', role = 'melee' }, { name = 'Ayame (UC)', job = 'SAM', role = 'melee' },
    { name = 'Old Name Gone', job = 'WAR', role = 'melee' } }, default_sets = { { name = 'Mine', trusts = { 'Shantotto II', 'Kupipi', 'Ayame (UC)' } } } };
T.STORE = { sets = {} };
T.flush();

-------------------------------------------------------------------------------- identity
ok(G.is_trust({ slot = 1, sid = 0x01000201 }) and not G.is_trust({ slot = 4, sid = 0x10005 }) and not G.is_trust({ slot = 0, sid = 0x01000001 }), 'is_trust: slots 1-5 with an NPC server id only');
ok(G.trust_release_cmd({ name = 'Kupipi' }) == '/returnfaith Kupipi', 'release: /returnfaith <name> (' .. tostring(G.trust_release_cmd({ name = 'Kupipi' })) .. ')');
ok(G.trust_release_cmd({ name = 'Ark EV' }) == '/returnfaith "Ark EV"', 'release: a name with a space quoted');
local d = T.data();
local ids, names, n_res = {}, {}, 0;
for _ in pairs(TS) do n_res = n_res + 1; end
local dup = false;
for _, e in ipairs(d.list) do
    if (ids[e.id or -1] or names[e.name]) then dup = true; end
    ids[e.id or -1], names[e.name] = true, true;
    ok(TS[e.id] == e.name, 'row ' .. tostring(e.id) .. ' labelled by its spell name exactly (' .. tostring(e.name) .. ')');
end
ok(not dup, 'no two rows share a spell id or a label');
ok(#d.list == n_res, ('every trust spell of the resources is a row (%d of %d)'):format(#d.list, n_res));
ok(d.by['newcomer'] ~= nil, 'a trust the hand-kept list lacks is a row');
ok(d.by['old name gone'] == nil, 'a hand-kept name the client lacks is not');
ok(d.by['shantotto ii'] and d.by['shantotto ii'].role == 'melee' and d.by['shantotto'].role == 'nuker', 'variants keep their own role');
-- out: the party's "Shantotto" with both Shantotto and Shantotto II learned (D. Shantotto not): OUT? on both
local on = T.out_names();
local o1, h1 = T.is_out(d.by['shantotto'], on);
local o2, h2 = T.is_out(d.by['shantotto ii'], on);
local o3 = T.is_out(d.by['d. shantotto'], on);
ok(o1 and o2 and h1 == 'maybe' and h2 == 'maybe' and not o3, ('one party Shantotto, two learned selves: both OUT? (%s %s / %s %s), the unlearned not'):format(tostring(o1), tostring(h1), tostring(o2), tostring(h2)));
T.note_cast(d.by['shantotto ii']);
on = T.out_names();
o1 = T.is_out(d.by['shantotto'], on); o2, h2 = T.is_out(d.by['shantotto ii'], on);
ok((not o1) and o2 and h2 == true, 'cast from the page: only Shantotto II out');
-- Ayame: only (UC) learned -> it, not plain Ayame
local a1 = T.is_out(d.by['ayame'], on); local a2, ha = T.is_out(d.by['ayame (uc)'], on);
ok((not a1) and a2 and ha == true, 'party Ayame, only Ayame (UC) learned: Ayame (UC) out, Ayame not');
ok(T.is_out(d.by['kupipi'], on) and not T.is_out(d.by['joachim'], on), 'Kupipi out, Joachim not');
ok(not T.is_out(d.by['lion'], on) and not T.is_out(d.by['lion ii'], on), 'Lion / Lion II: neither (not in the party)');

-------------------------------------------------------------------------------- the pages, by finger
local LASTG = nil;
local ff0 = frame_float;
local function frame_float(scr, o) local c, g = ff0(scr, o); LASTG = g; return c, g; end
local function tap(scr, o, x, y)
    frame_float(scr, { name = o.name, press = { x, y } });
    frame_float(scr, { name = o.name, keep_touch = true });
end
for _, sname in ipairs({ 'cover', 'inner', 'cover_land', 'inner_land' }) do
    local scr = SCREENS[sname];
    local o = { name = 'trel' };
    MOCK.my_status, MOCK.target_index = 0, 0;
    Fl.pop = nil; Pp.view = nil; Pp.armed = nil;
    Fl.open('Party', ctx or {}); Fl.detent.Party = 'large';
    local cmds;
    local function find(label)
        for _ = 1, 3 do cmds = frame_float(scr, o); end
        local function vis(c) return c and c[2][2] > 140 and c[2][2] + 20 < math.min(Fl.tab_rect and Fl.tab_rect[2] or scr.H, scr.H * 0.62) and c or nil; end
        local t = vis(texts(cmds, label));
        local tries = 0;
        while (t == nil and tries < 30) do
            tries = tries + 1;
            K.scroll("pg_party").y = tries * 60;
            for _ = 1, 2 do cmds = frame_float(scr, o); end
            t = vis(texts(cmds, label));
        end
        return t;
    end
    local t = find('Release Kupipi');
    ok(t ~= nil, sname .. ': Party page shows Release Kupipi');
    ok(texts(cmds, 'Release Mirabelle') == nil and texts(cmds, 'Release Rinna') == nil, sname .. ': no Release for a player or you');
    if (t) then
        pcall(save, 'r17r/trel_' .. sname, scr, cmds, LASTG);
        local n0 = #REG.cmds;
        tap(scr, o, t[2][1] + 10, t[2][2] + 6);
        cmds = frame_float(scr, o);
        if (os.getenv('TREL_DEBUG')) then io.stderr:write(('DBG %s at %d,%d tab %s armed %s\n'):format(sname, t[2][1], t[2][2], Fl.tab_rect and table.concat(Fl.tab_rect, ',') or '-', tostring(Pp.armed and Pp.armed.key))); end
        ok(texts(cmds, 'Tap again to release Kupipi') ~= nil, sname .. ': the first tap arms it (says Tap again)');
        local sent = since(n0);
        local rel = 0; for _, c in ipairs(sent) do if (c:find('returnfaith')) then rel = rel + 1; end end
        ok(rel == 0, sname .. ': the first tap sends nothing');
        pcall(save, 'r17r/trel_armed_' .. sname, scr, cmds, LASTG);
        local t2 = texts(cmds, 'Tap again to release Kupipi');
        if (t2) then tap(scr, o, t2[2][1] + 10, t2[2][2] + 6); end
        sent = since(n0);
        rel = 0; local exact = false;
        for _, c in ipairs(sent) do if (c:find('returnfaith')) then rel = rel + 1; exact = exact or c == '/returnfaith Kupipi'; end end
        ok(rel == 1 and exact, sname .. ': the second tap sends one /returnfaith Kupipi (' .. table.concat(sent, ', ') .. ')');
    end
    -- the member pages
    Fl.pop = nil; Pp.view = nil; Fl.open('Party', ctx or {}); Pp.open_member('Mirabelle');
    for _ = 1, 3 do cmds = frame_float(scr, o); end
    ok(texts(cmds, 'Release this trust') == nil, sname .. ': a player\'s page: no Release');
    Pp.view = 'Ayame'; K.scroll('pg_party_m').y = 0;
    local tr = nil;
    for k = 0, 8 do K.scroll('pg_party_m').y = k * 150; for _ = 1, 2 do cmds = frame_float(scr, o); end tr = texts(cmds, 'Release this trust'); if (tr) then break; end end
    ok(tr ~= nil, sname .. ': a trust\'s page: Release this trust');
    Pp.view = nil; Fl.pop = nil;
    -- the Trusts page with the variants
    Fl.open('Trusts', ctx or {}); Fl.detent.Trusts = 'large'; K.scroll('fu_trusts').y = 0;
    for _ = 1, 3 do cmds = frame_float(scr, { name = 'tlist' }); end
    pcall(save, 'r17r/tlist_' .. sname, scr, cmds, LASTG);
    K.scroll('fu_trusts').y = 260;
    for _ = 1, 2 do cmds = frame_float(scr, { name = 'tlist' }); end
    pcall(save, 'r17r/tlist2_' .. sname, scr, cmds, LASTG);
    Fl.pop = nil; frame_float(scr, o);
end
for i, s in pairs(save_m) do MOCK.members[i].name, MOCK.members[i].sid = s[1], s[2]; end
ok(#ERRORS == 0, 'no guarded errors: ' .. table.concat(ERRORS, ' | '));
io.stdout:write(('check_trustrel: %d checks, %d failed\n'):format(checks, bad));
os.exit(bad == 0 and 0 or 1);
]==];
local chunk = assert(loadstring(src:sub(1, cut) .. body, '=check_trustrel'));
arg = { [0] = HERE .. '/run.lua', STAGE, (os.getenv('TR_OUT') or '/private/tmp/claude-501/s/734544694241/scratchpad/trel') };
chunk();
