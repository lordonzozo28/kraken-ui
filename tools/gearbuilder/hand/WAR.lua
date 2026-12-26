-- WAR.lua by hand: stances; engaged (Kraken Club off hand, else Aftermath Lv.3 with Ukonvasara); idle; JA by name;
-- weapon skills by name.
return {
    build = function (x)
        local S = x.Sets;
        local KR = { k = 'worn', slot = 'Sub', item = 'Kraken Club' };
        local rules = {
            { label = 'Idle', when = { 'idle', 'resting' }, equip = x.eq(S.Idle) },
            { label = 'Kraken Club off hand', group = 'engaged', when = { 'engaged' }, cond = { KR }, equip = x.eq(S.EngagedKraken) },
            { label = 'Aftermath Lv.3 (Ukonvasara)', group = 'engaged', when = { 'engaged' }, cond = { { k = 'buff', name = 'Aftermath: Lv.3' }, { k = 'worn', slot = 'Main', item = 'Ukonvasara' } }, equip = x.eq(S.EngagedAM3) },
            { label = 'Engaged', group = 'engaged', when = { 'engaged' }, equip = x.eq(S.Engaged) },
        };
        local ja = {};
        for k in pairs(S.JA) do ja[#ja + 1] = k; end
        table.sort(ja);
        for _, k in ipairs(ja) do rules[#rules + 1] = { label = k, group = 'ja', when = { 'ability' }, match = { { k = 'name', is = k } }, equip = x.eq(S.JA[k]) }; end
        local ws = {};
        for k in pairs(S.WSByName) do ws[#ws + 1] = k; end
        table.sort(ws);
        for _, k in ipairs(ws) do rules[#rules + 1] = { label = k, group = 'ws', when = { 'weaponskill' }, match = { { k = 'name', is = k } }, equip = x.eq(S.WSByName[k]) }; end
        rules[#rules + 1] = { label = 'Weapon skill', group = 'ws', when = { 'weaponskill' }, equip = x.eq(S.WS) };
        return {
            settings = { AllowAddSet = true },
            modes = { x.stances(x.up('Stances'), x.up('StanceAlias')) },
            groups = { { key = 'engaged', label = 'Engaged', pick = 'first' }, { key = 'ja', label = 'Job abilities', pick = 'first' },
                { key = 'ws', label = 'Weapon skills', pick = 'first' } },
            rules = rules,
        };
    end,
    equiv = {
        dims = {
            { 'cmds', { { cmds = {} }, { cmds = { { 'ukon' } } }, { cmds = { { 'ukonvasara' } } }, { cmds = { { 'chango' } } }, { cmds = { { 'naegling' } } },
                { cmds = { { 'axes' } } }, { cmds = { { 'keep' } } }, { cmds = { { 'status' } } } } },
            { 'buffs', { { buffs = false }, { buffs = { ['Aftermath: Lv.3'] = true } } } },
            { 'worn', { { worn = false }, { worn = { Sub = 'Kraken Club' } }, { worn = { Main = 'Ukonvasara' } } } },
        },
        abilities = { 'Warcry', 'Blood Rage', 'Berserk', 'Restraint', 'Aggressor' },
        ws = { 'Upheaval', 'Savage Blade', 'Ukko\'s Fury', 'Decimation' },
    },
};
