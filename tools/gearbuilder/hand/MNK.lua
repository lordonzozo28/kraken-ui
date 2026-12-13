-- MNK.lua by hand: stances (never forced otherwise); engaged with the Impetus body; idle; fast cast for every spell;
-- Footwork; weapon skills by name with the Impetus body (Victory Smite, Ascetic's Fury) and the Footwork feet
-- (Dragon Kick, Tornado Kick); Hoxne Ampulla held in ammo (found worn turns it on; off puts Coiste Bodhar back).
return {
    build = function (x)
        local S = x.Sets;
        local imp = x.set('Impetus body', { Body = 'Bhikku Cyclas +3' }, { 'ws', 'overlay' });
        local kick = x.set('Footwork feet', { Feet = 'Anch. Gaiters +4' }, { 'ws', 'overlay' });
        local IMP = { k = 'buff', name = 'Impetus' };
        local rules = {
            { label = 'Engaged', when = { 'engaged' }, equip = x.eq(S.Engaged) },
            { label = 'Impetus', when = { 'engaged' }, cond = { IMP }, equip = x.eq(S.Impetus) },
            { label = 'Idle', when = { 'idle', 'resting' }, equip = x.eq(S.Idle) },
            { label = 'Fast cast', when = { 'precast' }, equip = x.eq(S.Precast) },
            { label = 'Footwork', when = { 'ability' }, match = { { k = 'name', is = 'Footwork' } }, equip = x.eq(S.Footwork) },
        };
        local ws = {};
        for k in pairs(S.WSByName) do ws[#ws + 1] = k; end
        table.sort(ws);
        for _, k in ipairs(ws) do rules[#rules + 1] = { label = k, group = 'ws', when = { 'weaponskill' }, match = { { k = 'name', is = k } }, equip = x.eq(S.WSByName[k]) }; end
        rules[#rules + 1] = { label = 'Weapon skill', group = 'ws', when = { 'weaponskill' }, equip = x.eq(S.WS) };
        rules[#rules + 1] = { label = 'Impetus body', when = { 'weaponskill' }, match = { { k = 'name', any = { 'Victory Smite', 'Ascetic\'s Fury' } } }, cond = { IMP }, equip = { imp } };
        rules[#rules + 1] = { label = 'Footwork feet', when = { 'weaponskill' }, match = { { k = 'name', any = { 'Dragon Kick', 'Tornado Kick' } } }, cond = { { k = 'buff', name = 'Footwork' } }, equip = { kick } };
        return {
            settings = { AllowAddSet = true },
            modes = { x.stances(x.up('Stances'), x.up('StanceAlias')) },
            toggles = {
                { key = 'Ampulla', label = 'Hoxne Ampulla (ammo held)', cmd = { 'ampulla' }, lock = { Ammo = 'Hoxne Ampulla' },
                    unlock_to = { Ammo = 'Coiste Bodhar' }, worn_on = 5, each_time = true },
            },
            groups = { { key = 'ws', label = 'Weapon skills', pick = 'first' } },
            rules = rules,
        };
    end,
    equiv = {
        dims = {
            { 'cmds', { { cmds = {} }, { cmds = { { 'vere' } } }, { cmds = { { 'verethragna' } } }, { cmds = { { 'godhands' } } }, { cmds = { { 'staff' } } },
                { cmds = { { 'ampulla' } } }, { cmds = { { 'ampulla', 'on' }, { 'ampulla', 'on' } } }, { cmds = { { 'ampulla' }, { 'ampulla' } } },
                { cmds = { { 'ampulla', 'off' } } }, { cmds = { { 'ampulla', 'on' }, { 'staff' }, { 'ampulla', 'off' } } },
                { cmds = { { 'status' }, { 'what' }, { 'unlock' } } } } },
            { 'buffs', { { buffs = false }, { buffs = { Impetus = true } }, { buffs = { Footwork = true } }, { buffs = { Impetus = true, Footwork = true } } } },
            { 'worn', { { worn = false }, { worn = { Ammo = 'Hoxne Ampulla' } }, { worn = { Main = 'Godhands' } } } },
            { 'mpp', { { mpp = 80 } } },
            { 'env', { { env = { 'None', 'None' } } } },
        },
        abilities = { 'Footwork', 'Impetus', 'Focus', 'Dodge', 'Chakra' },
        ws = { 'Victory Smite', 'Ascetic\'s Fury', 'Dragon Kick', 'Tornado Kick', 'Shijin Spiral', 'Howling Fist', 'Raging Fists', 'Asuran Fists', 'Cataclysm', 'Final Heaven' },
    },
};
