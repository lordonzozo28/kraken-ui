--[[
Copyright © 2017, Ivaar
All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are met:

* Redistributions of source code must retain the above copyright
  notice, this list of conditions and the following disclaimer.
* Redistributions in binary form must reproduce the above copyright
  notice, this list of conditions and the following disclaimer in the
  documentation and/or other materials provided with the distribution.
* Neither the name of SkillChains nor the
  names of its contributors may be used to endorse or promote products
  derived from this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND
ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED
WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
DISCLAIMED. IN NO EVENT SHALL IVAAR BE LIABLE FOR ANY
DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES
(INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES;
LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND
ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS
SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
]]

--[[ xi_skillchains -- the skillchain properties of every weapon skill, chain spell, trust,
  automaton, avatar and jug pet move by 0x028 category and id, with the game's rules for what
  they make and when a chain opens, closes or resets, for the phone bands.

  Data: Ivaar's SkillChains skills.lua (BSD licence above), checked 2026-12-04 against the
  client's own data (Windower Resources, generated from the game DATs), LandSandBoat and BG
  wiki. Added: the 14 Prime weapon skills, Fast Blade II, Dragon Blow, trust Namas and Deal
  Out, the newer jug pet Ready moves; fixed Fell Cleave (Scission/Detonation) and Daze.

    M.props(category, id)          the properties of a 0x028 action, or nil
    M.by_name[name]                properties by name (weapon skills win over trust copies)
    M.result(open, close[, mine])  what closing `open` with `close` makes: name, level
                                   (Aeonic property and Radiance/Umbra when your aftermath is up;
                                   nil once the chain is closed: level 4 or 6 steps)
    M.result_ws(open, name)        the same for a weapon skill by name
    M.burst[name]                  the elements a skillchain lets you magic burst
    M.on_action(act, now, chains, is_monster)   updates chains[target id] from one parsed 0x028
--]]


local skills = {}

skills.weapon_skills = {
    [1] = {en='Combo',skillchain={'Impaction'}},
    [2] = {en='Shoulder Tackle',skillchain={'Reverberation','Impaction'}},
    [3] = {en='One Inch Punch',skillchain={'Compression'}},
    [4] = {en='Backhand Blow',skillchain={'Detonation'}},
    [5] = {en='Raging Fists',skillchain={'Impaction'}},
    [6] = {en='Spinning Attack',skillchain={'Liquefaction','Impaction'}},
    [7] = {en='Howling Fist',skillchain={'Transfixion','Impaction'}},
    [8] = {en='Dragon Kick',skillchain={'Fragmentation'}},
    [9] = {en='Asuran Fists',skillchain={'Gravitation','Liquefaction'}},
    [10] = {en='Final Heaven',skillchain={'Light','Fusion'}},
    [11] = {en='Ascetic\'s Fury',skillchain={'Fusion','Transfixion'}},
    [12] = {en='Stringing Pummel',skillchain={'Gravitation','Liquefaction'}},
    [13] = {en='Tornado Kick',skillchain={'Induration','Detonation','Impaction'}},
    [14] = {en='Victory Smite',skillchain={'Light','Fragmentation'}},
    [15] = {en='Shijin Spiral',skillchain={'Fusion','Reverberation'},aeonic='Light',weapon='Godhand'},
    [16] = {en='Wasp Sting',skillchain={'Scission'}},
    [17] = {en='Viper Bite',skillchain={'Scission'}},
    [18] = {en='Shadowstitch',skillchain={'Reverberation'}},
    [19] = {en='Gust Slash',skillchain={'Detonation'}},
    [20] = {en='Cyclone',skillchain={'Detonation','Impaction'}},
    [23] = {en='Dancing Edge',skillchain={'Scission','Detonation'}},
    [24] = {en='Shark Bite',skillchain={'Fragmentation'}},
    [25] = {en='Evisceration',skillchain={'Gravitation','Transfixion'}},
    [26] = {en='Mercy Stroke',skillchain={'Darkness','Gravitation'}},
    [27] = {en='Mandalic Stab',skillchain={'Fusion','Compression'}},
    [28] = {en='Mordant Rime',skillchain={'Fragmentation','Distortion'}},
    [29] = {en='Pyrrhic Kleos',skillchain={'Distortion','Scission'}},
    [30] = {en='Aeolian Edge',skillchain={'Scission','Detonation','Impaction'}},
    [31] = {en='Rudra\'s Storm',skillchain={'Darkness','Distortion'}},
    [32] = {en='Fast Blade',skillchain={'Scission'}},
    [33] = {en='Burning Blade',skillchain={'Liquefaction'}},
    [34] = {en='Red Lotus Blade',skillchain={'Liquefaction','Detonation'}},
    [35] = {en='Flat Blade',skillchain={'Impaction'}},
    [36] = {en='Shining Blade',skillchain={'Scission'}},
    [37] = {en='Seraph Blade',skillchain={'Scission'}},
    [38] = {en='Circle Blade',skillchain={'Reverberation','Impaction'}},
    [40] = {en='Vorpal Blade',skillchain={'Scission','Impaction'}},
    [41] = {en='Swift Blade',skillchain={'Gravitation'}},
    [42] = {en='Savage Blade',skillchain={'Fragmentation','Scission'}},
    [43] = {en='Knights of Round',skillchain={'Light','Fusion'}},
    [44] = {en='Death Blossom',skillchain={'Fragmentation','Distortion'}},
    [45] = {en='Atonement',skillchain={'Fusion','Reverberation'}},
    [46] = {en='Expiacion',skillchain={'Distortion','Scission'}},
    [48] = {en='Hard Slash',skillchain={'Scission'}},
    [49] = {en='Power Slash',skillchain={'Transfixion'}},
    [50] = {en='Frostbite',skillchain={'Induration'}},
    [51] = {en='Freezebite',skillchain={'Induration','Detonation'}},
    [52] = {en='Shockwave',skillchain={'Reverberation'}},
    [53] = {en='Crescent Moon',skillchain={'Scission'}},
    [54] = {en='Sickle Moon',skillchain={'Scission','Impaction'}},
    [55] = {en='Spinning Slash',skillchain={'Fragmentation'}},
    [56] = {en='Ground Strike',skillchain={'Fragmentation','Distortion'}},
    [57] = {en='Scourge',skillchain={'Light','Fusion'}},
    [58] = {en='Herculean Slash',skillchain={'Induration','Detonation','Impaction'}},
    [59] = {en='Torcleaver',skillchain={'Light','Distortion'}},
    [60] = {en='Resolution',skillchain={'Fragmentation','Scission'},aeonic='Light',weapon='Lionheart'},
    [61] = {en='Dimidiation',skillchain={'Light','Fragmentation'}},
    [62] = {en='Fimbulvetr',skillchain={'Detonation','Compression','Distortion'}},
    [64] = {en='Raging Axe',skillchain={'Detonation','Impaction'}},
    [65] = {en='Smash Axe',skillchain={'Induration','Reverberation'}},
    [66] = {en='Gale Axe',skillchain={'Detonation'}},
    [67] = {en='Avalanche Axe',skillchain={'Scission','Impaction'}},
    [68] = {en='Spinning Axe',skillchain={'Liquefaction','Scission','Impaction'}},
    [69] = {en='Rampage',skillchain={'Scission'}},
    [70] = {en='Calamity',skillchain={'Scission','Impaction'}},
    [71] = {en='Mistral Axe',skillchain={'Fusion'}},
    [72] = {en='Decimation',skillchain={'Fusion','Reverberation'}},
    [73] = {en='Onslaught',skillchain={'Darkness','Gravitation'}},
    [74] = {en='Primal Rend',skillchain={'Gravitation','Reverberation'}},
    [75] = {en='Bora Axe',skillchain={'Scission','Detonation'}},
    [76] = {en='Cloudsplitter',skillchain={'Darkness','Fragmentation'}},
    [77] = {en='Ruinator',skillchain={'Distortion','Detonation'},aeonic='Darkness',weapon='Tri-Edge'},
    [78] = {en='Blitz',skillchain={'Liquefaction','Impaction','Fragmentation'}},
    [80] = {en='Shield Break',skillchain={'Impaction'}},
    [81] = {en='Iron Tempest',skillchain={'Scission'}},
    [82] = {en='Sturmwind',skillchain={'Reverberation','Scission'}},
    [83] = {en='Armor Break',skillchain={'Impaction'}},
    [84] = {en='Keen Edge',skillchain={'Compression'}},
    [85] = {en='Weapon Break',skillchain={'Impaction'}},
    [86] = {en='Raging Rush',skillchain={'Induration','Reverberation'}},
    [87] = {en='Full Break',skillchain={'Distortion'}},
    [88] = {en='Steel Cyclone',skillchain={'Distortion','Detonation'}},
    [89] = {en='Metatron Torment',skillchain={'Light','Fusion'}},
    [90] = {en='King\'s Justice',skillchain={'Fragmentation','Scission'}},
    [91] = {en='Fell Cleave',skillchain={'Scission','Detonation'}},
    [92] = {en='Ukko\'s Fury',skillchain={'Light','Fragmentation'}},
    [93] = {en='Upheaval',skillchain={'Fusion','Compression'},aeonic='Light',weapon='Chango'},
    [94] = {en='Disaster',skillchain={'Transfixion','Scission','Gravitation'}},
    [96] = {en='Slice',skillchain={'Scission'}},
    [97] = {en='Dark Harvest',skillchain={'Reverberation'}},
    [98] = {en='Shadow of Death',skillchain={'Induration','Reverberation'}},
    [99] = {en='Nightmare Scythe',skillchain={'Compression','Scission'}},
    [100] = {en='Spinning Scythe',skillchain={'Reverberation','Scission'}},
    [101] = {en='Vorpal Scythe',skillchain={'Transfixion','Scission'}},
    [102] = {en='Guillotine',skillchain={'Induration'}},
    [103] = {en='Cross Reaper',skillchain={'Distortion'}},
    [104] = {en='Spiral Hell',skillchain={'Distortion','Scission'}},
    [105] = {en='Catastrophe',skillchain={'Darkness','Gravitation'}},
    [106] = {en='Insurgency',skillchain={'Fusion','Compression'}},
    [107] = {en='Infernal Scythe',skillchain={'Compression','Reverberation'}},
    [108] = {en='Quietus',skillchain={'Darkness','Distortion'}},
    [109] = {en='Entropy',skillchain={'Gravitation','Reverberation'},aeonic='Darkness',weapon='Anguta'},
    [110] = {en='Origin',skillchain={'Induration','Reverberation','Fusion'}},
    [112] = {en='Double Thrust',skillchain={'Transfixion'}},
    [113] = {en='Thunder Thrust',skillchain={'Transfixion','Impaction'}},
    [114] = {en='Raiden Thrust',skillchain={'Transfixion','Impaction'}},
    [115] = {en='Leg Sweep',skillchain={'Impaction'}},
    [116] = {en='Penta Thrust',skillchain={'Compression'}},
    [117] = {en='Vorpal Thrust',skillchain={'Reverberation','Transfixion'}},
    [118] = {en='Skewer',skillchain={'Transfixion','Impaction'}},
    [119] = {en='Wheeling Thrust',skillchain={'Fusion'}},
    [120] = {en='Impulse Drive',skillchain={'Gravitation','Induration'}},
    [121] = {en='Geirskogul',skillchain={'Light','Distortion'}},
    [122] = {en='Drakesbane',skillchain={'Fusion','Transfixion'}},
    [123] = {en='Sonic Thrust',skillchain={'Transfixion','Scission'}},
    [124] = {en='Camlann\'s Torment',skillchain={'Light','Fragmentation'}},
    [125] = {en='Stardiver',skillchain={'Gravitation','Transfixion'},aeonic='Darkness',weapon='Trishula'},
    [126] = {en='Diarmuid',skillchain={'Transfixion','Scission','Gravitation'}},
    [128] = {en='Blade: Rin',skillchain={'Transfixion'}},
    [129] = {en='Blade: Retsu',skillchain={'Scission'}},
    [130] = {en='Blade: Teki',skillchain={'Reverberation'}},
    [131] = {en='Blade: To',skillchain={'Induration','Detonation'}},
    [132] = {en='Blade: Chi',skillchain={'Transfixion','Impaction'}},
    [133] = {en='Blade: Ei',skillchain={'Compression'}},
    [134] = {en='Blade: Jin',skillchain={'Detonation','Impaction'}},
    [135] = {en='Blade: Ten',skillchain={'Gravitation'}},
    [136] = {en='Blade: Ku',skillchain={'Gravitation','Transfixion'}},
    [137] = {en='Blade: Metsu',skillchain={'Darkness','Fragmentation'}},
    [138] = {en='Blade: Kamu',skillchain={'Fragmentation','Compression'}},
    [139] = {en='Blade: Yu',skillchain={'Reverberation','Scission'}},
    [140] = {en='Blade: Hi',skillchain={'Darkness','Gravitation'}},
    [141] = {en='Blade: Shun',skillchain={'Fusion','Impaction'},aeonic='Light',weapon='Heishi Shorinken'},
    [142] = {en='Zesho Meppo',skillchain={'Induration','Reverberation','Fusion'}},
    [144] = {en='Tachi: Enpi',skillchain={'Transfixion','Scission'}},
    [145] = {en='Tachi: Hobaku',skillchain={'Induration'}},
    [146] = {en='Tachi: Goten',skillchain={'Transfixion','Impaction'}},
    [147] = {en='Tachi: Kagero',skillchain={'Liquefaction'}},
    [148] = {en='Tachi: Jinpu',skillchain={'Scission','Detonation'}},
    [149] = {en='Tachi: Koki',skillchain={'Reverberation','Impaction'}},
    [150] = {en='Tachi: Yukikaze',skillchain={'Induration','Detonation'}},
    [151] = {en='Tachi: Gekko',skillchain={'Distortion','Reverberation'}},
    [152] = {en='Tachi: Kasha',skillchain={'Fusion','Compression'}},
    [153] = {en='Tachi: Kaiten',skillchain={'Light','Fragmentation'}},
    [154] = {en='Tachi: Rana',skillchain={'Gravitation','Induration'}},
    [155] = {en='Tachi: Ageha',skillchain={'Compression','Scission'}},
    [156] = {en='Tachi: Fudo',skillchain={'Light','Distortion'}},
    [157] = {en='Tachi: Shoha',skillchain={'Fragmentation','Compression'},aeonic='Light',weapon='Dojikiri Yasutsuna'},
    [158] = {en='Tachi: Suikawari',skillchain={'Fusion'}},
    [159] = {en='Tachi: Mumei',skillchain={'Detonation','Compression','Distortion'}},
    [160] = {en='Shining Strike',skillchain={'Impaction'}},
    [161] = {en='Seraph Strike',skillchain={'Impaction'}},
    [162] = {en='Brainshaker',skillchain={'Reverberation'}},
    [165] = {en='Skullbreaker',skillchain={'Induration','Reverberation'}},
    [166] = {en='True Strike',skillchain={'Detonation','Impaction'}},
    [167] = {en='Judgment',skillchain={'Impaction'}},
    [168] = {en='Hexa Strike',skillchain={'Fusion'}},
    [169] = {en='Black Halo',skillchain={'Fragmentation','Compression'}},
    [170] = {en='Randgrith',skillchain={'Light','Fragmentation'}},
    [172] = {en='Flash Nova',skillchain={'Induration','Reverberation'}},
    [174] = {en='Realmrazer',skillchain={'Fusion','Impaction'},aeonic='Light',weapon='Tishtrya'},
    [175] = {en='Exudation',skillchain={'Darkness','Fragmentation'}},
    [176] = {en='Heavy Swing',skillchain={'Impaction'}},
    [177] = {en='Rock Crusher',skillchain={'Impaction'}},
    [178] = {en='Earth Crusher',skillchain={'Detonation','Impaction'}},
    [179] = {en='Starburst',skillchain={'Compression','Reverberation'}},
    [180] = {en='Sunburst',skillchain={'Compression','Reverberation'}},
    [181] = {en='Shell Crusher',skillchain={'Detonation'}},
    [182] = {en='Full Swing',skillchain={'Liquefaction','Impaction'}},
    [184] = {en='Retribution',skillchain={'Gravitation','Reverberation'}},
    [185] = {en='Gate of Tartarus',skillchain={'Darkness','Distortion'}},
    [186] = {en='Vidohunir',skillchain={'Fragmentation','Distortion'}},
    [187] = {en='Garland of Bliss',skillchain={'Fusion','Reverberation'}},
    [188] = {en='Omniscience',skillchain={'Gravitation','Transfixion'}},
    [189] = {en='Cataclysm',skillchain={'Compression','Reverberation'}},
    [191] = {en='Shattersoul',skillchain={'Gravitation','Induration'},aeonic='Darkness',weapon='Khatvanga'},
    [192] = {en='Flaming Arrow',skillchain={'Liquefaction','Transfixion'}},
    [193] = {en='Piercing Arrow',skillchain={'Reverberation','Transfixion'}},
    [194] = {en='Dulling Arrow',skillchain={'Liquefaction','Transfixion'}},
    [196] = {en='Sidewinder',skillchain={'Reverberation','Transfixion','Detonation'}},
    [197] = {en='Blast Arrow',skillchain={'Induration','Transfixion'}},
    [198] = {en='Arching Arrow',skillchain={'Fusion'}},
    [199] = {en='Empyreal Arrow',skillchain={'Fusion','Transfixion'}},
    [200] = {en='Namas Arrow',skillchain={'Light','Distortion'}},
    [201] = {en='Refulgent Arrow',skillchain={'Reverberation','Transfixion'}},
    [202] = {en='Jishnu\'s Radiance',skillchain={'Light','Fusion'}},
    [203] = {en='Apex Arrow',skillchain={'Fragmentation','Transfixion'},aeonic='Light',weapon='Fail-Not'},
    [204] = {en='Sarv',skillchain={'Transfixion','Scission','Gravitation'}},
    [208] = {en='Hot Shot',skillchain={'Liquefaction','Transfixion'}},
    [209] = {en='Split Shot',skillchain={'Reverberation','Transfixion'}},
    [210] = {en='Sniper Shot',skillchain={'Liquefaction','Transfixion'}},
    [212] = {en='Slug Shot',skillchain={'Reverberation','Transfixion','Detonation'}},
    [213] = {en='Blast Shot',skillchain={'Induration','Transfixion'}},
    [214] = {en='Heavy Shot',skillchain={'Fusion'}},
    [215] = {en='Detonator',skillchain={'Fusion','Transfixion'}},
    [216] = {en='Coronach',skillchain={'Darkness','Fragmentation'}},
    [217] = {en='Trueflight',skillchain={'Fragmentation','Scission'}},
    [218] = {en='Leaden Salute',skillchain={'Gravitation','Transfixion'}},
    [219] = {en='Numbing Shot',skillchain={'Induration','Detonation','Impaction'}},
    [220] = {en='Wildfire',skillchain={'Darkness','Gravitation'}},
    [221] = {en='Last Stand',skillchain={'Fusion','Reverberation'},aeonic='Light',weapon='Fomalhaut'},
    [222] = {en='Terminus',skillchain={'Induration','Reverberation','Fusion'}},
    [224] = {en='Exenterator',skillchain={'Fragmentation','Scission'},aeonic='Light',weapon='Aeneas'},
    [225] = {en='Chant du Cygne',skillchain={'Light','Distortion'}},
    [226] = {en='Requiescat',skillchain={'Gravitation','Scission'},aeonic='Darkness',weapon='Sequence'},
    [227] = {en='Knights of Rotund',skillchain={'Light'}},
    [228] = {en='Final Paradise',skillchain={'Light'}},
    [229] = {en='Fast Blade II',skillchain={'Fusion'}},
    [230] = {en='Dragon Blow',skillchain={'Distortion'}},
    [231] = {en='Maru Kala',skillchain={'Detonation','Compression','Distortion'}},
    [232] = {en='Ruthless Stroke',skillchain={'Liquefaction','Impaction','Fragmentation'}},
    [233] = {en='Imperator',skillchain={'Detonation','Compression','Distortion'}},
    [234] = {en='Dagda',skillchain={'Transfixion','Scission','Gravitation'}},
    [235] = {en='Oshala',skillchain={'Induration','Reverberation','Fusion'}},
    [238] = {en='Uriel Blade',skillchain={'Light','Fragmentation'}},
    [239] = {en='Glory Slash',skillchain={'Light','Fusion'}},
    }

skills.spells = {
    [144] = {en='Fire',skillchain={'Liquefaction'}},
    [145] = {en='Fire II',skillchain={'Liquefaction'}},
    [146] = {en='Fire III',skillchain={'Liquefaction'}},
    [147] = {en='Fire IV',skillchain={'Liquefaction'}},
    [148] = {en='Fire V',skillchain={'Liquefaction'}},
    [149] = {en='Blizzard',skillchain={'Induration'}},
    [150] = {en='Blizzard II',skillchain={'Induration'}},
    [151] = {en='Blizzard III',skillchain={'Induration'}},
    [152] = {en='Blizzard IV',skillchain={'Induration'}},
    [153] = {en='Blizzard V',skillchain={'Induration'}},
    [154] = {en='Aero',skillchain={'Detonation'}},
    [155] = {en='Aero II',skillchain={'Detonation'}},
    [156] = {en='Aero III',skillchain={'Detonation'}},
    [157] = {en='Aero IV',skillchain={'Detonation'}},
    [158] = {en='Aero V',skillchain={'Detonation'}},
    [159] = {en='Stone',skillchain={'Scission'}},
    [160] = {en='Stone II',skillchain={'Scission'}},
    [161] = {en='Stone III',skillchain={'Scission'}},
    [162] = {en='Stone IV',skillchain={'Scission'}},
    [163] = {en='Stone V',skillchain={'Scission'}},
    [164] = {en='Thunder',skillchain={'Impaction'}},
    [165] = {en='Thunder II',skillchain={'Impaction'}},
    [166] = {en='Thunder III',skillchain={'Impaction'}},
    [167] = {en='Thunder IV',skillchain={'Impaction'}},
    [168] = {en='Thunder V',skillchain={'Impaction'}},
    [169] = {en='Water',skillchain={'Reverberation'}},
    [170] = {en='Water II',skillchain={'Reverberation'}},
    [171] = {en='Water III',skillchain={'Reverberation'}},
    [172] = {en='Water IV',skillchain={'Reverberation'}},
    [173] = {en='Water V',skillchain={'Reverberation'}},
    [278] = {en='Geohelix',skillchain={'Scission'},delay=5},
    [279] = {en='Hydrohelix',skillchain={'Reverberation'},delay=5},
    [280] = {en='Anemohelix',skillchain={'Detonation'},delay=5},
    [281] = {en='Pyrohelix',skillchain={'Liquefaction'},delay=5},
    [282] = {en='Cryohelix',skillchain={'Induration'},delay=5},
    [283] = {en='Ionohelix',skillchain={'Impaction'},delay=5},
    [284] = {en='Noctohelix',skillchain={'Compression'},delay=5},
    [285] = {en='Luminohelix',skillchain={'Transfixion'},delay=5},
    [503] = {en='Impact',skillchain={'Compression'}},
    [519] = {en='Screwdriver',skillchain={'Transfixion','Scission'}},
    [527] = {en='Smite of Rage',skillchain={'Detonation'}},
    [529] = {en='Bludgeon',skillchain={'Liquefaction'}},
    [539] = {en='Terror Touch',skillchain={'Compression','Reverberation'}},
    [540] = {en='Spinal Cleave',skillchain={'Scission','Detonation'}},
    [543] = {en='Mandibular Bite',skillchain={'Induration'}},
    [545] = {en='Sickle Slash',skillchain={'Compression'}},
    [551] = {en='Power Attack',skillchain={'Reverberation'}},
    [554] = {en='Death Scissors',skillchain={'Compression','Reverberation'}},
    [560] = {en='Frenetic Rip',skillchain={'Induration'}},
    [564] = {en='Body Slam',skillchain={'Impaction'}},
    [567] = {en='Helldive',skillchain={'Transfixion'}},
    [569] = {en='Jet Stream',skillchain={'Impaction'}},
    [577] = {en='Foot Kick',skillchain={'Detonation'}},
    [585] = {en='Ram Charge',skillchain={'Fragmentation'}},
    [587] = {en='Claw Cyclone',skillchain={'Scission'}},
    [589] = {en='Dimensional Death',skillchain={'Transfixion','Impaction'}},
    [594] = {en='Uppercut',skillchain={'Liquefaction','Impaction'}},
    [596] = {en='Pinecone Bomb',skillchain={'Liquefaction'}},
    [597] = {en='Sprout Smack',skillchain={'Reverberation'}},
    [599] = {en='Queasyshroom',skillchain={'Compression'}},
    [603] = {en='Wild Oats',skillchain={'Transfixion'}},
    [611] = {en='Disseverment',skillchain={'Distortion'}},
    [617] = {en='Vertical Cleave',skillchain={'Gravitation'}},
    [620] = {en='Battle Dance',skillchain={'Impaction'}},
    [622] = {en='Grand Slam',skillchain={'Induration'}},
    [623] = {en='Head Butt',skillchain={'Impaction'}},
    [628] = {en='Frypan',skillchain={'Impaction'}},
    [631] = {en='Hydro Shot',skillchain={'Reverberation'}},
    [638] = {en='Feather Storm',skillchain={'Transfixion'}},
    [640] = {en='Tail Slap',skillchain={'Reverberation'}},
    [641] = {en='Hysteric Barrage',skillchain={'Detonation'}},
    [643] = {en='Cannonball',skillchain={'Fusion'}},
    [650] = {en='Seedspray',skillchain={'Induration','Detonation'}},
    [652] = {en='Spiral Spin',skillchain={'Transfixion'}},
    [653] = {en='Asuran Claws',skillchain={'Liquefaction','Impaction'}},
    [654] = {en='Sub-zero Smash',skillchain={'Fragmentation'}},
    [665] = {en='Final Sting',skillchain={'Fusion'}},
    [666] = {en='Goblin Rush',skillchain={'Fusion','Impaction'}},
    [667] = {en='Vanity Dive',skillchain={'Transfixion','Scission'}},
    [669] = {en='Whirl of Rage',skillchain={'Scission','Detonation'}},
    [670] = {en='Benthic Typhoon',skillchain={'Gravitation','Transfixion'}},
    [673] = {en='Quad. Continuum',skillchain={'Distortion','Scission'}},
    [677] = {en='Empty Thrash',skillchain={'Compression','Scission'}},
    [682] = {en='Delta Thrust',skillchain={'Liquefaction','Detonation'}},
    [688] = {en='Heavy Strike',skillchain={'Fragmentation','Transfixion'}},
    [692] = {en='Sudden Lunge',skillchain={'Detonation'}},
    [693] = {en='Quadrastrike',skillchain={'Liquefaction','Scission','Impaction'}},
    [697] = {en='Amorphic Spikes',skillchain={'Gravitation'}},
    [699] = {en='Barbed Crescent',skillchain={'Distortion','Scission'}},
    [704] = {en='Paralyzing Triad',skillchain={'Gravitation'}},
    [706] = {en='Glutinous Dart',skillchain={'Fragmentation'}},
    [709] = {en='Thrashing Assault',skillchain={'Fusion'}},
    [714] = {en='Sinker Drill',skillchain={'Gravitation','Reverberation'}},
    [723] = {en='Saurian Slide',skillchain={'Fragmentation','Distortion'}},
    [740] = {en='Tourbillion',skillchain={'Light','Fragmentation'}},
    [742] = {en='Bilgestorm',skillchain={'Darkness','Gravitation'}},
    [743] = {en='Bloodrake',skillchain={'Darkness','Distortion'}},
    [885] = {en='Geohelix II',skillchain={'Scission'},delay=5},
    [886] = {en='Hydrohelix II',skillchain={'Reverberation'},delay=5},
    [887] = {en='Anemohelix II',skillchain={'Detonation'},delay=5},
    [888] = {en='Pyrohelix II',skillchain={'Liquefaction'},delay=5},
    [889] = {en='Cryohelix II',skillchain={'Induration'},delay=5},
    [890] = {en='Ionohelix II',skillchain={'Impaction'},delay=5},
    [891] = {en='Noctohelix II',skillchain={'Compression'},delay=5},
    [892] = {en='Luminohelix II',skillchain={'Transfixion'},delay=5},
    }

skills.monster_abilities = {
    [829] = {en='Great Wheel',skillchain={'Fragmentation','Scission'}},
    [830] = {en='Light Blade',skillchain={'Light','Fusion'}},
    [838] = {en='Howling Moon',skillchain={'Darkness','Distortion'}},
    [839] = {en='Howling Moon',skillchain={'Darkness','Distortion'}},
    [938] = {en='Circle Blade',skillchain={'Reverberation','Impaction'}},
    [939] = {en='Swift Blade',skillchain={'Gravitation'}},
    [940] = {en='Rampage',skillchain={'Scission'}},
    [941] = {en='Calamity',skillchain={'Scission','Impaction'}},
    [943] = {en='Vorpal Blade',skillchain={'Scission','Impaction'}},
    [944] = {en='Spinning Scythe',skillchain={'Reverberation','Scission'}},
    [945] = {en='Guillotine',skillchain={'Induration'}},
    [946] = {en='Tachi: Yukikaze',skillchain={'Induration','Detonation'}},
    [947] = {en='Tachi: Gekko',skillchain={'Distortion','Reverberation'}},
    [948] = {en='Tachi: Kasha',skillchain={'Fusion','Compression'}},
    [951] = {en='Hurricane Wing',skillchain={'Scission','Detonation'}},
    [953] = {en='Dragon Breath',skillchain={'Light','Fusion'}},
    [956] = {en='Hurricane Wing',skillchain={'Scission','Detonation'}},
    [968] = {en='Red Lotus Blade',skillchain={'Liquefaction','Detonation'}},
    [969] = {en='Flat Blade',skillchain={'Impaction'}},
    [970] = {en='Savage Blade',skillchain={'Fragmentation','Scission'}},
    [973] = {en='Red Lotus Blade',skillchain={'Liquefaction','Detonation'}},
    [975] = {en='Vorpal Blade',skillchain={'Scission','Impaction'}},
    [979] = {en='Power Slash',skillchain={'Transfixion'}},
    [980] = {en='Freezebite',skillchain={'Induration','Detonation'}},
    [981] = {en='Ground Strike',skillchain={'Fragmentation','Distortion'}},
    [985] = {en='Stellar Burst',skillchain={'Darkness','Gravitation'}},
    [986] = {en='Vortex',skillchain={'Distortion','Reverberation'}},
    [987] = {en='Shockwave',skillchain={'Reverberation'}},
    [1027] = {en='Combo',skillchain={'Impaction'}},
    [1029] = {en='One-Ilm Punch',skillchain={'Compression'}},
    [1030] = {en='Backhand Blow',skillchain={'Detonation'}},
    [1031] = {en='Spinning Attack',skillchain={'Liquefaction','Impaction'}},
    [1032] = {en='Howling Fist',skillchain={'Transfixion','Impaction'}},
    [1033] = {en='Dragon Kick',skillchain={'Fragmentation'}},
    [1034] = {en='Asuran Fists',skillchain={'Gravitation','Liquefaction'}},
    [1039] = {en='Hurricane Wing',skillchain={'Scission','Detonation'}},
    [1041] = {en='Dragon Breath',skillchain={'Light','Fusion'}},
    [1088] = {en='Goblin Rush',skillchain={'Fusion','Impaction'}},
    [1089] = {en='Bomb Toss',skillchain={'Liquefaction'}},
    [1090] = {en='Bomb Toss',skillchain={'Liquefaction'}},
    [1188] = {en='Final Heaven',skillchain={'Light','Fusion'}},
    [1189] = {en='Mercy Stroke',skillchain={'Darkness','Gravitation'}},
    [1190] = {en='Knights of Round',skillchain={'Light','Fusion'}},
    [1191] = {en='Scourge',skillchain={'Light','Fusion'}},
    [1192] = {en='Onslaught',skillchain={'Darkness','Gravitation'}},
    [1193] = {en='Metatron Torment',skillchain={'Light','Fusion'}},
    [1194] = {en='Catastrophe',skillchain={'Darkness','Gravitation'}},
    [1195] = {en='Geirskogul',skillchain={'Light','Distortion'}},
    [1196] = {en='Blade: Metsu',skillchain={'Darkness','Fragmentation'}},
    [1197] = {en='Tachi: Kaiten',skillchain={'Light','Fragmentation'}},
    [1198] = {en='Randgrith',skillchain={'Light','Fragmentation'}},
    [1199] = {en='Gate of Tartarus',skillchain={'Darkness','Distortion'}},
    [1200] = {en='Namas',skillchain={'Light','Distortion'}},
    [1201] = {en='Coronach',skillchain={'Darkness','Fragmentation'}},
    [1390] = {en='Amatsu: Torimai',skillchain={'Transfixion','Scission'}},
    [1391] = {en='Amatsu: Kazakiri',skillchain={'Scission','Detonation'}},
    [1392] = {en='Amatsu: Yukiarashi',skillchain={'Induration','Detonation'}},
    [1393] = {en='Amatsu: Tsukioboro',skillchain={'Distortion','Reverberation'}},
    [1394] = {en='Amatsu: Hanaikusa',skillchain={'Fusion','Compression'}},
    [1395] = {en='Amatsu: Tsukikage',skillchain={'Darkness','Fragmentation'}},
    [1397] = {en='Oisoya',skillchain={'Light','Distortion'}},
    [1444] = {en='Vorpal Blade',skillchain={'Scission','Impaction'}},
    [1476] = {en='Red Lotus Blade',skillchain={'Liquefaction','Detonation'}},
    [1477] = {en='Flat Blade',skillchain={'Impaction'}},
    [1478] = {en='Savage Blade',skillchain={'Fragmentation','Scission'}},
    [1481] = {en='Red Lotus Blade',skillchain={'Liquefaction','Detonation'}},
    [1483] = {en='Vorpal Blade',skillchain={'Scission','Impaction'}},
    [1489] = {en='Nullifying Dropkick',skillchain={'Induration','Detonation','Impaction'}},
    [1490] = {en='Auroral Uppercut',skillchain={'Light','Fragmentation'}},
    [1508] = {en='Luminous Lance',skillchain={'Light','Fusion'},delay=7},
    [1510] = {en='Revelation',skillchain={'Fusion','Transfixion'},delay=6},
    [1517] = {en='Goblin Rush',skillchain={'Fusion','Impaction'}},
    [1520] = {en='Howling Moon',skillchain={'Darkness','Distortion'}},
    [1586] = {en='Wild Oats',skillchain={'Transfixion'}},
    [1618] = {en='Uppercut',skillchain={'Liquefaction'}},
    [1737] = {en='Vorpal Blade',skillchain={'Scission','Impaction'}},
    [1854] = {en='Stellar Burst',skillchain={'Darkness','Gravitation'}},
    [1914] = {en='Great Wheel',skillchain={'Fragmentation','Scission'}},
    [1936] = {en='Shibaraku',skillchain={'Darkness','Gravitation'}},
    [1940] = {en='Chimera Ripper',skillchain={'Induration','Detonation'}},
    [1941] = {en='String Clipper',skillchain={'Scission','Impaction'}},
    [1942] = {en='Arcuballista',skillchain={'Liquefaction','Transfixion'}},
    [1943] = {en='Slapstick',skillchain={'Reverberation','Impaction'}},
    [1982] = {en='Nullifying Dropkick',skillchain={'Induration','Detonation','Impaction'}},
    [1983] = {en='Auroral Uppercut',skillchain={'Light','Fragmentation'}},
    [1998] = {en='Hane Fubuki',skillchain={'Transfixion'}},
    [2001] = {en='Happobarai',skillchain={'Reverberation','Impaction'}},
    [2065] = {en='Cannibal Blade',skillchain={'Compression','Reverberation'}},
    [2066] = {en='Daze',skillchain={'Impaction','Transfixion'}},
    [2067] = {en='Knockout',skillchain={'Scission','Detonation'}},
    [2088] = {en='Victory Beacon',skillchain={'Light','Distortion'}},
    [2089] = {en='Salamander Flame',skillchain={'Light','Fusion'}},
    [2090] = {en='Typhonic Arrow',skillchain={'Light','Fragmentation'}},
    [2091] = {en='Meteoric Impact',skillchain={'Darkness','Fragmentation'}},
    [2092] = {en='Scouring Bubbles',skillchain={'Darkness','Distortion'}},
    [2134] = {en='Victory Beacon',skillchain={'Light','Distortion'}},
    [2135] = {en='Salamander Flame',skillchain={'Light','Fusion'}},
    [2136] = {en='Typhonic Arrow',skillchain={'Light','Fragmentation'}},
    [2137] = {en='Meteoric Impact',skillchain={'Darkness','Fragmentation'}},
    [2138] = {en='Scouring Bubbles',skillchain={'Darkness','Distortion'}},
    [2140] = {en='Peacebreaker',skillchain={'Distortion','Reverberation'}},
    [2272] = {en='Bear Killer',skillchain={'Reverberation','Impaction'}},
    [2273] = {en='Uriel Blade',skillchain={'Light','Fragmentation'}},
    [2274] = {en='Spine Chiller',skillchain={'Distortion','Detonation'}},
    [2278] = {en='Glory Slash',skillchain={'Light','Fusion'}},
    [2280] = {en='Iainuki',skillchain={'Light','Fragmentation'},delay=7},
    [2299] = {en='Bone Crusher',skillchain={'Fragmentation'}},
    [2300] = {en='Armor Piercer',skillchain={'Gravitation'}},
    [2301] = {en='Magic Mortar',skillchain={'Fusion'}},
    [2386] = {en='Cobra Clamp',skillchain={'Fragmentation','Distortion'}},
    [2444] = {en='Dancer\'s Fury',skillchain={'Fragmentation','Scission'}},
    [2445] = {en='Whirling Edge',skillchain={'Distortion','Reverberation'}},
    [2468] = {en='King Cobra Clamp',skillchain={'Fragmentation','Distortion'}},
    [2469] = {en='Wasp Sting',skillchain={'Scission'}},
    [2470] = {en='Dancing Edge',skillchain={'Scission','Detonation'}},
    [2472] = {en='Songbird Swoop',skillchain={'Reverberation','Impaction'}},
    [2476] = {en='Gyre Strike',skillchain={'Fragmentation'}},
    [2477] = {en='Stag\'s Charge',skillchain={'Gravitation','Induration'}},
    [2478] = {en='Orcsbane',skillchain={'Light','Distortion'}},
    [2479] = {en='Temblor Blade',skillchain={'Reverberation','Impaction'}},
    [2486] = {en='Salvation Scythe',skillchain={'Darkness'}},
    [2487] = {en='Salvation Scythe',skillchain={'Darkness'}},
    [2588] = {en='Debonair Rush',skillchain={'Scission','Detonation'}},
    [2589] = {en='Iridal Pierce',skillchain={'Light','Fragmentation'}},
    [2590] = {en='Lunar Revolution',skillchain={'Gravitation','Reverberation'}},
    [2594] = {en='Quietus Sphere',skillchain={'Darkness','Gravitation'}},
    [2743] = {en='String Shredder',skillchain={'Distortion','Scission'}},
    [2744] = {en='Armor Shatterer',skillchain={'Fusion','Impaction'}},
    [2891] = {en='Grapeshot',skillchain={'Reverberation','Transfixion'}},
    [2892] = {en='Pirate Pummel',skillchain={'Fusion','Impaction'}},
    [2893] = {en='Powder Keg',skillchain={'Fusion','Compression'}},
    [2894] = {en='Walk the Plank',skillchain={'Light','Distortion'}},
    [2895] = {en='Knuckle Sandwich',skillchain={'Fusion','Compression'}},
    [2896] = {en='Imperial Authority',skillchain={'Fragmentation','Distortion'}},
    [2897] = {en='Sixth Element',skillchain={'Darkness','Gravitation'}},
    [2898] = {en='Shield Subverter',skillchain={'Light','Fusion'}},
    [2899] = {en='Shining Summer Samba',skillchain={'Liquefaction','Transfixion'}},
    [2900] = {en='Lovely Miracle Waltz',skillchain={'Liquefaction','Scission','Impaction'}},
    [2901] = {en='Neo Crystal Jig',skillchain={'Fusion','Transfixion'}},
    [2902] = {en='Super Crusher Jig',skillchain={'Gravitation','Reverberation'},delay=7},
    [3161] = {en='Camaraderie of the Crevasse',skillchain={'Detonation','Impaction'}},
    [3162] = {en='Into the Light',skillchain={'Fusion','Impaction'}},
    [3163] = {en='Arduous Decision',skillchain={'Fragmentation','Compression'}},
    [3164] = {en='12 Blades of Remorse',skillchain={'Light','Distortion'}},
    [3168] = {en='Aurous Charge',skillchain={'Liquefaction','Transfixion'}},
    [3169] = {en='Howling Gust',skillchain={'Fragmentation','Compression'},delay=6},
    [3170] = {en='Righteous Rasp',skillchain={'Fusion','Transfixion'}},
    [3171] = {en='Starward Yowl',skillchain={'Gravitation','Reverberation'}},
    [3172] = {en='Stalking Prey',skillchain={'Light','Fragmentation'}},
    [3176] = {en='Chant du Cygne',skillchain={'Light','Distortion'}},
    [3179] = {en='Chant du Cygne',skillchain={'Light','Distortion'}},
    [3185] = {en='Cloudsplitter',skillchain={'Darkness','Fragmentation'}},
    [3188] = {en='Tachi: Fudo',skillchain={'Light','Distortion'}},
    [3189] = {en='King Cobra Clamp',skillchain={'Fragmentation','Distortion'}},
    [3190] = {en='Red Lotus Blade',skillchain={'Liquefaction','Detonation'}},
    [3192] = {en='Vorpal Blade',skillchain={'Scission','Impaction'}},
    [3197] = {en='Ground Strike',skillchain={'Fragmentation','Distortion'}},
    [3198] = {en='Grapeshot',skillchain={'Reverberation','Transfixion'}},
    [3199] = {en='Pirate Pummel',skillchain={'Fusion','Impaction'}},
    [3200] = {en='Powder Keg',skillchain={'Fusion','Compression'}},
    [3201] = {en='Walk the Plank',skillchain={'Light','Distortion'}},
    [3202] = {en='Uriel Blade',skillchain={'Light','Fragmentation'}},
    [3203] = {en='Scouring Bubbles',skillchain={'Darkness','Distortion'}},
    [3204] = {en='Amatsu: Tsukikage',skillchain={'Darkness','Fragmentation'}},
    [3213] = {en='Vortex',skillchain={'Distortion','Reverberation'}},
    [3214] = {en='Light Blade',skillchain={'Light','Fusion'}},
    [3215] = {en='Peacebreaker',skillchain={'Distortion','Reverberation'}},
    [3216] = {en='Red Lotus Blade',skillchain={'Liquefaction','Detonation'}},
    [3217] = {en='Savage Blade',skillchain={'Fragmentation','Scission'}},
    [3231] = {en='Debonair Rush',skillchain={'Scission','Detonation'}},
    [3232] = {en='Iridal Pierce',skillchain={'Light','Fragmentation'}},
    [3233] = {en='Lunar Revolution',skillchain={'Gravitation','Reverberation'}},
    [3234] = {en='Nullifying Dropkick',skillchain={'Induration','Detonation','Impaction'}},
    [3235] = {en='Auroral Uppercut',skillchain={'Light','Fragmentation'}},
    [3236] = {en='Knuckle Sandwich',skillchain={'Fusion','Compression'}},
    [3237] = {en='Victory Beacon',skillchain={'Light','Distortion'}},
    [3238] = {en='Salamander Flame',skillchain={'Light','Fusion'}},
    [3239] = {en='Typhonic Arrow',skillchain={'Light','Fragmentation'}},
    [3240] = {en='Meteoric Impact',skillchain={'Darkness','Fragmentation'}},
    [3243] = {en='Imperial Authority',skillchain={'Fragmentation','Distortion'}},
    [3244] = {en='Sixth Element',skillchain={'Darkness','Gravitation'}},
    [3245] = {en='Shield Subverter',skillchain={'Light','Fusion'}},
    [3252] = {en='Bisection',skillchain={'Scission','Detonation'}},
    [3253] = {en='Leaden Salute',skillchain={'Gravitation','Transfixion'}},
    [3254] = {en='Akimbo Shot',skillchain={'Compression'},delay=5},
    [3255] = {en='Grisly Horizon',skillchain={'Darkness','Distortion'}},
    [3256] = {en='Hane Fubuki',skillchain={'Transfixion'}},
    [3257] = {en='Shibaraku',skillchain={'Darkness','Gravitation'}},
    [3259] = {en='Happobarai',skillchain={'Reverberation','Impaction'}},
    [3261] = {en='Bomb Toss',skillchain={'Liquefaction'}},
    [3262] = {en='Goblin Rush',skillchain={'Fusion','Impaction'}},
    [3263] = {en='Bear Killer',skillchain={'Reverberation','Impaction'}},
    [3264] = {en='Salvation Scythe',skillchain={'Darkness'}},
    [3283] = {en='Iniquitous Stab',skillchain={'Gravitation','Transfixion'}},
    [3284] = {en='Shockstorm Edge',skillchain={'Detonation','Impaction'}},
    [3285] = {en='Choreographed Carnage',skillchain={'Darkness','Distortion'}},
    [3286] = {en='Lock and Load',skillchain={'Fusion','Reverberation'}},
    [3292] = {en='Gyre Strike',skillchain={'Fragmentation'}},
    [3293] = {en='Stag\'s Charge',skillchain={'Gravitation','Induration'}},
    [3294] = {en='Orcsbane',skillchain={'Light','Distortion'}},
    [3295] = {en='Songbird Swoop',skillchain={'Reverberation','Impaction'}},
    [3296] = {en='Temblor Blade',skillchain={'Reverberation','Impaction'}},
    [3297] = {en='Cobra Clamp',skillchain={'Fragmentation','Distortion'}},
    [3303] = {en='Feast of Arrows',skillchain={'Gravitation','Transfixion'}},
    [3305] = {en='Regurgitated Swarm',skillchain={'Fusion','Compression'},delay=7},
    [3306] = {en='Setting the Stage',skillchain={'Gravitation','Induration'}},
    [3307] = {en='Last Laugh',skillchain={'Darkness','Gravitation'}},
    [3310] = {en='Dancer\'s Fury',skillchain={'Fragmentation','Scission'}},
    [3311] = {en='Whirling Edge',skillchain={'Distortion','Reverberation'}},
    [3314] = {en='True Strike',skillchain={'Detonation','Impaction'}},
    [3315] = {en='Hexa Strike',skillchain={'Fusion'}},
    [3322] = {en='Critical Mass',skillchain={'Fusion','Impaction'}},
    [3323] = {en='Fiery Tailings',skillchain={'Light','Fusion'}},
    [3336] = {en='Howling Moon',skillchain={'Darkness','Distortion'}},
    [3337] = {en='Lunar Bay',skillchain={'Gravitation','Transfixion'}},
    [3351] = {en='Wild Oats',skillchain={'Transfixion'}},
    [3356] = {en='Uppercut',skillchain={'Liquefaction'}},
    [3381] = {en='Frenzied Thrust',skillchain={'Fragmentation','Transfixion'}},
    [3382] = {en='Sinner\'s Cross',skillchain={'Gravitation','Scission'}},
    [3383] = {en='Open Coffin',skillchain={'Fusion','Compression'}},
    [3385] = {en='Hemocladis',skillchain={'Darkness','Distortion'}},
    [3411] = {en='Power Slash',skillchain={'Transfixion'}},
    [3412] = {en='Freezebite',skillchain={'Induration','Detonation'}},
    [3413] = {en='Combo',skillchain={'Impaction'}},
    [3414] = {en='One-Ilm Punch',skillchain={'Compression'}},
    [3415] = {en='Howling Fist',skillchain={'Transfixion','Impaction'}},
    [3416] = {en='Dragon Kick',skillchain={'Fragmentation'}},
    [3417] = {en='Asuran Fists',skillchain={'Gravitation','Liquefaction'}},
    [3418] = {en='Amatsu: Torimai',skillchain={'Transfixion','Scission'}},
    [3419] = {en='Amatsu: Kazakiri',skillchain={'Scission','Detonation'}},
    [3420] = {en='Amatsu: Yukiarashi',skillchain={'Induration','Detonation'}},
    [3421] = {en='Amatsu: Tsukioboro',skillchain={'Distortion','Reverberation'}},
    [3422] = {en='Amatsu: Hanaikusa',skillchain={'Fusion','Compression'}},
    [3423] = {en='Wasp Sting',skillchain={'Scission'}},
    [3424] = {en='Dancing Edge',skillchain={'Scission','Detonation'}},
    [3425] = {en='Flat Blade',skillchain={'Impaction'}},
    [3431] = {en='Fast Blade',skillchain={'Scission'}},
    [3432] = {en='Savage Blade',skillchain={'Fragmentation','Scission'}},
    [3434] = {en='Tachi: Kamai',skillchain={'Gravitation','Scission'}},
    [3435] = {en='Iainuki',skillchain={'Light','Fragmentation'},delay=7},
    [3436] = {en='Tachi: Goten',skillchain={'Transfixion','Impaction'}},
    [3437] = {en='Tachi: Kasha',skillchain={'Fusion','Compression'}},
    [3438] = {en='Dragon Breath',skillchain={'Light','Fusion'}},
    [3439] = {en='Hurricane Wing',skillchain={'Scission','Detonation'}},
    [3445] = {en='Merciless Strike',skillchain={'Detonation','Impaction'}},
    [3448] = {en='Uppercut',skillchain={'Liquefaction'}},
    [3454] = {en='Coming Up Roses',skillchain={'Light','Fusion'},delay=7},
    [3466] = {en='Paralyzing Microtube',skillchain={'Induration'},delay=6},
    [3467] = {en='Silencing Microtube',skillchain={'Liquefaction','Detonation'},delay=6},
    [3468] = {en='Binding Microtube',skillchain={'Gravitation','Induration'},delay=6},
    [3469] = {en='Twirling Dervish',skillchain={'Light','Fusion'},delay=8},
    [3470] = {en='Great Wheel',skillchain={'Fragmentation','Scission'}},
    [3471] = {en='Light Blade',skillchain={'Light','Fusion'}},
    [3472] = {en='Vortex',skillchain={'Distortion','Reverberation'}},
    [3473] = {en='Stellar Burst',skillchain={'Darkness','Gravitation'}},
    [3487] = {en='Sidewinder',skillchain={'Reverberation','Transfixion','Detonation'}},
    [3488] = {en='Arching Arrow',skillchain={'Fusion'}},
    [3489] = {en='Stellar Arrow',skillchain={'Darkness','Gravitation'}},
    [3490] = {en='Lux Arrow',skillchain={'Fragmentation','Distortion'}},
    [3491] = {en='Grapeshot',skillchain={'Reverberation','Transfixion'}},
    [3492] = {en='Pirate Pummel',skillchain={'Fusion','Impaction'}},
    [3493] = {en='Powder Keg',skillchain={'Fusion','Compression'}},
    [3494] = {en='Walk the Plank',skillchain={'Light','Distortion'}},
    [3495] = {en='Ground Strike',skillchain={'Fragmentation','Distortion'}},
    [3496] = {en='Hollow Smite',skillchain={'Light','Fragmentation'}},
    [3497] = {en='Sarva\'s Storm',skillchain={'Darkness','Distortion'}},
    [3498] = {en='Sarva\'s Storm',skillchain={'Darkness','Distortion'}},
    [3499] = {en='Soturi\'s Fury',skillchain={'Light','Fragmentation'}},
    [3500] = {en='Celidon\'s Torment',skillchain={'Light','Fragmentation'}},
    [3501] = {en='Tachi: Mudo',skillchain={'Light','Distortion'}},
    [3503] = {en='Justicebreaker',skillchain={'Darkness','Gravitation'},delay=5},
    [3536] = {en='Spine Chiller',skillchain={'Distortion','Detonation'}},
    [3537] = {en='Quietus Sphere',skillchain={'Darkness','Gravitation'}},
    [3538] = {en='Null Blast',skillchain={'Fusion','Compression'}},
    [3542] = {en='Oisoya',skillchain={'Light','Distortion'}},
    [3543] = {en='Knuckle Sandwich',skillchain={'Fusion','Compression'}},
    [3544] = {en='Whirling Edge',skillchain={'Distortion','Reverberation'}},
    [3551] = {en='Lunar Bay',skillchain={'Gravitation','Transfixion'}},
    [3556] = {en='Amatsu: Fuga',skillchain={'Impaction'},delay=6},
    [3557] = {en='Amatsu: Kyori',skillchain={'Induration'},delay=7},
    [3558] = {en='Amatsu: Hanadoki',skillchain={'Reverberation','Impaction'}},
    [3559] = {en='Amatsu: Choun',skillchain={'Liquefaction'}},
    [3560] = {en='Amatsu: Gachirin',skillchain={'Light','Fragmentation'},delay=7},
    [3561] = {en='Amatsu: Suien',skillchain={'Fusion'},delay=6},
    [3579] = {en='Expunge Magic',skillchain={'Distortion','Scission'}},
    [3580] = {en='Harmonic Displacement',skillchain={'Fusion','Reverberation'}},
    [3581] = {en='Sight Unseen',skillchain={'Fragmentation','Compression'}},
    [3582] = {en='Darkest Hour',skillchain={'Gravitation','Liquefaction'}},
    [3585] = {en='Naakual\'s Vengeance',skillchain={'Light','Fusion'},delay=7},
    [3591] = {en='Tartaric Sigil',skillchain={'Compression','Scission'}},
    [3592] = {en='Null Field',skillchain={'Fusion','Transfixion'}},
    [3593] = {en='Alabaster Burst',skillchain={'Distortion','Detonation'}},
    [3594] = {en='Noble Frenzy',skillchain={'Gravitation','Scission'}},
    [3595] = {en='Fulminous Fury',skillchain={'Fragmentation','Scission'},delay=6},
    [3596] = {en='No Quarter',skillchain={'Light','Distortion'},delay=7},
    [3611] = {en='Inexorable Strike',skillchain={'Light','Fusion'}},
    [3617] = {en='Feast of Arrows',skillchain={'Gravitation','Transfixion'}},
    [3618] = {en='Regurgitated Swarm',skillchain={'Fusion','Compression'},delay=7},
    [3619] = {en='Setting the Stage',skillchain={'Gravitation','Induration'}},
    [3620] = {en='Last Laugh',skillchain={'Darkness','Gravitation'}},
    [3621] = {en='Luminous Lance',skillchain={'Light','Fusion'},delay=7},
    [3623] = {en='Revelation',skillchain={'Fusion','Transfixion'},delay=6},
    [3632] = {en='Frenzied Thrust',skillchain={'Fragmentation','Transfixion'}},
    [3633] = {en='Sinner\'s Cross',skillchain={'Gravitation','Scission'}},
    [3634] = {en='Open Coffin',skillchain={'Fusion','Compression'}},
    [3636] = {en='Hemocladis',skillchain={'Darkness','Distortion'}},
    [3637] = {en='Shining Summer Samba',skillchain={'Liquefaction','Transfixion'}},
    [3638] = {en='Lovely Miracle Waltz',skillchain={'Liquefaction','Scission','Impaction'}},
    [3639] = {en='Neo Crystal Jig',skillchain={'Fusion','Transfixion'}},
    [3640] = {en='Super Crusher Jig',skillchain={'Gravitation','Reverberation'},delay=7},
    [3645] = {en='Inexorable Strike',skillchain={'Light','Fusion'}},
    [3647] = {en='Merciless Strike',skillchain={'Detonation','Impaction'}},
    [3653] = {en='Tartaric Sigil',skillchain={'Compression','Scission'}},
    [3654] = {en='Null Field',skillchain={'Fusion','Transfixion'}},
    [3655] = {en='Alabaster Burst',skillchain={'Distortion','Detonation'}},
    [3656] = {en='Noble Frenzy',skillchain={'Gravitation','Scission'}},
    [3657] = {en='Fulminous Fury',skillchain={'Fragmentation','Scission'},delay=6},
    [3658] = {en='No Quarter',skillchain={'Light','Distortion'},delay=7},
    [3677] = {en='Camaraderie of the Crevasse',skillchain={'Detonation','Impaction'}},
    [3678] = {en='Into the Light',skillchain={'Fusion','Impaction'}},
    [3679] = {en='Arduous Decision',skillchain={'Fragmentation','Compression'}},
    [3680] = {en='12 Blades of Remorse',skillchain={'Light','Distortion'}},
    [3684] = {en='Aurous Charge',skillchain={'Liquefaction','Transfixion'}},
    [3685] = {en='Howling Gust',skillchain={'Fragmentation','Compression'},delay=6},
    [3686] = {en='Righteous Rasp',skillchain={'Fusion','Transfixion'}},
    [3687] = {en='Starward Yowl',skillchain={'Gravitation','Reverberation'}},
    [3688] = {en='Stalking Prey',skillchain={'Light','Fragmentation'}},
    [3691] = {en='Bludgeon',skillchain={'Fusion'}},
    [3692] = {en='Deal Out',skillchain={'Distortion'}},
    [3699] = {en='Expunge Magic',skillchain={'Distortion','Scission'}},
    [3700] = {en='Harmonic Displacement',skillchain={'Fusion','Reverberation'}},
    [3701] = {en='Sight Unseen',skillchain={'Fragmentation','Compression'}},
    [3702] = {en='Darkest Hour',skillchain={'Gravitation','Liquefaction'}},
    [3705] = {en='Naakual\'s Vengeance',skillchain={'Light','Fusion'},delay=7},
    [3707] = {en='Circle Blade',skillchain={'Reverberation','Impaction'}},
    [3708] = {en='Swift Blade',skillchain={'Gravitation'}},
    [3709] = {en='Chant du Cygne',skillchain={'Light','Distortion'}},
    [3711] = {en='Vorpal Blade',skillchain={'Scission','Impaction'}},
    [3713] = {en='Chant du Cygne',skillchain={'Light','Distortion'}},
    [3715] = {en='Rampage',skillchain={'Scission'}},
    [3716] = {en='Calamity',skillchain={'Scission','Impaction'}},
    [3718] = {en='Cloudsplitter',skillchain={'Darkness','Fragmentation'}},
    [3719] = {en='Spinning Scythe',skillchain={'Reverberation','Scission'}},
    [3721] = {en='Guillotine',skillchain={'Induration'}},
    [3722] = {en='Tachi: Yukikaze',skillchain={'Induration','Detonation'}},
    [3723] = {en='Tachi: Gekko',skillchain={'Distortion','Reverberation'}},
    [3725] = {en='Tachi: Kasha',skillchain={'Fusion','Compression'}},
    [3726] = {en='Tachi: Fudo',skillchain={'Light','Distortion'}},
    [3732] = {en='Amatsu: Fuga',skillchain={'Impaction'},delay=6},
    [3733] = {en='Amatsu: Kyori',skillchain={'Induration'},delay=7},
    [3734] = {en='Amatsu: Hanadoki',skillchain={'Reverberation','Impaction'}},
    [3735] = {en='Amatsu: Choun',skillchain={'Liquefaction'}},
    [3736] = {en='Amatsu: Gachirin',skillchain={'Light','Fragmentation'},delay=7},
    [3737] = {en='Amatsu: Suien',skillchain={'Fusion'},delay=6},
    [3740] = {en='Final Exam',skillchain={'Light','Fusion'}},
    [3741] = {en='Doctor\'s Orders',skillchain={'Darkness','Gravitation'}},
    [3742] = {en='Empirical Research',skillchain={'Fragmentation','Transfixion'}},
    [3743] = {en='Lesson in Pain',skillchain={'Distortion','Scission'}},
    [3840] = {en='Foot Kick',skillchain={'Reverberation'}},
    [3842] = {en='Whirl Claws',skillchain={'Impaction'}},
    [3843] = {en='Head Butt',skillchain={'Detonation'}},
    [3845] = {en='Wild Oats',skillchain={'Transfixion'}},
    [3846] = {en='Leaf Dagger',skillchain={'Scission'}},
    [3849] = {en='Razor Fang',skillchain={'Impaction'}},
    [3850] = {en='Claw Cyclone',skillchain={'Scission'}},
    [3851] = {en='Tail Blow',skillchain={'Impaction'}},
    [3853] = {en='Blockhead',skillchain={'Reverberation'}},
    [3854] = {en='Brain Crush',skillchain={'Liquefaction'}},
    [3857] = {en='Lamb Chop',skillchain={'Impaction'}},
    [3859] = {en='Sheep Charge',skillchain={'Reverberation'}},
    [3863] = {en='Big Scissors',skillchain={'Scission'}},
    [3866] = {en='Needleshot',skillchain={'Transfixion'}},
    [3867] = {en='??? Needles',skillchain={'Darkness','Fragmentation'}},
    [3868] = {en='Frogkick',skillchain={'Compression'}},
    [3875] = {en='Power Attack',skillchain={'Reverberation'}},
    [3877] = {en='Rhino Attack',skillchain={'Detonation'}},
    [3885] = {en='Mandibular Bite',skillchain={'Detonation'}},
    [3891] = {en='Nimble Snap',skillchain={'Impaction'}},
    [3892] = {en='Cyclotail',skillchain={'Impaction'}},
    [3894] = {en='Double Claw',skillchain={'Liquefaction'}},
    [3895] = {en='Grapple',skillchain={'Reverberation'}},
    [3897] = {en='Spinning Top',skillchain={'Impaction'}},
    [3900] = {en='Suction',skillchain={'Compression'}},
    [3904] = {en='Sudden Lunge',skillchain={'Impaction'}},
    [3905] = {en='Spiral Spin',skillchain={'Scission'}},
    [3909] = {en='Scythe Tail',skillchain={'Liquefaction'}},
    [3910] = {en='Ripper Fang',skillchain={'Induration'}},
    [3911] = {en='Chomp Rush',skillchain={'Darkness','Gravitation'}},
    [3915] = {en='Back Heel',skillchain={'Reverberation'}},
    [3919] = {en='Tortoise Stomp',skillchain={'Liquefaction'}},
    [3922] = {en='Wing Slap',skillchain={'Gravitation','Liquefaction'}},
    [3923] = {en='Beak Lunge',skillchain={'Scission'}},
    [3925] = {en='Recoil Dive',skillchain={'Transfixion'}},
    [3927] = {en='Sensilla Blades',skillchain={'Scission'}},
    [3928] = {en='Tegmina Buffet',skillchain={'Distortion','Detonation'}},
    [3930] = {en='Swooping Frenzy',skillchain={'Fusion','Reverberation'}},
    [3931] = {en='Sweeping Gouge',skillchain={'Induration'}},
    [3933] = {en='Pentapeck',skillchain={'Light','Distortion'}},
    [3934] = {en='Tickling Tendrils',skillchain={'Impaction'}},
    [3938] = {en='Somersault',skillchain={'Compression'}},
    [3941] = {en='Pecking Flurry',skillchain={'Transfixion'}},
    [3942] = {en='Sickle Slash',skillchain={'Transfixion'}},
    [3950] = {en='Disembowel',skillchain={'Impaction'}},
    [3951] = {en='Extirpating Salvo',skillchain={'Fusion','Impaction'}},
    [3953] = {en='Mega Scissors',skillchain={'Gravitation','Scission'}},
    [3955] = {en='Rhinowrecker',skillchain={'Fusion','Transfixion'}},
    [3959] = {en='Crossthrash',skillchain={'Distortion','Detonation'}},
    [3961] = {en='Hoof Volley',skillchain={'Fragmentation'}},
    [4050] = {en='Wild Oats',skillchain={'Transfixion'}},
    [4124] = {en='Bomb Toss',skillchain={'Liquefaction'}},
    [4158] = {en='Blade: Metsu',skillchain={'Darkness','Fragmentation'}},
    [4211] = {en='Iniquitous Stab',skillchain={'Gravitation','Transfixion'}},
    [4212] = {en='Shockstorm Edge',skillchain={'Detonation','Impaction'}},
    [4213] = {en='Choreographed Carnage',skillchain={'Darkness','Distortion'}},
    [4214] = {en='Lock and Load',skillchain={'Fusion','Reverberation'}},
    }

skills.job_abilities = {
    [513] = {en='Poison Nails',skillchain={'Transfixion'}},
    [521] = {en='Regal Scratch',skillchain={'Scission'}},
    [528] = {en='Moonlit Charge',skillchain={'Compression'}},
    [529] = {en='Crescent Fang',skillchain={'Transfixion'}},
    [534] = {en='Eclipse Bite',skillchain={'Gravitation','Scission'}},
    [544] = {en='Punch',skillchain={'Liquefaction'}},
    [546] = {en='Burning Strike',skillchain={'Impaction'}},
    [547] = {en='Double Punch',skillchain={'Compression'}},
    [550] = {en='Flaming Crush',skillchain={'Fusion','Reverberation'}},
    [560] = {en='Rock Throw',skillchain={'Scission'}},
    [562] = {en='Rock Buster',skillchain={'Reverberation'}},
    [563] = {en='Megalith Throw',skillchain={'Induration'}},
    [566] = {en='Mountain Buster',skillchain={'Gravitation','Induration'}},
    [570] = {en='Crag Throw',skillchain={'Gravitation','Scission'}},
    [576] = {en='Barracuda Dive',skillchain={'Reverberation'}},
    [578] = {en='Tail Whip',skillchain={'Detonation'}},
    [582] = {en='Spinning Dive',skillchain={'Distortion','Detonation'}},
    [592] = {en='Claw',skillchain={'Detonation'}},
    [598] = {en='Predator Claws',skillchain={'Fragmentation','Scission'}},
    [608] = {en='Axe Kick',skillchain={'Induration'}},
    [612] = {en='Double Slap',skillchain={'Scission'}},
    [614] = {en='Rush',skillchain={'Distortion','Scission'}},
    [624] = {en='Shock Strike',skillchain={'Impaction'}},
    [630] = {en='Chaotic Strike',skillchain={'Fragmentation','Transfixion'}},
    [634] = {en='Volt Strike',skillchain={'Fragmentation','Scission'}},
    [656] = {en='Camisado',skillchain={'Compression'}},
    [667] = {en='Blindside',skillchain={'Gravitation','Transfixion'}},
    [672] = {en='Foot Kick',skillchain={'Reverberation'}},
    [674] = {en='Whirl Claws',skillchain={'Impaction'}},
    [675] = {en='Head Butt',skillchain={'Detonation'}},
    [677] = {en='Wild Oats',skillchain={'Transfixion'}},
    [678] = {en='Leaf Dagger',skillchain={'Scission'}},
    [681] = {en='Razor Fang',skillchain={'Impaction'}},
    [682] = {en='Claw Cyclone',skillchain={'Scission'}},
    [683] = {en='Tail Blow',skillchain={'Impaction'}},
    [685] = {en='Blockhead',skillchain={'Reverberation'}},
    [686] = {en='Brain Crush',skillchain={'Liquefaction'}},
    [689] = {en='Lamb Chop',skillchain={'Impaction'}},
    [691] = {en='Sheep Charge',skillchain={'Reverberation'}},
    [695] = {en='Big Scissors',skillchain={'Scission'}},
    [698] = {en='Needleshot',skillchain={'Transfixion'}},
    [699] = {en='??? Needles',skillchain={'Darkness','Fragmentation'}},
    [700] = {en='Frogkick',skillchain={'Compression'}},
    [707] = {en='Power Attack',skillchain={'Reverberation'}},
    [709] = {en='Rhino Attack',skillchain={'Detonation'}},
    [717] = {en='Mandibular Bite',skillchain={'Detonation'}},
    [723] = {en='Nimble Snap',skillchain={'Impaction'}},
    [724] = {en='Cyclotail',skillchain={'Impaction'}},
    [726] = {en='Double Claw',skillchain={'Liquefaction'}},
    [727] = {en='Grapple',skillchain={'Reverberation'}},
    [728] = {en='Spinning Top',skillchain={'Impaction'}},
    [732] = {en='Suction',skillchain={'Compression'}},
    [736] = {en='Sudden Lunge',skillchain={'Impaction'}},
    [737] = {en='Spiral Spin',skillchain={'Scission'}},
    [743] = {en='Scythe Tail',skillchain={'Liquefaction'}},
    [744] = {en='Ripper Fang',skillchain={'Induration'}},
    [745] = {en='Chomp Rush',skillchain={'Darkness','Gravitation'}},
    [749] = {en='Back Heel',skillchain={'Reverberation'}},
    [753] = {en='Tortoise Stomp',skillchain={'Liquefaction'}},
    [756] = {en='Wing Slap',skillchain={'Gravitation','Liquefaction'}},
    [757] = {en='Beak Lunge',skillchain={'Scission'}},
    [759] = {en='Recoil Dive',skillchain={'Transfixion'}},
    [761] = {en='Sensilla Blades',skillchain={'Scission'}},
    [762] = {en='Tegmina Buffet',skillchain={'Distortion','Detonation'}},
    [764] = {en='Swooping Frenzy',skillchain={'Fusion','Reverberation'}},
    [765] = {en='Sweeping Gouge',skillchain={'Induration'}},
    [767] = {en='Pentapeck',skillchain={'Light','Distortion'}},
    [768] = {en='Tickling Tendrils',skillchain={'Impaction'}},
    [772] = {en='Somersault',skillchain={'Compression'}},
    [776] = {en='Pecking Flurry',skillchain={'Transfixion'}},
    [777] = {en='Sickle Slash',skillchain={'Transfixion'}},
    [780] = {en='Regal Gash',skillchain={'Distortion','Detonation'}},
    [786] = {en='Disembowel',skillchain={'Impaction'}},
    [787] = {en='Extirpating Salvo',skillchain={'Fusion','Impaction'}},
    [789] = {en='Mega Scissors',skillchain={'Gravitation','Scission'}},
    [791] = {en='Rhinowrecker',skillchain={'Fusion','Transfixion'}},
    [795] = {en='Crossthrash',skillchain={'Distortion','Detonation'}},
    [797] = {en='Hoof Volley',skillchain={'Fragmentation'}},
    [961] = {en='Welt',skillchain={'Scission'}},
    [964] = {en='Roundhouse',skillchain={'Detonation'}},
    [970] = {en='Hysteric Assault',skillchain={'Fragmentation','Transfixion'}},
    }

local M = { skills = skills };

-- 0x028 category -> the table its id is in (3 weapon skill, 4 spell, 6/14 job ability or
-- dance, 11 monster / trust / automaton / jug pet TP move, 13 avatar or BST pet command)
local BY_CAT = { [3] = skills.weapon_skills, [4] = skills.spells, [6] = skills.job_abilities, [14] = skills.job_abilities,
    [11] = skills.monster_abilities, [13] = skills.job_abilities };
function M.props(cat, id)
    local t = BY_CAT[cat];
    local s = t and t[id];
    return s and s.skillchain or nil, s and s.en or nil, s;
end

-- by name: weapon skills first, so a player's weapon skill is never shadowed by a trust copy
M.by_name, M.entry_by_name = {}, {};
local ENTRY_OF = {};   -- [props table] = its entry (to find a closer's Aeonic property)
for _, t in ipairs({ skills.weapon_skills, skills.monster_abilities, skills.job_abilities, skills.spells }) do
    for _, id in ipairs((function () local k = {}; for i in pairs(t) do k[#k + 1] = i; end; table.sort(k); return k; end)()) do
        local s = t[id];
        if (M.by_name[s.en] == nil) then M.by_name[s.en] = s.skillchain; M.entry_by_name[s.en] = s; end
        ENTRY_OF[s.skillchain] = ENTRY_OF[s.skillchain] or s;
    end
end

-- what each property makes when closed by a property: { level, result }
local SC = {
    Radiance = { lvl = 4 }, Umbra = { lvl = 4 },
    Light = { Light = { 4, 'Light' }, lvl = 3 }, Darkness = { Darkness = { 4, 'Darkness' }, lvl = 3 },
    Gravitation = { Distortion = { 3, 'Darkness' }, Fragmentation = { 2, 'Fragmentation' }, lvl = 2 },
    Fragmentation = { Fusion = { 3, 'Light' }, Distortion = { 2, 'Distortion' }, lvl = 2 },
    Distortion = { Gravitation = { 3, 'Darkness' }, Fusion = { 2, 'Fusion' }, lvl = 2 },
    Fusion = { Fragmentation = { 3, 'Light' }, Gravitation = { 2, 'Gravitation' }, lvl = 2 },
    Compression = { Transfixion = { 1, 'Transfixion' }, Detonation = { 1, 'Detonation' }, lvl = 1 },
    Liquefaction = { Impaction = { 2, 'Fusion' }, Scission = { 1, 'Scission' }, lvl = 1 },
    Induration = { Reverberation = { 2, 'Fragmentation' }, Compression = { 1, 'Compression' }, Impaction = { 1, 'Impaction' }, lvl = 1 },
    Reverberation = { Induration = { 1, 'Induration' }, Impaction = { 1, 'Impaction' }, lvl = 1 },
    Transfixion = { Scission = { 2, 'Distortion' }, Reverberation = { 1, 'Reverberation' }, Compression = { 1, 'Compression' }, lvl = 1 },
    Scission = { Liquefaction = { 1, 'Liquefaction' }, Reverberation = { 1, 'Reverberation' }, Detonation = { 1, 'Detonation' }, lvl = 1 },
    Detonation = { Compression = { 2, 'Gravitation' }, Scission = { 1, 'Scission' }, lvl = 1 },
    Impaction = { Liquefaction = { 1, 'Liquefaction' }, Detonation = { 1, 'Detonation' }, lvl = 1 },
};
M.LEVEL = {};
for n, v in pairs(SC) do M.LEVEL[n] = v.lvl; end
local ULTIMATE = { Light = 'Radiance', Darkness = 'Umbra' };

---------------------------------------------------------------------------
-- You: Aeonic weapon + Aeonic Aftermath (270-272 = Aftermath Lv.1-3). Under it the Aeonic
-- weapon skill gains its Light / Darkness property, and Light+Light / Darkness+Darkness make
-- Radiance / Umbra. Lv.3 from the opener, Lv.2 from the 2nd step, Lv.1 from the 3rd (BG wiki).
---------------------------------------------------------------------------
local AEONIC_WEAPON = {};
for _, s in pairs(skills.weapon_skills) do if (s.weapon) then AEONIC_WEAPON[s.weapon:lower()] = true; end end
local me_cache = { at = -1 };
-- overridable (the test harness sets it): -> { id, am (0-3), weapons = { [lower name] = true } }
function M.player_state()
    local ok, st = pcall(function ()
        local mm = AshitaCore:GetMemoryManager();
        local am = 0;
        for _, b in pairs(mm:GetPlayer():GetBuffs()) do
            if (b == 270) then am = math.max(am, 1); elseif (b == 271) then am = math.max(am, 2); elseif (b == 272) then am = 3; end
        end
        local weapons, inv = {}, mm:GetInventory();
        for _, slot in ipairs({ 0, 2 }) do
            local e = inv:GetEquippedItem(slot);
            if (e ~= nil and e.Index ~= 0) then
                local it = inv:GetContainerItem(bit.band(e.Index, 0xFF00) / 0x0100, e.Index % 0x0100);
                local r = it and it.Id ~= 0 and AshitaCore:GetResourceManager():GetItemById(it.Id);
                if (r and r.Name and r.Name[1]) then weapons[r.Name[1]:lower()] = true; end
            end
        end
        return { id = mm:GetParty():GetMemberServerId(0), am = am, weapons = weapons };
    end);
    return ok and st or { am = 0, weapons = {} };
end
local function me()
    local now = os.clock();
    if (now - me_cache.at > 0.5) then me_cache.st, me_cache.at = M.player_state(), now; end
    return me_cache.st;
end
function M.refresh_player() me_cache.at = -1; end

-- is your Aeonic aftermath live for a chain now at `step` (1 = opening)?
local function aeonic_live(step)
    local p = me();
    if (p == nil or (p.am or 0) == 0) then return false; end
    local held = false;
    for w in pairs(p.weapons or {}) do if (AEONIC_WEAPON[w]) then held = true; end end
    return held and (3 - p.am) < (step or 1);
end
M.aeonic_live = aeonic_live;

-- a closer's properties as you would use it: + its Aeonic property while that is live
local function with_aeonic(props, entry, step)
    if (entry == nil or entry.aeonic == nil or not aeonic_live(step)) then return props; end
    local p = me();
    if (not (p.weapons or {})[entry.weapon:lower()]) then return props; end
    local out = { props[1], props[2], props[3] };
    local n = 0; for i = 1, 3 do if (out[i] ~= nil) then n = i; end end
    out[n + 1] = entry.aeonic;
    return out;
end
M.with_aeonic = with_aeonic;

local function pair(open, close)
    for k = 1, #open do
        local row = SC[open[k]];
        if (row ~= nil) then
            for i = 1, #close do
                local r = row[close[i]];
                if (r ~= nil) then return r[2], r[1]; end
                if (#open > 3 and SC[close[i]] ~= nil and row.lvl == SC[close[i]].lvl) then break; end
            end
        end
    end
    return nil;
end

-- What closing `open` with `close` makes: name, level. `open` is a chain's props (it carries
-- .step and .closed when it came from the tracker) or any property list; `close` is a props
-- table from this file (by_name / props) or any list. The game tries the opener's properties
-- in order against the closer's in order, and the first pair that chains wins. A level 4
-- chain (or a 6th step) can't be continued. `actor_is_me` defaults to true (the band asks
-- about your own weapon skills); pass false for someone else's.
function M.result(open, close, actor_is_me)
    if (open == nil or close == nil or open.closed) then return nil; end
    local step = open.step or 1;
    if (actor_is_me ~= false) then close = with_aeonic(close, ENTRY_OF[close], step); end
    local name, lvl = pair(open, close);
    if (name ~= nil and lvl == 4 and actor_is_me ~= false and aeonic_live(step)) then name = ULTIMATE[name] or name; end
    return name, lvl;
end
function M.result_ws(open, ws_name) return M.result(open, M.by_name[ws_name]); end

M.burst = {
    Radiance = { 'Fire', 'Wind', 'Thunder', 'Light' }, Light = { 'Fire', 'Wind', 'Thunder', 'Light' },
    Umbra = { 'Earth', 'Ice', 'Water', 'Dark' }, Darkness = { 'Earth', 'Ice', 'Water', 'Dark' },
    Gravitation = { 'Earth', 'Dark' }, Fragmentation = { 'Wind', 'Thunder' }, Distortion = { 'Ice', 'Water' },
    Fusion = { 'Fire', 'Light' }, Compression = { 'Dark' }, Liquefaction = { 'Fire' }, Induration = { 'Ice' },
    Reverberation = { 'Water' }, Transfixion = { 'Light' }, Scission = { 'Earth' }, Detonation = { 'Wind' }, Impaction = { 'Thunder' },
};

-- the skillchain an add-effect message names (288-301, 385-398, 767-770)
local SC_NAMES = { 'Light', 'Darkness', 'Gravitation', 'Fragmentation', 'Distortion', 'Fusion', 'Compression',
    'Liquefaction', 'Induration', 'Reverberation', 'Transfixion', 'Scission', 'Detonation', 'Impaction' };
M.SC_MSG = { [767] = 'Radiance', [768] = 'Umbra', [769] = 'Radiance', [770] = 'Umbra' };
for i, n in ipairs(SC_NAMES) do M.SC_MSG[287 + i] = n; M.SC_MSG[384 + i] = n; end

-- missed / evaded / no effect: the move did not land, the chain is untouched
local MISSED = { [188] = true, [31] = true, [189] = true, [158] = true, [324] = true, [282] = true };
-- Chain Affinity (164), Immanence (470), Azure Lore (163): the next spell chains
local CHAIN_BUFF = { [163] = 40, [164] = 30, [470] = 60 };
M.buffs = {};   -- [actor] = { [buff] = expiry (os.time) }
local CHAINBOUND = {
    [1] = { 'Compression', 'Liquefaction', 'Induration', 'Reverberation', 'Scission' },
    [2] = { 'Gravitation', 'Fragmentation', 'Distortion', 'Compression', 'Liquefaction', 'Induration', 'Reverberation', 'Scission' },
    [3] = { 'Light', 'Darkness', 'Gravitation', 'Fragmentation', 'Distortion', 'Compression', 'Liquefaction', 'Induration', 'Reverberation', 'Scission' },
};
-- a chain can be closed from DELAY s after the hit (some moves have a longer animation:
-- entry.delay) until DELAY + SPAN - step: 3 to 10 s after an opener, 1 s less each step
M.DELAY, M.SPAN, M.MAX_STEP = 3, 8, 6;

local function chain_buff(actor)
    local b = M.buffs[actor];
    if (b == nil) then return false; end
    for id in pairs(CHAIN_BUFF) do
        if (b[id] ~= nil and b[id] > os.time()) then b[id] = nil; return true; end
    end
    return false;
end

local function copy(props) local o = {}; for i, p in ipairs(props) do o[i] = p; end; return o; end
local function has(list, x) for _, v in ipairs(list or {}) do if (v == x) then return true; end end return false; end

-- chain = { name, props, sc, step, level, hit, at, till, closed, by }; props carries
-- .step / .closed so M.result knows where the chain stands
local function set(chains, tid, props, name, step, now, delay, sc, level, by)
    local closed = sc ~= nil and (step >= M.MAX_STEP or (level or 0) >= 4);
    local p = copy(props); p.step, p.closed = step, closed;
    chains[tid] = { name = name, props = p, sc = sc, step = step, level = level or (sc and M.LEVEL[sc]) or nil,
        hit = now, at = now + delay, till = now + delay + M.SPAN - step, closed = closed, by = by };
    return chains[tid];
end

-- One 0x028 resolution, every target and every action. is_monster(target id) says whether a
-- target is a monster (chains live on monsters only). Returns the skillchain that landed.
function M.on_action(act, now, chains, is_monster)
    local cat = act.category;
    if (cat == 6 or cat == 14) then   -- abilities: Chain Affinity / Immanence / Azure Lore on the user
        local t = act.targets[1]; local a = t and t.actions[1];
        if (a ~= nil and a.message == 100 and CHAIN_BUFF[a.param]) then
            M.buffs[act.actor] = M.buffs[act.actor] or {};
            M.buffs[act.actor][a.param] = os.time() + CHAIN_BUFF[a.param];
        end
    end
    if (cat ~= 3 and cat ~= 4 and cat ~= 6 and cat ~= 11 and cat ~= 13 and cat ~= 14) then return nil; end
    if (act.param == 0) then return nil; end
    local base, name, entry = M.props(cat, act.param);
    local mine = act.actor ~= nil and act.actor == (me() or {}).id;
    local delay = entry and entry.delay or M.DELAY;
    local landed_sc = nil;
    local spell_chains = cat == 4 and base ~= nil and chain_buff(act.actor);
    for _, t in ipairs(act.targets) do
        if (is_monster(t.id)) then
            for _, a in ipairs(t.actions) do
                local sc = a.add_message and M.SC_MSG[a.add_message] or nil;
                if (sc ~= nil) then
                    local prev = chains[t.id];
                    if (prev ~= nil and now >= prev.till) then prev = nil; end
                    local step = (prev and prev.step or 1) + 1;
                    local level = M.LEVEL[sc];
                    -- Light / Darkness made on a Light / Darkness property is level 4 (no further step)
                    if (level == 3 and prev ~= nil and has(prev.props, sc)) then level = 4; end
                    set(chains, t.id, { sc }, sc, step, now, delay, sc, level, act.actor);
                    landed_sc = landed_sc or { target = t.id, sc = sc, step = step, level = level, by = act.actor };
                    break;
                elseif (a.message == 529 and CHAINBOUND[a.param]) then
                    set(chains, t.id, CHAINBOUND[a.param], 'Chainbound', 1, now, 2, nil, nil, act.actor);
                    break;
                elseif (cat == 3 or cat == 11 or cat == 13) then
                    if (not MISSED[a.message]) then
                        if (base ~= nil and #base > 0) then
                            local props = mine and with_aeonic(base, entry, 1) or base;
                            set(chains, t.id, props, name, 1, now, delay, nil, nil, act.actor);
                        elseif (cat == 3) then chains[t.id] = nil; end   -- a weapon skill with no property resets it
                    end
                    break;
                elseif (spell_chains and a.message == 2) then
                    set(chains, t.id, base, name, 1, now, delay, nil, nil, act.actor);
                    break;
                end
            end
        end
    end
    return landed_sc;
end

return M;
