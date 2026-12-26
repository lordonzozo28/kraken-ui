-- THF.lua by hand: idle; engaged by offense mode (Kraken Club in either hand counts as KCLUB); weapon skills by name.
local KR = { k = 'any', c = { { k = 'worn', slot = 'either', item = 'Kraken Club' }, { k = 'mode', key = 'Offense', is = 'KCLUB' } } };
return {
    build = function (x)
        local S = x.Sets;
        return {
            settings = { AllowAddSet = true },
            modes = { { key = 'Offense', label = 'Offense', cmd = { 'mode' }, bare = false, default = 'Normal',
                values = { { key = 'Normal', label = 'Normal' }, { key = 'TH', label = 'Treasure Hunter' }, { key = 'KCLUB', label = 'Kraken Club' } } } },
            groups = { { key = 'engaged', label = 'Engaged', pick = 'first' }, { key = 'ws', label = 'Weapon skills', pick = 'first' } },
            rules = {
                { label = 'Idle', when = { 'idle', 'resting' }, equip = x.eq(S.Idle) },
                { label = 'Kraken Club', group = 'engaged', when = { 'engaged' }, cond = { KR }, equip = x.eq(S.EngagedKCLUB) },
                { label = 'Treasure Hunter', group = 'engaged', when = { 'engaged' }, cond = { { k = 'mode', key = 'Offense', is = 'TH' } }, equip = x.eq(S.EngagedTH) },
                { label = 'Engaged', group = 'engaged', when = { 'engaged' }, equip = x.eq(S.Engaged) },
                { label = 'Aeolian Edge', group = 'ws', when = { 'weaponskill' }, match = { { k = 'name', is = 'Aeolian Edge' } }, equip = x.eq(S.WSByName['Aeolian Edge']) },
                { label = 'Weapon skill', group = 'ws', when = { 'weaponskill' }, equip = x.eq(S.WS) },
            },
        };
    end,
    equiv = {
        dims = {
            { 'cmds', { { cmds = {} }, { cmds = { { 'mode' } } }, { cmds = { { 'mode' }, { 'mode' } } }, { cmds = { { 'mode', 'th' } } },
                { cmds = { { 'mode', 'KCLUB' } } }, { cmds = { { 'mode', 'th' }, { 'mode', 'normal' } } }, { cmds = { { 'mode', 'bogus' } } },
                { cmds = { { 'th' } } }, { cmds = { { 'status' }, { 'unlock' } } } } },
            { 'worn', { { worn = false }, { worn = { Sub = 'Kraken Club' } }, { worn = { Main = 'Kraken Club' } } } },
        },
        ws = { 'Aeolian Edge', 'Rudra\'s Storm', 'Evisceration' },
    },
};
