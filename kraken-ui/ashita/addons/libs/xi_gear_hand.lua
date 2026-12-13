--[[
  xi_gear_hand -- the GEAR-page LuAshitacast commands of the phone job bands, as data, so
  Full UI can show them as tiles. Data only.

  Sources (read 2026-12-11):
    WAR MNK THF DRG  xoa-fullui/stage/ashita/addons/meleeband/meleeband.lua  (DEF[job].stances/modes/ampulla/th, page_gear)
    BRD              xoa-fullui/stage/ashita/addons/bardband/bardband.lua    (STANCES, SUBS, page_gear)
    RDM              xoa-phone-push/ashita/addons/jobband/jobband.lua         (JOBS.RDM 'GEAR', xi_lac defs RDM)
    NIN              xoa-phone-push/ashita/addons/ninband/ninband.lua         ('GEAR' spec page)
    PUP              xoa-phone-push/ashita/addons/pupband/pupband.lua         (GEAR, xi_lac defs PUP)
    BST              xoa-phone-push/ashita/addons/bstband/bstband.lua         (GEAR, xi_lac defs BST)
  Every line was checked against that job's LuAshitacast profile (<JOB>.lua HandleCommand);
  only lines the profile accepts are kept. Warp, Unlock, Status, lockstyle and plain
  abilities are left out. Band-only tiles that send nothing to the profile are left out too
  (RDM 'Auto burst' is an info tile; BRD 'Harp', 'Max songs', 'Ballads for casters' are band settings).

  Fields:
    label    tile text (the band's)
    line     the words after '/lac fwd ' a tap sends (for a toggle: the bare word; it flips)
    group    tiles of one group are a one-of choice
    kind     'toggle' (on/off) or 'cycle' (each tap steps to the next value)
    on, off  for a toggle: the explicit lines (the bands send these, via xi_lac), when the profile takes them
    default  the profile's value when it loads (toggles; the group value for groups)
    item     { slot, name }: the profile equips exactly this for the tile, so it is lit while worn
    lit      'item' = known from the equipped item; 'tapped' = only from what was last sent
             (the profile keeps it in Settings and reports it only in its status chat line)
--]]

return {
    -- RDM.lua: weapon <key> equips Weapons[i].Set (Main + Ammurapi Shield); sub kraken = Sub only.
    -- Toggles are Settings flags (OnOff: on/off/none flips); enf acc|auto; enspell auto|off.
    -- RNG.lua (a converted profile: its Cfg block gives the modes; these add jobband's labels and the weapon that lights each)
    RNG = {
        { label = 'Naegling', line = 'mode offense naegling',      group = 'Offense', item = { slot = 'Main',  name = 'Naegling' } },
        { label = 'Tauret',   line = 'mode offense tauret',        group = 'Offense', item = { slot = 'Main',  name = 'Tauret' } },
        { label = 'Gastra',   line = 'mode offense gastra_shield', group = 'Offense', item = { slot = 'Range', name = 'Gastraphetes' } },
        { label = 'Fail-Not', line = 'mode offense fail_shield',   group = 'Offense', item = { slot = 'Range', name = 'Fail-Not' } },
        { label = 'Annihil.', line = 'mode offense anni_shield',   group = 'Offense', item = { slot = 'Range', name = 'Annihilator' } },
    },

    RDM = {
        { label = 'Crocea',    line = 'weapon crocea',   group = 'Weapon', item = { slot = 'Main', name = 'Crocea Mors' },  lit = 'item' },
        { label = 'Naegling',  line = 'weapon naegling', group = 'Weapon', item = { slot = 'Main', name = 'Naegling' },     lit = 'item' },
        { label = 'Bunzi',     line = 'weapon bunzi',    group = 'Weapon', item = { slot = 'Main', name = 'Bunzi\'s Rod' }, lit = 'item' },
        { label = 'Daybreak',  line = 'weapon daybreak', group = 'Weapon', item = { slot = 'Main', name = 'Daybreak' },     lit = 'item' },
        { label = 'Kraken',    line = 'sub kraken',      group = 'Sub',    item = { slot = 'Sub',  name = 'Kraken Club' },  lit = 'item' },
        { label = 'Free nuke', line = 'freenuke', kind = 'toggle', on = 'freenuke on', off = 'freenuke off', default = false, lit = 'tapped' },
        { label = 'Acc',       line = 'acc',      kind = 'toggle', on = 'acc on',      off = 'acc off',      default = false, lit = 'tapped' },
        { label = 'DT',        line = 'dt',       kind = 'toggle', on = 'dt on',       off = 'dt off',       default = false, lit = 'tapped' },
        { label = 'Enf acc',   line = 'enf',      kind = 'toggle', on = 'enf acc',     off = 'enf auto',     default = false, lit = 'tapped' },
        { label = 'Enspell',   line = 'enspell',  kind = 'toggle', on = 'enspell auto', off = 'enspell off', default = true,  lit = 'tapped' },
    },

    -- BRD.lua: Stances[cmd] (Main + Sub, Kraken Club for all but daybreak); sub <key> = Sub only.
    BRD = {
        { label = 'Naegling',    line = 'naegling',      group = 'Weapon', item = { slot = 'Main', name = 'Naegling' },   lit = 'item' },
        { label = 'Twashtar',    line = 'twashtar',      group = 'Weapon', item = { slot = 'Main', name = 'Twashtar' },   lit = 'item' },
        { label = 'Aeneas',      line = 'aeneas',        group = 'Weapon', item = { slot = 'Main', name = 'Aeneas' },     lit = 'item' },
        { label = 'Carnwenhan',  line = 'carnwenhan',    group = 'Weapon', item = { slot = 'Main', name = 'Carnwenhan' }, lit = 'item' },
        { label = 'Daybreak',    line = 'daybreak',      group = 'Weapon', item = { slot = 'Main', name = 'Daybreak' },   lit = 'item' },
        { label = 'Kraken Club', line = 'sub kraken',    group = 'Sub', item = { slot = 'Sub', name = 'Kraken Club' },     lit = 'item' },
        { label = 'Fusetto',     line = 'sub fusetto',   group = 'Sub', item = { slot = 'Sub', name = 'Fusetto +2' },      lit = 'item' },
        { label = 'Ammurapi',    line = 'sub ammurapi',  group = 'Sub', item = { slot = 'Sub', name = 'Ammurapi Shield' }, lit = 'item' },
    },

    -- BST.lua: weapon <key> sets Settings.Weapon and equips WeaponSet() (Main; Sub is Pangu C /
    -- Ikenga's Axe / Elder's Grip +1, Adapa Shield without /NIN /DNC, Kraken Club when kraken is on).
    -- kraken/hybrid/petfirst: OnOff (on/off/none flips). ampulla: OnOff, equips + locks Hoxne Ampulla.
    -- pet <off|melee|tank>: Settings.PetMode (a gear layer, nothing worn to read it from).
    -- offense: Named or Cycle over Normal, DD.
    BST = {
        { label = 'Aymur',    line = 'weapon aymur',    group = 'Weapon', item = { slot = 'Main', name = 'Aymur' },            lit = 'item' },
        { label = 'Pangu',    line = 'weapon pangu',    group = 'Weapon', item = { slot = 'Main', name = 'Pangu' },            lit = 'item' },
        { label = 'Naegling', line = 'weapon naegling', group = 'Weapon', item = { slot = 'Main', name = 'Naegling' },         lit = 'item' },
        { label = 'Raetic',   line = 'weapon raetic',   group = 'Weapon', item = { slot = 'Main', name = 'Raetic Scythe +1' }, lit = 'item' },
        -- worn only with /NIN or /DNC and a one-handed weapon; the setting itself is 'tapped'
        { label = 'Kraken',   line = 'kraken', kind = 'toggle', on = 'kraken on', off = 'kraken off', default = true,
          item = { slot = 'Sub', name = 'Kraken Club' }, lit = 'item' },
        { label = 'Pet melee', line = 'pet melee', group = 'Pet', default = true, lit = 'tapped' },
        { label = 'Pet tank',  line = 'pet tank',  group = 'Pet', lit = 'tapped' },
        { label = 'Pet off',   line = 'pet off',   group = 'Pet', lit = 'tapped' },
        { label = 'Pet first', line = 'petfirst', kind = 'toggle', on = 'petfirst on', off = 'petfirst off', default = false, lit = 'tapped' },
        { label = 'Hybrid',    line = 'hybrid',   kind = 'toggle', on = 'hybrid on',   off = 'hybrid off',   default = false, lit = 'tapped' },
        { label = 'Ampulla',   line = 'ampulla',  kind = 'toggle', on = 'ampulla on',  off = 'ampulla off',  default = false,
          item = { slot = 'Ammo', name = 'Hoxne Ampulla' }, lit = 'item' },
        { label = 'Offense',   line = 'offense', kind = 'cycle', values = { 'Normal', 'DD' }, default = 'Normal', lit = 'tapped' },
    },

    -- DRG.lua: Stances[cmd] (Main + Utu Grip / Kraken Club); th on|off|none flips Settings.TH.
    DRG = {
        { label = 'Ikenga\'s',   line = 'polearm', group = 'Weapon', item = { slot = 'Main', name = 'Ikenga\'s Lance' }, lit = 'item' },
        { label = 'Naegling',    line = 'savage',  group = 'Weapon', item = { slot = 'Main', name = 'Naegling' },        lit = 'item' },
        { label = 'Shining One', line = 'impulse', group = 'Weapon', item = { slot = 'Main', name = 'Shining One' },     lit = 'item' },
        { label = 'TH tag',      line = 'th', kind = 'toggle', on = 'th on', off = 'th off', default = true, lit = 'tapped' },
    },

    -- MNK.lua: Stances[cmd] (Main only); ampulla on|off|none -> SetAmpulla (equips + locks Hoxne Ampulla).
    MNK = {
        { label = 'Verethragna', line = 'vere',     group = 'Weapon', item = { slot = 'Main', name = 'Verethragna' }, lit = 'item' },
        { label = 'Godhands',    line = 'godhands', group = 'Weapon', item = { slot = 'Main', name = 'Godhands' },    lit = 'item' },
        { label = 'Staff',       line = 'staff',    group = 'Weapon', item = { slot = 'Main', name = 'Xoanon' },      lit = 'item' },
        { label = 'Ampulla',     line = 'ampulla', kind = 'toggle', on = 'ampulla on', off = 'ampulla off', default = false,
          item = { slot = 'Ammo', name = 'Hoxne Ampulla' }, lit = 'item' },
    },

    -- NIN.lua: Stances[cmd] (Main + Kunimitsu, Naegling + Kraken Club, Fudo A + Fudo C);
    -- tauret keeps a held Kraken Club / Kunimitsu offhand; sub <key> = Sub only.
    -- ampulla takes no on/off (any argument flips it): send the bare word only.
    NIN = {
        { label = 'Heishi',    line = 'heishi',   group = 'Weapon', item = { slot = 'Main', name = 'Heishi Shorinken' }, lit = 'item' },
        { label = 'Kannagi',   line = 'kannagi',  group = 'Weapon', item = { slot = 'Main', name = 'Kannagi' },          lit = 'item' },
        { label = 'Kikoku',    line = 'kikoku',   group = 'Weapon', item = { slot = 'Main', name = 'Kikoku' },           lit = 'item' },
        { label = 'Fudo',      line = 'fudo',     group = 'Weapon', item = { slot = 'Main', name = 'Fudo Masamune' },    lit = 'item' },
        { label = 'Naegling',  line = 'naegling', group = 'Weapon', item = { slot = 'Main', name = 'Naegling' },         lit = 'item' },
        { label = 'Tauret',    line = 'tauret',   group = 'Weapon', item = { slot = 'Main', name = 'Tauret' },           lit = 'item' },
        { label = 'Kraken',    line = 'sub kraken',    group = 'Sub', item = { slot = 'Sub', name = 'Kraken Club' }, lit = 'item' },
        { label = 'Kunimitsu', line = 'sub kunimitsu', group = 'Sub', item = { slot = 'Sub', name = 'Kunimitsu' },   lit = 'item' },
        { label = 'Ampulla',   line = 'ampulla', kind = 'toggle', default = false,
          item = { slot = 'Ammo', name = 'Hoxne Ampulla' }, lit = 'item' },
    },

    -- PUP.lua: weapon <key> equips Weapons[i].Set (Main + Range Neo Animator); pet <mode> sets
    -- Settings.PetMode (Named over Melee Tank Ranged Nuke Heal); offense: Named or Cycle over
    -- Normal Acc DD; hybrid/petda/am3/ampulla take on|off (none flips); ampulla equips + locks Hoxne Ampulla.
    PUP = {
        { label = 'Pet Tank',   line = 'pet tank',   group = 'Pet', lit = 'tapped' },
        { label = 'Pet Melee',  line = 'pet melee',  group = 'Pet', default = true, lit = 'tapped' },
        { label = 'Pet Ranged', line = 'pet ranged', group = 'Pet', lit = 'tapped' },
        { label = 'Pet Nuke',   line = 'pet nuke',   group = 'Pet', lit = 'tapped' },
        { label = 'Pet Heal',   line = 'pet heal',   group = 'Pet', lit = 'tapped' },
        { label = 'Kenkonken',  line = 'weapon kenkonken',   group = 'Weapon', item = { slot = 'Main', name = 'Kenkonken' },   lit = 'item' },
        { label = 'Godhands',   line = 'weapon godhands',    group = 'Weapon', item = { slot = 'Main', name = 'Godhands' },    lit = 'item' },
        { label = 'Vere',       line = 'weapon verethragna', group = 'Weapon', item = { slot = 'Main', name = 'Verethragna' }, lit = 'item' },
        { label = 'Offense',    line = 'offense', kind = 'cycle', values = { 'Normal', 'Acc', 'DD' }, default = 'Normal', lit = 'tapped' },
        { label = 'Hybrid',     line = 'hybrid',  kind = 'toggle', on = 'hybrid on',  off = 'hybrid off',  default = false, lit = 'tapped' },
        { label = 'Pet DA',     line = 'petda',   kind = 'toggle', on = 'petda on',   off = 'petda off',   default = false, lit = 'tapped' },
        { label = 'Ampulla',    line = 'ampulla', kind = 'toggle', on = 'ampulla on', off = 'ampulla off', default = false,
          item = { slot = 'Ammo', name = 'Hoxne Ampulla' }, lit = 'item' },
        { label = 'AM3',        line = 'am3',     kind = 'toggle', on = 'am3 on',     off = 'am3 off',     default = true,  lit = 'tapped' },
    },

    -- THF.lua: mode <normal|th|kclub> sets Settings.Mode (no arg cycles). Nothing is equipped
    -- for a mode. KCLUB is also chosen by the profile on its own while Kraken Club is in Main or
    -- Sub (ActiveMode), so a KCLUB tile can be lit from that; Normal / TH only from what was sent.
    THF = {
        { label = 'Normal', line = 'mode normal', group = 'Mode', default = true, lit = 'tapped' },
        { label = 'TH',     line = 'mode th',     group = 'Mode', lit = 'tapped' },
        { label = 'KCLUB',  line = 'mode kclub',  group = 'Mode', lit = 'tapped' },
    },

    -- WAR.lua: Stances[cmd] (ukonvasara is an alias of ukon); Sub is Utu Grip / Kraken Club / Ikenga's Axe.
    WAR = {
        { label = 'Ukonvasara', line = 'ukon',     group = 'Weapon', item = { slot = 'Main', name = 'Ukonvasara' }, lit = 'item' },
        { label = 'Chango',     line = 'chango',   group = 'Weapon', item = { slot = 'Main', name = 'Chango' },     lit = 'item' },
        { label = 'Naegling',   line = 'naegling', group = 'Weapon', item = { slot = 'Main', name = 'Naegling' },   lit = 'item' },
        { label = 'Axes',       line = 'axes',     group = 'Weapon', item = { slot = 'Main', name = 'Dolichenus' }, lit = 'item' },
    },
}
