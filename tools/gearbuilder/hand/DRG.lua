-- DRG.lua by hand: stances; engaged (Kraken Club off hand) and the Treasure Hunter tag (the first 6 s on a new target,
-- th on / off); idle; weapon skills by name. The Spirit / Soul Jump warning is chat only (not gear): left out.
return {
    build = function (x)
        local S = x.Sets;
        local rules = {
            { label = 'Idle', when = { 'idle', 'resting' }, equip = x.eq(S.Idle) },
            { label = 'Kraken Club off hand', group = 'engaged', when = { 'engaged' }, cond = { { k = 'worn', slot = 'Sub', item = 'Kraken Club' } }, equip = x.eq(S.EngagedKraken) },
            { label = 'Engaged', group = 'engaged', when = { 'engaged' }, equip = x.eq(S.Engaged) },
            { label = 'Treasure Hunter tag', when = { 'engaged' }, cond = { { k = 'toggle', key = 'TH' }, { k = 'new_target', v = 6 } }, equip = x.eq(S.TreasureHunter) },
        };
        local ws = {};
        for k in pairs(S.WSByName) do ws[#ws + 1] = k; end
        table.sort(ws);
        for _, k in ipairs(ws) do rules[#rules + 1] = { label = k, group = 'ws', when = { 'weaponskill' }, match = { { k = 'name', is = k } }, equip = x.eq(S.WSByName[k]) }; end
        rules[#rules + 1] = { label = 'Weapon skill', group = 'ws', when = { 'weaponskill' }, equip = x.eq(S.WS) };
        return {
            settings = { AllowAddSet = true },
            toggles = { { key = 'TH', label = 'Treasure Hunter tag', cmd = { 'th' }, default = true } },
            modes = { x.stances(x.up('Stances')) },
            groups = { { key = 'engaged', label = 'Engaged', pick = 'first' }, { key = 'ws', label = 'Weapon skills', pick = 'first' } },
            rules = rules,
        };
    end,
    equiv = {
        dims = {
            { 'cmds', { { cmds = {} }, { cmds = { { 'polearm' } } }, { cmds = { { 'savage' } } }, { cmds = { { 'impulse' } } },
                { cmds = { { 'th' } } }, { cmds = { { 'th', 'off' } } }, { cmds = { { 'th', 'off' }, { 'th', 'on' } } }, { cmds = { { 'th' }, { 'th' } } },
                { cmds = { { 'status' } } } } },
            { 'worn', { { worn = false }, { worn = { Sub = 'Kraken Club' } } } },
        },
        abilities = { 'Jump', 'Spirit Jump', 'Soul Jump' },
        ws = { 'Stardiver', 'Drakesbane', 'Camlann\'s Torment', 'Savage Blade', 'Impulse Drive' },
    },
};
