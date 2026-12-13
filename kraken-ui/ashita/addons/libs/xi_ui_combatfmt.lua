--[[ xi_ui_combatfmt.lua (12-11e stacks, Onzozo: "like the combat text, maybe we can truncate that to be like character first 2
letters or first 3 letters, and then an icon or emoji or something that notates a hit or a miss, and then the number.
So it's smaller but more interesting.")

ONE formatter for every line the floating combat column shows. A line is read against Cf.CATS, the game's own battle
message templates (the client's English battle messages, by their message ids), most specific first; each category
says what happened (its event) and which words are the actor, the target, the number and the skill. The event picks
the compact form, so every category has one by construction:

    Rin <sword> 312             a hit (the number white; red when it lands on you or your party)
    Rin <burst> 1,204           a critical hit (a bigger, brighter mark, the number gold)
    Rin <x>                     a miss (a weapon skill's miss: its name after the mark)
    Kai <spark> Thu4 2,210      magic damage: the spark tinted by the spell's element
    Rin <star> Ramp 1,204       a weapon skill or ability: its name shortened
    Kai + Cur3 412 > Tor        a heal, green (the target shown: it is not the current target)
    SC <link> Frag 1,650        a skillchain; MB: a magic burst
    Rin <skull> AT              a defeat;  <up> 312 EXP, a drop, gil, an effect on / off
    The actor's name cut to cfg.log_actor letters (2, 3 or 0 = full; enemies "Apex Toad" -> "ApT"), coloured by who
    acts: you, your party, your pet, an enemy, anyone else. The target only when it is not the current target.

Anything no category reads falls back to its plain text, cut to fit by the drawer: a line is never dropped.
Pure: no drawing, no game state. Cf.parse(text) -> p; Cf.compact(p, who, C) -> pieces { { t = 'text'|'glyph', ... } }.
The marks are the float icons lane's painted icons (xi_ui_floaticons, Cf.FI: a piece's .fi) while cfg.float_icons is
on, else drawn ones (xi_ui_ios K.glyph: fx_hit, fx_crit, fx_miss, fx_spark, fx_ws, fx_heal, fx_kill ...); never system
emoji: the game's font has none. --]]
local Cf = {};

-------------------------------------------------------------------------------- the categories

-- { id, game message ids (for the reader), pattern, fields (in capture order), event, extra }
-- fields: a actor, t target, n number, s skill (spell, weapon skill, ability), u unit (exp), i item
Cf.CATS = {
    { 'skillchain', '288-301,767-768', '^Skillchain: (%a+)%.%s*(.-) takes (%d+) points? of damage', { 's', 't', 'n' }, 'sc' },
    { 'sc_heal', '385-398,769-770', '^Skillchain: (%a+)%.%s*(.-) recovers (%d+) hit points', { 's', 't', 'n' }, 'sc', { heal = true } },
    { 'spikes', '44', '^(.-)\'s spikes deal (%d+) points? of damage to (.-)$', { 'a', 'n', 't' }, 'hit', { how = 'spikes' } },
    { 'retaliate', '536', '^(.-) retaliates%.%s*(.-) takes (%d+) points? of damage', { 'a', 't', 'n' }, 'hit', { counter = true } },
    { 'counter_shadow', '14', '^(.-)\'s attack is countered by (.-)%.%s*(%d+) of .-\'s shadows? absorbs?', { 't', 'a', 'n' }, 'shadow' },
    { 'parry', '70', '^(.-) parries (.-)\'s attack', { 't', 'a' }, 'evade', { how = 'parry' } },
    { 'intimidated', '106', '^(.-) is intimidated by (.-)\'s presence', { 'a', 't' }, 'evade', { how = 'intim' } },
    { 'ready', '43,326', '^(.-) readies (.-)$', { 'a', 's' }, 'cast', { ready = true } },
    { 'mb_spell', '252', '^(.-) casts (.-)%.%s*Magic Burst! (.-) takes (%d+) points? of damage', { 'a', 's', 't', 'n' }, 'mb' },
    { 'mb_drain', '274,748,803', '^(.-) %a+s (.-)%.%s*Magic Burst! (%d+) [HM]P drained from (.-)$', { 'a', 's', 'n', 't' }, 'mb' },
    { 'mb_skill', '747', '^(.-) uses (.-)%.%s*Magic Burst! (.-) takes (%d+) points? of damage', { 'a', 's', 't', 'n' }, 'mb' },
    { 'ranged_crit', '353', '^(.-)\'s ranged attack scores a critical hit!%s*(.-) takes (%d+) points? of damage', { 'a', 't', 'n' }, 'crit', { ranged = true } },
    { 'crit', '67', '^(.-) scores a critical hit!%s*(.-) takes (%d+) points? of damage', { 'a', 't', 'n' }, 'crit' },
    { 'ranged_square', '576', '^(.-)\'s ranged attack hits (.-) squarely for (%d+) points? of damage', { 'a', 't', 'n' }, 'hit', { ranged = true } },
    { 'ranged_true', '577', '^(.-)\'s ranged attack strikes true, pummeling (.-) for (%d+) points? of damage', { 'a', 't', 'n' }, 'hit', { ranged = true } },
    { 'ranged_hit', '352', '^(.-)\'s ranged attack hits (.-) for (%d+) points? of damage', { 'a', 't', 'n' }, 'hit', { ranged = true } },
    { 'ranged_miss', '354', '^(.-)\'s ranged attack misses', { 'a' }, 'miss', { ranged = true } },
    { 'counter', '33', '^(.-)\'s attack is countered by (.-)%.%s*(.-) takes (%d+) points? of damage', { 't', 'a', 'x', 'n' }, 'hit', { counter = true } },
    { 'hit', '1', '^(.-) hits (.-) for (%d+) points? of damage', { 'a', 't', 'n' }, 'hit' },
    { 'skill_miss', '188,158', '^(.-) uses (.-), but misses (.-)$', { 'a', 's', 't' }, 'miss', { skill = true } },
    { 'spell_dmg', '2,264', '^(.-) casts (.-)%.%s*(.-) takes (%d+) points? of damage', { 'a', 's', 't', 'n' }, 'spell' },
    { 'spell_heal', '7,24', '^(.-) casts (.-)%.%s*(.-) recovers (%d+) HP', { 'a', 's', 't', 'n' }, 'heal' },
    { 'spell_mp', '25,224', '^(.-) casts (.-)%.%s*(.-) recovers (%d+) MP', { 'a', 's', 't', 'n' }, 'heal', { mp = true } },
    { 'spell_drain', '227,228', '^(.-) casts (.-)%.%s*(%d+) [HM]P drained from (.-)$', { 'a', 's', 'n', 't' }, 'spell' },
    { 'spell_resist', '85,284', '^(.-) casts (.-)%.%s*(.-) resists the spell', { 'a', 's', 't' }, 'resist' },
    { 'spell_noeffect', '75', '^(.-)\'s (.-) has no effect on (.-)$', { 'a', 's', 't' }, 'resist' },
    { 'skill_resisted', '197', '^(.-) uses (.-), but (.-) resists%.%s*.- takes (%d+) points? of damage', { 'a', 's', 't', 'n' }, 'ws' },
    { 'skill_noeffect', '189', '^(.-) uses (.-)%.%s*No effect on (.-)$', { 'a', 's', 't' }, 'resist', { skill = true } },
    { 'skill_dmg', '185,110,317,522', '^(.-) uses (.-)%.%s*(.-) takes (%d+) points? of damage', { 'a', 's', 't', 'n' }, 'ws' },
    { 'skill_heal', '102,103,238', '^(.-) uses (.-)%.%s*(.-) recovers (%d+) HP', { 'a', 's', 't', 'n' }, 'heal', { skill = true } },
    { 'skill_drain', '187', '^(.-) uses (.-)%.%s*(%d+) HP drained from (.-)$', { 'a', 's', 'n', 't' }, 'ws' },
    { 'start_cast', '3,327', '^(.-) starts casting (.-) on (.-)$', { 'a', 's', 't' }, 'cast' },
    { 'start_cast_self', '3', '^(.-) starts casting (.-)$', { 'a', 's' }, 'cast' },
    { 'interrupt', '16', '^(.-)\'s casting is interrupted', { 'a' }, 'interrupt' },
    { 'skill_other', '100,101,...', '^(.-) uses (.-)%.%s*(.+)$', { 'a', 's', 'x' }, 'ability' },
    { 'spell_other', '230,236,...', '^(.-) casts (.-)%.%s*(.+)$', { 'a', 's', 'x' }, 'spell_fx' },
    { 'skill', '100', '^(.-) uses (.-)$', { 'a', 's' }, 'ability' },
    { 'addl_dmg', '163,229', '^Additional effect: (%d+) points? of damage', { 'n' }, 'spell', { addl = true } },
    { 'aoe_dmg', '264', '^(.-) takes (%d+) points? of damage', { 't', 'n' }, 'hit', { aoe = true } },
    { 'recover', '24,263', '^(.-) recovers (%d+) HP', { 't', 'n' }, 'heal' },
    { 'shadow', '31', '^(%d+) of (.-)\'s shadows? absorbs? the damage', { 'n', 't' }, 'shadow' },
    { 'dodge', '32', '^(.-) dodges the attack', { 't' }, 'evade' },
    { 'anticipate', '30', '^(.-) anticipates the attack', { 't' }, 'evade' },
    { 'evades', '282', '^(.-) evades$', { 't' }, 'evade' },
    { 'miss', '15,63', '^(.-) misses (.-)$', { 'a', 't' }, 'miss' },
    { 'defeat', '6,646', '^(.-) defeats (.-)$', { 'a', 't' }, 'kill' },
    { 'defeated_by', '97', '^(.-) was defeated by (.-)$', { 't', 'a' }, 'kill' },
    { 'falls', '20', '^(.-) falls to the ground', { 't' }, 'kill' },
    { 'exp', '8,105,253,718,719', '^(.-) gains? ([%d,]+) (%a+) points?', { 'a', 'n', 'u' }, 'exp' },
    { 'find', '...', '^You find (.-) on (.-)$', { 'i', 't' }, 'drop' },
    { 'gil', '565', '^(.-) obtains? ([%d,]+) gil', { 'a', 'n' }, 'gil' },
    { 'obtain', '...', '^(.-) obtains? (.-)$', { 'a', 'i' }, 'drop' },
    { 'effect_on', '186,194,203,205,230,266', '^(.-) gains the effect of (.-)$', { 'a', 's' }, 'buff_on' },
    { 'effect_on2', '...', '^(.-) receives the effect of (.-)$', { 'a', 's' }, 'buff_on' },
    { 'effect_off', '204,206', '^(.-)\'s (.-) effect wears off', { 'a', 's' }, 'buff_off' },
    { 'effect_off2', '...', '^(.-) is no longer (.-)$', { 'a', 's' }, 'buff_off' },
};

-- every event's compact form exists (check_combatfmt walks Cf.CATS against this)
Cf.EVENTS = { sc = true, mb = true, crit = true, hit = true, miss = true, spell = true, heal = true, resist = true, ws = true,
    cast = true, interrupt = true, ability = true, spell_fx = true, shadow = true, evade = true, kill = true, exp = true,
    drop = true, gil = true, buff_on = true, buff_off = true, other = true };

local function strip_the(s) return ((s or ''):gsub('^[Tt]he ', '')); end
local function num(s) return tonumber(((s or ''):gsub(',', ''))); end

-- a line -> { cat, ev, a, t, n, s, u, i, x, crit, ranged, skill, ... , text }. Never nil: 'other' with the text
function Cf.parse(text)
    local t = tostring(text or ''):gsub('%s+$', ''):gsub('^%s+', '');
    local body = t:gsub('[%.!]$', '');
    for _, c in ipairs(Cf.CATS) do
        local caps = { body:match(c[3]) };
        if (#caps > 0 and caps[1] ~= nil) then
            local p = { cat = c[1], ev = c[5], text = t };
            for k, f in ipairs(c[4]) do
                local v = caps[k];
                if (f == 'n') then p.n = num(v);
                elseif (f == 'a' or f == 't') then p[f] = strip_the(v);
                else p[f] = v; end
            end
            for k, v in pairs(c[6] or {}) do p[k] = v; end
            return p;
        end
    end
    return { cat = 'other', ev = 'other', text = t };
end

-------------------------------------------------------------------------------- shortening

local ROMAN = { I = '1', II = '2', III = '3', IV = '4', V = '5', VI = '6', VII = '7', VIII = '8' };

-- an actor's name: n letters (2 or 3; 0 or nil = the whole name). One word: its first n letters ("Rinna" -> "Rin");
-- more (a monster, "Apex Toad"): the first's first n-1 and the last's initial ("ApT", n 2: "AT")
function Cf.actor(name, n)
    name = strip_the(name);
    n = tonumber(n) or 3;
    if (n <= 0 or name == '') then return name; end
    local words = {};
    for w in name:gmatch('[^%s]+') do words[#words + 1] = w; end
    if (#words <= 1) then return name:sub(1, n); end
    local last = words[#words];
    local first = words[1]:sub(1, math.max(1, n - 1));
    return first .. last:sub(1, 1):upper();
end

-- a skill's name: one word its first 4 letters ("Rampage" -> "Ramp"); more: the first's 3 and each later capitalised
-- word's initial ("Savage Blade" -> "SavB"); a tier's numeral in digits ("Thunder IV" -> "Thu4", "Cure III" -> "Cur3")
function Cf.skill(name)
    name = tostring(name or ''):gsub('^[Tt]he ', '');
    local words = {};
    for w in name:gmatch('[^%s]+') do words[#words + 1] = w; end
    if (#words == 0) then return ''; end
    local tier = ROMAN[words[#words]];
    if (tier) then table.remove(words); end
    local out;
    if (#words == 1) then out = words[1]:sub(1, tier and 3 or 4);
    else
        out = (words[1] or ''):sub(1, 3);
        for i = 2, #words do local c = words[i]:sub(1, 1); if (c:match('%u')) then out = out .. c; end end
    end
    return out .. (tier or '');
end

-- a spell's element by its name (the tier and the -ga / -ja / -ra endings dropped)
local EL = {
    Fire = 'fire', Fira = 'fire', Firaga = 'fire', Firaja = 'fire', Flare = 'fire', Katon = 'fire', Pyrohelix = 'fire', Burn = 'fire',
    Blizzard = 'ice', Blizzaga = 'ice', Blizzaja = 'ice', Freeze = 'ice', Hyoton = 'ice', Cryohelix = 'ice', Frost = 'ice', Blizzara = 'ice',
    Aero = 'wind', Aeroga = 'wind', Aeroja = 'wind', Tornado = 'wind', Huton = 'wind', Anemohelix = 'wind', Choke = 'wind', Aerora = 'wind',
    Stone = 'earth', Stonega = 'earth', Stoneja = 'earth', Quake = 'earth', Doton = 'earth', Geohelix = 'earth', Rasp = 'earth', Stonera = 'earth',
    Thunder = 'thunder', Thundaga = 'thunder', Thundaja = 'thunder', Burst = 'thunder', Raiton = 'thunder', Ionohelix = 'thunder', Shock = 'thunder', Thundara = 'thunder',
    Water = 'water', Waterga = 'water', Waterja = 'water', Flood = 'water', Suiton = 'water', Hydrohelix = 'water', Drown = 'water', Watera = 'water',
    Banish = 'light', Banishga = 'light', Holy = 'light', Luminohelix = 'light', Flash = 'light',
    Bio = 'dark', Drain = 'dark', Aspir = 'dark', Noctohelix = 'dark', Comet = 'dark', Dia = 'light', Kaustra = 'dark', Death = 'dark',
};
function Cf.element(spell)
    local w = tostring(spell or ''):match('^(%a+)');
    return w and EL[w] or nil;
end
-- the element's colour key in K.C (the theme's own colours)
Cf.EL_COL = { fire = 'red', ice = 'teal', wind = 'green', earth = 'yellow', thunder = 'purple', water = 'tint', light = 'label', dark = 'indigo' };

local function fmt(n)
    if (n == nil) then return ''; end
    local s = tostring(math.floor(n));
    local out = s:reverse():gsub('(%d%d%d)', '%1,'):reverse();
    return (out:gsub('^,', ''));
end
Cf.fmt = fmt;

-------------------------------------------------------------------------------- the compact form

-- a drawn mark -> its painted icon's category (xi_ui_floaticons Fi.CAT); nil: always the drawn one (the target's arrow)
Cf.FI = { fx_hit = 'hit', fx_arrow = 'hit', fx_crit = 'crit', fx_miss = 'miss', fx_spark = 'magic', fx_ws = 'ws',
    fx_heal = 'heal', fx_chain = 'skillchain', fx_kill = 'defeat', fx_up = 'status_on', fx_down = 'status_off',
    fx_drop = 'item', fx_shadow = 'guard' };

-- who: { me = name, party = { [name] = true }, pet = name, target = name (the current target), n = 2|3|0 }
-- the side of a name: 'me' | 'party' | 'pet' | 'enemy' | 'other'
function Cf.side(name, who)
    if (name == nil or name == '') then return 'other'; end
    who = who or {};
    if (name == 'You' or name == who.me) then return 'me'; end
    if (who.pet and name == who.pet) then return 'pet'; end
    if (who.party and who.party[name]) then return 'party'; end
    if (who.target and name == who.target) then return 'enemy'; end
    if (who.enemies and who.enemies[name]) then return 'enemy'; end
    -- a monster's name has a space or starts with "the" in the line; a player's is one capitalised word
    if (name:find(' ', 1, true)) then return 'enemy'; end
    return 'other';
end
local SIDE_COL = { me = 'tint', party = 'teal', pet = 'pink', enemy = 'orange', other = 'label2' };
Cf.SIDE_COL = SIDE_COL;

local function ours(side) return side == 'me' or side == 'party' or side == 'pet'; end

-- p (Cf.parse) -> pieces: { t = 'text', s, col, weight } | { t = 'glyph', g, col, big }; and the row's kind colour.
-- C: the colours (K.C). The number's colour: dealt white, a crit gold, taken by you or the party red, a heal green, magic
-- its element's colour; the actor's: who acts
function Cf.compact(p, who, C)
    who = who or {};
    local n = who.n;
    if (n == nil) then n = 3; end
    local out = {};
    local function text(s, col, w) if (s and s ~= '') then out[#out + 1] = { t = 'text', s = s, col = col, weight = w }; end end
    -- (the float icons lane) each mark's painted icon (xi_ui_floaticons' category): drawn instead of the line glyph
    -- while cfg.float_icons is on and the picture loads; the drawn glyph is the fallback
    local function glyph(g, col, big, fi) out[#out + 1] = { t = 'glyph', g = g, col = col, big = big, fi = fi or Cf.FI[g] }; end
    local aside = Cf.side(p.a, who);
    local tside = Cf.side(p.t, who);
    -- (the packet path) a server id says which names are monsters: a one-word monster ("Tiamat") is an enemy too
    if (p.a_mob and aside == 'other') then aside = 'enemy'; end
    if (p.t_mob and tside == 'other') then tside = 'enemy'; end
    local function actor() if (p.a and p.a ~= '') then text(Cf.actor(p.a, n), C[SIDE_COL[aside]] or C.label, 'semibold'); end end
    -- the target: only when it is not the current target (and not the actor itself)
    local function target()
        if (p.t and p.t ~= '' and p.t ~= who.target and p.t ~= p.a) then
            glyph('fx_to', C.label3);
            text(Cf.actor(p.t, n), C[SIDE_COL[tside]] or C.label2);
        end
    end
    local taken = ours(tside) and not ours(aside);
    local ev = p.ev;
    local kc = C.label2;
    if (ev == 'hit' or ev == 'crit') then
        actor();
        if (ev == 'crit') then glyph('fx_crit', C.yellow, true); else glyph(p.ranged and 'fx_arrow' or 'fx_hit', taken and C.red or C.label2); end
        text(fmt(p.n), taken and C.red or ((ev == 'crit') and C.yellow or C.label), 'semibold');
        if (p.kick) then text('kick', C.label3); elseif (p.how) then text(p.how, C.label3); elseif (p.counter) then text('ctr', C.label3); end
        target();
        kc = taken and C.red or ((ev == 'crit') and C.yellow or C.orange);
    elseif (ev == 'miss') then
        actor();
        glyph('fx_miss', C.label3);
        if (p.skill and p.s) then text(Cf.skill(p.s), C.label2); end
        target();
        kc = C.label3;
    elseif (ev == 'evade') then
        text(Cf.actor(p.t, n), C[SIDE_COL[tside]] or C.label2, 'semibold');
        glyph('fx_miss', C.label3, nil, 'guard');
        text(p.how or 'evade', C.label3);
        kc = C.label3;
    elseif (ev == 'shadow') then
        text(Cf.actor(p.t, n), C[SIDE_COL[tside]] or C.label2, 'semibold');
        glyph('fx_shadow', C.label2);
        text('-' .. fmt(p.n), C.label2);
        kc = C.label3;
    elseif (ev == 'spell' or ev == 'mb') then
        actor();
        local el = Cf.element(p.s);
        local ec = (el and C[Cf.EL_COL[el]]) or C.purple;
        glyph('fx_spark', ec, ev == 'mb', (ev == 'mb') and 'burst' or 'magic');
        if (ev == 'mb') then text('MB', C.purple, 'semibold'); end
        if (p.s) then text(Cf.skill(p.s), C.label2); end
        text(fmt(p.n), taken and C.red or ec, 'semibold');
        target();
        kc = taken and C.red or ec;
    elseif (ev == 'heal') then
        actor();
        glyph('fx_heal', p.mp and C.tint or C.green);
        if (p.s) then text(Cf.skill(p.s), C.label2); end
        text(fmt(p.n), p.mp and C.tint or C.green, 'semibold');
        target();
        kc = C.green;
    elseif (ev == 'ws') then
        actor();
        glyph('fx_ws', taken and C.red or C.orange);
        if (p.s) then text(Cf.skill(p.s), C.label2); end
        text(fmt(p.n), taken and C.red or C.label, 'semibold');
        target();
        kc = taken and C.red or C.orange;
    elseif (ev == 'sc') then
        text('SC', C.purple, 'semibold');
        glyph('fx_chain', C.purple);
        text(Cf.skill(p.s), C.purple);
        text(fmt(p.n), p.heal and C.green or C.label, 'semibold');
        target();
        kc = C.purple;
    elseif (ev == 'resist') then
        actor();
        glyph('fx_spark', C.label3, nil, 'guard');
        if (p.s) then text(Cf.skill(p.s), C.label2); end
        text('resist', C.label3);
        target();
        kc = C.label3;
    elseif (ev == 'cast') then
        actor();
        glyph('fx_spark', C.label3);
        text(Cf.skill(p.s) .. '...', C.label2);
        target();
        kc = C.label3;
    elseif (ev == 'interrupt') then
        actor();
        glyph('fx_miss', C.label3);
        text('cast', C.label3);
        kc = C.label3;
    elseif (ev == 'ability' or ev == 'spell_fx') then
        actor();
        glyph((ev == 'spell_fx') and 'fx_spark' or 'fx_ws', C.label2);
        text(Cf.skill(p.s), C.label2);
        target();
        kc = C.label2;
    elseif (ev == 'kill') then
        actor();
        glyph('fx_kill', C.yellow);
        if (p.t and p.t ~= p.a) then text(Cf.actor(p.t, n), C[SIDE_COL[tside]] or C.label2); end
        kc = C.yellow;
    elseif (ev == 'exp') then
        actor();
        local u = tostring(p.u or ''):lower();
        glyph('fx_up', C.teal, nil, (u == 'capacity') and 'cp' or ((u == 'limit') and 'limit' or 'exp'));
        text(fmt(p.n), C.teal, 'semibold');
        text((u == 'capacity') and 'CP' or ((u == 'limit') and 'LP' or 'EXP'), C.label2);
        kc = C.teal;
    elseif (ev == 'drop') then
        if (p.a) then actor(); end
        glyph('fx_drop', C.yellow);
        text((tostring(p.i or ''):gsub('^an? ', ''):gsub('^the ', '')), C.label);
        kc = C.yellow;
    elseif (ev == 'gil') then
        actor();
        glyph('fx_drop', C.yellow, nil, 'gil');
        text(fmt(p.n) .. 'g', C.yellow, 'semibold');
        kc = C.yellow;
    elseif (ev == 'buff_on' or ev == 'buff_off') then
        actor();
        glyph((ev == 'buff_on') and 'fx_up' or 'fx_down', (ev == 'buff_on') and C.green or C.label3, nil, (ev == 'buff_on') and 'status_on' or 'status_off');
        text(p.s, (ev == 'buff_on') and C.label or C.label3);
        kc = C.label3;
    else
        -- the fallback: the line as it came (the drawer fits it to the room); never dropped
        text(p.text or '', C.label2);
        kc = C.label3;
    end
    return out, kc;
end

-- the pieces' widths (tw(s, size, weight) -> pt; a glyph is size + 2 wide, a big one size + 5) and their sum (gap between)
function Cf.measure(pieces, size, tw, gap)
    gap = gap or 4;
    local total = 0;
    for k, pc in ipairs(pieces) do
        if (pc.t == 'glyph') then pc.w = size + (pc.big and 5 or 2);
        elseif (pc.t == 'icon') then pc.w = size + 3 + (pc.letter and (tw(pc.letter, size - 2, 'bold') + 1) or 0);   -- (hot-chat icons) a member's job / portrait
        else pc.w = tw(pc.s, size, pc.weight); end
        total = total + pc.w + ((k < #pieces) and gap or 0);
    end
    return total;
end

-------------------------------------------------------------------------------- the packet path (12-11e cpk)
--[[ (Onzozo: "right by construction") The combat column's rows from the game's action packet (0x028, read by the shared
parser xi_action: fullui.lua feeds every one), not from its English: the category says what was done, each result's
message id what came of it, the ids name who and with what.

The message ids: Windower's resources, resources_data/action_messages.lua (github.com/Windower/Resources), the client's
own battle-message table by id; each id's English is quoted beside it. 'status': a status gained (its line says
"gains / receives the effect of"): no row, by design: xi_ui_log sends those lines to the system list (L.kind), so the
packet path leaves them to their line. LandSandBoat sends the same ids (its
xi.msg.basic). An id not in Cf.MSG makes no row: the game's own line for it is not deduplicated, so it shows through the
text path (Cf.parse, or shortened), and the id is logged to fullui.log once (Cf.note).

Cf.from_record(rec, R) -> rows (p, the shape Cf.parse gives, plus pkt = true, mid, cat_id), misses { 'c4:m999', ... }
    R: resolvers { name(id, index), spell(id), ws(id), ability(id), mob(id), pet(id), item(id) } -> name or nil
Cf.text(p) -> the line the game prints for p (the row's e.text: search, the log page, the burst check read it)
Cf.match(q, p) -> a text line's parse q is the packet row p's own line;  Cf.dedupe(window) -> D (D.packet, D.text) --]]

-- id -> { event, extras }. n: the result's damage field (a count of shadows for 31; the add effect's param for 163)
Cf.MSG = {
    [1] = { 'hit' },                                   -- ${actor} hits ${target} for ${number} points of damage.
    [67] = { 'crit' },                                 -- ${actor} scores a critical hit! ${target} takes ...
    [15] = { 'miss' },                                 -- ${actor} misses ${target}.
    [31] = { 'shadow' },                               -- ${number} of ${target}'s shadows absorbs the damage ...
    [14] = { 'shadow' },                               -- ... is countered by ${target}. ${number} of ...'s shadows absorbs
    [30] = { 'evade', { how = 'antic' } },             -- ${target} anticipates the attack.
    [32] = { 'evade', { how = 'dodge' } },             -- ${target} dodges the attack.
    [70] = { 'evade', { how = 'parry' } },             -- ${target} parries ${actor}'s attack with his weapon.
    [106] = { 'evade', { how = 'intim' } },            -- ${actor} is intimidated by ${target}'s presence.
    [282] = { 'evade' },                               -- ${target} evades.
    [352] = { 'hit', { ranged = true } },              -- ${actor}'s ranged attack hits ${target} for ${number} ...
    [576] = { 'hit', { ranged = true } },              -- ... ranged attack hits ${target} squarely for ${number} ...
    [577] = { 'hit', { ranged = true } },              -- ... ranged attack strikes true, pummeling ${target} for ...
    [353] = { 'crit', { ranged = true } },             -- ${actor}'s ranged attack scores a critical hit! ...
    [354] = { 'miss', { ranged = true } },             -- ${actor}'s ranged attack misses.
    [157] = { 'hit', { ranged = true, s = 'Barrage' } },  -- ${actor} uses Barrage. ${target} takes ${number} ...
    [2] = { 'spell' },                                 -- ${actor} casts ${spell}. ${target} takes ${number} points ...
    [252] = { 'mb' },                                  -- ${actor} casts ${spell}. Magic Burst! ${target} takes ...
    [227] = { 'spell', { drain = 'HP' } },             -- ${actor} casts ${spell}. ${number} HP drained from ${target}.
    [228] = { 'spell', { drain = 'MP' } },             -- ${actor} casts ${spell}. ${number} MP drained from ${target}.
    [274] = { 'mb', { drain = 'HP' } },                -- ... Magic Burst! ${number} HP drained from ${target}.
    [7] = { 'heal' },                                  -- ${actor} casts ${spell}. ${target} recovers ${number} HP.
    [24] = { 'heal' },                                 -- ${target} recovers ${number} HP.
    [263] = { 'heal' },                                -- ${target} recovers ${number} HP.
    [25] = { 'heal', { mp = true } },                  -- ${target} recovers ${number} MP.
    [224] = { 'heal', { mp = true } },                 -- ${actor} uses ${weapon_skill}. ${target} recovers ${number} MP.
    [102] = { 'heal' },                                -- ${actor} uses ${ability}. ${target} recovers ${number} HP.
    [103] = { 'heal' },                                -- ${actor} uses ${weapon_skill}. ${target} recovers ...
    [238] = { 'heal' },                                -- ${actor} uses ${weapon_skill}. ${target} recovers ...
    [85] = { 'resist' },                               -- ${actor} casts ${spell}. ${target} resists the spell.
    [284] = { 'resist' },                              -- ${target} resists the effects of the spell!
    [75] = { 'resist' },                               -- ${actor}'s ${spell} has no effect on ${target}.
    [189] = { 'resist', { skill = true } },            -- ${actor} uses ${weapon_skill}. No effect on ${target}.
    [185] = { 'ws' },                                  -- ${actor} uses ${weapon_skill}. ${target} takes ${number} ...
    [197] = { 'ws' },                                  -- ... but ${target} resists. ${target} takes ${number} ...
    [110] = { 'ws' },                                  -- ${actor} uses ${ability}. ${target} takes ${number} ...
    [317] = { 'ws' },                                  -- ${actor} uses ${ability}. ${target} takes ${number} ...
    [522] = { 'ws' },                                  -- ... ${target} takes ${number} points of damage and is stunned.
    [187] = { 'ws', { drain = 'HP' } },                -- ${actor} uses ${weapon_skill}. ${number} HP drained from ...
    [802] = { 'ws', { drain = 'HP' } },                -- ${actor} uses ${ability}. ${number} HP drained from ${target}.
    [747] = { 'mb', { skill = true } },                -- ${actor} uses ${weapon_skill}. Magic Burst! ${target} takes ...
    [748] = { 'mb', { skill = true, drain = 'HP' } },  -- ... Magic Burst! ${number} HP drained from ${target}.
    [803] = { 'mb', { skill = true, drain = 'HP' } },  -- ${actor} uses ${ability}. Magic Burst! ${number} HP drained ...
    [264] = { 'aoe' },                                 -- ${target} takes ${number} points of damage.
    [188] = { 'miss', { skill = true } },              -- ${actor} uses ${weapon_skill}, but misses ${target}.
    [158] = { 'miss', { skill = true } },              -- ${actor} uses ${ability}, but misses.
    [100] = { 'ability' },                             -- ${actor} uses ${ability}.
    [101] = { 'ability' },                             -- ${actor} uses ${weapon_skill}.
    [115] = { 'ability' },                             -- ${actor} uses ${ability}. Attacks are enhanced but ...
    [420] = { 'status' },                             -- ${actor} uses ${ability}. The total comes to ${number}! ...
    [186] = { 'status' },                             -- ${actor} uses ${weapon_skill}. ${target} gains the effect ...
    [194] = { 'status' },                             -- (the same)
    [242] = { 'ability' },                             -- ${actor} uses ${weapon_skill}. ${target} is ${status}.
    [375] = { 'status' },                             -- ${actor} uses a ${item}. ${target} receives the effect of ...
    [230] = { 'status' },                            -- ${actor} casts ${spell}. ${target} gains the effect of ...
    [236] = { 'spell_fx' },                            -- ${actor} casts ${spell}. ${target} is ${status}.
    [237] = { 'status' },                            -- ${actor} casts ${spell}. ${target} receives the effect of ...
    [268] = { 'status' },                            -- ... Magic Burst! ${target} receives the effect of ${status}.
    [271] = { 'spell_fx' },                            -- ... Magic Burst! ${target} is ${status}.
    [266] = { 'status' },                            -- ${target} gains the effect of ${status}.
    [277] = { 'spell_fx' },                            -- ${target} is ${status}.
    [278] = { 'status' },                            -- ${target} receives the effect of ${status}.
    [83] = { 'spell_fx' },                             -- ${actor} casts ${spell}. ${actor} successfully removes ...
    [6] = { 'kill' },                                  -- ${actor} defeats ${target}.
    [3] = { 'cast' },                                  -- ${actor} starts casting ${spell}.
    [327] = { 'cast' },                                -- ${actor} starts casting ${spell} on ${target}.
    [43] = { 'cast', { ready = true } },               -- ${actor} readies ${weapon_skill}.
    [326] = { 'cast', { ready = true } },              -- ${actor} readies ${ability}.
    [16] = { 'interrupt' },                            -- ${actor}'s casting is interrupted.
};
-- the added effect (rides on a result): a skillchain (its element by id) or added damage
local SC_NAMES = { 'Light', 'Darkness', 'Gravitation', 'Fragmentation', 'Distortion', 'Fusion', 'Compression',
    'Liquefaction', 'Induration', 'Reverberation', 'Transfixion', 'Scission', 'Detonation', 'Impaction' };
Cf.SC = {};
for i, nm in ipairs(SC_NAMES) do
    Cf.SC[287 + i] = { nm };                -- 288-301: Skillchain: ${name}. ${target} takes ${number} points of damage.
    Cf.SC[384 + i] = { nm, true };          -- 385-398: Skillchain: ${name}. ${target} recovers ${number} hit points!
end
Cf.SC[767] = { 'Radiance' }; Cf.SC[768] = { 'Umbra' }; Cf.SC[769] = { 'Radiance', true }; Cf.SC[770] = { 'Umbra', true };
Cf.ADDL = { [163] = true, [229] = true };   -- Additional effect: ${number} points of damage. / ${target} takes ${number} ...
-- the spike / counter effect (the target strikes back at the actor)
Cf.SPIKE = { [44] = { how = 'spikes' }, [33] = { counter = true }, [536] = { counter = true } };

-- the category's what (its name resolver) and its kind (spells' lines say "casts", the rest "uses")
local CAT = {
    [1] = { what = 'melee' }, [2] = { what = 'ranged' }, [3] = { what = 'ws', r = 'ws', skill = true },
    [4] = { what = 'spell', r = 'spell' }, [5] = { what = 'item', r = 'item', skill = true },
    [6] = { what = 'ja', r = 'ability', skill = true }, [7] = { what = 'ws_start' }, [8] = { what = 'spell_start' },
    [9] = { what = 'item_start' }, [11] = { what = 'mob_tp', r = 'mob', skill = true }, [12] = { what = 'ranged_start' },
    [13] = { what = 'pet', r = 'pet', skill = true }, [14] = { what = 'dance', r = 'ability', skill = true },
    [15] = { what = 'rune', r = 'ability', skill = true },
};
Cf.CAT = CAT;
Cf.START, Cf.INTERRUPT = 24931, 28787;   -- a *_start category's param: begun / interrupted
local MOB_BASE = 16777216;   -- (a monster's server id: 1 << 24 and up)
local function is_mob(id) return id ~= nil and id >= MOB_BASE; end

local function call(R, k, ...) local f = R and R[k]; if (type(f) ~= 'function') then return nil; end local ok, v = pcall(f, ...); if (ok and type(v) == 'string' and v ~= '') then return v; end return nil; end

-- rec (xi_action's record) -> rows, misses. One row per result (and one more for its skillchain, added damage or spikes)
function Cf.from_record(rec, R)
    local rows, misses = {}, {};
    if (type(rec) ~= 'table') then return rows, misses; end
    local c = rec.category;
    local cd = CAT[c];
    if (cd == nil) then misses[#misses + 1] = 'c' .. tostring(c); return rows, misses; end
    local a = call(R, 'name', rec.actor_id, rec.actor_index);
    if (a == nil) then misses[#misses + 1] = 'c' .. c .. ':noactor'; return rows, misses; end
    a = strip_the(a);
    local starts = (c == 7 or c == 8 or c == 9 or c == 12);
    if (starts and rec.param ~= Cf.START and rec.param ~= Cf.INTERRUPT) then return rows, misses; end
    if (c == 9 or c == 12) then return rows, misses; end   -- an item / a shot begun: the game prints no line
    local sname;
    if (cd.r) then sname = call(R, cd.r, rec.param); end
    for _, t in ipairs(rec.targets or {}) do
        local tn = call(R, 'name', t.id, t.index);
        tn = tn and strip_the(tn) or nil;
        for _, r in ipairs(t.results or {}) do
            local mid = r.message_id;
            local function row(ev, extra, n, aa, tt, amob, tmob)
                local p = { cat = 'pkt', ev = ev, a = aa or a, t = tt or tn, n = n, s = sname, mid = mid, cat_id = c, pkt = true,
                    a_mob = amob, t_mob = tmob, skill = cd.skill or nil };
                for k, v in pairs(extra or {}) do p[k] = v; end
                rows[#rows + 1] = p;
                return p;
            end
            if (starts) then
                if (rec.param == Cf.INTERRUPT) then
                    if (c == 8) then row('interrupt', nil, nil, nil, nil, is_mob(rec.actor_id)); end
                else
                    local id = r.damage;
                    local nm = (c == 8) and call(R, 'spell', id) or ((id < 256) and call(R, 'ws', id) or call(R, 'mob', id));
                    local m = Cf.MSG[mid];
                    if (nm and m and m[1] == 'cast') then
                        local p = row('cast', m[2], nil, nil, nil, is_mob(rec.actor_id), is_mob(t.id));
                        p.s = nm;
                        if (mid == 3 or mid == 43 or mid == 326 or tn == a) then p.t = nil; end
                    else misses[#misses + 1] = 'c' .. c .. ':m' .. tostring(mid) .. (nm and '' or ':noname'); end
                end
            else
                local m = Cf.MSG[mid];
                local ev = m and m[1];
                if (ev == 'aoe') then ev = (c == 4) and 'spell' or ((cd.skill) and 'ws' or 'hit'); end
                local needs = (ev == 'ws' or ev == 'spell' or ev == 'mb' or ev == 'ability' or ev == 'spell_fx' or ev == 'resist'
                    or (ev == 'heal' and c ~= 1) or (ev == 'miss' and cd.skill));
                if (ev == 'status') then   -- (the system list's, by its line: L.kind)
                elseif (m == nil or ev == nil) then misses[#misses + 1] = 'c' .. c .. ':m' .. tostring(mid);
                elseif (needs and sname == nil and not (m[2] and m[2].s)) then misses[#misses + 1] = 'c' .. c .. ':m' .. mid .. ':noname';
                elseif (tn == nil and ev ~= 'miss') then misses[#misses + 1] = 'c' .. c .. ':notarget';
                else
                    local n = r.damage;
                    if (ev == 'miss' or ev == 'evade' or ev == 'ability' or ev == 'spell_fx' or ev == 'resist' or ev == 'kill' or ev == 'cast' or ev == 'interrupt') then n = nil; end
                    local p = row(ev, m[2], n, nil, nil, is_mob(rec.actor_id), is_mob(t.id));
                    if (c == 1 and (r.hand == 'kick' or r.animation == 2 or r.animation == 3)) then p.kick = true; end
                    if (c == 1 and r.animation == 1) then p.off = true; end
                    if (c == 4 and (ev == 'heal' or ev == 'resist' or ev == 'spell_fx')) then p.skill = nil; end
                end
                local ae = r.add_effect;
                if (ae and ae.message_id and ae.message_id ~= 0) then
                    local sc = Cf.SC[ae.message_id];
                    if (sc) then
                        local p = row('sc', { heal = sc[2] or nil }, ae.param, 'Skillchain', nil, false, is_mob(t.id));
                        p.s = sc[1]; p.mid = ae.message_id; p.skill = nil; p.a = nil;
                    elseif (Cf.ADDL[ae.message_id]) then
                        local p = row('spell', { addl = true }, ae.param, nil, nil, is_mob(rec.actor_id), is_mob(t.id));
                        p.s = nil; p.mid = ae.message_id; p.skill = nil;
                    else misses[#misses + 1] = 'c' .. c .. ':ae' .. ae.message_id; end
                end
                local sp = r.spike;
                if (sp and sp.message_id and sp.message_id ~= 0) then
                    local k = Cf.SPIKE[sp.message_id];
                    if (k and tn) then
                        local p = row('hit', k, sp.param, tn, a, is_mob(t.id), is_mob(rec.actor_id));
                        p.s = nil; p.mid = sp.message_id; p.skill = nil;
                    else misses[#misses + 1] = 'c' .. c .. ':sp' .. sp.message_id; end
                end
            end
        end
    end
    return rows, misses;
end

-- the line the game prints for a row (Windower's templates above, one line, the "${lb}" a space)
function Cf.text(p)
    local a, t, s, n = p.a or '', p.t or '', p.s or '', p.n and tostring(math.floor(p.n)) or '';   -- (the game prints no commas)
    local ev = p.ev;
    local verb = p.skill and 'uses' or 'casts';
    if (ev == 'hit') then
        if (p.how == 'spikes') then return ("%s's spikes deal %s points of damage to %s."):format(a, n, t); end
        if (p.counter) then return ("%s's attack is countered by %s. %s takes %s points of damage."):format(t, a, t, n); end
        if (p.s == 'Barrage') then return ('%s uses Barrage. %s takes %s points of damage.'):format(a, t, n); end
        if (p.ranged) then return ("%s's ranged attack hits %s for %s points of damage."):format(a, t, n); end
        return ('%s hits %s for %s points of damage.'):format(a, t, n);
    elseif (ev == 'crit') then
        return ((p.ranged and "%s's ranged attack scores a critical hit! %s takes %s points of damage." or '%s scores a critical hit! %s takes %s points of damage.')):format(a, t, n);
    elseif (ev == 'miss') then
        if (p.ranged) then return ("%s's ranged attack misses."):format(a); end
        if (p.skill) then return ('%s uses %s, but misses %s.'):format(a, s, t); end
        return ('%s misses %s.'):format(a, t);
    elseif (ev == 'evade') then
        if (p.how == 'parry') then return ("%s parries %s's attack with his weapon."):format(t, a); end
        if (p.how == 'dodge') then return ('%s dodges the attack.'):format(t); end
        if (p.how == 'antic') then return ('%s anticipates the attack.'):format(t); end
        if (p.how == 'intim') then return ("%s is intimidated by %s's presence."):format(a, t); end
        return ('%s evades.'):format(t);
    elseif (ev == 'shadow') then return ("%s of %s's shadows absorbs the damage and disappears."):format(n, t);
    elseif (ev == 'spell' and p.addl) then return ('Additional effect: %s points of damage.'):format(n);
    elseif (ev == 'spell' or ev == 'ws' or ev == 'mb') then
        local mb = (ev == 'mb') and 'Magic Burst! ' or '';
        if (p.drain) then return ('%s %s %s. %s%s %s drained from %s.'):format(a, verb, s, mb, n, p.drain, t); end
        return ('%s %s %s. %s%s takes %s points of damage.'):format(a, verb, s, mb, t, n);
    elseif (ev == 'heal') then
        if (s == '') then return ('%s recovers %s %s.'):format(t, n, p.mp and 'MP' or 'HP'); end
        return ('%s %s %s. %s recovers %s %s.'):format(a, verb, s, t, n, p.mp and 'MP' or 'HP');
    elseif (ev == 'sc') then
        if (p.heal) then return ('Skillchain: %s. %s recovers %s hit points!'):format(s, t, n); end
        return ('Skillchain: %s. %s takes %s points of damage.'):format(s, t, n);
    elseif (ev == 'resist') then
        if (p.skill) then return ('%s uses %s. No effect on %s.'):format(a, s, t); end
        return ('%s casts %s. %s resists the spell.'):format(a, s, t);
    elseif (ev == 'cast') then
        if (p.ready) then return ('%s readies %s.'):format(a, s); end
        if (p.t) then return ('%s starts casting %s on %s.'):format(a, s, t); end
        return ('%s starts casting %s.'):format(a, s);
    elseif (ev == 'interrupt') then return ("%s's casting is interrupted."):format(a);
    elseif (ev == 'ability') then return ('%s uses %s.'):format(a, s);
    elseif (ev == 'spell_fx') then return ('%s casts %s. %s gains the effect of %s.'):format(a, s, t, s);
    elseif (ev == 'kill') then return ('%s defeats %s.'):format(a, t);
    end
    return ('%s %s %s'):format(a, s, t);
end

-- the text line's parse q is the packet row p's own line (or one half of it: the game's two-line messages)
local function low(x) return x and strip_the(x):lower() or nil; end
local function same(x, y) return x ~= nil and y ~= nil and low(x) == low(y); end
local CLASS = { hit = 'd', crit = 'd', spell = 'd', mb = 'd', ws = 'd', sc = 'd', heal = 'h', miss = 'm', evade = 'e', shadow = 'e',
    resist = 'r', kill = 'k', cast = 'c', interrupt = 'i', ability = 'a', spell_fx = 'a', buff_on = 'a' };
function Cf.match(q, p)
    if (q == nil or p == nil or q.ev == nil or q.ev == 'other') then return false; end
    if (q.n ~= nil) then
        if (p.n ~= q.n) then return false; end
        if ((q.ev == 'sc') ~= (p.ev == 'sc')) then return false; end
        if (q.t and not same(q.t, p.t)) then return false; end
        if (q.a and not same(q.a, p.a)) then return false; end
        return q.t ~= nil or q.a ~= nil or (q.addl == true and p.addl == true);
    end
    if (p.n ~= nil and q.s == nil) then return false; end
    if (q.ev == 'buff_on') then return same(q.a, p.t) and (p.ev == 'spell_fx' or p.ev == 'ability'); end
    if (q.a and q.s) then return same(q.a, p.a) and same(q.s, p.s); end
    if (CLASS[q.ev] ~= CLASS[p.ev]) then return false; end
    if (q.a and q.t) then return same(q.a, p.a) and same(q.t, p.t); end
    if (q.a) then return same(q.a, p.a); end
    if (q.t) then return same(q.t, p.t); end
    return false;
end

-- the recent packet rows a text line is checked against (window s; a row may stand for several lines: the game's
-- two-line messages, the same swing printed once)
function Cf.dedupe(window)
    local D = { rows = {}, w = window or 3 };
    function D.prune(now) local k = 1; while (k <= #D.rows) do if (now - D.rows[k].t > D.w) then table.remove(D.rows, k); else k = k + 1; end end end
    function D.packet(p, now) D.prune(now); D.rows[#D.rows + 1] = { p = p, t = now }; while (#D.rows > 96) do table.remove(D.rows, 1); end end
    function D.text(q, now)
        D.prune(now);
        for k = #D.rows, 1, -1 do if (Cf.match(q, D.rows[k].p)) then return true, D.rows[k].p; end end
        return false;
    end
    return D;
end

-- an unclassified id: logged once (log(s) is the caller's file log; never the game's chat). At most 30 different keys
Cf.noted = {};
Cf.noted_n = 0;
function Cf.note(key, log, rec)
    if (Cf.noted[key] or Cf.noted_n >= 30 or type(log) ~= 'function') then return false; end
    Cf.noted[key] = true; Cf.noted_n = Cf.noted_n + 1;
    pcall(log, ('combat: no packet row for %s (cat %s param %s): its line shows as text'):format(key, tostring(rec and rec.category), tostring(rec and rec.param)));
    return true;
end

return Cf;
