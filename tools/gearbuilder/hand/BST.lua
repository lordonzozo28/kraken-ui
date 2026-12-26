-- BST.lua by hand: weapon pairs (a shield off /NIN and /DNC, Kraken Club when asked, two-handers alone); engaged
-- (Kraken Club sets when held, DD overlay, hybrid DT); idle; the pet layer while the pet fights; Ready moves by
-- magic or physical; job abilities; Call Beast with the jug; Hoxne Ampulla locked in the ammo slot; weapon skills.
local DW = { 'NIN', 'DNC' };
local function sorted(set) local t = {}; for k in pairs(set or {}) do t[#t + 1] = k; end table.sort(t); return t; end
return {
    build = function (x)
        local S = x.Sets;
        local W = x.up('Weapons');
        local vals = {};
        for _, w in ipairs(W) do
            vals[#vals + 1] = { key = w.Key, label = (type(w.Main) == 'table' and w.Main.Name or w.Main),
                tags = w.TwoHanded and { 'TwoHanded' } or nil,
                set = x.set('Weapons ' .. w.Key, { Main = w.Main, Sub = w.Sub }, { 'weapons' }) };
        end
        local magic = sorted(x.up('MagicReady'));
        local ready = sorted(x.up('ReadyMoves'));
        table.insert(ready, 1, 'Sic'); table.insert(ready, 1, 'Ready');
        local shield = x.set('Off hand shield', { Sub = 'Adapa Shield' }, { 'weapons' });
        local kraken = x.set('Off hand Kraken Club', { Sub = 'Kraken Club' }, { 'weapons', 'accuracy' });
        local jug = x.set('Jug', { Ammo = { text = 'Jug' } }, { 'pet' });
        local KCW = { k = 'worn', slot = 'Sub', item = 'Kraken Club' };
        local KC = { k = 'toggle', key = 'KCSet' };
        local DD = { k = 'mode', key = 'Offense', is = 'DD' };
        local ONEH = { k = 'not', c = { k = 'mode_tag', key = 'Weapon', tag = 'TwoHanded' }, label = 'a one-handed weapon pair' };
        local PETFIGHTS = { k = 'pet', status = 'Engaged', label = 'the pet is fighting' };
        local MEFREE = { k = 'any', c = { { k = 'not', c = { k = 'status', is = 'Engaged' } }, { k = 'toggle', key = 'PetFirst' } }, label = 'you are not fighting, or pet layer while engaged is on' };
        local WEAPON_WHEN = { 'idle', 'engaged', 'resting', 'pet', 'weaponskill', 'command' };
        local rules = {
            { label = 'Ready move', when = { 'pet' }, equip = x.eq(S.PetReady) },
            { label = 'Magic Ready move', group = 'ready', when = { 'pet' }, match = { { k = 'name', any = magic } }, equip = x.eq(S.PetReadyMagic) },
            { label = 'Physical Ready move', group = 'ready', when = { 'pet' }, equip = x.eq(S.PetReadyPhys) },
            { label = 'Kraken Club, DD', group = 'engaged', when = { 'engaged' }, cond = { KC, KCW, DD }, equip = x.eq(S.EngagedKC, S.EngagedKCDD) },
            { label = 'Kraken Club', group = 'engaged', when = { 'engaged' }, cond = { KC, KCW }, equip = x.eq(S.EngagedKC) },
            { label = 'Engaged, DD', group = 'engaged', when = { 'engaged' }, cond = { DD }, equip = x.eq(S.Engaged, S.EngagedDD) },
            { label = 'Engaged', group = 'engaged', when = { 'engaged' }, equip = x.eq(S.Engaged) },
            { label = 'Hybrid DT', when = { 'engaged' }, cond = { { k = 'toggle', key = 'HybridDT' } }, equip = x.eq(S.EngagedDT) },
            { label = 'Idle', when = { 'idle', 'resting' }, equip = x.eq(S.Idle) },
            { label = 'Pet fights: melee', when = { 'idle', 'resting', 'engaged' }, cond = { PETFIGHTS, { k = 'mode', key = 'PetMode', is = 'Melee' }, MEFREE }, equip = x.eq(S.PetMelee) },
            { label = 'Pet fights: tank', when = { 'idle', 'resting', 'engaged' }, cond = { PETFIGHTS, { k = 'mode', key = 'PetMode', is = 'Tank' }, MEFREE }, equip = x.eq(S.PetTank) },
            { label = 'Ready, Sic', group = 'ja', when = { 'ability' }, match = { { k = 'name', any = ready } }, equip = x.eq(S.ReadyRecast) },
            { label = 'Reward', group = 'ja', when = { 'ability' }, match = { { k = 'name', is = 'Reward' } }, equip = x.eq(S.Reward) },
            { label = 'Charm', group = 'ja', when = { 'ability' }, match = { { k = 'name', is = 'Charm' } }, equip = x.eq(S.Charm) },
            { label = 'Tame', group = 'ja', when = { 'ability' }, match = { { k = 'name', is = 'Tame' } }, equip = x.eq(S.Tame) },
            { label = 'Call Beast', group = 'ja', when = { 'ability' }, match = { { k = 'name', any = { 'Call Beast', 'Bestial Loyalty' } } }, equip = x.eq(S.CallBeast) },
            { label = 'Spur', group = 'ja', when = { 'ability' }, match = { { k = 'name', is = 'Spur' } }, equip = x.eq(S.Spur) },
            { label = 'The jug for Call Beast', when = { 'ability' }, match = { { k = 'name', any = { 'Call Beast', 'Bestial Loyalty' } } },
                cond = { { k = 'text', key = 'Jug' }, { k = 'not', c = { k = 'toggle', key = 'Ampulla' } } }, equip = { jug } },
            { label = 'The jug, when named', group = 'jug', when = { 'command' }, cond = { { k = 'not', c = { k = 'toggle', key = 'Ampulla' } } }, equip = { jug } },
            { label = 'Magic weapon skill', group = 'ws', when = { 'weaponskill' }, match = { { k = 'name', any = { 'Primal Rend', 'Cloudsplitter' } } }, equip = x.eq(S.WSMagic) },
            { label = 'Weapon skill', group = 'ws', when = { 'weaponskill' }, equip = x.eq(S.WS) },
        };
        for _, k in ipairs(sorted(S.WSOverlay)) do
            rules[#rules + 1] = { label = k, when = { 'weaponskill' }, match = { { k = 'name', is = k } }, equip = x.eq(S.WSOverlay[k]) };
        end
        rules[#rules + 1] = { label = 'Weapons', group = 'weapons', when = WEAPON_WHEN, weapons = 'mode', mode = 'Weapon' };
        rules[#rules + 1] = { label = 'Shield off hand (no dual wield)', group = 'weapons', when = WEAPON_WHEN,
            cond = { ONEH, { k = 'not', c = { k = 'subjob', any = DW } } }, equip = { shield } };
        rules[#rules + 1] = { label = 'Kraken Club off hand', group = 'weapons', when = WEAPON_WHEN,
            cond = { ONEH, { k = 'subjob', any = DW }, { k = 'toggle', key = 'Kraken' } }, equip = { kraken } };
        local words = { dt = true, normal = false };
        return {
            settings = { AllowAddSet = true },
            modes = {
                { key = 'Weapon', label = 'Weapons', cmd = { 'weapon' }, bare = false, default = W[1].Key, apply = 'weapons', values = vals },
                { key = 'Offense', label = 'Offense', cmd = { 'offense' }, bare = false, loose = 'next', default = 'Normal',
                    values = { { key = 'Normal', label = 'Normal' }, { key = 'DD', label = 'DD' } } },
                { key = 'PetMode', label = 'Pet layer', cmd = { 'pet' }, bare = false, cycle = false, default = 'Melee',
                    values = { { key = 'Off', label = 'Off' }, { key = 'Melee', label = 'Melee' }, { key = 'Tank', label = 'Tank' } } },
            },
            toggles = {
                { key = 'Kraken', label = 'Kraken Club off hand', cmd = { 'kraken' }, default = true, words = words, apply = 'weapons' },
                { key = 'HybridDT', label = 'Hybrid DT', cmd = { 'hybrid' }, words = words },
                { key = 'PetFirst', label = 'Pet layer while engaged', cmd = { 'petfirst' }, words = words },
                { key = 'KCSet', label = 'Kraken Club engaged sets', cmd = { 'kcset' }, default = true, words = words },
                { key = 'Ampulla', label = 'Hoxne Ampulla (ammo locked)', cmd = { 'ampulla' }, words = words, lock = { Ammo = 'Hoxne Ampulla' } },
            },
            texts = { { key = 'Jug', label = 'Jug', cmd = { 'jug' }, clear = { 'none', 'off' }, apply = 'jug' } },
            groups = {
                { key = 'ready', label = 'Ready moves', pick = 'first' },
                { key = 'engaged', label = 'Engaged', pick = 'first' },
                { key = 'ja', label = 'Job abilities', pick = 'first' },
                { key = 'jug', label = 'The jug', pick = 'all' },
                { key = 'ws', label = 'Weapon skills', pick = 'first' },
                { key = 'weapons', label = 'Weapons (last, so nothing else moves them)', pick = 'all' },
            },
            rules = rules,
        };
    end,
    equiv = {
        dims = {
            { 'cmds', {
                { cmds = {} }, { cmds = { { 'weapon' } } }, { cmds = { { 'weapon', 'raetic' } } }, { cmds = { { 'weapon', 'naegling' }, { 'kraken', 'off' } } },
                { cmds = { { 'weapon', 'bogus' } } }, { cmds = { { 'kraken' } } }, { cmds = { { 'offense' } } }, { cmds = { { 'offense', 'dd' } } },
                { cmds = { { 'offense', 'what' }, { 'hybrid', 'dt' } } }, { cmds = { { 'hybrid' }, { 'kcset', 'off' } } },
                { cmds = { { 'pet', 'tank' }, { 'petfirst', 'on' } } }, { cmds = { { 'pet' }, { 'pet', 'off' } } }, { cmds = { { 'pet', 'zzz' } } },
                { cmds = { { 'jug', 'Dire', 'Broth' } } }, { cmds = { { 'jug', 'Dire', 'Broth' }, { 'ampulla' } } },
                { cmds = { { 'ampulla', 'on' }, { 'jug', 'Wispy', 'Broth' }, { 'ampulla', 'on' } } },
                { cmds = { { 'ampulla' }, { 'ampulla', 'off' }, { 'jug', 'Wispy', 'Broth' }, { 'jug', 'none' }, { 'jug' } } },
                { cmds = { { 'status' }, { 'nonsense' }, { 'unlock' } } } } },
            { 'sub', { { sub = 'NIN' }, { sub = 'WAR' } } },
            { 'worn', { { worn = false }, { worn = { Sub = 'Kraken Club' } } } },
            { 'pet', { { pet = false }, { pet = true, pet_name = 'Fatso Fargann', pet_status = 'Idle' }, { pet = true, pet_name = 'Fatso Fargann', pet_status = 'Engaged' } } },
            { 'mpp', { { mpp = 80 } } },
            { 'env', { { env = { 'None', 'None' } } } },
        },
        abilities = { 'Ready', 'Sic', 'Fireball', 'Foot Kick', 'Reward', 'Charm', 'Tame', 'Call Beast', 'Bestial Loyalty', 'Spur',
            'Killer Instinct', 'Familiar' },
        ws = { 'Decimation', 'Onslaught', 'Ruinator', 'Primal Rend', 'Cloudsplitter', 'Savage Blade', 'Calamity' },
        pet_actions = { 'Fireball', 'Foot Kick', 'Sheep Song', 'Tegmina Buffet' },
    },
};
