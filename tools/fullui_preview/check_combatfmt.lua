-- check_combatfmt.lua (12-11e stacks, Onzozo: "truncate that to be like character first 2 letters or first 3 letters, and
-- then an icon ... and then the number"): xi_ui_combatfmt's ONE formatter, as a table over the game's battle message
-- categories. Every category (Cf.CATS) has a sample line here, read back to its own category with its actor, target,
-- number and skill; its compact form has the actor cut, a drawn mark (never an emoji), the number; the colours by who
-- acts and who is hit; the target only when it is not the current target. A line no category reads falls back to its
-- own text, never dropped.
--   build/luajit tools/fullui_preview/check_combatfmt.lua [kraken-ui/ashita]
local STAGE = arg and arg[1] or 'kraken-ui/ashita';
package.path = STAGE .. '/addons/libs/?.lua;' .. package.path;
local Cf = require('xi_ui_combatfmt');
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; io.stdout:write('FAIL ', what, '\n'); end end
-- the colours by name (what Cf.compact picks is checked by name)
local C = setmetatable({}, { __index = function (_, k) return k; end });
local WHO = { me = 'Rinna', party = { Rinna = true, Torvin = true, Kaito = true, Lyralinde = true, Mirabelle = true, Brakk = true }, pet = 'Ifrit', target = 'Apex Toad', n = 3 };

-- { line, category, fields, compact: { text pieces wanted (in order) }, glyph wanted, extra }
local T = {
    { 'Skillchain: Fusion. The Apex Toad takes 1650 points of damage.', 'skillchain', { s = 'Fusion', t = 'Apex Toad', n = 1650 }, { 'SC', 'Fusi', '1,650' }, 'fx_chain' },
    { 'Lyralinde casts Fire V. Magic Burst! The Apex Toad takes 3120 points of damage.', 'mb_spell', { a = 'Lyralinde', s = 'Fire V', n = 3120 }, { 'Lyr', 'MB', 'Fir5', '3,120' }, 'fx_spark', { numcol = 'red' } },
    { 'Rinna uses Sanguine Blade. Magic Burst! The Apex Toad takes 2400 points of damage.', 'mb_skill', { a = 'Rinna', s = 'Sanguine Blade', n = 2400 }, { 'Rin', 'MB', 'SanB', '2,400' }, 'fx_spark' },
    { 'Mirabelle\'s ranged attack scores a critical hit! The Apex Toad takes 822 points of damage.', 'ranged_crit', { a = 'Mirabelle', n = 822 }, { 'Mir', '822' }, 'fx_crit', { big = true, numcol = 'yellow' } },
    { 'Brakk scores a critical hit! The Apex Toad takes 611 points of damage.', 'crit', { a = 'Brakk', t = 'Apex Toad', n = 611 }, { 'Bra', '611' }, 'fx_crit', { big = true, numcol = 'yellow', actcol = 'teal' } },
    { 'Mirabelle\'s ranged attack hits the Apex Toad for 402 points of damage.', 'ranged_hit', { a = 'Mirabelle', n = 402 }, { 'Mir', '402' }, 'fx_arrow' },
    { 'Mirabelle\'s ranged attack misses.', 'ranged_miss', { a = 'Mirabelle' }, { 'Mir' }, 'fx_miss' },
    { 'Skillchain: Light. Torvin recovers 210 hit points!', 'sc_heal', { s = 'Light', t = 'Torvin', n = 210, heal = true }, { 'SC', 'Ligh', '210' }, 'fx_chain', { numcol = 'green' } },
    { 'The Apex Toad\'s spikes deal 40 points of damage to Rinna.', 'spikes', { a = 'Apex Toad', t = 'Rinna', n = 40 }, { 'ApT', '40', 'spikes' }, 'fx_hit', { numcol = 'red' } },
    { 'The Apex Toad retaliates. Rinna takes 88 points of damage.', 'retaliate', { a = 'Apex Toad', t = 'Rinna', n = 88 }, { 'ApT', '88' }, 'fx_hit', { numcol = 'red' } },
    { 'Rinna\'s attack is countered by the Apex Toad. 1 of Rinna\'s shadows absorbs the damage and disappears.', 'counter_shadow', { t = 'Rinna', n = 1 }, { 'Rin', '-1' }, 'fx_shadow' },
    { 'The Apex Toad parries Rinna\'s attack with his weapon.', 'parry', { t = 'Apex Toad', a = 'Rinna' }, { 'ApT', 'parry' }, 'fx_miss' },
    { 'Brakk is intimidated by the Apex Toad\'s presence.', 'intimidated', { a = 'Brakk' }, { 'intim' }, 'fx_miss' },
    { 'The Apex Toad readies Frog Kick.', 'ready', { a = 'Apex Toad', s = 'Frog Kick' }, { 'ApT', 'FroK...' }, 'fx_spark' },
    { 'Mirabelle\'s ranged attack hits the Apex Toad squarely for 610 points of damage!', 'ranged_square', { a = 'Mirabelle', t = 'Apex Toad', n = 610 }, { 'Mir', '610' }, 'fx_arrow' },
    { 'Mirabelle\'s ranged attack strikes true, pummeling the Apex Toad for 720 points of damage!', 'ranged_true', { a = 'Mirabelle', t = 'Apex Toad', n = 720 }, { 'Mir', '720' }, 'fx_arrow' },
    { 'Kaito casts Aspir II. Magic Burst! 120 MP drained from the Apex Toad.', 'mb_drain', { a = 'Kaito', s = 'Aspir II', n = 120, t = 'Apex Toad' }, { 'Kai', 'MB', 'Asp2', '120' }, 'fx_spark' },
    { 'Torvin uses Savage Blade, but the Apex Toad resists. The Apex Toad takes 400 points of damage.', 'skill_resisted', { a = 'Torvin', s = 'Savage Blade', n = 400 }, { 'Tor', 'SavB', '400' }, 'fx_ws' },
    { 'The Apex Toad uses Frog Song. No effect on Brakk.', 'skill_noeffect', { a = 'Apex Toad', s = 'Frog Song', t = 'Brakk' }, { 'ApT', 'FroS', 'resist' }, 'fx_spark' },
    { 'Rinna\'s attack is countered by the Apex Toad. Rinna takes 120 points of damage.', 'counter', { a = 'Apex Toad', t = 'Rinna', n = 120 }, { 'ApT', '120', 'Rin' }, 'fx_hit', { numcol = 'red' } },
    { 'Rinna hits the Apex Toad for 312 points of damage.', 'hit', { a = 'Rinna', t = 'Apex Toad', n = 312 }, { 'Rin', '312' }, 'fx_hit', { actcol = 'tint', numcol = 'label', notarget = true } },
    { 'Torvin uses Savage Blade, but misses the Apex Toad.', 'skill_miss', { a = 'Torvin', s = 'Savage Blade' }, { 'Tor', 'SavB' }, 'fx_miss' },
    { 'Kaito casts Aero IV. The Apex Bat takes 940 points of damage.', 'spell_dmg', { a = 'Kaito', s = 'Aero IV', t = 'Apex Bat', n = 940 }, { 'Kai', 'Aer4', '940', 'ApB' }, 'fx_spark', { numcol = 'green' } },
    { 'Kaito casts Cure IV. Torvin recovers 612 HP.', 'spell_heal', { a = 'Kaito', s = 'Cure IV', t = 'Torvin', n = 612 }, { 'Kai', 'Cur4', '612', 'Tor' }, 'fx_heal', { numcol = 'green' } },
    { 'Kaito casts Aspir II. Kaito recovers 120 MP.', 'spell_mp', { a = 'Kaito', s = 'Aspir II', n = 120 }, { 'Kai', 'Asp2', '120' }, 'fx_heal', { numcol = 'tint' } },
    { 'Lyralinde casts Drain III. 300 HP drained from the Apex Toad.', 'spell_drain', { a = 'Lyralinde', s = 'Drain III', n = 300, t = 'Apex Toad' }, { 'Lyr', 'Dra3', '300' }, 'fx_spark' },
    { 'Lyralinde casts Stone V. The Apex Toad resists the spell.', 'spell_resist', { a = 'Lyralinde', s = 'Stone V' }, { 'Lyr', 'Sto5', 'resist' }, 'fx_spark' },
    { 'Kaito\'s Slow has no effect on the Apex Toad.', 'spell_noeffect', { a = 'Kaito', s = 'Slow' }, { 'Kai', 'Slow', 'resist' }, 'fx_spark' },
    { 'Torvin uses Savage Blade. The Apex Toad takes 1840 points of damage.', 'skill_dmg', { a = 'Torvin', s = 'Savage Blade', n = 1840 }, { 'Tor', 'SavB', '1,840' }, 'fx_ws' },
    { 'Kaito uses Divine Waltz. Brakk recovers 300 HP.', 'skill_heal', { a = 'Kaito', s = 'Divine Waltz', n = 300 }, { 'Kai', 'DivW', '300', 'Bra' }, 'fx_heal' },
    { 'Rinna uses Energy Drain. 150 HP drained from the Apex Toad.', 'skill_drain', { a = 'Rinna', s = 'Energy Drain', n = 150 }, { 'Rin', 'EneD', '150' }, 'fx_ws' },
    { 'Kaito starts casting Cure IV on Torvin.', 'start_cast', { a = 'Kaito', s = 'Cure IV', t = 'Torvin' }, { 'Kai', 'Cur4...', 'Tor' }, 'fx_spark' },
    { 'The Apex Toad starts casting Water IV.', 'start_cast_self', { a = 'Apex Toad', s = 'Water IV' }, { 'ApT', 'Wat4...' }, 'fx_spark', { actcol = 'orange' } },
    { 'Kaito\'s casting is interrupted.', 'interrupt', { a = 'Kaito' }, { 'Kai', 'cast' }, 'fx_miss' },
    { 'Brakk uses Berserk. Brakk gains the effect of Berserk.', 'skill_other', { a = 'Brakk', s = 'Berserk' }, { 'Bra', 'Bers' }, 'fx_ws' },
    { 'Kaito casts Haste. Brakk gains the effect of Haste.', 'spell_other', { a = 'Kaito', s = 'Haste' }, { 'Kai', 'Hast' }, 'fx_spark' },
    { 'Ifrit uses Flaming Crush.', 'skill', { a = 'Ifrit', s = 'Flaming Crush' }, { 'Ifr', 'FlaC' }, 'fx_ws', { actcol = 'pink' } },
    { 'Additional effect: 30 points of damage.', 'addl_dmg', { n = 30 }, { '30' }, 'fx_spark' },
    { 'The Apex Toad takes 210 points of damage.', 'aoe_dmg', { t = 'Apex Toad', n = 210 }, { '210' }, 'fx_hit' },
    { 'Torvin recovers 95 HP.', 'recover', { t = 'Torvin', n = 95 }, { '95', 'Tor' }, 'fx_heal' },
    { '1 of Torvin\'s shadows absorbs the damage and disappears.', 'shadow', { t = 'Torvin', n = 1 }, { 'Tor', '-1' }, 'fx_shadow' },
    { 'Torvin dodges the attack.', 'dodge', { t = 'Torvin' }, { 'Tor', 'evade' }, 'fx_miss' },
    { 'Brakk anticipates the attack.', 'anticipate', { t = 'Brakk' }, { 'Bra', 'evade' }, 'fx_miss' },
    { 'Rinna evades.', 'evades', { t = 'Rinna' }, { 'Rin', 'evade' }, 'fx_miss' },
    { 'The Apex Toad misses Torvin.', 'miss', { a = 'Apex Toad', t = 'Torvin' }, { 'ApT', 'Tor' }, 'fx_miss' },
    { 'Kaito defeats the Apex Bat.', 'defeat', { a = 'Kaito', t = 'Apex Bat' }, { 'Kai', 'ApB' }, 'fx_kill' },
    { 'Rinna was defeated by the Apex Toad.', 'defeated_by', { a = 'Apex Toad', t = 'Rinna' }, { 'ApT', 'Rin' }, 'fx_kill' },
    { 'The Apex Bat falls to the ground.', 'falls', { t = 'Apex Bat' }, { 'ApB' }, 'fx_kill' },
    { 'Rinna gains 1,312 experience points.', 'exp', { a = 'Rinna', n = 1312 }, { 'Rin', '1,312', 'EXP' }, 'fx_up' },
    { 'You find a Beetle Shell on the Apex Toad.', 'find', { i = 'a Beetle Shell' }, { 'Beetle Shell' }, 'fx_drop' },
    { 'Rinna obtains 120 gil.', 'gil', { a = 'Rinna', n = 120 }, { 'Rin', '120g' }, 'fx_drop' },
    { 'Rinna obtains a Beetle Shell.', 'obtain', { a = 'Rinna' }, { 'Rin', 'Beetle Shell' }, 'fx_drop' },
    { 'Rinna gains the effect of Haste.', 'effect_on', { a = 'Rinna', s = 'Haste' }, { 'Rin', 'Haste' }, 'fx_up' },
    { 'Rinna receives the effect of Protect V.', 'effect_on2', { a = 'Rinna', s = 'Protect V' }, { 'Rin', 'Protect V' }, 'fx_up' },
    { 'Rinna\'s Haste effect wears off.', 'effect_off', { a = 'Rinna', s = 'Haste' }, { 'Rin', 'Haste' }, 'fx_down' },
    { 'Rinna is no longer stunned.', 'effect_off2', { a = 'Rinna', s = 'stunned' }, { 'Rin', 'stunned' }, 'fx_down' },
};

local covered = {};
local function texts(pcs) local o = {}; for _, pc in ipairs(pcs) do if (pc.t == 'text') then o[#o + 1] = pc.s; end end return o; end
local function glyph_of(pcs) for _, pc in ipairs(pcs) do if (pc.t == 'glyph' and pc.g ~= 'fx_to') then return pc; end end return nil; end
for _, row in ipairs(T) do
    local line, cat, fields, want, gl, ex = row[1], row[2], row[3], row[4], row[5], row[6] or {};
    local p = Cf.parse(line);
    covered[p.cat] = true;
    ok(p.cat == cat, ('%q read as %s, wanted %s'):format(line, tostring(p.cat), cat));
    for k, v in pairs(fields) do ok(p[k] == v, ('%q: %s = %s, wanted %s'):format(line, k, tostring(p[k]), tostring(v))); end
    ok(Cf.EVENTS[p.ev], cat .. ': event ' .. tostring(p.ev) .. ' has no compact form');
    local pcs, kc = Cf.compact(p, WHO, C);
    ok(#pcs > 0 and kc ~= nil, cat .. ': no compact pieces');
    local tx = texts(pcs);
    local j = 1;
    for _, s in ipairs(tx) do if (want[j] and s == want[j]) then j = j + 1; end end
    ok(j > #want, ('%s: compact %s, wanted %s in order'):format(cat, table.concat(tx, ' | '), table.concat(want, ' | ')));
    local g = glyph_of(pcs);
    ok(g ~= nil and g.g == gl, ('%s: mark %s, wanted %s'):format(cat, tostring(g and g.g), gl));
    if (ex.big) then ok(g and g.big == true, cat .. ': a crit\'s mark not the big one'); end
    local numpc;
    for _, pc in ipairs(pcs) do if (pc.t == 'text' and fields.n and pc.s == Cf.fmt(fields.n)) then numpc = pc; end end
    if (fields.n and cat ~= 'shadow' and cat ~= 'counter_shadow' and cat ~= 'gil') then ok(numpc ~= nil, cat .. ': the number not shown'); end
    if (ex.numcol) then ok(numpc and numpc.col == ex.numcol, ('%s: number colour %s, wanted %s'):format(cat, tostring(numpc and numpc.col), ex.numcol)); end
    if (ex.actcol) then ok(pcs[1].col == ex.actcol, ('%s: actor colour %s, wanted %s'):format(cat, tostring(pcs[1].col), ex.actcol)); end
    if (ex.notarget) then for _, pc in ipairs(pcs) do ok(not (pc.t == 'glyph' and pc.g == 'fx_to'), cat .. ': the current target shown'); end end
    -- never a system emoji or other non-ASCII byte in what is drawn as text (the game's font has none)
    for _, s in ipairs(tx) do ok(not s:find('[\128-\255]'), cat .. ': a non-ASCII text piece ' .. s); end
end
-- every category has a line in the table, every event a compact form
for _, c in ipairs(Cf.CATS) do ok(covered[c[1]], 'category ' .. c[1] .. ' has no test line'); ok(Cf.EVENTS[c[5]], 'category ' .. c[1] .. ': event ' .. c[5] .. ' unknown'); end
-- the fallback: nothing dropped
for _, line in ipairs({ '[trustsets] Set 2 saved.', 'You cannot see the Apex Toad.', 'Unable to use job ability.', '' }) do
    local p = Cf.parse(line);
    local pcs = Cf.compact(p, WHO, C);
    if (line ~= '') then
        ok(p.cat == 'other', ('%q read as %s'):format(line, p.cat));
        ok(#pcs == 1 and pcs[1].s == line, ('%q: the fallback is not the line as it came'):format(line));
    end
end
-- names: 3, 2, whole; a monster's two words
ok(Cf.actor('Rinna', 3) == 'Rin' and Cf.actor('Rinna', 2) == 'Ri' and Cf.actor('Rinna', 0) == 'Rinna', 'actor letters');
ok(Cf.actor('the Apex Toad', 3) == 'ApT' and Cf.actor('Apex Toad', 2) == 'AT' and Cf.actor('Apex Toad', 0) == 'Apex Toad', 'a monster\'s name cut');
do
    local p = Cf.parse('Rinna hits the Apex Toad for 312 points of damage.');
    local pcs = Cf.compact(p, { me = 'Rinna', party = WHO.party, target = 'Apex Toad', n = 2 }, C);
    ok(pcs[1].s == 'Ri', '2 letters not used');
    pcs = Cf.compact(p, { me = 'Rinna', party = WHO.party, target = 'Apex Bat', n = 0 }, C);
    ok(pcs[1].s == 'Rinna', 'whole name not used');
    local to = false; for _, pc in ipairs(pcs) do if (pc.g == 'fx_to') then to = true; end end
    ok(to, 'a target that is not the current one not shown');
end
-- damage taken by you or the party is red; dealt is not
do
    local _, kc = Cf.compact(Cf.parse('The Apex Toad hits Rinna for 152 points of damage.'), WHO, C);
    ok(kc == 'red', 'damage taken by you not red');
    local _, kc2 = Cf.compact(Cf.parse('The Apex Toad uses Frog Song. Brakk takes 340 points of damage.'), WHO, C);
    ok(kc2 == 'red', 'damage taken by the party not red');
    local _, kc3 = Cf.compact(Cf.parse('Rinna hits the Apex Toad for 312 points of damage.'), WHO, C);
    ok(kc3 ~= 'red', 'damage dealt red');
end
-- who acts: you, the party, the pet, an enemy
ok(Cf.side('Rinna', WHO) == 'me' and Cf.side('Torvin', WHO) == 'party' and Cf.side('Ifrit', WHO) == 'pet' and Cf.side('Apex Toad', WHO) == 'enemy', 'sides');
-- the skills' short names
ok(Cf.skill('Savage Blade') == 'SavB' and Cf.skill('Thunder IV') == 'Thu4' and Cf.skill('Rampage') == 'Ramp' and Cf.skill('Chant du Cygne') == 'ChaC', 'skill names');
ok(Cf.element('Thunder V') == 'thunder' and Cf.element('Blizzaga III') == 'ice' and Cf.element('Cure') == nil, 'elements');
-- (the float icons lane) every mark's painted icon is one xi_ui_floaticons has; every compact mark carries one (but
-- the target's arrow), so cfg.float_icons on paints them and off (or a picture missing) draws the line glyph
do
    package.loaded['xi_ui_ios'] = package.loaded['xi_ui_ios'] or { C = {}, alpha = function (c) return c; end };
    local okF, Fi = pcall(require, 'xi_ui_floaticons');
    ok(okF and type(Fi) == 'table' and Fi.CAT ~= nil, 'xi_ui_floaticons not loaded: ' .. tostring(Fi));
    if (okF and Fi.CAT) then
        for g, c in pairs(Cf.FI) do ok(Fi.CAT[c] ~= nil, ('mark %s -> icon %s: not in Fi.CAT'):format(g, c)); end
        for _, row in ipairs(T) do
            local pcs = Cf.compact(Cf.parse(row[1]), WHO, C);
            for _, pc in ipairs(pcs) do
                if (pc.t == 'glyph' and pc.g ~= 'fx_to') then ok(pc.fi ~= nil and Fi.CAT[pc.fi] ~= nil, ('%s: mark %s has no painted icon (%s)'):format(row[2], pc.g, tostring(pc.fi))); end
            end
        end
        local function fi_of(line) for _, pc in ipairs(Cf.compact(Cf.parse(line), WHO, C)) do if (pc.t == 'glyph' and pc.g ~= 'fx_to') then return pc.fi; end end end
        ok(fi_of('Lyralinde casts Fire V. Magic Burst! The Apex Toad takes 3120 points of damage.') == 'burst', 'a magic burst not the burst icon');
        ok(fi_of('Torvin dodges the attack.') == 'guard', 'an evade not the guard icon');
        ok(fi_of('Rinna obtains 120 gil.') == 'gil', 'gil not the gil icon');
        ok(fi_of('Rinna gains 24 capacity points.') == 'cp', 'capacity points not the cp icon');
    end
end
-- the drawn marks exist (xi_ui_ios's glyph table)
do
    local src = io.open(STAGE .. '/addons/libs/xi_ui_ios.lua'):read('*a');
    for _, g in ipairs({ 'fx_hit', 'fx_crit', 'fx_miss', 'fx_spark', 'fx_ws', 'fx_heal', 'fx_kill', 'fx_up', 'fx_down', 'fx_drop', 'fx_chain', 'fx_shadow', 'fx_to', 'fx_arrow' }) do
        ok(src:find('G.' .. g .. ' = function', 1, true) ~= nil, 'glyph ' .. g .. ' not drawn in xi_ui_ios');
    end
end
-------------------------------------------------------------------------------- the packet path (12-11e cpk)
-- synthetic 0x028 packets (pkt028, the game's bit layout) through the shared parser (xi_action) into Cf.from_record:
-- every category, several targets, dual wield and kicks, crits and misses, a weapon skill and its skillchain, a magic
-- burst, heals, a monster's TP move over the party; each row's own line (Cf.text) read back to the same event, and
-- matched by the dedupe; the game's lines (with "the", two-line) matched; others not; unknown ids: no row, logged once
do
    xi = xi or {};
    xi.game = xi.game or {};
    local HERE = (arg and arg[0] or ''):match('^(.*)/') or 'tools/fullui_preview';
    local pkt = dofile(HERE .. '/pkt028.lua');
    local Ax = require('xi_action');
    local ME, LYR, TOR, KAI, MIR, BRA, PET = 0x10001, 0x10002, 0x10003, 0x10004, 0x10005, 0x10006, 0x10010;
    local MOB, MOB2, TIA = 0x01085000 + 210, 0x01085000 + 214, 0x01085000 + 300;
    local NAMES = { [ME] = 'Rinna', [LYR] = 'Lyralinde', [TOR] = 'Torvin', [KAI] = 'Kaito', [MIR] = 'Mirabelle', [BRA] = 'Brakk',
        [PET] = 'Ifrit', [MOB] = 'Apex Toad', [MOB2] = 'Apex Bat', [TIA] = 'Tiamat' };
    local R = {
        name = function (id) return NAMES[id]; end,
        spell = function (id) return ({ [148] = 'Fire V', [4] = 'Cure IV', [9] = 'Curaga III', [157] = 'Aero IV', [163] = 'Stone V', [57] = 'Haste', [56] = 'Slow' })[id]; end,
        ws = function (id) return ({ [42] = 'Savage Blade', [88] = 'Rampage' })[id]; end,
        ability = function (id) return ({ [1] = 'Berserk', [158] = 'Jump', [200] = 'Violent Flourish', [370] = 'Ignis', [190] = 'Divine Waltz' })[id]; end,
        mob = function (id) return ({ [300] = 'Frog Song', [301] = 'Frog Kick' })[id]; end,
        pet = function (id) return ({ [600] = 'Flaming Crush' })[id]; end,
        item = function (id) return ({ [4155] = 'Remedy' })[id]; end,
    };
    local function res(msg, dmg, o) o = o or {}; o.message_id = msg; o.damage = dmg or 0; o.animation = o.animation or 0; o.reaction = o.reaction or 8; return o; end
    local function rows_of(actor, cat, param, targets)
        local rec = Ax.parse(pkt(actor, cat, param, targets));
        ok(rec ~= nil and rec.category == cat, 'packet cat ' .. cat .. ' not parsed');
        return Cf.from_record(rec, R);
    end
    local function find(rows, f) for _, p in ipairs(rows) do local hit = true; for k, v in pairs(f) do if (p[k] ~= v) then hit = false; end end if (hit) then return p; end end return nil; end
    local ALL = {};
    local function each(rows, tag)
        for _, p in ipairs(rows) do
            ALL[#ALL + 1] = p;
            ok(p.pkt and Cf.EVENTS[p.ev], tag .. ': row event ' .. tostring(p.ev));
            local line = Cf.text(p);
            local q = Cf.parse(line);
            ok(q.cat ~= 'other', ('%s: its own line %q not read'):format(tag, line));
            ok(q.ev == p.ev or (p.s == 'Barrage' and q.ev == 'ws'), ('%s: its own line %q read as %s, the row %s'):format(tag, line, tostring(q.ev), p.ev));
            ok(Cf.match(q, p), ('%s: its own line %q not matched to the row'):format(tag, line));
            local pcs, kc = Cf.compact(p, WHO, C);
            ok(#pcs > 0 and kc ~= nil, tag .. ': no compact pieces');
            for _, pc in ipairs(pcs) do if (pc.t == 'text') then ok(not pc.s:find('[\128-\255]'), tag .. ': non-ASCII'); end end
        end
    end
    -- 1 melee: dual wield (main, off), a kick, a crit, a miss, an added effect, the target's spikes; two rounds' worth
    local r1, m1 = rows_of(ME, 1, 0, { { id = MOB, r = {
        res(1, 312, { animation = 0, add_effect = { animation = 1, effect = 1, param = 30, message_id = 163 } }),
        res(67, 611, { animation = 1 }), res(1, 140, { animation = 2 }), res(15, 0, { reaction = 1, animation = 0, spike = { animation = 1, effect = 1, param = 40, message_id = 44 } }),
        res(1, 298, { animation = 1 }), res(31, 1), res(70, 0, { reaction = 3 }), res(32, 0), res(30, 0) } } });
    each(r1, 'melee');
    ok(#m1 == 0, 'melee: misses ' .. table.concat(m1, ','));
    ok(#r1 == 11, 'melee: 9 results + added effect + spikes, one row each (got ' .. #r1 .. ')');
    ok(find(r1, { ev = 'hit', n = 312, a = 'Rinna', t = 'Apex Toad' }) ~= nil, 'melee: the main hand hit');
    ok(find(r1, { ev = 'crit', n = 611, off = true }) ~= nil, 'melee: the off hand crit');
    ok(find(r1, { ev = 'hit', n = 140, kick = true }) ~= nil, 'melee: the kick');
    ok(find(r1, { ev = 'hit', n = 298, off = true }) ~= nil and find(r1, { ev = 'hit', n = 312 }) ~= find(r1, { ev = 'hit', n = 298 }), 'melee: two hits, two rows');
    ok(find(r1, { ev = 'miss', a = 'Rinna' }) ~= nil, 'melee: the miss');
    ok(find(r1, { ev = 'spell', addl = true, n = 30 }) ~= nil, 'melee: the added effect');
    ok(find(r1, { ev = 'hit', how = 'spikes', a = 'Apex Toad', t = 'Rinna', n = 40 }) ~= nil, 'melee: the spikes (the target strikes the actor)');
    ok(find(r1, { ev = 'shadow', n = 1 }) and find(r1, { ev = 'evade', how = 'parry' }) and find(r1, { ev = 'evade', how = 'dodge' }) and find(r1, { ev = 'evade', how = 'antic' }), 'melee: shadow, parry, dodge, anticipate');
    do local pcs = Cf.compact(find(r1, { ev = 'hit', n = 140 }), WHO, C); local kick = false; for _, pc in ipairs(pcs) do if (pc.s == 'kick') then kick = true; end end ok(kick, 'melee: a kick not marked'); end
    -- 2 ranged
    local r2 = rows_of(MIR, 2, 0, { { id = MOB, r = { res(352, 402), res(353, 822), res(354, 0, { reaction = 1 }), res(576, 610), res(577, 720) } } });
    each(r2, 'ranged');
    ok(#r2 == 5 and find(r2, { ev = 'crit', ranged = true, n = 822 }) and find(r2, { ev = 'miss', ranged = true }) and find(r2, { ev = 'hit', n = 720, ranged = true }), 'ranged: hit, crit, miss, square, true');
    -- 3 weapon skill + its skillchain; a weapon skill missed
    local r3 = rows_of(TOR, 3, 42, { { id = MOB, r = { res(185, 1840, { add_effect = { animation = 3, effect = 0, param = 1650, message_id = 293 } }) } } });
    each(r3, 'ws');
    ok(#r3 == 2 and find(r3, { ev = 'ws', s = 'Savage Blade', n = 1840, a = 'Torvin' }) and find(r3, { ev = 'sc', s = 'Fusion', n = 1650, t = 'Apex Toad' }), 'ws: the weapon skill and its skillchain (Fusion, 1650)');
    for id, nm in pairs({ [288] = 'Light', [301] = 'Impaction', [767] = 'Radiance', [768] = 'Umbra', [394] = 'Reverberation' }) do
        local rr = rows_of(TOR, 3, 42, { { id = MOB, r = { res(185, 100, { add_effect = { param = 900, message_id = id } }) } } });
        ok(find(rr, { ev = 'sc', s = nm, n = 900 }) ~= nil, 'skillchain id ' .. id .. ' not ' .. nm);
    end
    ok(Cf.SC[385][2] == true and Cf.SC[288][2] == nil and Cf.SC[770][2] == true, 'skillchain heals (385-398, 769-770)');
    local r3m = rows_of(TOR, 3, 88, { { id = MOB, r = { res(188, 0, { reaction = 1 }) } } });
    each(r3m, 'ws miss');
    ok(find(r3m, { ev = 'miss', s = 'Rampage', skill = true }) ~= nil, 'ws: missed, its name shown');
    -- 4 spells: a magic burst on two targets, heals (Curaga: three targets, one line each), a resist, a buff
    local r4 = rows_of(LYR, 4, 148, { { id = MOB, r = { res(252, 3120) } }, { id = MOB2, r = { res(264, 2800) } } });
    each(r4, 'spell mb');
    ok(#r4 == 2 and find(r4, { ev = 'mb', s = 'Fire V', n = 3120, t = 'Apex Toad' }) and find(r4, { ev = 'spell', n = 2800, t = 'Apex Bat' }), 'spell: magic burst, second target');
    local r4h = rows_of(KAI, 4, 9, { { id = TOR, r = { res(7, 612) } }, { id = BRA, r = { res(24, 488) } }, { id = ME, r = { res(24, 380) } } });
    each(r4h, 'heal');
    ok(#r4h == 3 and find(r4h, { ev = 'heal', t = 'Brakk', n = 488 }) and not find(r4h, { skill = true }), 'heal: three targets, three rows, "casts"');
    local r4r = rows_of(LYR, 4, 163, { { id = MOB, r = { res(85, 0) } } });
    each(r4r, 'resist');
    local r4b, m4b = rows_of(KAI, 4, 57, { { id = BRA, r = { res(230, 33) } } });
    ok(#r4b == 0 and #m4b == 0, 'a status gained (230): no row (its line goes to the system list), not logged as unknown');
    local r4s = rows_of(KAI, 4, 56, { { id = MOB, r = { res(236, 13) } } });
    each(r4s, 'enfeeble');
    ok(find(r4r, { ev = 'resist', s = 'Stone V' }) and find(r4s, { ev = 'spell_fx', s = 'Slow', t = 'Apex Toad' }), 'resist, enfeeble');
    -- 5 item, 6 job ability (and one that hits), 13 pet, 14 dance / flourish, 15 rune
    each(rows_of(ME, 5, 4155, { { id = ME, r = { res(100, 0) } } }), 'item');
    local r6 = rows_of(BRA, 6, 1, { { id = BRA, r = { res(100, 0) } } }); each(r6, 'ja');
    ok(#rows_of(BRA, 6, 1, { { id = BRA, r = { res(420, 7) } } }) == 0, 'a roll (420, "receives the effect"): the system list\'s');
    ok(find(r6, { ev = 'ability', s = 'Berserk', a = 'Brakk' }) ~= nil, 'ja: Berserk');
    local r6j = rows_of(TOR, 6, 158, { { id = MOB, r = { res(110, 512) } } }); each(r6j, 'ja dmg');
    ok(find(r6j, { ev = 'ws', s = 'Jump', n = 512 }) ~= nil, 'ja: a Jump\'s damage');
    local r13 = rows_of(PET, 13, 600, { { id = MOB, r = { res(317, 900) } } }); each(r13, 'pet');
    ok(find(r13, { ev = 'ws', a = 'Ifrit', s = 'Flaming Crush', n = 900 }) ~= nil, 'pet: Flaming Crush');
    local r14 = rows_of(KAI, 14, 200, { { id = MOB, r = { res(110, 50) } } }); each(r14, 'flourish');
    local r14h = rows_of(KAI, 14, 190, { { id = BRA, r = { res(102, 300) } }, { id = TOR, r = { res(263, 280) } } }); each(r14h, 'waltz');
    ok(find(r14h, { ev = 'heal', s = 'Divine Waltz', t = 'Torvin', n = 280 }) ~= nil, 'waltz: second target');
    each(rows_of(KAI, 15, 370, { { id = KAI, r = { res(100, 0) } } }), 'rune');
    -- 11 a monster's TP move over the party: damage (red: taken), shadows, an evade, no effect
    local r11 = rows_of(MOB, 11, 300, { { id = ME, r = { res(185, 340) } }, { id = TOR, r = { res(264, 330) } }, { id = BRA, r = { res(31, 2) } },
        { id = KAI, r = { res(282, 0) } }, { id = LYR, r = { res(189, 0) } } });
    each(r11, 'mob tp');
    ok(#r11 == 5 and find(r11, { ev = 'ws', t = 'Rinna', n = 340, s = 'Frog Song', a_mob = true }) and find(r11, { ev = 'ws', t = 'Torvin', n = 330 }), 'mob tp: two hit, rows each');
    do local _, kc = Cf.compact(find(r11, { t = 'Torvin' }), WHO, C); ok(kc == 'red', 'mob tp: damage to the party not red'); end
    ok(find(r11, { ev = 'shadow', t = 'Brakk', n = 2 }) and find(r11, { ev = 'evade', t = 'Kaito' }) and find(r11, { ev = 'resist', t = 'Lyralinde', skill = true }), 'mob tp: shadows, evade, no effect');
    -- a one-word monster: an enemy by its id (the text path would guess 'other')
    do local rr = rows_of(TIA, 1, 0, { { id = ME, r = { res(1, 900) } } }); local pcs, kc = Cf.compact(rr[1], WHO, C); ok(pcs[1].col == 'orange' and kc == 'red', 'Tiamat: an enemy (orange), the hit on you red'); end
    -- 7 / 8 begun (and 8 interrupted); 9 / 12 begun: no line
    local r7 = rows_of(MOB, 7, Cf.START, { { id = ME, r = { res(43, 301) } } }); each(r7, 'tp start');
    ok(find(r7, { ev = 'cast', ready = true, s = 'Frog Kick', a = 'Apex Toad' }) ~= nil, 'tp start: readies Frog Kick');
    local r7w = rows_of(TOR, 7, Cf.START, { { id = MOB, r = { res(43, 42) } } });
    ok(find(r7w, { s = 'Savage Blade' }) ~= nil, 'ws start: the id under 256 is a weapon skill');
    local r8 = rows_of(LYR, 8, Cf.START, { { id = MOB, r = { res(327, 148) } } }); each(r8, 'cast start');
    ok(find(r8, { ev = 'cast', s = 'Fire V', t = 'Apex Toad' }) ~= nil, 'cast start: Fire V on the toad');
    local r8i = rows_of(LYR, 8, Cf.INTERRUPT, { { id = LYR, r = { res(16, 0) } } }); each(r8i, 'interrupt');
    ok(#r8i == 1 and r8i[1].ev == 'interrupt', 'cast interrupted');
    local r9, m9 = rows_of(ME, 9, Cf.START, { { id = ME, r = { res(28, 4155) } } });
    local r12, m12 = rows_of(MIR, 12, Cf.START, { { id = MOB, r = { res(0, 0) } } });
    ok(#r9 == 0 and #r12 == 0 and #m9 == 0 and #m12 == 0, 'item / shot begun: no row, nothing logged');
    -- every category in Cf.CAT met
    local cats = {}; for _, p in ipairs(ALL) do cats[p.cat_id] = true; end
    for c in pairs(Cf.CAT) do if (c ~= 9 and c ~= 12) then ok(cats[c], 'category ' .. c .. ' has no packet test'); end end
    -- unknown: no row (its line shows as text), noted once per id, never more than 30 notes
    local rU, mU = rows_of(ME, 1, 0, { { id = MOB, r = { res(999, 5), res(1, 7, { add_effect = { param = 3, message_id = 160 } }) } } });
    ok(#rU == 1 and rU[1].n == 7, 'unknown id: no row for it, the known one kept');
    ok(table.concat(mU, ',') == 'c1:m999,c1:ae160', 'unknown ids reported: ' .. table.concat(mU, ','));
    local logged = {};
    local function log(s) logged[#logged + 1] = s; end
    Cf.noted, Cf.noted_n = {}, 0;
    Cf.note('c1:m999', log, {}); Cf.note('c1:m999', log, {}); Cf.note('c1:ae160', log, {});
    ok(#logged == 2, 'an unknown id logged once (got ' .. #logged .. ')');
    for i = 1, 40 do Cf.note('k' .. i, log, {}); end
    ok(#logged == 30, 'the notes capped at 30 (got ' .. #logged .. ')');
    local rN, mN = Cf.from_record(Ax.parse(pkt(0x10099, 1, 0, { { id = MOB, r = { res(1, 5) } } })), R);
    ok(#rN == 0 and mN[1] == 'c1:noactor', 'an actor with no name: no row (its line shows as text)');
    local rS, mS = Cf.from_record(Ax.parse(pkt(TOR, 3, 77, { { id = MOB, r = { res(185, 5) } } })), R);
    ok(#rS == 0 and mS[1] == 'c3:m185:noname', 'a weapon skill with no name: no row');
    -- the dedupe: the game's own lines (with "the", the two-line messages) dropped while the row is recent; others kept
    local D = Cf.dedupe(3);
    for _, p in ipairs(r1) do D.packet(p, 10); end
    for _, p in ipairs(r3) do D.packet(p, 10); end
    for _, p in ipairs(r4h) do D.packet(p, 10); end
    for _, p in ipairs(r11) do D.packet(p, 10); end
    for _, p in ipairs(r8) do D.packet(p, 10); end
    local GAME = { 'Rinna hits the Apex Toad for 312 points of damage.', 'Rinna scores a critical hit! The Apex Toad takes 611 points of damage.',
        'Rinna misses the Apex Toad.', 'Additional effect: 30 points of damage.', 'The Apex Toad\'s spikes deal 40 points of damage to Rinna.',
        'Torvin uses Savage Blade. The Apex Toad takes 1840 points of damage.', 'Torvin uses Savage Blade.', 'The Apex Toad takes 1840 points of damage.',
        'Skillchain: Fusion. The Apex Toad takes 1650 points of damage.', 'Kaito casts Curaga III. Torvin recovers 612 HP.', 'Brakk recovers 488 HP.',
        'The Apex Toad uses Frog Song. Rinna takes 340 points of damage.', 'Torvin takes 330 points of damage.', '2 of Brakk\'s shadows absorbs the damage and disappears.',
        'Kaito evades.', 'The Apex Toad parries Rinna\'s attack with his weapon.', 'Lyralinde starts casting Fire V on the Apex Toad.' };
    for _, line in ipairs(GAME) do ok(D.text(Cf.parse(line), 11) == true, ('dedupe: the game\'s line %q not matched'):format(line)); end
    local KEEP = { 'Rinna hits the Apex Toad for 313 points of damage.', 'Brakk hits the Apex Toad for 312 points of damage.', 'Rinna hits the Apex Bat for 312 points of damage.',
        'Rinna gains 1,312 experience points.', 'You find a Beetle Shell on the Apex Toad.', 'Rinna obtains 120 gil.', '[trustsets] Set 2 saved.',
        'Brakk misses the Apex Toad.', 'Skillchain: Fusion. The Apex Toad takes 1651 points of damage.', 'Mirabelle\'s ranged attack misses.',
        'Rinna\'s Haste effect wears off.', 'Kaito uses Berserk.' };
    for _, line in ipairs(KEEP) do ok(D.text(Cf.parse(line), 11) == false, ('dedupe: %q dropped with no packet behind it'):format(line)); end
    ok(D.text(Cf.parse(GAME[1]), 13.5) == false, 'dedupe: a line after the window kept');
end
print(bad == 0 and ('check_combatfmt: ok (' .. #Cf.CATS .. ' categories, ' .. checks .. ' checks)') or ('check_combatfmt: ' .. bad .. ' failed of ' .. checks));
os.exit(bad == 0 and 0 or 1);
