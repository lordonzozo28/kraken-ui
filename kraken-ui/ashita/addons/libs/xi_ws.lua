-- wsdata.lua : FFXI weapon skill skillchain properties + SMN blood pacts.
-- Source: BG-wiki (Category:Weapon_Skills, Category:Blood_Pact), fetched 2026-11-27.
-- Effect strings are short summaries; entries marked -- unverified were not confirmed on BG-wiki.

local ws = {
    -- Katana
    ['Blade: Shun']   = { 'Light', 'Fusion', 'Impaction' },
    ['Blade: Hi']     = { 'Darkness', 'Gravitation' },
    ['Blade: Ten']    = { 'Gravitation' },
    ['Blade: Ku']     = { 'Gravitation', 'Transfixion' },
    ['Blade: Metsu']  = { 'Darkness', 'Fragmentation' },
    ['Blade: Kamu']   = { 'Fragmentation', 'Compression' },
    ['Blade: Chi']    = { 'Impaction', 'Transfixion' },
    ['Blade: Teki']   = { 'Reverberation' },
    ['Blade: To']     = { 'Detonation', 'Induration' },
    ['Blade: Ei']     = { 'Compression' },
    ['Blade: Jin']    = { 'Detonation', 'Impaction' },
    ['Blade: Retsu']  = { 'Scission' },
    -- Sword
    ['Savage Blade']     = { 'Fragmentation', 'Scission' },
    ['Sanguine Blade']   = {}, -- magical, no skillchain property
    ['Seraph Blade']     = { 'Scission' },
    ['Requiescat']       = { 'Darkness', 'Gravitation', 'Scission' },
    ['Chant du Cygne']   = { 'Light', 'Distortion' },
    ['Red Lotus Blade']  = { 'Liquefaction', 'Detonation' },
    ['Death Blossom']    = { 'Fragmentation', 'Distortion' },
    ['Knights of Round'] = { 'Light', 'Fusion' },
    ['Atonement']        = { 'Fusion', 'Reverberation' },
    -- Dagger
    ['Aeolian Edge']   = { 'Scission', 'Detonation', 'Impaction' },
    ['Evisceration']   = { 'Gravitation', 'Transfixion' },
    ["Rudra's Storm"]  = { 'Darkness', 'Distortion' },
    ['Exenterator']    = { 'Light', 'Fragmentation', 'Scission' },
    ['Pyrrhic Kleos']  = { 'Distortion', 'Scission' },
    ['Shark Bite']     = { 'Fragmentation' },
    ['Dancing Edge']   = { 'Scission', 'Detonation' },
    ['Mandalic Stab']  = { 'Fusion', 'Compression' },
    -- Hand-to-Hand
    ['Victory Smite']    = { 'Light', 'Fragmentation' },
    ['Shijin Spiral']    = { 'Light', 'Fusion', 'Reverberation' },
    ['Stringing Pummel'] = { 'Gravitation', 'Liquefaction' },
    ['Howling Fist']     = { 'Impaction', 'Transfixion' },
    ['Raging Fists']     = { 'Impaction' },
    ['Asuran Fists']     = { 'Gravitation', 'Liquefaction' },
    ['Combo']            = { 'Impaction' },
    ['Spinning Attack']  = { 'Liquefaction', 'Impaction' },
    ['Dragon Kick']      = { 'Fragmentation' },
    ['Tornado Kick']     = { 'Detonation', 'Induration', 'Impaction' },
    -- Club
    ['Black Halo']       = { 'Fragmentation', 'Compression' },
    ['Seraph Strike']    = { 'Impaction' },
    ['Judgment']         = { 'Impaction' },
    ['Flash Nova']       = { 'Reverberation', 'Induration' },
    ['Hexa Strike']      = { 'Fusion' },
    ['Realmrazer']       = { 'Light', 'Fusion', 'Impaction' },
    ['Exudation']        = { 'Darkness', 'Fragmentation' },
    ['Starlight']        = {}, -- MP restore, no skillchain property
    ['Moonlight']        = {}, -- party MP restore, no skillchain property
    -- Axe
    ['Decimation']    = { 'Fusion', 'Reverberation' },
    ['Ruinator']      = { 'Darkness', 'Distortion', 'Detonation' },
    ['Onslaught']     = { 'Darkness', 'Gravitation' },
    ['Primal Rend']   = { 'Gravitation', 'Reverberation' },
    ['Cloudsplitter'] = { 'Darkness', 'Fragmentation' },
    ['Mistral Axe']   = { 'Fusion' },
    ['Calamity']      = { 'Scission', 'Impaction' },
    ['Rampage']       = { 'Scission' },
    -- Great Axe
    ['Upheaval']      = { 'Light', 'Fusion', 'Compression' },
    ['Fell Cleave']   = { 'Scission', 'Detonation' },
    ['Steel Cyclone'] = { 'Distortion', 'Detonation' },
    -- Scythe
    ['Entropy']      = { 'Darkness', 'Gravitation', 'Reverberation' },
    ['Catastrophe']  = { 'Darkness', 'Gravitation' },
    ['Cross Reaper'] = { 'Distortion' },
    ['Insurgency']   = { 'Fusion', 'Compression' },
    ['Quietus']      = { 'Darkness', 'Distortion' },
    -- Great Sword
    ['Torcleaver']   = { 'Light', 'Distortion' },
    ['Resolution']   = { 'Light', 'Fragmentation', 'Scission' },
    -- Marksmanship
    ['Last Stand']   = { 'Light', 'Fusion', 'Reverberation' },
    ['Wildfire']     = { 'Darkness', 'Gravitation' },
    ['Trueflight']   = { 'Fragmentation', 'Scission' },
    ['Coronach']     = { 'Darkness', 'Fragmentation' },
    ['Hot Shot']     = { 'Liquefaction', 'Transfixion' },
    -- Archery
    ['Apex Arrow']        = { 'Light', 'Fragmentation', 'Transfixion' },
    ['Flaming Arrow']     = { 'Liquefaction', 'Transfixion' },
    ["Jishnu's Radiance"] = { 'Light', 'Fusion' },
    ['Empyreal Arrow']    = { 'Fusion', 'Transfixion' },
    -- Great Katana
    ['Tachi: Fudo']     = { 'Light', 'Distortion' },
    ['Tachi: Shoha']    = { 'Light', 'Fragmentation', 'Compression' },
    ['Tachi: Kasha']    = { 'Fusion', 'Compression' },
    ['Tachi: Jinpu']    = { 'Scission', 'Detonation' },
    ['Tachi: Ageha']    = { 'Compression', 'Scission' },
    ['Tachi: Rana']     = { 'Gravitation', 'Induration' },
    ['Tachi: Gekko']    = { 'Distortion', 'Reverberation' },
    ['Tachi: Yukikaze'] = { 'Induration', 'Detonation' },
    ['Tachi: Kaiten']   = { 'Light', 'Fragmentation' },
    -- Staff
    ['Omniscience']      = { 'Gravitation', 'Transfixion' },
    ['Myrkr']            = {}, -- MP restore, no skillchain property
    ['Shattersoul']      = { 'Darkness', 'Gravitation', 'Induration' },
    ['Cataclysm']        = { 'Reverberation', 'Compression' },
    ['Retribution']      = { 'Gravitation', 'Reverberation' },
    ['Garland of Bliss'] = { 'Fusion', 'Reverberation' },
}

-- Blood pacts. type: 'rage'|'ward'; kind: 'phys'|'magic'|'buff'|'debuff'|'heal'.
-- Pact names, rage/ward, phys/magic and SC from BG-wiki Category:Blood_Pact.
-- Effect text for wards/buffs is a short summary from general game knowledge.
local pacts = {
    Carbuncle = {
        spell = 'Carbuncle',
        { name='Searing Light', type='rage', kind='magic', effect='astral flow: AoE light dmg' },
        { name='Poison Nails', type='rage', kind='phys', effect='phys + poison', sc={ 'Transfixion' } },
        { name='Meteorite', type='rage', kind='magic', effect='light magic dmg' },
        { name='Holy Mist', type='rage', kind='magic', effect='AoE light magic dmg' },
        { name='Healing Ruby', type='ward', kind='heal', effect='single-target cure' },
        { name='Shining Ruby', type='ward', kind='buff', effect='party Protect+Shell', best=true },
        { name='Glittering Ruby', type='ward', kind='buff', effect='party random stat boost' },
        { name='Healing Ruby II', type='ward', kind='heal', effect='party cure' },
        { name='Soothing Ruby', type='ward', kind='heal', effect='party erase debuffs' },
        { name='Pacifying Ruby', type='ward', kind='debuff', effect='target dispel/TP-lower' }, -- unverified effect
    },
    Ifrit = {
        spell = 'Ifrit',
        { name='Inferno', type='rage', kind='magic', effect='astral flow: AoE fire dmg' },
        { name='Punch', type='rage', kind='phys', effect='1-hit phys', sc={ 'Liquefaction' } },
        { name='Fire II', type='rage', kind='magic', effect='fire magic dmg' },
        { name='Burning Strike', type='rage', kind='phys', effect='hybrid phys+fire', sc={ 'Impaction' } },
        { name='Double Punch', type='rage', kind='phys', effect='2-hit phys', sc={ 'Compression' } },
        { name='Fire IV', type='rage', kind='magic', effect='fire magic dmg' },
        { name='Flaming Crush', type='rage', kind='phys', effect='hybrid 3-hit phys+fire', sc={ 'Fusion', 'Reverberation' }, best=true },
        { name='Meteor Strike', type='rage', kind='magic', effect='fire magic dmg' },
        { name='Conflag Strike', type='rage', kind='magic', effect='fire breath dmg + burn' },
        { name='Crimson Howl', type='ward', kind='buff', effect='party Warcry' },
        { name='Inferno Howl', type='ward', kind='buff', effect='party Enfire + attack' },
    },
    Titan = {
        spell = 'Titan',
        { name='Earthen Fury', type='rage', kind='magic', effect='astral flow: AoE earth dmg' },
        { name='Rock Throw', type='rage', kind='phys', effect='phys + Slow', sc={ 'Scission' } },
        { name='Stone II', type='rage', kind='magic', effect='earth magic dmg' },
        { name='Rock Buster', type='rage', kind='phys', effect='phys + Bind', sc={ 'Reverberation' } },
        { name='Megalith Throw', type='rage', kind='phys', effect='phys + Slow', sc={ 'Induration' } },
        { name='Stone IV', type='rage', kind='magic', effect='earth magic dmg' },
        { name='Mountain Buster', type='rage', kind='phys', effect='phys + Bind', sc={ 'Gravitation', 'Induration' } },
        { name='Geocrush', type='rage', kind='magic', effect='earth magic dmg + stun' },
        { name='Crag Throw', type='rage', kind='phys', effect='phys + Slow', sc={ 'Gravitation', 'Scission' }, best=true },
        { name='Earthen Ward', type='ward', kind='buff', effect='party Stoneskin' },
        { name='Earthen Armor', type='ward', kind='buff', effect='party dmg reduction' },
    },
    Leviathan = {
        spell = 'Leviathan',
        { name='Tidal Wave', type='rage', kind='magic', effect='astral flow: AoE water dmg' },
        { name='Barracuda Dive', type='rage', kind='phys', effect='1-hit phys', sc={ 'Reverberation' } },
        { name='Water II', type='rage', kind='magic', effect='water magic dmg' },
        { name='Tail Whip', type='rage', kind='phys', effect='phys + Weight', sc={ 'Detonation' } },
        { name='Water IV', type='rage', kind='magic', effect='water magic dmg' },
        { name='Spinning Dive', type='rage', kind='phys', effect='phys dmg', sc={ 'Distortion', 'Detonation' } },
        { name='Grand Fall', type='rage', kind='magic', effect='water magic dmg', best=true },
        { name='Slowga', type='ward', kind='debuff', effect='AoE Slow' },
        { name='Spring Water', type='ward', kind='heal', effect='party cure + erase' },
        { name='Tidal Roar', type='ward', kind='debuff', effect='AoE attack down' },
        { name='Soothing Current', type='ward', kind='buff', effect='party cure potency received+' },
    },
    Garuda = {
        spell = 'Garuda',
        { name='Aerial Blast', type='rage', kind='magic', effect='astral flow: AoE wind dmg' },
        { name='Claw', type='rage', kind='phys', effect='1-hit phys', sc={ 'Detonation' } },
        { name='Aero II', type='rage', kind='magic', effect='wind magic dmg' },
        { name='Aero IV', type='rage', kind='magic', effect='wind magic dmg' },
        { name='Predator Claws', type='rage', kind='phys', effect='3-hit phys', sc={ 'Fragmentation', 'Scission' }, best=true },
        { name='Wind Blade', type='rage', kind='magic', effect='wind magic dmg' },
        { name='Aerial Armor', type='ward', kind='buff', effect='party Blink' },
        { name='Whispering Wind', type='ward', kind='heal', effect='party cure' },
        { name='Hastega', type='ward', kind='buff', effect='party Haste' },
        { name='Fleet Wind', type='ward', kind='buff', effect='party movement speed' },
        { name='Hastega II', type='ward', kind='buff', effect='party Haste', best=true },
    },
    Shiva = {
        spell = 'Shiva',
        { name='Diamond Dust', type='rage', kind='magic', effect='astral flow: AoE ice dmg' },
        { name='Axe Kick', type='rage', kind='phys', effect='1-hit phys', sc={ 'Induration' } },
        { name='Blizzard II', type='rage', kind='magic', effect='ice magic dmg' },
        { name='Double Slap', type='rage', kind='phys', effect='2-hit phys', sc={ 'Scission' } },
        { name='Blizzard IV', type='rage', kind='magic', effect='ice magic dmg' },
        { name='Rush', type='rage', kind='phys', effect='5-hit phys', sc={ 'Distortion', 'Scission' } },
        { name='Heavenly Strike', type='rage', kind='magic', effect='ice magic dmg' },
        { name='Frost Armor', type='ward', kind='buff', effect='party Ice Spikes' },
        { name='Sleepga', type='ward', kind='debuff', effect='AoE Sleep' },
        { name='Diamond Storm', type='ward', kind='debuff', effect='AoE evasion down' },
        { name='Crystal Blessing', type='ward', kind='buff', effect='party TP bonus', best=true },
    },
    Ramuh = {
        spell = 'Ramuh',
        { name='Judgment Bolt', type='rage', kind='magic', effect='astral flow: AoE thunder dmg' },
        { name='Shock Strike', type='rage', kind='phys', effect='phys + Stun', sc={ 'Impaction' } },
        { name='Thunder II', type='rage', kind='magic', effect='thunder magic dmg' },
        { name='Thunderspark', type='rage', kind='magic', effect='AoE thunder dmg + paralyze' },
        { name='Thunder IV', type='rage', kind='magic', effect='thunder magic dmg' },
        { name='Chaotic Strike', type='rage', kind='phys', effect='3-hit phys + stun', sc={ 'Fragmentation', 'Transfixion' } },
        { name='Thunderstorm', type='rage', kind='magic', effect='AoE thunder dmg' },
        { name='Volt Strike', type='rage', kind='phys', effect='phys + stun', sc={ 'Fragmentation', 'Scission' }, best=true },
        { name='Rolling Thunder', type='ward', kind='buff', effect='party Enthunder' },
        { name='Lightning Armor', type='ward', kind='buff', effect='party Shock Spikes' },
        { name='Shock Squall', type='ward', kind='debuff', effect='AoE Stun' },
    },
    Fenrir = {
        spell = 'Fenrir',
        { name='Howling Moon', type='rage', kind='magic', effect='astral flow: AoE dark dmg' },
        { name='Moonlit Charge', type='rage', kind='phys', effect='phys + Blind', sc={ 'Compression' } },
        { name='Crescent Fang', type='rage', kind='phys', effect='phys + Paralyze', sc={ 'Transfixion' } },
        { name='Eclipse Bite', type='rage', kind='phys', effect='3-hit phys', sc={ 'Gravitation', 'Scission' } },
        { name='Lunar Bay', type='rage', kind='magic', effect='dark magic dmg' },
        { name='Impact', type='rage', kind='magic', effect='dark magic dmg + stat down', best=true },
        { name='Lunar Cry', type='ward', kind='debuff', effect='AoE acc/eva down' },
        { name='Lunar Roar', type='ward', kind='debuff', effect='AoE dispel' },
        { name='Ecliptic Growl', type='ward', kind='buff', effect='party stats up (moon phase)' },
        { name='Ecliptic Howl', type='ward', kind='buff', effect='party acc/eva (moon phase)' },
        { name='Heavenward Howl', type='ward', kind='buff', effect='party Moonlit/Endrain (moon phase)' },
    },
    Diabolos = {
        spell = 'Diabolos',
        { name='Ruinous Omen', type='rage', kind='magic', effect='astral flow: %HP dmg' },
        { name='Camisado', type='rage', kind='phys', effect='1-hit phys', sc={ 'Compression' } },
        { name='Nether Blast', type='rage', kind='magic', effect='dark breath dmg' },
        { name='Night Terror', type='rage', kind='magic', effect='dark magic dmg', best=true },
        { name='Blindside', type='rage', kind='phys', effect='phys dmg', sc={ 'Gravitation', 'Transfixion' } },
        -- BG-wiki classes Somnolence as Ward though it deals dark magic dmg
        { name='Somnolence', type='ward', kind='magic', effect='dark magic dmg + Weight', best=true },
        { name='Nightmare', type='ward', kind='debuff', effect='AoE Sleep + bio' },
        { name='Ultimate Terror', type='ward', kind='debuff', effect='AoE stat down' },
        { name='Noctoshield', type='ward', kind='buff', effect='party Phalanx' },
        { name='Dream Shroud', type='ward', kind='buff', effect='party MAB/MDB (time of day)' },
        { name='Pavor Nocturnus', type='ward', kind='debuff', effect='AoE dispel + dark dmg' },
    },
    ['Cait Sith'] = {
        spell = 'Cait Sith',
        { name="Altana's Favor", type='ward', kind='buff', effect='astral flow: party Arise + Reraise' },
        { name='Regal Scratch', type='rage', kind='phys', effect='3-hit phys', sc={ 'Scission' } },
        { name='Level ? Holy', type='rage', kind='magic', effect='light magic dmg (dice roll)' },
        { name='Regal Gash', type='rage', kind='phys', effect='phys + bonus dmg', sc={ 'Distortion', 'Detonation' } },
        { name='Raise II', type='ward', kind='heal', effect='Raise II' },
        { name='Mewing Lullaby', type='ward', kind='debuff', effect='AoE Sleep + TP reset', best=true },
        { name='Reraise II', type='ward', kind='buff', effect='Reraise II' },
        { name='Eerie Eye', type='ward', kind='debuff', effect='cone Silence + Amnesia', best=true },
    },
    Siren = {
        spell = 'Siren',
        { name='Clarsach Call', type='rage', kind='magic', effect='astral flow: AoE wind dmg' },
        { name='Welt', type='rage', kind='phys', effect='1-hit phys', sc={ 'Scission' } },
        { name='Roundhouse', type='rage', kind='phys', effect='1-hit phys', sc={ 'Detonation' } },
        { name='Sonic Buffet', type='rage', kind='magic', effect='wind magic dmg + dispel' },
        { name='Tornado II', type='rage', kind='magic', effect='wind magic dmg' },
        { name='Hysteric Assault', type='rage', kind='phys', effect='multi-hit phys + HP drain', sc={ 'Fragmentation', 'Transfixion' }, best=true },
        { name='Lunatic Voice', type='ward', kind='debuff', effect='AoE Silence' },
        { name='Katabatic Blades', type='ward', kind='buff', effect='party Enaero' },
        { name='Chinook', type='ward', kind='buff', effect='party Aquaveil/Blink' }, -- unverified effect
        { name='Bitter Elegy', type='ward', kind='debuff', effect='AoE Elegy (slow)' },
        { name="Wind's Blessing", type='ward', kind='buff', effect='party MDB/MP regen' }, -- unverified effect
    },
    Atomos = {
        spell = 'Atomos',
        { name='Deconstruction', type='ward', kind='debuff', effect='strip/dispel target' }, -- unverified effect
        { name='Chronoshift', type='ward', kind='buff', effect='copy buffs to party' }, -- unverified effect
    },
    Alexander = {
        spell = 'Alexander',
        { name='Perfect Defense', type='ward', kind='buff', effect='astral flow: party massive status/dmg resist' },
    },
    Odin = {
        spell = 'Odin',
        { name='Zantetsuken', type='rage', kind='magic', effect='astral flow: chance of instant KO' },
    },
}

-- One source of truth: every weapon skill and pact the shared skillchain table knows takes its
-- properties from there (the client's own data, checked against BG wiki 2026-12-04). This table
-- used to fold Aeonic Light/Darkness in as a first property (Blade: Shun, Requiescat...), which
-- is only true under Aeonic aftermath; xi_skillchains adds it when your aftermath is live.
local okx, SCX = pcall(require, 'xi_skillchains');
if (okx and type(SCX) == 'table' and SCX.by_name ~= nil) then
    for name in pairs(ws) do
        local p = SCX.by_name[name];
        if (p ~= nil) then ws[name] = p; end
    end
    for _, list in pairs(pacts) do
        for _, bp in ipairs(list) do
            local p = SCX.by_name[bp.name];
            if (bp.sc ~= nil and p ~= nil and #p > 0) then bp.sc = p; end
        end
    end
end

return { ws = ws, pacts = pacts }
