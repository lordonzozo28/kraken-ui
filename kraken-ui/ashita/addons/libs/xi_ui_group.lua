--[[
  xi_ui_group -- Full UI's group play data (addons/libs/xi_ui_group.lua): what the party frames, the Party page,
  the Treasure page and the target plate read. Data only (no drawing): memory and packets, never a game window.

    frames
      Grp.frames(ctx)        -> { { label, members = { m ... } } x 1..3 }: the party, then the alliance's other two;
                                each m: G.party()'s fields plus buffs = { { id, debuff, secs, approx } } (debuffs first),
                                dead, fix (the debuff a spell can lift: { id, spell }), sug (what one tap does, below)
    one tap
      Grp.suggest(m, ctx)    -> { spell, cmd, why } or nil: Raise when KO, the debuff's -na / Cursna / Erase when one
                                is on, else the smallest Cure that covers the missing HP (Curaga when 2+ are low);
                                only spells the player can cast now (xi_ui_actions.spells), and only with the MP for it
      Grp.casts(m, ctx)      -> the spells that can go on that member, healing first (the long press's list)
      Grp.cast(m, spell)     -> sends /ma "Spell" <pN> | <aNN> | <me>
    timers (buffs and debuffs the party put on; approximate: base durations, gear not counted)
      Grp.on_packet(id, data)  0x028 (effects landed), 0x029 (wore off, defeated); called by fullui.lua
      Grp.timers(sid)        -> { { id, name, left, approx, by } } soonest first
      Grp.timer_add(sid, key, name, secs, opts)   a timer of anyone's (the Sortie layer: a door, a boss), opts.approx
      Grp.timer_clear(sid, key)
    treasure
      Grp.pool()             -> { { i, id, name, count, lot, win_lot, winner, mine = 'lot'|'pass'|nil, left, rare_have,
                                rare, ex } }
      Grp.lot(i) / Grp.pass(i) / Grp.lot_all() / Grp.pass_all()   which slots: the packets are xi_pg_treasure's P.send (0x041 / 0x042,
                                what the game's treasure window sends), at most one per slot every 2 s
    phrases
      Grp.phrases(cfg)       -> the party's quick phrases (cfg.phrases or the defaults); Grp.say(text) sends /p text
--]]

local G = require('xi_ui_game');

local Grp = {};

local function num(v) return tonumber(v) or 0; end
local function now() return G.now(); end

-------------------------------------------------------------------------------- status and spells

-- the debuffs a spell lifts, most urgent first: { status ids, spells in order of preference }
local FIX = {
    { ids = { 15 }, spells = { 'Cursna' }, name = 'Doom' },
    { ids = { 7 }, spells = { 'Stona' }, name = 'Petrified' },
    { ids = { 2, 19 }, spells = { 'Cure', 'Curaga' }, name = 'Asleep', wake = true },
    { ids = { 9, 20 }, spells = { 'Cursna' }, name = 'Curse' },
    { ids = { 4 }, spells = { 'Paralyna', 'Erase' }, name = 'Paralysis' },
    { ids = { 6 }, spells = { 'Silena' }, name = 'Silence' },
    { ids = { 31 }, spells = { 'Viruna' }, name = 'Plague' },
    { ids = { 8 }, spells = { 'Viruna' }, name = 'Disease' },
    { ids = { 5 }, spells = { 'Blindna' }, name = 'Blind' },
    { ids = { 3 }, spells = { 'Poisona' }, name = 'Poison' },
    { ids = { 11, 12, 13, 21, 128, 129, 130, 131, 132, 133, 134, 135, 136, 137, 138, 139, 140, 141, 142, 144, 145, 146, 147,
        148, 149, 156, 167, 168, 174, 175, 186, 189, 192, 193, 194, 404 }, spells = { 'Erase' }, name = 'Erase' },
};
local FIX_OF = {};
for rank, f in ipairs(FIX) do for _, id in ipairs(f.ids) do FIX_OF[id] = { rank = rank, f = f }; end end
Grp.FIX = FIX;

-- what a Cure tier heals at 99 (rough: healing skill, MND, no gear); a smaller tier is picked when it covers the loss
local CURES = { { 'Cure', 60 }, { 'Cure II', 150 }, { 'Cure III', 330 }, { 'Cure IV', 650 }, { 'Cure V', 900 }, { 'Cure VI', 1200 } };
local CURAGAS = { { 'Curaga', 150 }, { 'Curaga II', 300 }, { 'Curaga III', 550 }, { 'Curaga IV', 800 }, { 'Curaga V', 1100 } };
local RAISES = { 'Arise', 'Raise III', 'Raise II', 'Raise' };
local HEALING = { Cure = 1, Curaga = 1, Raise = 1, Arise = 1, Reraise = 1, Cursna = 1, Stona = 1, Paralyna = 1, Silena = 1, Viruna = 1,
    Blindna = 1, Poisona = 1, Erase = 1, Esuna = 1, Sacrifice = 1, Regen = 1, Cura = 1 };
local function family(name) return (tostring(name or ''):gsub(' [IVX]+$', '')); end
Grp.family = family;

-- the castable spells now, by name: { name = { id, name, mp, targets } } (xi_ui_actions, cached there for 5 s)
local function castable()
    local okA, A = pcall(require, 'xi_ui_actions');
    local out = {};
    if (not okA or type(A) ~= 'table' or not A.spells) then return out; end
    local ok, by = pcall(A.spells);
    if (not ok or type(by) ~= 'table') then return out; end
    for kind, list in pairs(by) do
        if (kind ~= 8) then for _, s in ipairs(list) do out[s.name] = s; end end   -- (no Trusts)
    end
    return out;
end
Grp.castable = castable;

local function my_mp(ctx)
    local me = (ctx and ctx.party and ctx.party[1]) or G.party()[1];
    return me and num(me.mp) or 0;
end

local function can(sp, name, mp) local s = sp[name]; return s ~= nil and num(s.mp) <= mp, s; end

-- the member's target token: <me>, <p1>..<p5>, <a10>..<a25>
local function token(m)
    if (m.slot == nil or m.slot == 0) then return '<me>'; end
    return G.slot_token(m.slot);
end
Grp.token = token;

-------------------------------------------------------------------------------- one tap

function Grp.suggest(m, ctx, sp)
    if (m == nil or m.away) then return nil; end
    sp = sp or castable();
    local mp = my_mp(ctx);
    local alliance = (m.slot or 0) >= 6;
    -- KO: a Raise
    if (m.dead) then
        for _, r in ipairs(RAISES) do if (can(sp, r, mp)) then return { spell = r, why = 'KO' }; end end
        return nil;
    end
    -- the worst debuff a known spell lifts (the -na spells reach the party only; Cursna / Erase the same)
    if (not alliance and m.fix) then
        for _, s in ipairs(m.fix.f.spells) do
            if (s == 'Cure' or s == 'Curaga') then break; end
            if (can(sp, s, mp)) then return { spell = s, why = m.fix.f.name }; end
        end
    end
    local hpp = m.hpp or 1;
    local asleep = m.fix and m.fix.f.wake;
    if (hpp >= 0.85 and not asleep) then return nil; end
    -- the HP lost (HP / HP% gives the most); unknown: a middle tier
    local maxhp = (hpp > 0.01 and (m.hp or 0) > 0) and ((m.hp or 0) / hpp) or 0;
    local lost = (maxhp > 0) and (maxhp - (m.hp or 0)) or 400;
    -- two or more of the party under 75%: Curaga on this one (the party around them)
    if (not alliance and ctx and ctx.party) then
        local low = 0;
        for _, o in ipairs(ctx.party) do if (not o.away and not o.dead and (o.hpp or 1) < 0.75) then low = low + 1; end end
        if (low >= 2) then
            local pick;
            for _, c in ipairs(CURAGAS) do if (can(sp, c[1], mp)) then pick = c[1]; if (c[2] >= lost * 0.9) then break; end end end
            if (pick) then return { spell = pick, why = low .. ' low' }; end
        end
    end
    local pick;
    for _, c in ipairs(CURES) do
        if (can(sp, c[1], mp)) then pick = c[1]; if (c[2] >= lost * 0.95) then break; end end
    end
    if (pick) then return { spell = pick, why = asleep and 'Asleep' or (math.floor(lost + 0.5) .. ' HP') }; end
    return nil;
end

-- every spell that can go on this member, healing first (then the rest by name); alliance members: only spells that
-- reach the alliance (the resource's Targets bit 8: the Cures, Raises)
function Grp.casts(m, ctx, sp)
    sp = sp or castable();
    local mp = my_mp(ctx);
    local heal, rest = {}, {};
    local alliance = (m and (m.slot or 0) >= 6);
    local self = (m == nil or (m.slot or 0) == 0);
    for name, s in pairs(sp) do
        local t = num(s.targets);
        local ok;
        if (self) then ok = bit.band(t, 1) ~= 0;
        elseif (alliance) then ok = bit.band(t, 8) ~= 0;
        else ok = bit.band(t, 4) ~= 0; end
        -- (a Raise targets a KO member only; a Cure on a KO member is wasted)
        local fam = family(name);
        if (ok and m and m.dead and fam ~= 'Raise' and fam ~= 'Arise') then ok = false; end
        if (ok and m and not m.dead and (fam == 'Raise' or fam == 'Arise')) then ok = false; end
        if (ok) then
            local e = { spell = name, mp = num(s.mp), short = num(s.mp) > mp, index = s.index or s.id or 0 };
            if (HEALING[fam]) then heal[#heal + 1] = e; else rest[#rest + 1] = e; end
        end
    end
    table.sort(heal, function (a, b) return a.index < b.index; end);
    table.sort(rest, function (a, b) return a.spell < b.spell; end);
    return heal, rest;
end

Grp.sent = nil;   -- the last command sent (the previews read it)
function Grp.cast(m, spell)
    local cmd = ('/ma "%s" %s'):format(spell, token(m or {}));
    Grp.sent = cmd;
    G.cmd(cmd);
    return cmd;
end

-------------------------------------------------------------------------------- timers

-- base durations in seconds by spell name (then by family); gear and merits make most longer: shown with a "~"
local DUR = {
    Dia = 60, ['Dia II'] = 120, ['Dia III'] = 180, Diaga = 60, ['Diaga II'] = 120, Bio = 60, ['Bio II'] = 120, ['Bio III'] = 180,
    Slow = 180, ['Slow II'] = 180, Paralyze = 120, ['Paralyze II'] = 120, Silence = 120, Blind = 180, ['Blind II'] = 180,
    Gravity = 120, ['Gravity II'] = 120, Bind = 60, Sleep = 60, ['Sleep II'] = 90, Sleepga = 60, ['Sleepga II'] = 90,
    Repose = 90, Break = 30, Breakga = 30, Poison = 90, ['Poison II'] = 120, Poisonga = 90, Addle = 180, ['Addle II'] = 180,
    Distract = 120, ['Distract II'] = 120, ['Distract III'] = 120, Frazzle = 120, ['Frazzle II'] = 120, ['Frazzle III'] = 120,
    Inundation = 300, Burn = 90, Frost = 90, Choke = 90, Rasp = 90, Shock = 90, Drown = 90, Stun = 5,
    ['Foe Requiem'] = 64, ['Battlefield Elegy'] = 120, ['Carnage Elegy'] = 180, ['Foe Lullaby'] = 30, ['Horde Lullaby'] = 30,
    Haste = 180, ['Haste II'] = 180, Flurry = 180, ['Flurry II'] = 180, Refresh = 150, ['Refresh II'] = 150, ['Refresh III'] = 150,
    Regen = 75, Phalanx = 180, ['Phalanx II'] = 120, Blink = 300, Stoneskin = 300, Aquaveil = 600, Reraise = 3600,
    Sneak = 300, Invisible = 300, Deodorize = 300, Auspice = 180, Adloquium = 180, Embrava = 90,
};
local DUR_FAMILY = { Protect = 1800, Protectra = 1800, Shell = 1800, Shellra = 1800, Regen = 60, Boost = 300, Gain = 300,
    Ballad = 120, March = 120, Minuet = 120, Madrigal = 120, Minne = 120, Paeon = 120, Mambo = 120, Etude = 120, Carol = 120,
    Prelude = 120, Mazurka = 120, Threnody = 60, Requiem = 64, Storm = 180 };
local function duration(name)
    if (name == nil) then return nil; end
    if (DUR[name]) then return DUR[name]; end
    local fam = family(name);
    if (DUR_FAMILY[fam]) then return DUR_FAMILY[fam]; end
    for word, d in pairs(DUR_FAMILY) do if (name:find(word, 1, true)) then return d; end end
    if (name:find('^Bar')) then return 480; end
    return nil;
end
Grp.duration = duration;

-- [target sid] = { [key] = { id, name, t0, dur, approx, by } }
local T = {};
Grp.T = T;
local APPLY = { [230] = true, [236] = true, [237] = true, [266] = true, [268] = true, [271] = true, [277] = true };
local WEAR = { [204] = true, [206] = true };
local DEFEAT = { [6] = true, [20] = true, [97] = true, [113] = true, [406] = true, [605] = true, [646] = true };

local function ours(sid)
    if (sid == 0) then return false; end
    for _, m in ipairs(G.party()) do if (m.sid == sid) then return true; end end
    for _, p in ipairs(G.alliance()) do for _, m in ipairs(p) do if (m.sid == sid) then return true; end end end
    return false;
end

function Grp.timer_add(sid, key, name, secs, opts)
    if (sid == nil or key == nil or secs == nil) then return; end
    local t = T[sid] or {};
    T[sid] = t;
    t[key] = { id = (type(key) == 'number') and key or nil, name = name or ((type(key) ~= 'number') and tostring(key) or nil), t0 = now(), dur = secs,
        approx = opts and opts.approx or false, by = opts and opts.by or nil };
end
function Grp.timer_clear(sid, key)
    if (T[sid] == nil) then return; end
    if (key == nil) then T[sid] = nil; else T[sid][key] = nil; end
end

-- the action packet's targets and their effects (bit offsets as xi_ui_game.parse_action reads the first one)
function Grp.parse_targets(data)
    local bits = G.bits;
    local out = {};
    local n = bits(data, 72, 10);
    local pos = 150;
    local max = #data * 8;
    for _ = 1, math.min(n, 64) do
        if (pos + 36 > max) then break; end
        local t = { sid = bits(data, pos, 32), acts = {} };
        local na = bits(data, pos + 32, 4);
        pos = pos + 36;
        for _ = 1, na do
            if (pos + 87 > max) then break; end
            local a = { param = bits(data, pos + 27, 17), msg = bits(data, pos + 44, 10) };
            pos = pos + 85;
            if (bits(data, pos, 1) == 1) then pos = pos + 1 + 37; else pos = pos + 1; end   -- an added effect
            if (bits(data, pos, 1) == 1) then pos = pos + 1 + 34; else pos = pos + 1; end   -- a spike effect
            t.acts[#t.acts + 1] = a;
        end
        out[#out + 1] = t;
    end
    return out;
end

function Grp.on_packet(id, data)
    if (type(data) ~= 'string') then return; end
    if (id == 0x028 and #data >= 24) then
        local actor = G.bits(data, 40, 32);
        local cat = G.bits(data, 82, 4);
        if (cat ~= 4 or not ours(actor)) then return; end   -- (a spell finished, cast by the party or the alliance)
        local spell = G.bits(data, 86, 16);
        local name = G.spell_name(spell);
        local dur = duration(name);
        if (dur == nil) then return; end
        local who = G.name_by_sid(actor);
        for _, t in ipairs(Grp.parse_targets(data)) do
            for _, a in ipairs(t.acts) do
                if (APPLY[a.msg] and a.param > 0 and a.param < 1024) then
                    Grp.timer_add(t.sid, a.param, G.buff_name(a.param), dur, { approx = true, by = who });
                end
            end
        end
    elseif (id == 0x029 and #data >= 28) then
        local target = num(data:byte(9)) + num(data:byte(10)) * 256 + num(data:byte(11)) * 65536 + num(data:byte(12)) * 16777216;
        local p1 = num(data:byte(13)) + num(data:byte(14)) * 256;
        local msg = (num(data:byte(25)) + num(data:byte(26)) * 256) % 32768;
        if (WEAR[msg]) then Grp.timer_clear(target, p1);
        elseif (DEFEAT[msg]) then Grp.timer_clear(target); end
    end
end

-- a target's timers, soonest first (gone ones dropped); keep (a set of status ids it shows now): others dropped after 3 s
function Grp.timers(sid, keep)
    local t = T[sid];
    local out = {};
    if (t == nil) then return out; end
    local tn = now();
    for key, e in pairs(t) do
        local left = e.dur - (tn - e.t0);
        if (left < -2 or (keep and e.id and not keep[e.id] and tn - e.t0 > 3)) then t[key] = nil;
        else out[#out + 1] = { id = e.id, key = key, name = e.name, left = math.max(0, left), approx = e.approx, by = e.by }; end
    end
    if (next(t) == nil) then T[sid] = nil; end
    table.sort(out, function (a, b) return a.left < b.left; end);
    return out;
end

-------------------------------------------------------------------------------- frames

local function buff_list(m, ids, real, timers)
    local out, have = {}, {};
    for _, b in ipairs(real or {}) do
        out[#out + 1] = { id = b.id, debuff = b.debuff, secs = b.secs };
        have[b.id] = true;
    end
    for _, id in ipairs(ids or {}) do
        if (not have[id]) then out[#out + 1] = { id = id, debuff = G.DEBUFF[id] == true }; have[id] = true; end
    end
    -- the tracked timers lend their time to an icon of the same status (a member's icons carry none)
    local by = {};
    for _, t in ipairs(timers or {}) do if (t.id) then by[t.id] = t; end end
    for _, b in ipairs(out) do
        local t = by[b.id];
        if (b.secs == nil and t) then b.secs, b.approx = math.floor(t.left + 0.5), true; end
    end
    -- an alliance member's buffs are never sent: what the party put on them, from the timers
    if (ids == nil and real == nil) then
        for _, t in ipairs(timers or {}) do if (t.id and not have[t.id]) then out[#out + 1] = { id = t.id, debuff = G.DEBUFF[t.id] == true, secs = math.floor(t.left + 0.5), approx = true }; end end
    end
    table.sort(out, function (a, b)
        if (a.debuff ~= b.debuff) then return a.debuff; end
        local fa, fb = FIX_OF[a.id], FIX_OF[b.id];
        if ((fa ~= nil) ~= (fb ~= nil)) then return fa ~= nil; end
        if (fa and fb and fa.rank ~= fb.rank) then return fa.rank < fb.rank; end
        return (a.secs or 1e9) < (b.secs or 1e9);
    end);
    -- the worst debuff a spell lifts
    for _, b in ipairs(out) do
        local f = FIX_OF[b.id];
        if (f and (m.fix == nil or f.rank < m.fix.rank)) then m.fix = { rank = f.rank, f = f.f, id = b.id }; end
    end
    return out;
end

-- the frames: the party (you first), then the alliance's two other parties; each member with buffs, KO, fix and sug
function Grp.frames(ctx)
    local party = (ctx and ctx.party) or G.party();
    local ally = (ctx and ctx.ally) or G.alliance();
    local okb, pb = pcall(G.party_buffs);
    if (not okb or type(pb) ~= 'table') then pb = {}; end
    local mine = (ctx and ctx.buffs) or G.my_buffs();
    local sp = castable();
    local groups = { { label = 'Party', members = {} } };
    local function dress(m, ids, real)
        local c = {};
        for k, v in pairs(m) do c[k] = v; end
        c.dead = (num(m.hp) == 0 and num(m.hpp) == 0 and not m.away);
        c.fix = nil;
        local keep;
        if (ids) then keep = {}; for _, i in ipairs(ids) do keep[i] = true; end end
        if (real) then keep = {}; for _, b in ipairs(real) do keep[b.id] = true; end end
        c.buffs = buff_list(c, ids, real, Grp.timers(m.sid, keep));
        return c;
    end
    for i, m in ipairs(party) do
        local c = (i == 1) and dress(m, nil, mine) or dress(m, pb[m.sid] or {}, nil);
        groups[1].members[#groups[1].members + 1] = c;
    end
    for k, p in ipairs(ally or {}) do
        if (#p > 0) then
            local g = { label = 'Alliance ' .. k, members = {} };
            for _, m in ipairs(p) do g.members[#g.members + 1] = dress(m, nil, nil); end
            groups[#groups + 1] = g;
        end
    end
    local pctx = { party = groups[1].members };
    for _, g in ipairs(groups) do for _, m in ipairs(g.members) do m.sug = Grp.suggest(m, pctx, sp); end end
    Grp.can_heal = (sp.Cure ~= nil or sp['Cure II'] ~= nil or sp.Curaga ~= nil);
    return groups;
end

-- the frames, at most every 0.2 s (the HUD asks every frame)
local fc, fc_at = nil, -1;
function Grp.frames_cached(ctx)
    local t = now();
    if (fc ~= nil and t - fc_at >= 0 and t - fc_at < 0.2) then return fc; end
    fc, fc_at = Grp.frames(ctx), t;
    return fc;
end
function Grp.invalidate() fc = nil; end

-------------------------------------------------------------------------------- treasure

local function have_item(id)
    for _, b in ipairs(G.bags()) do
        for _, e in ipairs(G.bag_items(b.id)) do if (e.id == id) then return true; end end
    end
    return false;
end

function Grp.pool()
    local out = {};
    local tnow = os.time();
    for _, p in ipairs(G.treasure()) do
        local r = G.item(p.id);
        local rf = r and num(r.Flags) or 0;
        local rare = math.floor(rf / 0x8000) % 2 == 1;
        local e = { i = p.i, id = p.id, name = p.name, count = p.count, lot = p.lot, win_lot = p.win_lot, winner = p.winner,
            rare = rare, ex = math.floor(rf / 0x4000) % 2 == 1 };
        if (p.lot == 0xFFFF) then e.mine = 'pass'; elseif (p.lot > 0 and p.lot <= 999) then e.mine = 'lot'; end
        if (p.drop and p.drop > 1000000000 and p.drop <= tnow + 60) then e.left = math.max(0, p.drop + 300 - tnow); end
        if (rare) then local ok, h = pcall(have_item, p.id); e.rare_have = ok and h or false; end
        out[#out + 1] = e;
    end
    return out;
end

-- (r17h) Lot and Pass are the one exception to "Full UI sends no packets" (Onzozo's yes, as sellband): the client's own
-- 0x041 / 0x042, built and sent only in xi_pg_treasure (P.send, the one call site tools/fullui_preview/check_no_packets.sh
-- allows). Here: which slot may be sent. Only a slot the pool holds now (memory), not already passed (Pass) or lotted /
-- a Rare you have (Lot); one send per slot and kind in 2 s; never retried. Grp.sender: the page's P.send (nil: nothing)
Grp.LOT_HINT = 'Lot and pass in the game\'s treasure menu for now';
Grp.sender = nil;
local sent_at = {};
local function send(kind, slot)
    if (type(slot) ~= 'number' or slot < 0 or slot > 9 or slot % 1 ~= 0) then return false; end
    local e = nil;
    for _, p in ipairs(Grp.pool()) do if (p.i == slot) then e = p; end end
    if (e == nil or not e.id or e.id == 0) then return false; end   -- (nothing in that slot now)
    if (kind == 'pass' and e.mine == 'pass') then return false; end
    if (kind == 'lot' and (e.mine ~= nil or e.rare_have)) then return false; end
    local k = kind .. slot;
    if (sent_at[k] and now() - sent_at[k] < 2) then return false; end
    if (type(Grp.sender) ~= 'function') then Grp.last_refused = { kind = kind, slot = slot }; return false; end
    sent_at[k] = now();
    Grp.last_packet = { kind = kind, slot = slot, at = now() };   -- (r17j-items: the Items page keeps 0.5 s after it)
    local ok, r = pcall(Grp.sender, kind, slot);
    return ok and r == true;
end
function Grp.lot(i) return send('lot', i); end
function Grp.pass(i) return send('pass', i); end
-- (r17k) Lot all / Pass all: the first slot now, the rest queued (Grp.queue) and sent one at a time by Grp.tick, each
-- after the one sender's shared 0.5 s gap (xi_ui_send S.GAP); every queued slot is checked again when its turn comes.
-- Returns how many slots will be sent. Never retried: a refused slot is dropped.
Grp.queue = {};
Grp.QGAP = 0.5;
local q_at = nil;
function Grp.tick()
    local q = Grp.queue;
    if (#q == 0) then return; end
    if (q_at and now() - q_at < Grp.QGAP) then return; end
    local it = table.remove(q, 1);
    q_at = now();
    send(it.kind, it.slot);
end
local function all(kind, want)
    local slots = {};
    for _, e in ipairs(Grp.pool()) do if (want(e)) then slots[#slots + 1] = e.i; end end
    if (#slots == 0) then return 0; end
    if (not send(kind, slots[1])) then return 0; end
    q_at = now();
    Grp.queue = {};
    for k = 2, #slots do Grp.queue[#Grp.queue + 1] = { kind = kind, slot = slots[k] }; end
    return #slots;
end
function Grp.lot_all() return all('lot', function (e) return e.mine == nil and not e.rare_have; end); end
function Grp.pass_all() return all('pass', function (e) return e.mine ~= 'pass'; end); end

-------------------------------------------------------------------------------- phrases

-- (1211d polish, Onzozo: the "Pulling <t>" leftover) the old default "Pulling <t>" (a raw <t> on a chip) is gone, also
-- from a list saved with it (/fullui phrase add copied the defaults into the saved list)
Grp.PHRASES = { 'Ready', 'Wait a moment', 'Need MP', 'Back in a minute', 'Opening skillchain', 'Magic burst now',
    'Help!', 'Thanks!', 'Good job, everyone' };
Grp.GONE = { ['Pulling <t>'] = true };
function Grp.phrases(cfg)
    if (cfg and type(cfg.phrases) == 'table' and #cfg.phrases > 0) then
        local out = {};
        for _, p in ipairs(cfg.phrases) do if (not Grp.GONE[p]) then out[#out + 1] = p; end end
        if (#out > 0) then return out; end
    end
    return Grp.PHRASES;
end
function Grp.say(text)
    local cmd = '/p ' .. tostring(text or '');
    Grp.sent = cmd;
    G.cmd(cmd);
    return cmd;
end

return Grp;
