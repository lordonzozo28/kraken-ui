-- check_trustsave.lua (r17r1, Onzozo 9 Dec: "in the original party that I saved Shantotto number 2, and when it gets
-- recast I get D Shantotto"): trustsets' /trusts save on a fake game. Cause before r17r1: the save matched each party
-- member's name ("Shantotto" for every variant) to the first trust in A-Z order whose name began alike: D. Shantotto.
--   Shantotto II cast by the player (0x028 cat 4, its id) and joined: saved as Shantotto II; is_out tells it apart
--   the same for a (UC) pair; a trust out before the addon saw its cast, with two learned variants: no guess, "which
--   one?" kept in the set, and /trusts pick names it; a member with ONE learned variant: that one
--   build/luajit tools/fullui_preview/check_trustsave.lua [kraken-ui/ashita]
local STAGE = arg and arg[1] or 'kraken-ui/ashita';
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; io.stdout:write('FAIL ', what, '\n'); end end
local SPELLS = { [896] = 'Shantotto', [1019] = 'Shantotto II', [1000] = 'D. Shantotto', [898] = 'Kupipi', [900] = 'Ayame', [1004] = 'Ayame (UC)' };
local LEARNED = { [896] = true, [1019] = true, [1000] = true, [898] = true, [900] = true, [1004] = true };
local PARTY = { { sid = 0x100, name = 'Me' } };
local OUT, WARN = {}, {};
T = function (t) return t; end
local function stub(name, v) package.preload[name] = function () return v; end end
stub('common', true);
stub('chat', { header = function () return { append = function (s, x) return tostring(x); end }; end, message = function (s) return s; end, error = function (s) return s; end });
stub('imgui', setmetatable({}, { __index = function () return function () return false; end; end }));
local saved_cfg;
stub('settings', { load = function (d) saved_cfg = d; return d; end, register = function () end, save = function () end });
stub('data', { trusts = {}, default_sets = {} });
for id, n in pairs(SPELLS) do table.insert(package.loaded['data'] or {}, nil); end
local data = require('data');
for id, n in pairs(SPELLS) do data.trusts[#data.trusts + 1] = { name = n, job = 'BLM', role = 'nuker' }; end
addon = {};
local H = {};
ashita = { events = { register = function (ev, _, fn) H[ev] = fn; end },
    bits = { unpack_be = function (s, _, off, len) local v = 0; for b = off, off + len - 1 do local byte = s:byte(math.floor(b / 8) + 1) or 0; v = v * 2 + (math.floor(byte / 2 ^ (7 - b % 8)) % 2); end return v; end } };
print = function (s) OUT[#OUT + 1] = tostring(s); end
local function sp(id) return { Index = id, Type = 8, CastTime = 0, RecastDelay = 0, Name = { SPELLS[id], SPELLS[id] }, Description = { '', '' } }; end
local RM = { GetSpellByName = function (_, n) for id, x in pairs(SPELLS) do if (x == n) then return sp(id); end end return nil; end,
    GetSpellById = function (_, id) return SPELLS[id] and sp(id) or nil; end };
local P = { GetMemberServerId = function (_, i) return PARTY[i + 1] and PARTY[i + 1].sid or 0; end,
    GetMemberIsActive = function (_, i) return PARTY[i + 1] and 1 or 0; end,
    GetMemberName = function (_, i) return PARTY[i + 1] and PARTY[i + 1].name or ''; end,
    GetAlliancePartyLeaderServerId1 = function () return 0x100; end };
AshitaCore = { GetResourceManager = function () return RM; end, GetInstallPath = function () return '/nonexistent'; end,
    GetMemoryManager = function () return { GetParty = function () return P; end,
        GetPlayer = function () return { HasSpell = function (_, id) return LEARNED[id] == true; end }; end,
        GetRecast = function () return { GetSpellTimer = function () return 0; end }; end }; end,
    GetChatManager = function () return { QueueCommand = function () end }; end };
string.args = function (s) local t = {}; for w in s:gmatch('%S+') do t[#t + 1] = w; end return t; end
local clk = 100;
os.clock = function () return clk; end
local chunk = assert(loadfile(STAGE .. '/addons/trustsets/trustsets.lua'));
chunk();
pcall(H['load']);
local function cmd(s) local e = { command = s }; H['command'](e); end
-- the fake 0x028: actor at bit 40 (32), category at 82 (4), param at 86 (16)
local function act(actor, cat, param)
    local bits = {};
    for i = 0, 255 do bits[i] = 0; end
    local function put(off, len, v) for b = len - 1, 0, -1 do bits[off + b] = v % 2; v = math.floor(v / 2); end end
    put(40, 32, actor); put(82, 4, cat); put(86, 16, param);
    local by = {};
    for i = 0, 31 do local v = 0; for b = 0, 7 do v = v * 2 + bits[i * 8 + b]; end by[#by + 1] = string.char(v); end
    H['packet_in']({ id = 0x028, data_raw = table.concat(by), data = table.concat(by) });
end
local function join(sid, name) PARTY[#PARTY + 1] = { sid = sid, name = name }; clk = clk + 1; cmd('/trusts list'); end
local function lastsaved() OUT = {}; cmd('/trusts list'); return table.concat(OUT, ' | '); end
local function load_saved()
    -- the store as written: trustsets keeps it in memory; its list line shows it
    return lastsaved();
end
-- 1. Shantotto II cast, then joined: saved as Shantotto II
act(0x100, 4, 1019); clk = clk + 2; join(0x01000001, 'Shantotto');
OUT = {}; cmd('/trusts save T1');
local said = table.concat(OUT, ' | ');
ok(said:find('Saved T1: Shantotto II', 1, true) ~= nil, 'Shantotto II cast and joined: saved as Shantotto II (' .. said .. ')');
ok(said:find('D. Shantotto', 1, true) == nil, 'never D. Shantotto (' .. said .. ')');
-- 2. the (UC) pair: Ayame (UC) joined BEFORE the packet came (within 5 s)
join(0x01000002, 'Ayame'); clk = clk + 1; act(0x100, 4, 1004);
OUT = {}; cmd('/trusts save T2');
said = table.concat(OUT, ' | ');
ok(said:find('Ayame (UC)', 1, true) ~= nil, 'Ayame (UC), its packet after the join: saved as Ayame (UC) (' .. said .. ')');
-- 3. a trust out before we saw it (no packet): two learned Shantottos -> asked, not guessed; Kupipi (one) saved
PARTY = { { sid = 0x100, name = 'Me' } }; clk = clk + 30; cmd('/trusts list');
join(0x01000010, 'Shantotto'); join(0x01000011, 'Kupipi');
OUT = {}; cmd('/trusts save T3');
said = table.concat(OUT, ' | ');
ok(said:find('Saved T3: Kupipi', 1, true) ~= nil and said:find('Shantotto', 1, true) and said:find('Which one?', 1, true) ~= nil, 'out before the addon: Kupipi saved, Shantotto asked (' .. said .. ')');
ok(not said:find('Saved T3: Kupipi, ', 1, true), 'no Shantotto guessed into T3 (' .. said .. ')');
OUT = {}; cmd('/trusts pick Shantotto II');
said = table.concat(OUT, ' | ');
ok(said:find('Shantotto II added', 1, true) ~= nil, '/trusts pick Shantotto II (' .. said .. ')');
OUT = {}; cmd('/trusts list');
said = table.concat(OUT, ' | ');
ok(said:find('T3: Kupipi, Shantotto II', 1, true) ~= nil, 'T3 now Kupipi, Shantotto II (' .. said .. ')');
-- 4. a cast of something else between: no wrong join (a non-trust spell id leaves nothing pending)
PARTY = { { sid = 0x100, name = 'Me' } }; clk = clk + 30; cmd('/trusts list');
act(0x100, 4, 144); clk = clk + 1; join(0x01000020, 'Shantotto');
OUT = {}; cmd('/trusts save T4');
said = table.concat(OUT, ' | ');
ok(said:find('Which one?', 1, true) ~= nil, 'a Fire cast is no trust identity: still asked (' .. said .. ')');
io.stdout:write(('check_trustsave: %d checks, %d failed\n'):format(checks, bad));
os.exit(bad == 0 and 0 or 1);
