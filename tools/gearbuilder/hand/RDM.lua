-- RDM.lua by hand: weapon pairs and main / off-hand commands (never forced otherwise); engaged by the real off hand
-- (Kraken Club, a shield or empty, or a dual wield weapon, /DNC extras), accuracy overlay, the enspell waist with
-- Crocea Mors (Hachirin-no-Obi when the day or weather matches the running enspell); idle; DT over both; fast cast
-- (Impact: Twilight Cloak); enfeebling split by spell (accuracy mode, skill, MND, duration, Saboteur); enhancing
-- (enspells, skill, Refresh, Composure on others); elemental (burst, free nuke, obi); cures; dark; divine; weapon
-- skills (magic ones with their element's obi, Sanguine Blade); key binds.
local function sorted(set) local t = {}; for k in pairs(set or {}) do t[#t + 1] = k; end table.sort(t); return t; end
return {
    build = function (x)
        local S = x.Sets;
        local W = x.up('Weapons');
        local wv = {};
        for _, w in ipairs(W) do wv[#wv + 1] = { key = w.Key, label = w.Set.Main .. ' / ' .. w.Set.Sub, set = x.set('Weapons ' .. w.Key, w.Set, { 'weapons' }) }; end
        local function slotvals(tbl, slot, skip)
            local v = {};
            for _, k in ipairs(sorted(tbl)) do if (not skip or not skip[k]) then v[#v + 1] = { key = k, label = tbl[k], set = x.set((slot == 'Main' and 'Main ' or 'Off hand ') .. k, { [slot] = tbl[k] }, { 'weapons' }) }; end end
            return v;
        end
        local SH = sorted(x.up('Shields'));
        local KR = { k = 'worn', slot = 'Sub', item = 'Kraken Club' };
        local DNC = { k = 'subjob', any = { 'DNC' } };
        local SHIELD = { k = 'any', c = { { k = 'worn', slot = 'Sub', item = false }, { k = 'worn', slot = 'Sub', any = SH } }, label = 'a shield or nothing in the off hand' };
        local function nm(list) return { k = 'name', any = list }; end
        local function start(w) return { k = 'name_has', is = w, at = 'start' }; end
        local NOTIMPACT = { k = 'not', c = { k = 'name', is = 'Impact' } };
        local ENF = { NOTIMPACT, { k = 'any', c = { { k = 'name', is = 'Dispel' }, { k = 'skill', is = 'Enfeebling Magic' } } } };
        local function skill(s) return { NOTIMPACT, { k = 'not', c = { k = 'name', is = 'Dispel' } }, { k = 'skill', is = s } }; end
        local ENH = skill('Enhancing Magic');
        local ELE = skill('Elemental Magic');
        local ens = {};
        for k in pairs(x.up('EnspellElement')) do ens[#ens + 1] = k; ens[#ens + 1] = k .. ' II'; end
        table.sort(ens);
        local rules = {
            { label = 'Kraken Club off hand', group = 'engaged', when = { 'engaged' }, cond = { KR }, equip = x.eq(S.EngagedKraken) },
            { label = 'Shield or empty off hand', group = 'engaged', when = { 'engaged' }, cond = { SHIELD }, equip = x.eq(S.Engaged) },
            { label = 'Dual wield (/DNC)', group = 'engaged', when = { 'engaged' }, cond = { DNC }, equip = x.eq(S.Engaged, S.EngagedDWDNC) },
            { label = 'Dual wield', group = 'engaged', when = { 'engaged' }, equip = x.eq(S.Engaged, S.EngagedDW) },
            { label = 'Kraken Club, /DNC', when = { 'engaged' }, cond = { KR, DNC }, equip = x.eq(S.EngagedKrakenDNC) },
            { label = 'Accuracy', when = { 'engaged' }, cond = { { k = 'toggle', key = 'Acc' } }, equip = x.eq(S.AccOverlay) },
        };
        local ORDER = x.up('EnspellBuffOrder');
        local ENS_BASE = { { k = 'mode', key = 'Enspell', is = 'auto' }, { k = 'not', c = { k = 'toggle', key = 'Acc' } }, { k = 'worn', slot = 'Main', item = 'Crocea Mors' } };
        for i, el in ipairs(ORDER) do
            local on = { k = 'any', c = { { k = 'buff', name = 93 + i }, { k = 'buff', name = 276 + i } }, label = 'en' .. el:lower() .. ' running' };
            local c1, c2 = { on, { k = 'obi', is = 'either', el = el } }, { on };
            for _, b in ipairs(ENS_BASE) do table.insert(c1, 1, b); table.insert(c2, 1, b); end
            rules[#rules + 1] = { label = el .. ' enspell: obi', group = 'enspell', when = { 'engaged' }, cond = c1, equip = x.eq(S.EnspellObi) };
            rules[#rules + 1] = { label = el .. ' enspell: sash', group = 'enspell', when = { 'engaged' }, cond = c2, equip = x.eq(S.EnspellSash) };
        end
        for _, r in ipairs({
            { label = 'Idle', when = { 'idle', 'resting' }, equip = x.eq(S.Idle) },
            { label = 'Damage taken', when = { 'idle', 'resting', 'engaged' }, cond = { { k = 'toggle', key = 'DT' } }, equip = x.eq(S.DT) },
            { label = 'Chainspell', group = 'ja', when = { 'ability' }, match = { { k = 'name', is = 'Chainspell' } }, equip = x.eq(S.Chainspell) },
            { label = 'Saboteur', group = 'ja', when = { 'ability' }, match = { { k = 'name', is = 'Saboteur' } }, equip = x.eq(S.Saboteur) },
            { label = 'Fast cast', when = { 'precast' }, equip = x.eq(S.Precast) },
            { label = 'Impact: Twilight Cloak', when = { 'precast' }, match = { { k = 'name', is = 'Impact' } }, equip = x.eq(S.PrecastImpact) },
            { label = 'Impact', when = { 'midcast' }, match = { { k = 'name', is = 'Impact' } }, equip = x.eq(S.Enfeebling, S.Impact), note = 'Twilight Cloak, accuracy set' },
            { label = 'Enfeebling', when = { 'midcast' }, match = ENF, equip = x.eq(S.Enfeebling) },
            { label = 'Accuracy for every enfeeble', group = 'enfpot', when = { 'midcast' }, match = ENF,
                cond = { { k = 'mode', key = 'EnfMode', is = 'acc' }, { k = 'buff', name = 'Stymie', is = false } }, equip = {}, note = 'accuracy set (enf acc)' },
            { label = 'Skill potency', group = 'enfpot', when = { 'midcast' }, match = { ENF[1], ENF[2], nm(sorted(x.up('EnfeebSkill'))) }, equip = x.eq(S.EnfeebleSkill), note = 'skill potency' },
            { label = 'MND potency', group = 'enfpot', when = { 'midcast' }, match = { ENF[1], ENF[2], nm(sorted(x.up('EnfeebMnd'))) }, equip = x.eq(S.EnfeebleMnd), note = 'MND potency' },
            { label = 'Duration', when = { 'midcast' }, match = { ENF[1], ENF[2], nm(sorted(x.up('EnfeebDuration'))) }, equip = x.eq(S.EnfeebleDuration), note = '+duration' },
            { label = 'Saboteur hands', when = { 'midcast' }, match = ENF, cond = { { k = 'buff', name = 'Saboteur' } }, equip = x.eq(S.SaboteurHands), note = 'SABOTEUR' },
            { label = 'Enhancing', when = { 'midcast' }, match = ENH, equip = x.eq(S.Enhancing) },
            { label = 'Enspell: skill', group = 'enh', when = { 'midcast' }, match = { ENH[1], ENH[2], ENH[3], nm(ens) }, equip = x.eq(S.EnhancingSkill), note = 'enspell skill set' },
            { label = 'Skill enhancing', group = 'enh', when = { 'midcast' }, match = { ENH[1], ENH[2], ENH[3], { k = 'any', c = { nm(sorted(x.up('SkillEnhancing'))), start('Gain-') } } },
                equip = x.eq(S.EnhancingSkill), note = 'skill set' },
            { label = 'Refresh', group = 'enh', when = { 'midcast' }, match = { ENH[1], ENH[2], ENH[3], start('Refresh') }, equip = x.eq(S.Refresh), note = 'Refresh set' },
            { label = 'Composure on another player', when = { 'midcast' }, match = ENH, cond = { { k = 'buff', name = 'Composure' }, { k = 'target', is = 'other' } },
                equip = x.eq(S.ComposureOther), note = 'COMPOSURE + empyrean bonus (on another player)' },
            { label = 'Elemental', when = { 'midcast' }, match = ELE, equip = x.eq(S.Elemental) },
            { label = 'Magic burst', when = { 'midcast' }, match = ELE, cond = { { k = 'toggle', key = 'MagicBurst' } }, equip = x.eq(S.Burst), note = 'MAGIC BURST set' },
            { label = 'Free nuke', when = { 'midcast' }, match = ELE, cond = { { k = 'toggle', key = 'FreeNuke' } }, equip = x.eq(S.FreeNuke), note = 'free nuke' },
            { label = 'Obi', when = { 'midcast' }, match = ELE, cond = { { k = 'obi', is = 'either' } }, equip = x.eq(S.Obi), note = 'Hachirin obi' },
            { label = 'Cure', when = { 'midcast' }, match = skill('Healing Magic'), cond = { { k = 'not', c = { k = 'any', c = { start('Raise'), start('Reraise') } }, label = 'not Raise or Reraise' } },
                equip = x.eq(S.Cure) },
            { label = 'Dark magic', when = { 'midcast' }, match = skill('Dark Magic'), equip = x.eq(S.Dark) },
            { label = 'Divine magic', when = { 'midcast' }, match = skill('Divine Magic'), equip = x.eq(S.Enfeebling) },
        }) do rules[#rules + 1] = r; end
        local MWS = x.up('MagicWSElement');
        local mws = sorted(MWS);
        rules[#rules + 1] = { label = 'Magic weapon skill', group = 'ws', when = { 'weaponskill' }, match = { nm(mws) }, equip = x.eq(S.MagicWS) };
        rules[#rules + 1] = { label = 'Weapon skill', group = 'ws', when = { 'weaponskill' }, equip = x.eq(S.WS) };
        rules[#rules + 1] = { label = 'Sanguine Blade', when = { 'weaponskill' }, match = { { k = 'name', is = 'Sanguine Blade' } }, equip = x.eq(S.Sanguine) };
        for _, k in ipairs(mws) do
            rules[#rules + 1] = { label = k .. ': obi', when = { 'weaponskill' }, match = { { k = 'name', is = k } }, cond = { { k = 'obi', is = 'either', el = MWS[k] } }, equip = x.eq(S.Obi), note = 'Hachirin obi' };
        end
        for _, k in ipairs(sorted(S.WSOverlay)) do
            rules[#rules + 1] = { label = k, when = { 'weaponskill' }, match = { { k = 'name', is = k } }, equip = x.eq(S.WSOverlay[k]) };
        end
        local binds, unbinds = {}, {};
        for _, b in ipairs(x.up('Binds')) do binds[#binds + 1] = '/bind ' .. b[1] .. ' ' .. b[2]; unbinds[#unbinds + 1] = '/unbind ' .. b[1]; end
        return {
            settings = { AllowAddSet = true, FastCast = 80 },
            binds = binds, unbinds = unbinds,
            modes = {
                { key = 'Weapon', label = 'Weapons', cmd = { 'weapon', 'weapons' }, default = 'none', values = wv },
                { key = 'Main', label = 'Main hand', cmd = { 'main' }, bare = false, cycle = false, default = 'none', values = slotvals(x.up('Mains'), 'Main') },
                { key = 'Sub', label = 'Off hand', cmd = { 'sub' }, bare = false, cycle = false, default = 'none', alias = { ammurapi = 'shield' },
                    values = slotvals(x.up('Subs'), 'Sub', { ammurapi = true }) },
                { key = 'EnfMode', label = 'Enfeebling', cmd = { 'enf' }, bare = false, loose = 'next', default = 'auto',
                    values = { { key = 'auto', label = 'Per spell' }, { key = 'acc', label = 'Accuracy for all' } } },
                { key = 'Enspell', label = 'Enspell waist', cmd = { 'enspell' }, bare = false, loose = 'next', default = 'auto', alias = { on = 'auto' },
                    values = { { key = 'auto', label = 'Auto' }, { key = 'off', label = 'Off' } } },
            },
            toggles = {
                { key = 'MagicBurst', label = 'Magic Burst', cmd = { 'mb', 'burst' } },
                { key = 'FreeNuke', label = 'Free Nuke', cmd = { 'freenuke' } },
                { key = 'Acc', label = 'Melee accuracy', cmd = { 'acc' } },
                { key = 'DT', label = 'Damage taken', cmd = { 'dt' } },
                { key = 'Notify', label = 'Cast notes', cmd = { 'notify' }, default = true },
            },
            groups = {
                { key = 'engaged', label = 'Engaged by off hand', pick = 'first' },
                { key = 'enspell', label = 'Enspell waist', pick = 'first' },
                { key = 'ja', label = 'Job abilities', pick = 'first' },
                { key = 'enfpot', label = 'Enfeebling potency', pick = 'first' },
                { key = 'enh', label = 'Enhancing', pick = 'first' },
                { key = 'ws', label = 'Weapon skills', pick = 'first' },
            },
            rules = rules,
        };
    end,
    equiv = {
        dims = {
            { 'cmds', { { cmds = {} }, { cmds = { { 'weapon' } } }, { cmds = { { 'weapon' }, { 'weapon' } } }, { cmds = { { 'weapons', 'croceakc' } } },
                { cmds = { { 'naeglingdw' } } }, { cmds = { { 'weapon', 'zzz' } } }, { cmds = { { 'main', 'crocea' }, { 'sub', 'gleti' } } },
                { cmds = { { 'sub', 'ammurapi' } } }, { cmds = { { 'sub' }, { 'main', 'nope' } } },
                { cmds = { { 'mb' }, { 'freenuke', 'on' } } }, { cmds = { { 'burst', 'on' }, { 'acc' } } }, { cmds = { { 'dt' }, { 'notify', 'off' } } },
                { cmds = { { 'enf' } } }, { cmds = { { 'enf', 'acc' }, { 'enspell', 'off' } } }, { cmds = { { 'enspell' }, { 'enspell', 'on' } } },
                { cmds = { { 'status' }, { 'what' }, { 'unlock' } } } } },
            { 'sub', { { sub = 'NIN' }, { sub = 'DNC' }, { sub = 'WHM' } } },
            { 'worn', { { worn = false }, { worn = { Sub = 'Kraken Club' } }, { worn = { Main = 'Crocea Mors', Sub = 'Gleti\'s Knife' } },
                { worn = { Main = 'Crocea Mors', Sub = 'Ammurapi Shield' } } } },
            { 'buffs', { { buffs = false }, { buffs = { Saboteur = true, Stymie = true } }, { buffs = { [94] = true } }, { buffs = { [278] = true, Composure = true } },
                { buffs = { Chainspell = true } }, { buffs = { [96] = true } }, { buffs = { [97] = true } }, { buffs = { [281] = true } }, { buffs = { [99] = true } } } },
            { 'env', { { env = { 'None', 'None' } }, { env = { 'Fire', 'None' } }, { env = { 'Ice', 'Wind' } }, { env = { 'Earth', 'Thunder' } },
                { env = { 'Water', 'Dark' } }, { env = { 'None', 'Light' } } } },
            { 'target', { { target_index = false }, { target_index = 1 } } },
            { 'mpp', { { mpp = 80 } } },
        },
        spells = { { 'Slow II', 'Enfeebling Magic', 'Earth' }, { 'Paralyze II', 'Enfeebling Magic', 'Ice' }, { 'Frazzle III', 'Enfeebling Magic', 'Dark' },
            { 'Distract III', 'Enfeebling Magic', 'Ice' }, { 'Sleep II', 'Enfeebling Magic', 'Dark' }, { 'Silence', 'Enfeebling Magic', 'Wind' },
            { 'Bind', 'Enfeebling Magic', 'Ice' }, { 'Gravity II', 'Enfeebling Magic', 'Wind' }, { 'Dispel', 'Enfeebling Magic', 'Dark' },
            { 'Dia III', 'Enfeebling Magic', 'Light' }, { 'Temper II', 'Enhancing Magic', 'Fire' }, { 'Phalanx II', 'Enhancing Magic', 'Light' },
            { 'Gain-STR', 'Enhancing Magic', 'Fire' }, { 'Enfire', 'Enhancing Magic', 'Fire' }, { 'Enblizzard II', 'Enhancing Magic', 'Ice' },
            { 'Refresh III', 'Enhancing Magic', 'Earth' }, { 'Haste II', 'Enhancing Magic', 'Wind' }, { 'Impact', 'Elemental Magic', 'Dark' },
            { 'Fire V', 'Elemental Magic', 'Fire' }, { 'Raise II', 'Healing Magic', 'Light' }, { 'Reraise', 'Healing Magic', 'Light' },
            { 'Cure IV', 'Healing Magic', 'Light' }, { 'Bio III', 'Dark Magic', 'Dark' }, { 'Banish II', 'Divine Magic', 'Light' } },
        abilities = { 'Chainspell', 'Saboteur', 'Composure', 'Convert' },
        ws = { 'Savage Blade', 'Death Blossom', 'Requiescat', 'Black Halo', 'Chant du Cygne', 'Aeolian Edge', 'Red Lotus Blade', 'Seraph Blade',
            'Sanguine Blade', 'Seraph Strike', 'Knights of Round' },
    },
};
