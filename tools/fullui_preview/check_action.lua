-- check_action.lua: xi_action, the 0x028 parser the combat column reads. A
-- synthetic packet built bit by bit in the game's layout: every field of the record (actor id and index, category,
-- param, recast, each target's id and index, each result's reaction, animation, effect, knockback, damage, message id,
-- info, crit, miss, hand, the added effect and the spike effect with their own fields), several targets, a weapon
-- skill (one result, a skillchain riding on it), a short packet; Ax.on / Ax.off / Ax.feed: once per action, only
-- while someone listens, one failing subscriber never stopping the others.
--   build/luajit tools/fullui_preview/check_action.lua [kraken-ui/ashita]
local STAGE = arg and arg[1] or 'kraken-ui/ashita';
package.path = STAGE .. '/addons/libs/?.lua;' .. package.path;
xi = { game = { entity_by_server_id = function (sid) if (sid == 0x10001) then return 1024; end return nil; end } };
local Ax = require('xi_action');
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; io.stdout:write('FAIL ', what, '\n'); end end

local function pkt(actor, cat, param, recast, targets)
    local B = {};
    local function put(pos, n, v) v = v or 0; for k = 0, n - 1 do B[pos + k] = math.floor(v / 2 ^ k) % 2; end end
    put(0, 9, 0x028); put(40, 32, actor); put(72, 10, #targets); put(82, 4, cat); put(86, 16, param); put(118, 32, recast);
    local pos = 150;
    for _, t in ipairs(targets) do
        put(pos, 32, t.id); put(pos + 32, 4, #t.r); pos = pos + 36;
        for _, a in ipairs(t.r) do
            put(pos, 5, a.reaction); put(pos + 5, 12, a.animation); put(pos + 17, 7, a.effect); put(pos + 24, 3, a.knockback);
            put(pos + 27, 17, a.damage); put(pos + 44, 10, a.message_id); put(pos + 54, 31, a.info);
            pos = pos + 85;
            local ae = a.add_effect;
            if (ae) then put(pos, 1, 1); put(pos + 1, 6, ae.animation); put(pos + 7, 4, ae.effect); put(pos + 11, 17, ae.param); put(pos + 28, 10, ae.message_id); pos = pos + 38;
            else put(pos, 1, 0); pos = pos + 1; end
            local sp = a.spike;
            if (sp) then put(pos, 1, 1); put(pos + 1, 6, sp.animation); put(pos + 7, 4, sp.effect); put(pos + 11, 14, sp.param); put(pos + 25, 10, sp.message_id); pos = pos + 35;
            else put(pos, 1, 0); pos = pos + 1; end
        end
    end
    local out = {};
    for i = 0, math.floor((pos + 7) / 8) + 3 do local v = 0; for k = 0, 7 do if (B[i * 8 + k] == 1) then v = v + 2 ^ k; end end out[#out + 1] = string.char(v); end
    return table.concat(out);
end
local ME, MOB, MOB2 = 0x10001, 0x01085000 + 210, 0x01085000 + 214;
local swings = {
    { reaction = 8, animation = 0, effect = 16, knockback = 0, damage = 321, message_id = 1, info = 7 },
    { reaction = 8, animation = 1, effect = 34, knockback = 2, damage = 1234, message_id = 67, info = 0, add_effect = { animation = 5, effect = 3, param = 45, message_id = 163 } },
    { reaction = 1, animation = 2, effect = 0, knockback = 0, damage = 0, message_id = 15, info = 0, spike = { animation = 9, effect = 1, param = 120, message_id = 44 } },
    { reaction = 3, animation = 4, effect = 0, knockback = 0, damage = 0, message_id = 70, info = 2147483647 },
};
local d = pkt(ME, 1, 0, 0, { { id = MOB, r = swings }, { id = MOB2, r = { swings[1] } } });
local rec = Ax.parse(d);
ok(rec and rec.actor_id == ME and rec.actor_index == 1024 and rec.category == 1 and rec.param == 0 and rec.recast == 0, 'the header: actor id, index (the host\'s table), category, param, recast');
ok(rec and #rec.targets == 2, 'two targets');
local t = rec and rec.targets[1];
ok(t and t.id == MOB and t.index == 210 and #t.results == 4, 'target 1: id, index (a monster\'s low 12 bits), four results');
for i, w in ipairs(swings) do
    local r = t and t.results[i] or {};
    for _, k in ipairs({ 'reaction', 'animation', 'effect', 'knockback', 'damage', 'message_id', 'info' }) do
        ok(r[k] == w[k], ('result %d %s: %s (want %s)'):format(i, k, tostring(r[k]), tostring(w[k])));
    end
    for _, sub in ipairs({ 'add_effect', 'spike' }) do
        if (w[sub]) then for k, v in pairs(w[sub]) do ok(r[sub] and r[sub][k] == v, ('result %d %s.%s'):format(i, sub, k)); end
        else ok(r[sub] == nil, ('result %d: no %s'):format(i, sub)); end
    end
end
local r = t and t.results or {};
ok(r[1].hand == 'main' and r[2].hand == 'off' and r[3].hand == 'kick' and r[4].hand == 'throw', 'hands from the animation');
ok(not r[1].crit and r[2].crit and not r[1].miss and not r[2].miss and r[3].miss and r[4].miss, 'crit (67) and miss (15; 70 a parry)');
ok(rec.targets[2].id == MOB2 and rec.targets[2].index == 214 and #rec.targets[2].results == 1 and rec.targets[2].results[1].damage == 321, 'target 2 read after target 1\'s added and spike effects');
-- a weapon skill: one result, its total, the skillchain on it
local ws = Ax.parse(pkt(ME, 3, 9, 0, { { id = MOB, r = { { reaction = 8, animation = 9, effect = 0, knockback = 0, damage = 4862, message_id = 185, info = 0,
    add_effect = { animation = 12, effect = 1, param = 1977, message_id = 293 } } } } }));
ok(ws and ws.category == 3 and ws.param == 9 and #ws.targets[1].results == 1 and ws.targets[1].results[1].damage == 4862
    and ws.targets[1].results[1].hand == nil and ws.targets[1].results[1].add_effect.message_id == 293 and ws.targets[1].results[1].add_effect.param == 1977,
    'a weapon skill: one result, the total, a skillchain (293) with its damage');
-- a spell start: the header alone
local st = Ax.parse(pkt(ME, 8, 24931, 0, { { id = MOB, r = { { reaction = 0, animation = 0, effect = 0, knockback = 0, damage = 144, message_id = 327, info = 0 } } } }));
ok(st and st.category == 8 and st.param == 24931 and st.targets[1].results[1].damage == 144, 'a spell start: 24931, the spell id in the result');
ok(Ax.parse('short') == nil and Ax.parse(nil) == nil, 'a short packet: nil');
-- the hook
local seen = {};
local function a(x) seen[#seen + 1] = 'a' .. x.category; end
local function boom() error('a broken subscriber'); end
local function b(x, raw) seen[#seen + 1] = 'b' .. x.category .. ((raw == d) and '+raw' or ''); end
ok(Ax.feed(d) == nil, 'no subscriber: not even parsed');
Ax.on(a); Ax.on(boom); Ax.on(b); Ax.on(a);
ok(Ax.count() == 3, 'one subscription each (a twice is once)');
local got = Ax.feed(d);
ok(got and #seen == 2 and seen[1] == 'a1' and seen[2] == 'b1+raw' and Ax.errors == 1, 'once per action, in order, the raw packet too; a failing one counted, the rest still run');
Ax.off(a); Ax.off(boom);
Ax.feed(d);
ok(#seen == 3 and seen[3] == 'b1+raw', 'off: no longer called');
Ax.off(b);
io.stdout:write(bad == 0 and ('check_action: ok (' .. checks .. ' checks)\n') or ('check_action: ' .. bad .. ' of ' .. checks .. ' failed\n'));
os.exit(bad == 0 and 0 or 1);
