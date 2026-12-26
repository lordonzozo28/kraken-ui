-- PUP.lua by hand: weapon pairs (Main + Neo Animator) worn in every set; engaged (Aftermath Lv.3 Store TP set, else
-- Karagoz with offense / hybrid DT); idle; the pet layer split three ways (master engaged: the pet mode's set, with
-- Taeon multi-attack; master idle and pet fighting: Taeon + pet core for melee / ranged, else the mode's set; both
-- idle: pet core), none with DD or AM3; maneuvers, Activate (the pet mode's set), pet job abilities; fast cast,
-- cures; weapon skills; Hoxne Ampulla locks ammo; "man" casts one missing maneuver for the pet mode.
local function sorted(set) local t = {}; for k in pairs(set or {}) do t[#t + 1] = k; end table.sort(t); return t; end
return {
    build = function (x)
        local S = x.Sets;
        local W = x.up('Weapons');
        local vals = {};
        for _, w in ipairs(W) do vals[#vals + 1] = { key = w.Key, label = w.Set.Main, set = x.set('Weapons ' .. w.Key, w.Set, { 'weapons' }) }; end
        local PM = x.up('PetModes');
        local AM3 = { k = 'all', c = { { k = 'toggle', key = 'AM3Set' }, { k = 'buff', name = 272 } }, label = 'Aftermath Lv.3 with the AM3 set on' };
        local NOTAM3 = { k = 'not', c = AM3, label = 'no Aftermath Lv.3 set' };
        local DD = { k = 'mode', key = 'Offense', is = 'DD' };
        local DT = { k = 'toggle', key = 'HybridDT' };
        local ACC = { k = 'mode', key = 'Offense', is = 'Acc' };
        local PET = { k = 'pet' };
        local MR = { k = 'any', c = { { k = 'mode', key = 'PetMode', is = 'Melee' }, { k = 'mode', key = 'PetMode', is = 'Ranged' } }, label = 'pet mode Melee or Ranged' };
        local PETFIGHTS = { k = 'pet', status = 'Engaged' };
        local collar = x.set('Acc DT neck', { Neck = 'Pup. Collar +2' }, { 'engaged', 'overlay' });
        local rules = {
            { label = 'Aftermath Lv.3: Store TP', group = 'engaged', when = { 'engaged' }, cond = { AM3 }, equip = x.eq(S.EngagedAM3) },
            { label = 'Engaged', group = 'engaged', when = { 'engaged' }, equip = x.eq(S.Engaged) },
            { label = 'Aftermath Lv.3, hybrid DT', when = { 'engaged' }, cond = { AM3, DT }, equip = x.eq(S.EngagedAM3DT) },
            { label = 'Hybrid DT', group = 'offense', when = { 'engaged' }, cond = { NOTAM3, DT }, equip = x.eq(S.EngagedDT) },
            { label = 'Accuracy', group = 'offense', when = { 'engaged' }, cond = { NOTAM3, ACC }, equip = x.eq(S.EngagedAcc) },
            { label = 'DD', group = 'offense', when = { 'engaged' }, cond = { NOTAM3, DD }, equip = x.eq(S.EngagedDD) },
            { label = 'Hybrid DT, accuracy neck', when = { 'engaged' }, cond = { NOTAM3, DT, ACC }, equip = { collar } },
            { label = 'Idle', when = { 'idle', 'resting' }, equip = x.eq(S.Idle) },
        };
        for _, m in ipairs(PM) do
            rules[#rules + 1] = { label = 'Pet layer: ' .. m, when = { 'engaged' }, cond = { PET, NOTAM3, { k = 'not', c = DD }, { k = 'mode', key = 'PetMode', is = m } }, equip = x.eq(S['Pet' .. m]) };
        end
        rules[#rules + 1] = { label = 'Pet multi-attack (Taeon)', when = { 'engaged' }, cond = { PET, NOTAM3, { k = 'not', c = DD }, { k = 'toggle', key = 'PetDA' }, MR }, equip = x.eq(S.PetMultiAttack) };
        rules[#rules + 1] = { label = 'Pet fights, melee / ranged', group = 'petidle', when = { 'idle', 'resting' }, cond = { PETFIGHTS, MR }, equip = x.eq(S.PetMultiAttack, S.PetIdle) };
        for _, m in ipairs(PM) do
            if (m ~= 'Melee' and m ~= 'Ranged') then
                rules[#rules + 1] = { label = 'Pet fights: ' .. m, group = 'petidle', when = { 'idle', 'resting' }, cond = { PETFIGHTS, { k = 'mode', key = 'PetMode', is = m } }, equip = x.eq(S['Pet' .. m]) };
            end
        end
        rules[#rules + 1] = { label = 'Pet out: pet core', group = 'petidle', when = { 'idle', 'resting' }, cond = { PET }, equip = x.eq(S.PetIdle) };
        rules[#rules + 1] = { label = 'Maneuver', group = 'ja', when = { 'ability' }, match = { { k = 'name_has', is = 'Maneuver', at = 'end' } }, equip = x.eq(S.Maneuver) };
        for _, m in ipairs(PM) do
            rules[#rules + 1] = { label = 'Activate: ' .. m, group = 'ja', when = { 'ability' }, match = { { k = 'name', any = { 'Activate', 'Deus Ex Automata' } } },
                cond = { { k = 'mode', key = 'PetMode', is = m } }, equip = x.eq(S['Pet' .. m]) };
        end
        for _, k in ipairs(sorted(S.JA)) do
            rules[#rules + 1] = { label = k, group = 'ja', when = { 'ability' }, match = { { k = 'name', is = k } }, equip = x.eq(S.JA[k]) };
        end
        rules[#rules + 1] = { label = 'Weapons for Activate', when = { 'ability' }, match = { { k = 'name', any = { 'Activate', 'Deus Ex Automata' } } }, weapons = 'mode', mode = 'Weapon' };
        rules[#rules + 1] = { label = 'Fast cast', when = { 'precast' }, equip = x.eq(S.Precast) };
        rules[#rules + 1] = { label = 'Cure', group = 'mid', when = { 'midcast' }, match = { { k = 'name_has', is = 'Cur', at = 'start' } }, equip = x.eq(S.Cure) };
        rules[#rules + 1] = { label = 'Fast cast (midcast)', group = 'mid', when = { 'midcast' }, equip = x.eq(S.Precast) };
        rules[#rules + 1] = { label = 'Weapon skill', when = { 'weaponskill' }, equip = x.eq(S.WS) };
        for _, k in ipairs(sorted(S.WSOverlay)) do
            rules[#rules + 1] = { label = k, when = { 'weaponskill' }, match = { { k = 'name', is = k } }, equip = x.eq(S.WSOverlay[k]) };
        end
        rules[#rules + 1] = { label = 'Weapons', when = { 'idle', 'engaged', 'resting', 'weaponskill' }, weapons = 'mode', mode = 'Weapon' };
        local MB = x.up('ManeuverBuff');
        local names = {};
        for el, id in pairs(MB) do names[el] = { ja = el .. ' Maneuver', buff = id }; end
        local lists = {};
        for m, l in pairs(x.up('Maneuvers')) do lists[m] = {}; for _, e in ipairs(l) do lists[m][#lists[m] + 1] = { e[1], e[2] }; end end
        local words = { dt = true, normal = false };
        return {
            settings = { AllowAddSet = true },
            modes = {
                { key = 'PetMode', label = 'Pet gear', cmd = { 'pet' }, bare = false, cycle = false, default = 'Melee',
                    values = (function () local v = {}; for _, m in ipairs(PM) do v[#v + 1] = { key = m, label = m }; end return v; end)() },
                { key = 'Weapon', label = 'Weapons', cmd = { 'weapon' }, bare = false, default = W[1].Key, values = vals },
                { key = 'Offense', label = 'Offense', cmd = { 'offense' }, bare = false, loose = 'next', default = 'Normal',
                    values = { { key = 'Normal', label = 'Normal' }, { key = 'Acc', label = 'Accuracy' }, { key = 'DD', label = 'DD' } } },
            },
            toggles = {
                { key = 'HybridDT', label = 'Hybrid DT', cmd = { 'hybrid' }, words = words },
                { key = 'PetDA', label = 'Taeon pet multi-attack', cmd = { 'petda' } },
                { key = 'AM3Set', label = 'AM3 Store TP set', cmd = { 'am3' }, default = true },
                { key = 'Ampulla', label = 'Hoxne Ampulla (ammo locked)', cmd = { 'ampulla' }, lock = { Ammo = 'Hoxne Ampulla' } },
            },
            keepers = { { key = 'Maneuvers', label = 'maneuvers', cmd = { 'man' }, mode = 'PetMode', max = 3, names = names, lists = lists,
                alias = { lightning = 'Thunder' }, blocked = { buff = 299, text = 'Overloaded: maneuvers would be wasted. Use Cooldown.' } } },
            groups = {
                { key = 'engaged', label = 'Engaged', pick = 'first' },
                { key = 'offense', label = 'Offense', pick = 'first' },
                { key = 'petidle', label = 'Pet layer while you are idle', pick = 'first' },
                { key = 'ja', label = 'Job abilities', pick = 'first' },
                { key = 'mid', label = 'Midcast', pick = 'first' },
            },
            rules = rules,
        };
    end,
    equiv = {
        dims = {
            { 'cmds', { { cmds = {} }, { cmds = { { 'pet', 'tank' } } }, { cmds = { { 'pet', 'ranged' }, { 'petda' } } }, { cmds = { { 'pet', 'nuke' } } },
                { cmds = { { 'pet', 'heal' }, { 'pet' } } }, { cmds = { { 'pet', 'zzz' } } },
                { cmds = { { 'weapon' } } }, { cmds = { { 'weapon', 'xiucoatl' } } }, { cmds = { { 'weapon', 'nope' } } },
                { cmds = { { 'offense', 'acc' } } }, { cmds = { { 'offense', 'acc' }, { 'hybrid', 'dt' } } }, { cmds = { { 'offense' }, { 'offense' } } },
                { cmds = { { 'offense', 'what' } } }, { cmds = { { 'hybrid' } } }, { cmds = { { 'am3', 'off' } } }, { cmds = { { 'petda', 'on' }, { 'am3' } } },
                { cmds = { { 'ampulla' } } }, { cmds = { { 'ampulla', 'on' }, { 'ampulla', 'on' }, { 'ampulla', 'off' } } },
                { cmds = { { 'man' } } }, { cmds = { { 'man', 'show' }, { 'man', 'fire', '2' }, { 'man' } } },
                { cmds = { { 'pet', 'tank' }, { 'man', 'wind', '3' }, { 'man', 'lightning', '1' }, { 'man' } } },
                { cmds = { { 'man', 'bogus', '1' }, { 'man', 'light', 'off' }, { 'man', 'fire', '0' }, { 'man' } } },
                { cmds = { { 'status' }, { 'nonsense' }, { 'unlock' } } } } },
            { 'buffs', { { buffs = false }, { buffs = { [272] = true } }, { buffs = { [300] = 1, [302] = 1 } }, { buffs = { [299] = 1 } } } },
            { 'pet', { { pet = false }, { pet = true, pet_name = 'Automaton', pet_status = 'Idle' }, { pet = true, pet_name = 'Automaton', pet_status = 'Engaged' } } },
            { 'mpp', { { mpp = 80 } } },
            { 'env', { { env = { 'None', 'None' } } } },
        },
        abilities = { 'Fire Maneuver', 'Light Maneuver', 'Activate', 'Deus Ex Automata', 'Overdrive', 'Ventriloquy', 'Role Reversal',
            'Tactical Switch', 'Cooldown', 'Repair', 'Maintenance', 'Deploy' },
        ws = { 'Victory Smite', 'Stringing Pummel', 'Shijin Spiral', 'Asuran Fists', 'Raging Fists', 'Spinning Attack', 'Combo', 'Howling Fist', 'Maru Kala' },
    },
};
