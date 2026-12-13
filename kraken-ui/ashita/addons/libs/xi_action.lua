--[[
  xi_action -- the game's action packet (0x028) as one plain record, read by Full UI's compact combat column
  (xi_ui_combatfmt via F.combat_packet). Read only: nothing is sent. Raw but complete: entity names and what
  a message id means belong to the formatter (xi_ui_combatfmt); the only judgments made here are crit / miss / hand,
  conveniences from the message id, reaction and animation, kept beside the raw fields they came from.

    local Ax = require('xi_action')
    Ax.parse(data) -> rec | nil      data: the packet as a Lua string (Ashita's e.data); nil when too short
    Ax.on(fn) -> fn                  fn(rec, data) once per parsed action (each Ax.feed)
    Ax.off(fn)
    Ax.feed(data) -> rec | nil       parse and hand to every subscriber (fullui.lua's 0x028 hook; parsed only when
                                     someone listens)
    Ax.index_of(id) -> index | nil   an entity's index from its server id (the host's table, else a monster's low 12
                                     bits), never its name

  rec = {
    actor_id      server id of the one acting (32 bits @40)
    actor_index   its entity index (Ax.index_of), or nil
    category      @82, 4 bits: 1 melee round, 2 ranged finish, 3 weapon skill finish, 4 spell finish, 5 item finish,
                  6 job ability, 7 weapon skill / TP move start, 8 spell start, 9 item start, 11 monster TP move,
                  12 ranged start, 13 pet ability, 14 dance / flourish, 15 rune / ward ... (the game's own)
    param         @86, 16 bits: the ability / weapon skill / spell id (categories 3, 4, 6, 11...), 24931 a start,
                  28787 an interruption (categories 7, 8, 9, 12)
    recast        @118, 32 bits (the header's own; 0 for most)
    targets = { {
      id          the target's server id (32 bits)
      index       its entity index (Ax.index_of), or nil
      results = { {                 one a swing in a melee round, one a shot in a ranged one, one a target in a
                                    weapon skill / spell (the TOTAL damage: there is no per-hit damage in it)
        reaction    5 bits: 1 miss, 2 guard, 3 parry, 4 block, 8 hit, 9 evade, 16 ability (server side values)
        animation   12 bits: melee 0 main hand, 1 off hand, 2 / 3 right / left kick, 4 a throw (Daken)
        effect      7 bits: special effect (2 blood, 16 hit, 34 critical, ...)
        knockback   3 bits
        damage      17 bits: the param (damage, healing, the status id a spell gave ...)
        message_id  10 bits
        info        31 bits
        crit        true for message 67 (melee) / 353 (ranged), the critical hit messages
        miss        true for messages 15 / 30 / 31 / 32 / 70 / 106 / 188 / 189 / 354 or reaction 1, 3, 9
        hand        'main' | 'off' | 'kick' | 'throw' | nil (melee only: from the animation)
        add_effect  nil, or { animation 6, effect 4, param 17, message_id 10 } (an added effect; a skillchain on a
                    weapon skill: messages 288-301, 385-398, 767-770, its param the skillchain's damage)
        spike       nil, or { animation 6, effect 4, param 14, message_id 10 } (a spike effect)
      } }
    } }
  }
  Layout (bits LSB first from the packet's first byte, the same offsets xi_ui_game.parse_action and
  xi_ui_group.parse_targets read): targets from bit 150; each target 36 bits (id 32, result count 4); each result 85
  bits, a 1-bit added effect flag (+37 when set), a 1-bit spike flag (+34 when set). --]]

local Ax = {};

local function bits(data, pos, n)
    local v, mul = 0, 1;
    for k = 0, n - 1 do
        local p = pos + k;
        local byte = data:byte(1 + math.floor(p / 8)) or 0;
        if (math.floor(byte / (2 ^ (p % 8))) % 2 == 1) then v = v + mul; end
        mul = mul * 2;
    end
    return v;
end
Ax.bits = bits;

Ax.MISS = { [15] = true, [30] = true, [31] = true, [32] = true, [70] = true, [106] = true, [188] = true, [189] = true, [354] = true };
Ax.MISS_REACTION = { [1] = true, [3] = true, [9] = true };
Ax.CRIT = { [67] = true, [353] = true };
Ax.HAND = { [0] = 'main', [1] = 'off', [2] = 'kick', [3] = 'kick', [4] = 'throw' };

function Ax.index_of(id)
    if (type(id) ~= 'number' or id == 0) then return nil; end
    if (xi and xi.game and xi.game.entity_by_server_id) then
        local ok, i = pcall(xi.game.entity_by_server_id, id);
        if (ok and type(i) == 'number' and i > 0) then return i; end
    end
    if (id >= 0x01000000) then return id % 4096; end
    return nil;
end

function Ax.parse(data)
    if (type(data) ~= 'string' or #data < 20) then return nil; end
    local max = #data * 8;
    local cat = bits(data, 82, 4);
    local rec = { actor_id = bits(data, 40, 32), category = cat, param = bits(data, 86, 16), recast = (max >= 150) and bits(data, 118, 32) or 0, targets = {} };
    rec.actor_index = Ax.index_of(rec.actor_id);
    local n = bits(data, 72, 10);
    local pos = 150;
    for _ = 1, math.min(n, 64) do
        if (pos + 36 > max) then break; end
        local t = { id = bits(data, pos, 32), results = {} };
        t.index = Ax.index_of(t.id);
        local na = bits(data, pos + 32, 4);
        pos = pos + 36;
        for _ = 1, na do
            if (pos + 87 > max) then break; end
            local r = { reaction = bits(data, pos, 5), animation = bits(data, pos + 5, 12), effect = bits(data, pos + 17, 7),
                knockback = bits(data, pos + 24, 3), damage = bits(data, pos + 27, 17), message_id = bits(data, pos + 44, 10),
                info = bits(data, pos + 54, 31) };
            r.crit = Ax.CRIT[r.message_id] == true;
            r.miss = Ax.MISS[r.message_id] == true or (Ax.MISS_REACTION[r.reaction] == true and not r.crit);
            if (cat == 1) then r.hand = Ax.HAND[r.animation]; end
            pos = pos + 85;
            if (bits(data, pos, 1) == 1) then
                if (pos + 38 <= max) then
                    r.add_effect = { animation = bits(data, pos + 1, 6), effect = bits(data, pos + 7, 4), param = bits(data, pos + 11, 17), message_id = bits(data, pos + 28, 10) };
                end
                pos = pos + 1 + 37;
            else pos = pos + 1; end
            if (bits(data, pos, 1) == 1) then
                if (pos + 35 <= max) then
                    r.spike = { animation = bits(data, pos + 1, 6), effect = bits(data, pos + 7, 4), param = bits(data, pos + 11, 14), message_id = bits(data, pos + 25, 10) };
                end
                pos = pos + 1 + 34;
            else pos = pos + 1; end
            t.results[#t.results + 1] = r;
        end
        rec.targets[#rec.targets + 1] = t;
    end
    return rec;
end

local subs = {};
function Ax.on(fn) if (type(fn) == 'function') then for _, f in ipairs(subs) do if (f == fn) then return fn; end end subs[#subs + 1] = fn; end return fn; end
function Ax.off(fn) for i = #subs, 1, -1 do if (subs[i] == fn) then table.remove(subs, i); end end end
function Ax.count() return #subs; end
Ax.errors = 0;   -- a subscriber that failed (it is not dropped; the others still run)
function Ax.feed(data)
    if (#subs == 0) then return nil; end
    local rec = Ax.parse(data);
    if (rec == nil) then return nil; end
    for i = 1, #subs do local ok = pcall(subs[i], rec, data); if (not ok) then Ax.errors = Ax.errors + 1; end end
    return rec;
end

return Ax;
