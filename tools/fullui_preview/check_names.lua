-- check_names: (12-11d) xi_ui_names, the game's per-entity "no name" bit (Render.Flags2 0x08): set on what is wanted,
-- kept set every frame (a packet rewrites it), cleared only where we set it, everything put back when Full UI goes off,
-- a server-nameless entity never touched, and the safety stops and puts back on a bad read-back or a lost drawn bit
package.path = 'kraken-ui/ashita/addons/libs/?.lua;' .. package.path;
local F0, F2 = {}, {};
local bad_write = false;
local E = {
    GetRenderFlags0 = function (_, i) return F0[i] or 0; end,
    GetRenderFlags2 = function (_, i) return F2[i] or 0; end,
    SetRenderFlags2 = function (_, i, v) F2[i] = bad_write and (v + 1) or v; end,
};
local ZONE = 100;
AshitaCore = { GetMemoryManager = function () return { GetEntity = function () return E; end, GetParty = function () return { GetMemberZone = function () return ZONE; end }; end }; end };
local N = require('xi_ui_names');
local logs = {};
local bad0 = 0;
-- (12-11e) nothing of it in the game's chat: print fails the check; its lines go to fullui.log (xi.log) only
print = function (s) bad0 = bad0 + 1; io.stdout:write('FAIL chat line: ' .. tostring(s) .. '\n'); end
xi = { log = function (s) logs[#logs + 1] = s; end };
local bad = 0;
local function fail(m) print('FAIL ' .. m); bad = bad + 1; end
local function bit(i) return math.floor((F2[i] or 0) / 8) % 2 == 1; end
for _, i in ipairs({ 10, 300, 301, 302, 900 }) do F0[i] = 0x200 + 0x2000; F2[i] = 0x20001; end
F2[302] = 0x20001 + 8;                        -- (the server made 302 nameless)
-- my own name off, the chips 300 / 301 / 302, the target 301 with the game's target bar on
local cfg = { my_name = false, chip_names = 'ours' };
N.tick(N.want(cfg, 10, { 300, 301, 302 }, 301, true), true);
if (not bit(10)) then fail('own name not hidden'); end
if (not bit(300)) then fail('chip 300 name not hidden'); end
if (bit(301)) then fail('the target hidden with the game\'s target bar on (its HP gauge)'); end
if (not bit(302) or N.ours[302]) then fail('server-nameless 302 touched'); end
if (F2[10] ~= 0x20001 + 8) then fail('other Flags2 bits changed: ' .. F2[10]); end
-- a packet rewrites 300's flags: the next frame sets it again
F2[300] = 0x20001;
N.tick(N.want(cfg, 10, { 300, 301, 302 }, 301, true), true);
if (not bit(300)) then fail('not set again after a packet rewrite'); end
-- (12-11e) no churn: a frame with nothing rewritten writes nothing; one log line per entity per zone
do
    local writes = 0; local set0 = E.SetRenderFlags2;
    E.SetRenderFlags2 = function (...) writes = writes + 1; return set0(...); end
    for _ = 1, 50 do N.tick(N.want(cfg, 10, { 300, 301, 302 }, 301, true), true); end
    if (writes ~= 0) then fail(('%d writes in 50 quiet frames'):format(writes)); end
    E.SetRenderFlags2 = set0;
    local n300 = 0; for _, l in ipairs(logs) do if (l:find('entity 300:', 1, true)) then n300 = n300 + 1; end end
    if (n300 ~= 1) then fail('entity 300 logged ' .. n300 .. ' times in one zone'); end
    if (N.reapplied ~= 1) then fail('re-applies counted ' .. tostring(N.reapplied)); end
end
-- 300 leaves the chips: its bit back; the server's 302 left set
N.tick(N.want(cfg, 10, { 301, 302 }, 0, false), true);
if (bit(300)) then fail('300 kept hidden after its chip went'); end
if (not bit(301)) then fail('301 not hidden once the game target bar is off'); end
if (not bit(302)) then fail('the server\'s bit on 302 cleared'); end
-- my own name on again
cfg.my_name = true;
N.tick(N.want(cfg, 10, { 301 }, 0, false), true);
if (bit(10)) then fail('own name not back'); end
-- chips' game names wanted (the Customize row to the game's)
cfg.chip_names = 'game';
N.tick(N.want(cfg, 10, { 301 }, 0, false), true);
if (bit(301)) then fail('301 kept hidden with chip names the game\'s'); end
-- Full UI off: everything back
cfg.chip_names = 'ours'; cfg.my_name = false;
N.tick(N.want(cfg, 10, { 300 }, 0, false), true);
N.tick(nil, false);
if (bit(10) or bit(300) or next(N.ours)) then fail('not put back with Full UI off'); end
if (not bit(302)) then fail('302 cleared by Full UI off'); end
-- an unused slot (not drawn) never written
F0[900] = 0;
N.tick(N.want(cfg, 10, { 900 }, 0, false), true);
if (bit(900)) then fail('an entity not drawn was written'); end
-- the safety: a write that does not read back stops it for the session and puts back what it set
bad_write = true;
N.tick(N.want(cfg, 10, { 300 }, 0, false), true);
if (not N.OFF) then fail('safety did not trip on a bad read-back'); end
bad_write = false;
N.tick(N.want(cfg, 10, { 300 }, 0, false), true);
if (next(N.ours)) then fail('safety left bits of ours set'); end
local saw = false; for _, l in ipairs(logs) do if (l:find('safety')) then saw = true; end end
if (not saw) then fail('no safety log line'); end
bad = bad + bad0;
io.stdout:write((bad == 0 and 'check_names: ok' or ('check_names: ' .. bad .. ' failed')) .. '\n');
os.exit(bad == 0 and 0 or 1);
