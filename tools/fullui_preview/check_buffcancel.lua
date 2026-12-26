-- check_buffcancel.lua (r17j): headless checks of xi_ui_buffcancel (the game's buff cancel, 0x0F1) over the preview's
-- made-up game (mock.lua), and the double tap in xi_ui_float (F.buff_double): the exact bytes (Windower fields.lua
-- outgoing[0x0F1] / our shim's ffxi.cancel_buff), never for a debuff, nothing zoning / in an event / knocked out / while
-- one is in flight / within 0.5 s of another packet of ours, one tap never sends, a double tap only asks, the confirm
-- sends one, "did not go through" once after 3 s with the effect still up.
--   build/luajit tools/fullui_preview/check_buffcancel.lua
package.path = 'kraken-ui/ashita/addons/libs/?.lua;tools/fullui_preview/?.lua;' .. package.path;
local zero = setmetatable({}, { __index = function () return 0; end });
local K = setmetatable({ C = zero, T = zero, R = zero, compact = true, frame_no = 1 }, { __index = function () return function () return nil; end end });
K.rgba = function () return 0; end
package.loaded['xi_ui_ios'] = K;
package.loaded['imgui'] = {};
local M = require('mock');
local REG = { cmds = {} };
local core = M.core(REG);
local pkts = {};
local PM = { AddOutgoingPacket = function (_, id, b) local c = {}; for i, v in ipairs(b) do c[i] = v; end pkts[#pkts + 1] = { id = id, b = c }; end };
AshitaCore = setmetatable({ GetPacketManager = function () return PM; end }, { __index = core });
local G = require('xi_ui_game');
local clock = 1000;
G.now = function () return clock; end
local status = 0;
G.my_status = function () return status; end
local BC = require('xi_ui_buffcancel');
local IP = require('xi_ui_itempkt');

local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; print('FAIL ' .. what); end end
local function bytes_are(b, want) if (#b ~= #want) then return false; end for i = 1, #want do if (b[i] ~= want[i]) then return false; end end return true; end
local function reset() BC.pending, BC.last_at = nil, nil; IP.last_at = nil; clock = clock + 5; end

local protect = { id = 40, name = 'Protect', debuff = false };
local haste = { id = 33, name = 'Haste', debuff = false };
local poison = { id = 3, name = 'Poison', debuff = true };

-- the bytes: id little-endian at @04, two zero bytes
ok(bytes_are(BC.packet(40), { 0xF1, 0x04, 0, 0, 40, 0, 0, 0 }), 'Protect (40): F1 04 00 00 28 00 00 00');
ok(bytes_are(BC.packet(600), { 0xF1, 0x04, 0, 0, 0x58, 0x02, 0, 0 }), 'id 600: low byte then high byte');
ok(BC.packet(0) == nil and BC.packet(-1) == nil and BC.packet(1.5) == nil and BC.packet(5000) == nil and BC.packet('x') == nil, 'no bytes for a bad id');
ok(not BC.send({ 0x28, 0x04, 0, 0, 1, 0, 0, 0 }) and not BC.send({ 0xF1, 0x04 }) and #pkts == 0, 'the call site sends only 0x0F1 bytes of 8');

-- refusals
reset();
ok(not BC.cancel(poison) and #pkts == 0, 'a debuff: nothing sent');
M.login_status = 1;
local c1, w1 = BC.cancel(protect);
ok(not c1 and w1 == 'Not while zoning' and #pkts == 0, 'zoning: nothing sent');
M.login_status = nil;
status = 4; ok(not BC.cancel(protect) and #pkts == 0, 'in an event: nothing sent');
status = 2; ok(not BC.cancel(protect) and #pkts == 0, 'knocked out: nothing sent');
status = 0;

-- one send, then one in flight
reset();
local c2 = BC.cancel(protect);
ok(c2 and #pkts == 1 and pkts[1].id == 0xF1 and bytes_are(pkts[1].b, { 0xF1, 0x04, 0, 0, 40, 0, 0, 0 }), 'the confirm: one 0x0F1 for Protect');
clock = clock + 1;
ok(not BC.cancel(haste) and #pkts == 1, 'one in flight: a second is refused');
ok(BC.tick(clock, { protect, haste }) == nil, 'still up at 1 s: no line yet');
ok(BC.tick(clock + 0.5, { haste }) == 'Protect cancelled' and BC.pending == nil, 'the effect gone: "Protect cancelled"');
-- the gap after another packet of ours
reset();
IP.last_at = clock - 0.2;
ok(not BC.cancel(haste) and #pkts == 1, 'within 0.5 s of an Items packet: refused');
reset();
ok(BC.cancel(haste) and #pkts == 2, 'after the gap: sent');
clock = clock + 3.1;
ok(BC.tick(clock, { haste }) == 'Cancel Haste did not go through' and BC.pending == nil, 'still up after 3 s: "did not go through" once');
ok(BC.tick(clock + 5, { haste }) == nil and #pkts == 2, 'never a retry');

-- the double tap in the floating layer (no iOS alert in the preview: the third-tap confirm)
local Fl = require('xi_ui_float');
reset();
local n0 = #pkts;
ok(Fl.buff_double(nil, protect, clock) == false and #pkts == n0, 'one tap: the tip, nothing sent');
clock = clock + 1;
ok(Fl.buff_double(nil, protect, clock) == false and #pkts == n0, 'a second tap a second later: not a double tap');
clock = clock + 0.3;
ok(Fl.buff_double(nil, protect, clock) == true and #pkts == n0 and Fl.bc_armed ~= nil, 'a double tap: asks (armed), nothing sent');
clock = clock + 0.4;
ok(Fl.buff_double(nil, haste, clock) == false and #pkts == n0, 'a tap on another effect: nothing sent');
clock = clock + 0.4;
ok(Fl.buff_double(nil, protect, clock) == true and #pkts == n0 + 1 and pkts[#pkts].b[5] == 40, 'the confirming tap on Protect: one packet');
reset();
Fl.bc_armed = nil; Fl.bc_last = nil;
Fl.buff_double(nil, protect, clock); clock = clock + 0.2; Fl.buff_double(nil, protect, clock);
clock = clock + 3.5;
local n1 = #pkts;
Fl.buff_double(nil, protect, clock);
ok(#pkts == n1, 'the confirm after 3 s: expired, nothing sent');
reset(); Fl.bc_armed = nil; Fl.bc_last = nil;
Fl.buff_double(nil, poison, clock); clock = clock + 0.2;
ok(Fl.buff_double(nil, poison, clock) == true and Fl.bc_armed == nil and #pkts == n1, 'a debuff double-tapped: not offered');

print(('check_buffcancel: %d checks, %d failed'):format(checks, bad));
os.exit(bad == 0 and 0 or 1);
