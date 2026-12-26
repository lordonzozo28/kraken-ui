-- NIN.lua by hand: stances (tauret keeps a Kraken Club or Kunimitsu off hand, "tauret kraken" names one) and off-hand
-- commands; engaged: no shadows with Yonin up turns to the Malignance wall, else the offense frame with the dual wield
-- ladder by estimated magic haste and the Tauret overlay; Kraken Club overlay; Sange hands; idle with Dusk-to-Dawn
-- feet; fast cast; Utsusemi swaps the off hand to Yagyu Darkblade and puts the held weapons back after; ninjutsu;
-- weapon skills (Aeolian Edge alone, magic ones, the rest by overlay); Hoxne Ampulla locks ammo (Seki Shuriken after).
local HASTE = { { name = 'Haste', v = 15 }, { name = 'Embrava', v = 10 }, { name = 'Haste Samba', v = 5 }, { name = 'March', v = 7, each = true } };
local function sorted(set) local t = {}; for k in pairs(set or {}) do t[#t + 1] = k; end table.sort(t); return t; end
return {
    build = function (x)
        local S = x.Sets;
        local stance = x.stances(x.up('Stances'), x.up('StanceAlias') or {});
        for _, v in ipairs(stance.values) do
            if (v.key == 'tauret') then v.set = x.set('Stance tauret', { Main = 'Tauret' }, { 'weapons' }); v.arg_cmd = 'sub'; end
        end
        stance.apply = 'tauret';
        local SUBS = x.up('Subs');
        local subvals = {};
        for _, k in ipairs(sorted(SUBS)) do subvals[#subvals + 1] = { key = k, label = (type(SUBS[k]) == 'table' and (SUBS[k].Name .. ' ' .. SUBS[k].AugPath) or SUBS[k]), set = x.set('Off hand ' .. k, { Sub = SUBS[k] }, { 'weapons' }) }; end
        local kuni = x.set('Off hand Kunimitsu (Tauret)', { Sub = 'Kunimitsu' }, { 'weapons' });
        local yagyu = x.set('Yagyu Darkblade', { Sub = 'Yagyu Darkblade' }, { 'weapons', 'precast' });
        local tekko = x.set('Sange hands', { Hands = 'Hachiya Tekko +4' }, { 'engaged', 'overlay' });
        local SHADOWS = { k = 'any', c = { { k = 'buff', name = 66 }, { k = 'buff', name = 444 }, { k = 'buff', name = 445 }, { k = 'buff', name = 446 } }, label = 'shadows up' };
        local TURTLE = { k = 'all', c = { { k = 'not', c = SHADOWS }, { k = 'buff', name = 'Yonin' } }, label = 'no shadows, Yonin up' };
        local NOTTURTLE = { k = 'not', c = TURTLE, label = 'not turtling' };
        local AMP = { k = 'toggle', key = 'Ampulla' };
        local UTSU = { { k = 'skill', is = 'Ninjutsu' }, { k = 'name_has', is = 'Utsusemi' } };
        local function haste(v) return { k = 'buff_sum', parts = HASTE, op = '>=', v = v }; end
        local MW = sorted(x.up('MagicWS'));
        local rules = {
            { label = 'Tauret off hand', group = 'tauret', when = { 'command' }, cond = { { k = 'mode', key = 'Stance', is = 'tauret' },
                { k = 'not', c = { k = 'any', c = { { k = 'worn', slot = 'Sub', item = 'Kraken Club' }, { k = 'worn', slot = 'Sub', item = 'Kunimitsu' } } } } },
                equip = { kuni } },
            { label = 'No shadows, Yonin: DT wall', group = 'engaged', when = { 'engaged' }, cond = { TURTLE }, equip = x.eq(S.Shadowless) },
            { label = 'Engaged', group = 'engaged', when = { 'engaged' }, equip = x.eq(S.Engaged) },
            { label = 'Haste capped (34+)', group = 'dw', when = { 'engaged' }, cond = { NOTTURTLE, haste(34) }, equip = x.eq(S.CapHaste) },
            { label = 'High haste (25+)', group = 'dw', when = { 'engaged' }, cond = { NOTTURTLE, haste(25) }, equip = x.eq(S.HighHaste) },
            { label = 'Mid haste (12+)', group = 'dw', when = { 'engaged' }, cond = { NOTTURTLE, haste(12) }, equip = x.eq(S.MidHaste) },
            { label = 'Tauret cleave', when = { 'engaged' }, cond = { NOTTURTLE, { k = 'worn', slot = 'Main', item = 'Tauret' } }, equip = x.eq(S.TauretOverlay) },
            { label = 'Kraken Club off hand', when = { 'engaged' }, cond = { { k = 'worn', slot = 'Sub', item = 'Kraken Club' } }, equip = x.eq(S.KrakenOverlay) },
            { label = 'Sange: throwing hands', when = { 'engaged' }, cond = { { k = 'buff', name = 'Sange' }, { k = 'not', c = AMP } }, equip = { tekko } },
            { label = 'Idle', when = { 'idle', 'resting' }, equip = x.eq(S.Idle) },
            { label = 'Dusk to dawn', when = { 'idle', 'resting' }, cond = { { k = 'time', from = 17, to = 7 } }, equip = x.eq(S.IdleNight) },
            { label = 'Sange', when = { 'ability' }, match = { { k = 'name', is = 'Sange' } }, equip = x.eq(S.Sange) },
            { label = 'Fast cast', when = { 'precast' }, equip = x.eq(S.Precast) },
            { label = 'Utsusemi', when = { 'precast' }, match = UTSU, save_weapons = true, equip = { x.eq(S.PrecastUtsusemi)[1], yagyu } },
            { label = 'Elemental ninjutsu', group = 'nin', when = { 'midcast' }, match = { { k = 'skill', is = 'Ninjutsu' }, { k = 'name_has', is = 'ton:' } }, equip = x.eq(S.NinjutsuElemental) },
            { label = 'Utsusemi', group = 'nin', when = { 'midcast' }, match = UTSU, equip = { x.eq(S.Ninjutsu)[1], x.eq(S.UtsusemiOverlay)[1], yagyu } },
            { label = 'Ninjutsu', group = 'nin', when = { 'midcast' }, match = { { k = 'skill', is = 'Ninjutsu' } }, equip = x.eq(S.Ninjutsu) },
            { label = 'Aeolian Edge', group = 'ws', when = { 'weaponskill' }, match = { { k = 'name', is = 'Aeolian Edge' } }, equip = x.eq(S.AeolianEdge) },
            { label = 'Blade: Ei', group = 'ws', when = { 'weaponskill' }, match = { { k = 'name', is = 'Blade: Ei' } }, equip = x.eq(S.MagicWS, S.BladeEi) },
            { label = 'Magic weapon skill', group = 'ws', when = { 'weaponskill' }, match = { { k = 'name', any = MW } }, equip = x.eq(S.MagicWS) },
            { label = 'Weapon skill', group = 'ws', when = { 'weaponskill' }, equip = x.eq(S.WS) },
        };
        for _, k in ipairs(sorted(S.WSOverlay)) do
            rules[#rules + 1] = { label = k, when = { 'weaponskill' }, match = { { k = 'name', is = k } }, equip = x.eq(S.WSOverlay[k]) };
        end
        return {
            settings = { AllowAddSet = true },
            modes = { stance, { key = 'Offhand', label = 'Off hand', cmd = { 'sub' }, bare = false, cycle = false, default = 'kunimitsu',
                alias = { kclub = 'kraken', kuni = 'kunimitsu' }, values = subvals } },
            toggles = {
                { key = 'Ampulla', label = 'Hoxne Ampulla (ammo locked)', cmd = { 'ampulla' }, args = false, lock = { Ammo = 'Hoxne Ampulla' },
                    unlock_to = { Ammo = 'Seki Shuriken' } },
            },
            groups = {
                { key = 'tauret', label = 'Tauret off hand', pick = 'all' },
                { key = 'engaged', label = 'Engaged', pick = 'first' },
                { key = 'dw', label = 'Dual wield ladder', pick = 'first' },
                { key = 'nin', label = 'Ninjutsu', pick = 'first' },
                { key = 'ws', label = 'Weapon skills', pick = 'first' },
            },
            rules = rules,
        };
    end,
    equiv = {
        dims = {
            { 'cmds', { { cmds = {} }, { cmds = { { 'heishi' } } }, { cmds = { { 'fudo' } } }, { cmds = { { 'naegling' } } },
                { cmds = { { 'tauret' } } }, { cmds = { { 'naegling' }, { 'tauret' } } }, { cmds = { { 'tauret', 'kraken' } } }, { cmds = { { 'tauret', 'kuni' } } },
                { cmds = { { 'kikoku' }, { 'sub', 'fudo' } } }, { cmds = { { 'sub', 'kraken' } } }, { cmds = { { 'sub', 'bogus' } } },
                { cmds = { { 'ampulla' } } }, { cmds = { { 'ampulla', 'on' }, { 'ampulla', 'on' } } },
                { cmds = { { 'status' }, { 'what' }, { 'unlock' } } } } },
            { 'buffs', { { buffs = false }, { buffs = { [446] = true } }, { buffs = { Yonin = true } }, { buffs = { Yonin = true, [66] = true } },
                { buffs = { Haste = true } }, { buffs = { Haste = true, March = 2 } }, { buffs = { Haste = true, Embrava = true, March = 2 } },
                { buffs = { Sange = true, [445] = true } } } },
            { 'worn', { { worn = false }, { worn = { Sub = 'Kraken Club' } }, { worn = { Main = 'Tauret', Sub = 'Kraken Club' } },
                { worn = { Main = { Name = 'Fudo Masamune', AugPath = 'A' }, Sub = { Name = 'Fudo Masamune', AugPath = 'C' } } } } },
            { 'time', { { time = 12 }, { time = 20 } } },
            { 'mpp', { { mpp = 80 } } },
            { 'env', { { env = { 'None', 'None' } } } },
        },
        spells = { { 'Utsusemi: Ni', 'Ninjutsu', 'Water' }, { 'Utsusemi: Ichi', 'Ninjutsu', 'Water' }, { 'Katon: San', 'Ninjutsu', 'Fire' },
            { 'Kurayami: Ni', 'Ninjutsu', 'Dark' }, { 'Migawari: Ichi', 'Ninjutsu', 'Dark' } },
        abilities = { 'Sange', 'Yonin', 'Innin', 'Mijin Gakure' },
        ws = { 'Blade: Shun', 'Blade: Metsu', 'Blade: Ku', 'Blade: Hi', 'Savage Blade', 'Blade: Chi', 'Blade: Ei', 'Blade: Teki', 'Aeolian Edge', 'Blade: Ten' },
    },
};
