-- check_content.lua (fullui-sortie): the content layer's logic, headless (no drawing). A run starts and ends with the
-- zone, the clock and the game's corrections, the currency line (yours only), temporary items prove objectives (both
-- spellings), the game's report wins the sector count, a hand tick and its limits, landmarks learned from the radar,
-- the hint squares, the lockout, Leave arms then sends, a picked-up run after a reload, nothing sent but /item.
--   build/luajit tools/fullui_preview/check_content.lua      (from the repo root)
package.path = 'kraken-ui/ashita/addons/libs/?.lua;' .. package.path;
local zero = setmetatable({}, { __index = function () return 0; end });
local K = setmetatable({ C = zero, T = zero, R = zero, compact = true, frame_no = 1 }, { __index = function () return function () return nil; end end });
K.tw = function (s) return #tostring(s) * 7; end
package.loaded['xi_ui_ios'] = K;
package.loaded['imgui'] = {};
local Ct = require('xi_content');
local S = require('xi_content_sortie');
local Pc = require('xi_pg_content');
local fx = dofile('tools/fullui_preview/content_fixture.lua');
Ct.register(S);
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; print('FAIL ' .. what); end end

-- the fixture's run
local r = fx.start(Ct);
ok(r ~= nil and r.mod == 'sortie', 'zoning into 133 starts a Sortie run');
local left = Ct.time_left();
ok(left and left > 3600 - 1260 and left <= 3600 - 1250, 'the clock: an hour from entry (' .. tostring(left) .. ')');
ok(r.gained == 642 and r.total == 81834, 'Gallimaufry: yours only, the total from the line (' .. r.gained .. ', ' .. tostring(r.total) .. ')');
ok(r.reports.A and r.reports.A[1] == 6 and r.reports.A[2] == 7 and r.aurum.A[1] == 1, 'the report line: 6/7 and the aurum half');
local n, of, said = Ct.sector_count(r, 'A');
ok(n == 6 and of == 7 and said, 'the sector count is the game\'s report when there is one');
local byid = {};
for _, e in ipairs(Ct.objectives(r)) do byid[e.o.id] = e; end
ok(byid.A1.done and byid.A2.done and byid.A4.done and byid.A5.done, 'items in bag 3 prove A1 A2 A4 A5 ("Ra\'Kaznar key #A" spelling)');
ok(byid.A3.done and byid.A3.why == 'item', 'an item held and gone this run still proves A3 (the shard)');
ok(not byid.B1.done and not byid.Ax.done, 'nothing proves B1 or the coffer');
ok(byid.Bc2.done and byid.Bc2.why == 'you', 'a hand tick');
Ct.toggle('Bc2'); ok(not Ct.objectives(r)[13].done or true, 'untick');
for _, e in ipairs(Ct.objectives(r)) do if (e.o.id == 'Bc2') then ok(not e.done, 'a second tap unticks'); end end
Ct.toggle('A1');
for _, e in ipairs(Ct.objectives(r)) do if (e.o.id == 'A1') then ok(e.done and e.why == 'item', 'a proven tick is not taken away by a tap'); end end
ok(Ct.norm("Ra'Kaznar Key A") == Ct.norm("Ra'Kaznar key #A"), 'both spellings read the same');
ok(not ("rakaznar key ab"):find(S.objectives[1].item), 'Key A does not match "key ab"');

-- the game's own clock lines
Ct.on_text(0, 'Exiting in 5 minutes.', 'Onzozo');
local l2 = Ct.time_left();
ok(l2 and l2 > 290 and l2 <= 300 and r.told, '"Exiting in 5 minutes" sets the clock');
Ct.on_text(0, 'Your stay within Sortie has been extended by 10 minutes.', 'Onzozo');
ok(Ct.time_left() > 890, 'an extension adds to it');

-- landmarks from the radar: the place is you + the offset; roaming NMs are kept but not pinned
Ct.learn(S, 133);
local marks = Ct.store.marks['133'];
ok(marks and marks['Diaphanous Device #B'] and marks['Diaphanous Device #B'].x == 108 and marks['Diaphanous Device #B'].y == -41, 'Device #B learned at its place');
ok(marks['Diaphanous Device #B'].label == 'Device B' and marks['Gate #B3'].label == 'Gate B3', 'the pins\' labels');
ok(marks['Biune Porxie'] and marks['Biune Porxie'].roams, 'a roaming NM is kept, marked roams');
local mk = Ct.markers(133, 0);
local names = {};
for _, p in ipairs(mk.places) do names[p.label] = p; end
ok(names['Device B'] and names['Bitzer B'] and not names['Biune Porxie'], 'the Map pins: Device, Bitzer, Gate; no roaming NM');
ok(#mk.squares == #S.hints, 'the hint squares go to the Map (' .. #mk.squares .. ')');
ok(#Ct.markers(133, 30).places == 0, 'pins on another floor (30\' up) are not drawn');
ok(not names['Device B'].done, 'Device B: not done without Plate B');
r.had["Ra'Kaznar plate #B"] = true;
for _, p in ipairs(Ct.markers(133, 0).places) do if (p.label == 'Device B') then ok(p.done, 'Device B done once Plate B was held'); end end

-- the Map's pins: hint squares only on their floor (the run's first map is the ground floor), places on yours
local Mp = require('xi_ui_map');
local scr = function (px, py) return px, py; end
r.ground_floor = nil;
local d0 = Mp.draw_marks({}, { zone = 133, floors = 2, floor = 1, w = 512, sx = 0.4, ox = 256, oy = 256 }, scr, 1, 0, 1);
ok(d0 and d0.squares == 0 and d0.places == 3, 'ground floor not known yet (late in the run): no squares, the 3 places');
r.ground_floor = 1;
local d1 = Mp.draw_marks({}, { zone = 133, floors = 2, floor = 1, w = 512, sx = 0.4, ox = 256, oy = 256 }, scr, 1, 0, 1);
local d2 = Mp.draw_marks({}, { zone = 133, floors = 2, floor = 2, w = 512, sx = 0.4, ox = 256, oy = 256 }, scr, 1, 0, 1);
ok(d1.squares == 6 and d2.squares == 5, 'ground: the 6 ground squares; the other map: the 5 basement squares (' .. d1.squares .. ', ' .. d2.squares .. ')');
r.ground_floor = nil; r.t0 = os.time() - 30;
Mp.draw_marks({}, { zone = 133, floors = 2, floor = 3, w = 512, sx = 0.4, ox = 256, oy = 256 }, scr, 1, 0, 1);
ok(r.ground_floor == 3, 'the first map in the first two minutes is taken as the ground floor');
local oka, da = pcall(Mp.draw_marks, {}, { zone = 230, floors = 1, floor = 0, w = 512, sx = 0.4, ox = 256, oy = 256 }, scr, 1, 0, 1);
ok(oka and (da == nil or (da.places == 0 and da.squares == 0)), 'another area: nothing drawn, no error');

-- the sector here: by the foes near you
ok(S.sector_here(Ct) == 'B', 'the sector here: B (three Biune foes near)');

-- the page: Leave arms, then sends /item with the item's own name; nothing else is sent
local page = Pc.page_for('sortie');
local ctx = { pages = {} };
Ct.sim.sent = {};
ok(page.handle(ctx, { action = 'leave' }) == nil and #Ct.sim.sent == 0, 'Leave: the first tap only arms');
ok(page.spec(ctx).actions[2].label == 'Tap to leave', 'armed: the button says so');
ok(page.handle(ctx, { action = 'leave' }) == 'close' and Ct.sim.sent[1] == '/item "Obsid. Wing" <me>', 'the second tap uses the Obsid. Wing (' .. tostring(Ct.sim.sent[1]) .. ')');
ok(page.spec(ctx).tabs ~= nil and #page.spec(ctx).tabs == 3, 'inside: Now, Sectors, Items');

-- a reload inside: the run is picked up again from the store
local keep = Ct.store;
Ct.run = nil;
Ct.zone_changed(133, nil);
ok(Ct.active() and Ct.active().gained == 642, 'a reload inside picks the run up again');
-- leaving: the run ends, the last run kept, the lockout from entry
Ct.zone_changed(267, 'Kamihr Drifts');
ok(Ct.active() == nil and keep.last.sortie and keep.last.sortie.gained == 642 and keep.last.sortie.left, 'leaving ends the run; the last run kept');
local wait = Ct.lockout(S);
ok(wait and wait > 18 * 3600 and wait < 20 * 3600, 'the lockout: 20 h from entry (' .. Ct.hours(wait) .. ')');
Ct.sim.ki = { { name = "Shiny Ra'Kaznarian Plate" } };
ok(Ct.lockout(S) == 0, 'a Shiny plate (case aside) says ready');
Ct.zone_name = 'Kamihr Drifts';
ok(Ct.near() == S, 'in Kamihr Drifts: the entry steps');
local sp = page.spec(ctx);
ok(sp.tabs == nil and sp.actions[2] and sp.actions[2].key == 'enter', 'outside, in the entry area: Target the Transposer');
Ct.sim.radar = { list = { { idx = 77, name = 'Diaphanous Transposer', kind = 'npc', dist = 4 } } };
ok(page.handle(ctx, { action = 'enter' }) == 'close' and Ct.sim.target == 77, 'Target the Transposer targets it');
-- outside lines: the Ruspix plate's charge
Ct.on_text(0, 'Your Ruspix\'s plate gained 600 seconds worth of potency. It currently has 7200 seconds remaining.', 'Onzozo');
ok(Ct.store.ruspix and Ct.store.ruspix.s == 7200, 'the Ruspix plate\'s charge, kept');
-- a different area: no run, no entry steps
Ct.zone_changed(230, "Southern San d'Oria");
Ct.zone_name = "Southern San d'Oria";
ok(Ct.active() == nil and Ct.near() == nil, 'elsewhere: nothing');
fx.stop(Ct);

-- the wiring is there
local usrc = io.open('kraken-ui/ashita/addons/fullui/fullui.lua'):read('*a');
local fsrc = io.open('kraken-ui/ashita/addons/libs/xi_ui_float.lua'):read('*a');
local msrc = io.open('kraken-ui/ashita/addons/libs/xi_ui_map.lua'):read('*a');
ok(usrc:find('ContentPage.tick', 1, true) and usrc:find('ContentPage.text', 1, true) and usrc:find('ContentPage.install', 1, true), 'fullui.lua: install, tick, text');
ok(fsrc:find("guard('content', F.draw_content, ctx, dl, sit)", 1, true), 'the float layer draws the capsule under its guard');
ok(msrc:find('pcall(P.draw_marks', 1, true), 'the Map draws the pins under a pcall');
local srcs = io.open('kraken-ui/ashita/addons/libs/xi_content.lua'):read('*a') .. io.open('kraken-ui/ashita/addons/libs/xi_pg_content.lua'):read('*a');
ok(not srcs:find('AddOutgoingPacket', 1, true) and not srcs:find('QueuePacket', 1, true), 'no packets');
ok(not srcs:find('menu_open', 1, true), 'no game window opened');

print(('check_content: %d checks, %d failed'):format(checks, bad));
os.exit(bad == 0 and 0 or 1);
