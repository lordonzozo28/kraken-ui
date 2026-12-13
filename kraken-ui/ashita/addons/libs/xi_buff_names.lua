-- xi_buff_names.lua (fullui-1211d-polish): the game's own status effect names, English, by id. Read once from the
-- client's string table buffs.names (DAT file 55732, the table the host's resource manager serves as
-- GetString('buffs.names', id)); the same words the game prints. G.buff_name asks the host first and comes here only
-- when the host has no string for an id (the previews, a host without that table). false: the game's table has no name
-- for that id (255 "(None)", 514, 520, 521, and every id past 635): the label is hidden, never "Status N".
-- One entry a status, id 0 first: NAMES[id + 1].
local NAMES = {
    'KO', 'weakness', 'sleep', 'poison', 'paralysis', 'blindness', 'silence', 'petrification',  -- 0
    'disease', 'curse', 'stun', 'bind', 'weight', 'slow', 'charm', 'doom',  -- 8
    'amnesia', 'charm', 'gradual petrification', 'sleep', 'curse', 'addle', 'intimidate', 'Kaustra',  -- 16
    'ST24', 'ST25', 'ST26', 'ST27', 'terror', 'mute', 'bane', 'plague',  -- 24
    'Flee', 'Haste', 'Blaze Spikes', 'Ice Spikes', 'Blink', 'Stoneskin', 'Shock Spikes', 'Aquaveil',  -- 32
    'Protect', 'Shell', 'Regen', 'Refresh', 'Mighty Strikes', 'Boost', 'Hundred Fists', 'Manafont',  -- 40
    'Chainspell', 'Perfect Dodge', 'Invincible', 'Blood Weapon', 'Soul Voice', 'Eagle Eye Shot', 'Meikyo Shisui', 'Astral Flow',  -- 48
    'Berserk', 'Defender', 'Aggressor', 'Focus', 'Dodge', 'Counterstance', 'Sentinel', 'Souleater',  -- 56
    'Last Resort', 'Sneak Attack', 'Copy Image', 'Third Eye', 'Warcry', 'Invisible', 'Deodorize', 'Sneak',  -- 64
    'Sharpshot', 'Barrage', 'Holy Circle', 'Arcane Circle', 'Hide', 'Camouflage', 'Divine Seal', 'Elemental Seal',  -- 72
    'STR Boost', 'DEX Boost', 'VIT Boost', 'AGI Boost', 'INT Boost', 'MND Boost', 'CHR Boost', 'Trick Attack',  -- 80
    'Max HP Boost', 'Max MP Boost', 'Accuracy Boost', 'Attack Boost', 'Evasion Boost', 'Defense Boost', 'Enfire', 'Enblizzard',  -- 88
    'Enaero', 'Enstone', 'Enthunder', 'Enwater', 'Barfire', 'Barblizzard', 'Baraero', 'Barstone',  -- 96
    'Barthunder', 'Barwater', 'Barsleep', 'Barpoison', 'Barparalyze', 'Barblind', 'Barsilence', 'Barpetrify',  -- 104
    'Barvirus', 'Reraise', 'Cover', 'Unlimited Shot', 'Phalanx', 'Warding Circle', 'Ancient Circle', 'STR Boost',  -- 112
    'DEX Boost', 'VIT Boost', 'AGI Boost', 'INT Boost', 'MND Boost', 'CHR Boost', 'Spirit Surge', 'Costume',  -- 120
    'Burn', 'Frost', 'Choke', 'Rasp', 'Shock', 'Drown', 'Dia', 'Bio',  -- 128
    'STR Down', 'DEX Down', 'VIT Down', 'AGI Down', 'INT Down', 'MND Down', 'CHR Down', 'Level Restriction',  -- 136
    'Max HP Down', 'Max MP Down', 'Accuracy Down', 'Attack Down', 'Evasion Down', 'Defense Down', 'Physical Shield', 'Arrow Shield',  -- 144
    'Magic Shield', 'Damage Spikes', 'Shining Ruby', 'medicine', 'Flash', 'SJ Restriction', 'Provoke', 'penalty',  -- 152
    'preparations', 'Sprint', 'enchantment', 'Azure Lore', 'Chain Affinity', 'Burst Affinity', 'Overdrive', 'Magic Def. Down',  -- 160
    'Inhibit TP', 'Potency', 'Regain', 'Pax', 'Intension', 'Dread Spikes', 'Magic Acc. Down', 'Magic Atk. Down',  -- 168
    'quickening', 'encumbrance', 'Firestorm', 'Hailstorm', 'Windstorm', 'Sandstorm', 'Thunderstorm', 'Rainstorm',  -- 176
    'Aurorastorm', 'Voidstorm', 'Helix', 'Sublimation: Activated', 'Sublimation: Complete', 'Max TP Down', 'Magic Atk. Boost', 'Magic Def. Boost',  -- 184
    'Requiem', 'Lullaby', 'Elegy', 'Paeon', 'Ballad', 'Minne', 'Minuet', 'Madrigal',  -- 192
    'Prelude', 'Mambo', 'Aubade', 'Pastoral', 'Hum', 'Fantasia', 'Operetta', 'Capriccio',  -- 200
    'Serenade', 'Round', 'Gavotte', 'Fugue', 'Rhapsody', 'Aria', 'March', 'Etude',  -- 208
    'Carol', 'Threnody', 'Hymnus', 'Mazurka', 'Sirvente', 'Dirge', 'Scherzo', 'Nocturne',  -- 216
    'ST224', 'ST225', 'ST226', 'Store TP', 'Embrava', 'Manawell', 'Spontaneity', 'Marcato',  -- 224
    '(N/A)', 'Auto-Regen', 'Auto-Refresh', 'Fishing Imagery', 'Woodworking Imagery', 'Smithing Imagery', 'Goldsmithing Imagery', 'Clothcraft Imagery',  -- 232
    'Leathercraft Imagery', 'Bonecraft Imagery', 'Alchemy Imagery', 'Cooking Imagery', '(Imagery)', '(Imagery)', '(Imagery)', '(Imagery)',  -- 240
    '(Imagery)', 'Dedication', 'EF Badge', 'Food', 'Mounted', 'Signet', 'Battlefield', false,  -- 248
    'Sanction', 'Besieged', 'Illusion', 'encumbrance', 'Obliviscence', 'impairment', 'Omerta', 'debilitation',  -- 256
    'Pathos', 'Flurry', 'Concentration', 'Allied Tags', 'Sigil', 'Level Sync', 'Aftermath: Lv.1', 'Aftermath: Lv.2',  -- 264
    'Aftermath: Lv.3', 'Aftermath', 'Enlight', 'Auspice', 'Confrontation', 'Enfire II', 'Enblizzard II', 'Enaero II',  -- 272
    'Enstone II', 'Enthunder II', 'Enwater II', 'Perfect Defense', 'Egg', 'Visitant', 'Baramnesia', 'Atma',  -- 280
    'Endark', 'Enmity Boost', 'Subtle Blow Plus', 'Enmity Down', 'Pennant', 'Negate Petrify', 'Negate Terror', 'Negate Amnesia',  -- 288
    'Negate Doom', 'Negate Poison', 'critical hit evasion down', 'Overload', 'Fire Maneuver', 'Ice Maneuver', 'Wind Maneuver', 'Earth Maneuver',  -- 296
    'Thunder Maneuver', 'Water Maneuver', 'Light Maneuver', 'Dark Maneuver', 'Double-Up Chance', 'Bust', 'Fighter\'s Roll', 'Monk\'s Roll',  -- 304
    'Healer\'s Roll', 'Wizard\'s Roll', 'Warlock\'s Roll', 'Rogue\'s Roll', 'Gallant\'s Roll', 'Chaos Roll', 'Beast Roll', 'Choral Roll',  -- 312
    'Hunter\'s Roll', 'Samurai Roll', 'Ninja Roll', 'Drachen Roll', 'Evoker\'s Roll', 'Magus\'s Roll', 'Corsair\'s Roll', 'Puppet Roll',  -- 320
    'Dancer\'s Roll', 'Scholar\'s Roll', 'Bolter\'s Roll', 'Caster\'s Roll', 'Courser\'s Roll', 'Blitzer\'s Roll', 'Tactician\'s Roll', 'Allies\' Roll',  -- 328
    'Miser\'s Roll', 'Companion\'s Roll', 'Avenger\'s Roll', 'Naturalist\'s Roll', 'Warrior\'s Charge', 'Formless Strikes', 'Assassin\'s Charge', 'Feint',  -- 336
    'Fealty', 'Dark Seal', 'Diabolic Eye', 'Nightingale', 'Troubadour', 'Killer Instinct', 'Stealth Shot', 'Flashy Shot',  -- 344
    'Sange', 'Hasso', 'Seigan', 'Convergence', 'Diffusion', 'Snake Eye', 'Light Arts', 'Dark Arts',  -- 352
    'Penury', 'Parsimony', 'Celerity', 'Alacrity', 'Rapture', 'Ebullience', 'Accession', 'Manifestation',  -- 360
    'Drain Samba', 'Aspir Samba', 'Haste Samba', 'Velocity Shot', '.', '.', '.', 'Building Flourish',  -- 368
    'Trance', 'Tabula Rasa', 'Drain Daze', 'Aspir Daze', 'Haste Daze', 'Finishing Move', 'Finishing Move (2)', 'Finishing Move (3)',  -- 376
    'Finishing Move (4)', 'Finishing Move (5)', 'Lethargic Daze', 'Lethargic Daze', 'Lethargic Daze', 'Lethargic Daze', 'Lethargic Daze', 'Sluggish Daze',  -- 384
    'Sluggish Daze', 'Sluggish Daze', 'Sluggish Daze', 'Sluggish Daze', 'Weakened Daze', 'Weakened Daze', 'Weakened Daze', 'Weakened Daze',  -- 392
    'Weakened Daze', 'Addendum: White', 'Addendum: Black', 'Reprisal', 'Magic Evasion Down', 'Retaliation', 'Footwork', 'Klimaform',  -- 400
    'Sekkanoki', 'Pianissimo', 'Saber Dance', 'Fan Dance', 'Altruism', 'Focalization', 'Tranquility', 'Equanimity',  -- 408
    'Enlightenment', 'Afflatus Solace', 'Afflatus Misery', 'Composure', 'Yonin', 'Innin', 'Carbuncle\'s Favor', 'Ifrit\'s Favor',  -- 416
    'Shiva\'s Favor', 'Garuda\'s Favor', 'Titan\'s Favor', 'Ramuh\'s Favor', 'Leviathan\'s Favor', 'Fenrir\'s Favor', 'Diabolos\'s Favor', 'Avatar\'s Favor',  -- 424
    'Multi Strikes', 'Double Shot', 'Transcendency', 'Restraint', 'Perfect Counter', 'Mana Wall', 'Divine Emblem', 'Nether Void',  -- 432
    'Sengikori', 'Futae', 'Presto', 'Climactic Flourish', 'Copy Image (2)', 'Copy Image (3)', 'Copy Image (4+)', 'Multi Shots',  -- 440
    'Bewildered Daze', 'Bewildered Daze', 'Bewildered Daze', 'Bewildered Daze', 'Bewildered Daze', 'Divine Caress', 'Saboteur', 'Tenuto',  -- 448
    'Spur', 'Efflux', 'Earthen Armor', 'Divine Caress', 'Blood Rage', 'Impetus', 'Conspirator', 'Sepulcher',  -- 456
    'Arcane Crest', 'Hamanoha', 'Dragon Breaker', 'Triple Shot', 'Striking Flourish', 'Perpetuance', 'Immanence', 'Migawari',  -- 464
    'Ternary Flourish', 'muddle', 'Prowess', 'Voidwatcher', 'Ensphere', 'Sacrosanctity', 'Palisade', 'Scarlet Delirium',  -- 472
    'Scarlet Delirium', 'Abdhaljs Seal', 'Decoy Shot', 'Hagakure', 'Issekigan', 'Unbridled Learning', 'Counter Boost', 'Endrain',  -- 480
    'Enaspir', 'Afterglow', 'Brazen Rush', 'Inner Strength', 'Asylum', 'Subtle Sorcery', 'Stymie', 'Macro Test',  -- 488
    'Intervene', 'Soul Enslavement', 'Unleash', 'Clarion Call', 'Overkill', 'Yaegasumi', 'Mikage', 'Fly High',  -- 496
    'Astral Conduit', 'Unbridled Wisdom', 'Grace', 'Grand Pas', 'Widened Compass', 'Odyllic Subterfuge', 'Ergon Might', 'Reive Mark',  -- 504
    'Ionis', 'Bolster', false, 'Lasting Emanation', 'Ecliptic Attrition', 'Collimated Fervor', 'Dematerialize', 'Theurgic Focus',  -- 512
    false, false, 'Elemental Sforzo', 'Ignis', 'Gelus', 'Flabra', 'Tellus', 'Sulpor',  -- 520
    'Unda', 'Lux', 'Tenebrae', 'Vallation', 'Swordplay', 'Pflug', 'Embolden', 'Valiance',  -- 528
    'Gambit', 'Liement', 'One for All', 'Regen', 'poison', 'Refresh', 'STR Boost', 'DEX Boost',  -- 536
    'VIT Boost', 'AGI Boost', 'INT Boost', 'MND Boost', 'CHR Boost', 'Attack Boost', 'Defense Boost', 'Magic Atk. Boost',  -- 544
    'Magic Def. Boost', 'Accuracy Boost', 'Evasion Boost', 'Magic Acc. Boost', 'Magic Evasion Boost', 'Attack Down', 'Defense Down', 'Magic Atk. Down',  -- 552
    'Magic Def. Down', 'Accuracy Down', 'Evasion Down', 'Magic Acc. Down', 'Magic Evasion Down', 'slow', 'paralysis', 'weight',  -- 560
    'Foil', 'Blaze of Glory', 'Battuta', 'Rayke', 'Avoidance Down', 'Deluge Spikes', 'Fast Cast', 'gestation',  -- 568
    'Doubt', 'Cait Sith\'s Favor', 'Fishy Intuition', 'Commitment', 'Haste', 'Flurry', 'Contradance', 'Apogee',  -- 576
    'Entrust', 'Costume', 'Curing Conduit', 'TP Bonus', 'Finishing Move (6+)', 'Firestorm', 'Hailstorm', 'Windstorm',  -- 584
    'Sandstorm', 'Thunderstorm', 'Rainstorm', 'Aurorastorm', 'Voidstorm', 'Inundation', 'Cascade', 'Consume Mana',  -- 592
    'Runeist\'s Roll', 'Crooked Cards', 'Vorseal', 'Elvorseal', 'Mighty Guard', 'Gale Spikes', 'Clod Spikes', 'Glint Spikes',  -- 600
    'Negate Virus', 'Negate Curse', 'Negate Charm', 'Magic Evasion Boost', 'Colure Active', 'Mumor\'s Radiance', 'Ullegore\'s Gloom', 'Boost',  -- 608
    'Artisanal Knowledge', 'Sacrifice', 'Emporox\'s Gift', 'Spirit Bond', 'Awaken', 'Majesty', 'Guarding Rate Boost', 'Rampart',  -- 616
    'Wind\'s Blessing', 'Siren\'s Favor', 'Negate Sleep', 'Mobilization', 'Hover Shot', 'Moogle Amplifier', 'taint', 'haunt',  -- 624
    'Black Sanctus', 'animated', 'Serpent\'s Guile', 'resolved',
};
local B = { LAST = #NAMES - 1 };
function B.name(id)
    id = tonumber(id);
    if (id == nil or id < 0 or id ~= math.floor(id)) then return nil; end
    return NAMES[id + 1] or nil;
end
return B;
