-- BRD.lua by hand: stances and off-hand commands; every cast saves the held weapons and the next default puts them
-- back (songs and casting sets swap to Carnwenhan); engaged with the Kraken Club overlay; idle; the Honor March hold
-- (Marsyas kept on 4 s); Bihu job abilities; songs by kind (lullaby, debuff, tier) with the instrument last
-- (extra songs: Daurdabla); cures, enhancing, enfeebling; weapon skills; F10 bound to extra songs.
local function sorted(set) local t = {}; for k in pairs(set or {}) do t[#t + 1] = k; end table.sort(t); return t; end
return {
    build = function (x)
        local S = x.Sets;
        local I = x.up('Instrument');
        local function inst(item) return x.set('Instrument ' .. item, { Range = item }, { 'precast', 'midcast' }); end
        local SUBS = x.up('Subs');
        local subvals = {};
        for _, k in ipairs(sorted(SUBS)) do subvals[#subvals + 1] = { key = k, label = SUBS[k], set = x.set('Off hand ' .. k, { Sub = SUBS[k] }, { 'weapons' }) }; end
        local SING = { k = 'skill', is = 'Singing' };
        local function has(w) return { k = 'name_has', is = w }; end
        local HONOR = { k = 'name', is = 'Honor March' };
        local rules = {
            { label = 'Engaged', when = { 'engaged' }, equip = x.eq(S.Engaged) },
            { label = 'Kraken Club off hand', when = { 'engaged' }, cond = { { k = 'worn', slot = 'Sub', item = 'Kraken Club' } }, equip = x.eq(S.EngagedKraken) },
            { label = 'Idle', when = { 'idle', 'resting' }, equip = x.eq(S.Idle) },
            { label = 'Honor March hold', when = { 'idle', 'resting', 'engaged' }, cond = { { k = 'toggle', key = 'Honor' } },
                equip = { x.set('Honor March hold', { Ammo = 'remove', Range = I.honor }, { 'precast' }) } },
            { label = 'Marsyas now', group = 'honor', when = { 'command' }, equip = { inst(I.honor) } },
        };
        for _, k in ipairs({ 'Soul Voice', 'Nightingale', 'Troubadour', 'Con Anima', 'Con Brio' }) do
            rules[#rules + 1] = { label = k, group = 'ja', when = { 'ability' }, match = { { k = 'name', is = k } }, equip = x.eq(S[k]) };
        end
        local more = {
            { label = 'Fast cast (weapons saved)', when = { 'precast' }, save_weapons = true, equip = x.eq(S.Precast) },
            { label = 'Honor March: Marsyas', group = 'pre_inst', when = { 'precast' }, match = { SING, HONOR }, equip = { inst(I.honor) } },
            { label = 'Song: Gjallarhorn', group = 'pre_inst', when = { 'precast' }, match = { SING }, equip = { inst(I.song) } },
            { label = 'Song', when = { 'midcast' }, match = { SING }, equip = x.eq(S.Song) },
            { label = 'Lullaby', group = 'song', when = { 'midcast' }, match = { SING, has('Lullaby') }, equip = x.eq(S.SongDebuff, S.SongLullaby) },
            { label = 'Debuff song', group = 'song', when = { 'midcast' }, match = { SING, { k = 'any', c = { has('Elegy'), has('Finale'), has('Threnody'), has('Requiem'), has('Nocturne') } } },
                equip = x.eq(S.SongDebuff) },
            { label = 'Threnody', when = { 'midcast' }, match = { SING, has('Threnody') }, cond = { { k = 'not', c = has('Lullaby') } }, equip = x.eq(S.SongThrenody) },
        };
        for _, r in ipairs(more) do rules[#rules + 1] = r; end
        for _, k in ipairs(sorted(S.SongTier)) do
            rules[#rules + 1] = { label = k, group = 'song', when = { 'midcast' }, match = { SING, has(k) }, equip = x.eq(S.SongTier[k]) };
        end
        for _, r in ipairs({
            { label = 'Extra songs: Daurdabla', group = 'inst', when = { 'midcast' }, match = { SING }, cond = { { k = 'toggle', key = 'ExtraSongs' }, { k = 'not', c = HONOR } }, equip = { inst(I.extra) } },
            { label = 'Horde Lullaby: Daurdabla', group = 'inst', when = { 'midcast' }, match = { SING, has('Lullaby'), has('Horde') }, equip = { inst(I.horde) } },
            { label = 'Lullaby: Marsyas', group = 'inst', when = { 'midcast' }, match = { SING, has('Lullaby') }, equip = { inst(I.lullaby) } },
            { label = 'Honor March: Marsyas', group = 'inst', when = { 'midcast' }, match = { SING, HONOR }, equip = { inst(I.honor) } },
            { label = 'Song: Gjallarhorn', group = 'inst', when = { 'midcast' }, match = { SING }, equip = { inst(I.song) } },
            { label = 'Cure', group = 'magic', when = { 'midcast' }, match = { { k = 'any', c = { has('Cure'), has('Cura') } } }, cond = { { k = 'not', c = SING } }, equip = x.eq(S.Cure) },
            { label = 'Enhancing', group = 'magic', when = { 'midcast' }, match = { { k = 'skill', is = 'Enhancing Magic' } }, equip = x.eq(S.Enhancing) },
            { label = 'Enfeebling', group = 'magic', when = { 'midcast' }, match = { { k = 'skill', is = 'Enfeebling Magic' } }, equip = x.eq(S.Song, S.SongDebuff) },
            { label = 'Aeolian Edge', group = 'ws', when = { 'weaponskill' }, match = { { k = 'name', is = 'Aeolian Edge' } }, equip = x.eq(S.WSAeolian) },
            { label = 'Weapon skill', group = 'ws', when = { 'weaponskill' }, equip = x.eq(S.WS) },
            { label = 'DEX weapon skill', when = { 'weaponskill' }, match = { { k = 'name', any = { 'Rudra\'s Storm', 'Evisceration', 'Exenterator' } } }, equip = x.eq(S.WSDex) },
            { label = 'Mordant Rime', when = { 'weaponskill' }, match = { { k = 'name', is = 'Mordant Rime' } }, equip = x.eq(S.WSMordant) },
        }) do rules[#rules + 1] = r; end
        return {
            settings = { AllowAddSet = true },
            binds = { '/bind F10 /lac fwd extrasongs' },
            unbinds = { '/unbind F10' },
            modes = { x.stances(x.up('Stances'), {}),
                { key = 'Offhand', label = 'Off hand', cmd = { 'sub' }, bare = false, cycle = false, default = 'kraken', values = subvals } },
            toggles = {
                { key = 'ExtraSongs', label = 'Extra songs (Daurdabla)', cmd = { 'extrasongs' } },
                { key = 'Honor', label = 'Honor March hold', cmd = { 'honor' }, timer = 4, apply = 'honor', silent = true },
            },
            groups = {
                { key = 'honor', label = 'Honor March hold', pick = 'all' },
                { key = 'ja', label = 'Job abilities', pick = 'first' },
                { key = 'pre_inst', label = 'Instrument at precast', pick = 'first' },
                { key = 'song', label = 'Songs by kind', pick = 'first' },
                { key = 'inst', label = 'Instrument', pick = 'first' },
                { key = 'magic', label = 'Other magic', pick = 'first' },
                { key = 'ws', label = 'Weapon skills', pick = 'first' },
            },
            rules = rules,
        };
    end,
    equiv = {
        dims = {
            { 'cmds', { { cmds = {} }, { cmds = { { 'naegling' } } }, { cmds = { { 'daybreak' } } }, { cmds = { { 'carnwenhan' }, { 'sub', 'fusetto' } } },
                { cmds = { { 'sub', 'ammurapi' } } }, { cmds = { { 'sub', 'nope' } } }, { cmds = { { 'sub' } } },
                { cmds = { { 'extrasongs' } } }, { cmds = { { 'extrasongs', 'on' } } }, { cmds = { { 'extrasongs', 'on' }, { 'extrasongs', 'off' } } },
                { cmds = { { 'honor' } } }, { cmds = { { 'twashtar' }, { 'honor' }, { 'extrasongs' } } },
                { cmds = { { 'status' }, { 'what' }, { 'unlock' } } } } },
            { 'worn', { { worn = false }, { worn = { Main = 'Naegling', Sub = 'Kraken Club' } } } },
            { 'mpp', { { mpp = 80 } } },
            { 'env', { { env = { 'None', 'None' } } } },
        },
        spells = { { 'Honor March', 'Singing', 'Light' }, { 'Victory March', 'Singing', 'Light' }, { 'Horde Lullaby II', 'Singing', 'Light' },
            { 'Foe Lullaby II', 'Singing', 'Light' }, { 'Carnage Elegy', 'Singing', 'Earth' }, { 'Magic Finale', 'Singing', 'Light' },
            { 'Ice Threnody II', 'Singing', 'Ice' }, { 'Foe Requiem VII', 'Singing', 'Light' }, { 'Pining Nocturne', 'Singing', 'Fire' },
            { 'Mage\'s Ballad III', 'Singing', 'Light' }, { 'Sentinel\'s Scherzo', 'Singing', 'Light' }, { 'Fire Carol II', 'Singing', 'Fire' },
            { 'Dragonfoe Mambo', 'Singing', 'Light' }, { 'Herculean Etude', 'Singing', 'Light' }, { 'Knight\'s Minne V', 'Singing', 'Light' },
            { 'Army\'s Paeon VI', 'Singing', 'Light' }, { 'Blade Madrigal', 'Singing', 'Light' }, { 'Valor Minuet V', 'Singing', 'Light' },
            { 'Cure IV', 'Healing Magic', 'Light' }, { 'Curaga', 'Healing Magic', 'Light' }, { 'Haste', 'Enhancing Magic', 'Wind' },
            { 'Slow', 'Enfeebling Magic', 'Earth' } },
        abilities = { 'Soul Voice', 'Nightingale', 'Troubadour', 'Con Anima', 'Con Brio', 'Pianissimo' },
        ws = { 'Aeolian Edge', 'Rudra\'s Storm', 'Evisceration', 'Exenterator', 'Mordant Rime', 'Savage Blade' },
    },
};
