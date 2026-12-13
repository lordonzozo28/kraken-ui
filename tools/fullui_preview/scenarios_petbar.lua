-- scenarios_petbar.lua (r17f lane 7, the pet bar: xi_ui_petbar). Onzozo: "For jobs with pet jobs that have like the
-- equivalent of attack, return, stay, release, can we put those as static buttons on the ability bar".
-- The drawer model's fight (round 15's v14/fight) with a pet job as main or sub, the pet out or not: BST, SMN, PUP, DRG,
-- GEO as main; BST and SMN as a subjob (WAR/BST, RDM/SMN at 49), DRG as a subjob (no wyvern: nothing); a popover open
-- (Ready, Blood Pact: Rage, Maneuvers, the avatar picker, the jugs); PUP overloaded; Controls on the left; FFXI blue and
-- Light glass; the switch off and a job with no pet (both: the band exactly as before).
-- Each state carries sc.petbar = { want = { names in order }, call = true when it is the call button, none = true when
-- nothing may show }; run.lua's petbar block checks them (the commands, every tap, overlaps, off-mode identity).
return function (MOCK, F, REG, K, STAGE)
    local here = debug.getinfo(1, 'S').source:match('^@(.*)/') or '.';
    local ok11, v11 = pcall(dofile, here .. '/scenarios11.lua');
    if (not ok11) then error(v11); end
    local fight;
    for _, sc in ipairs(v11(MOCK, F, REG, K, STAGE)) do if (sc.name == 'v14/fight') then fight = sc; end end
    local Fl = require('xi_ui_float');
    local list = {};
    local PET_IDX = 1500;

    -- the fake game's pet commands (HasPetCommand: ids 0x700 and up) and avatars (summoning, SMN 15: LevelRequired[16])
    local READY_IDS = {};
    local function ready_moves(on)
        local names = { 'Foot Kick', 'Dust Cloud', 'Whirl Claws', 'Wild Carrot' };
        for i, n in ipairs(names) do
            local id = 0x700 + 40 + i;
            READY_IDS[i] = id;
            MOCK.ABILS[id] = on and { Name = { n, n }, TPCost = 0, ManaCost = 0, Targets = 32, RecastTimerId = 102 } or nil;
        end
    end
    do
        local id = 869;
        for _, n in ipairs({ 'Carbuncle', 'Ifrit', 'Shiva', 'Garuda', 'Titan', 'Ramuh' }) do
            id = id + 1;
            local lv = {}; for j = 1, 24 do lv[j] = -1; end
            lv[16] = 1;
            MOCK.SPELLS[id] = { Name = { n, n }, Type = 3, ManaCost = 5, Targets = 1, LevelRequired = lv, Index = id };
        end
    end
    -- broths in the bag (the jug choice)
    MOCK.more_items = MOCK.more_items or {};
    MOCK.more_items[17880] = { 'Vis. Broth', 4, 0, 0x10000 };
    MOCK.more_items[17881] = { 'Bubbly Broth', 4, 0, 0x10000 };

    local saved_cd = MOCK.abil_cd;
    local function add(name, o)
        list[#list + 1] = { name = 'v20/petbar_' .. name, float = true, frames = 3, petbar = o.expect,
            setup = function (scr)
                fight.setup(scr);
                Fl.cfg.band_labels = o.labels == true;
                MOCK.main_job, MOCK.sub_job = o.job, o.sub or 3;
                MOCK.members[0].job, MOCK.members[0].sub = o.job, o.sub or 3;
                MOCK.main_lvl, MOCK.sub_lvl = 99, 49;
                MOCK.pet = o.pet and { idx = PET_IDX, name = o.pet, hpp = o.hpp or 86, mpp = o.mpp or 0, tp = o.tp or 640, dist = o.dist or 4.6, target = o.ptarget } or nil;
                MOCK.abil_cd = o.cd or {};
                if (o.buffs) then MOCK.buffs = o.buffs; end
                ready_moves(o.ready == true or o.cmds == true);
                if (o.jugs) then MOCK.items[0][#MOCK.items[0] + 1] = { 17880, 3 }; MOCK.items[0][#MOCK.items[0] + 1] = { 17881, 1 }; end
                Fl.cfg.left = o.left == true;
                Fl.cfg.theme = o.theme;
                Fl.cfg.petbar = o.off ~= true;
                local P = Fl.PetBar;
                if (P) then P.pop = o.pop and { kind = o.pop } or nil; P.flash = nil; P.heat = { 0, 0, 0, 0, 0, 0, 0, 0 }; P.heat_at = 0;
                    if (o.heat) then P.heat[1] = o.heat; end end
                -- (a party line up: with Controls on the left and no bubbles, the left edge's combat grip sits under the
                -- mob chips' column with or without the pet bar - a pre-existing r17f issue, noted in the handoff)
                if (o.left) then Fl.bubbles = {}; Fl.add_line({ ch = 'party', mode = 13, who = 'Torvin', text = 'pull when ready' }, 'Milet'); end
            end,
            teardown = function ()
                MOCK.pet = nil; MOCK.main_lvl, MOCK.sub_lvl = nil, nil;
                MOCK.abil_cd = saved_cd;
                ready_moves(false);
                if (o.jugs) then MOCK.items[0][#MOCK.items[0]] = nil; MOCK.items[0][#MOCK.items[0]] = nil; end
                Fl.cfg.left = false; Fl.cfg.theme = nil; Fl.cfg.petbar = true; Fl.bubbles = {};
                if (Fl.PetBar) then Fl.PetBar.pop = nil; end
                MOCK.main_job, MOCK.sub_job = 4, 5;
                MOCK.members[0].job, MOCK.members[0].sub = 4, 5;
                MOCK.buffs = { 33, 40, 41, 43, 251, 4, 13, 116 };
            end };
    end
    local BST_OUT = { 'Fight', 'Heel', 'Stay', 'Sic', 'Ready', 'Reward', 'Leave' };   -- (actions, K10: Sic, Reward)
    local SMN_OUT = { 'Assault', 'Retreat', 'Release', 'Blood Pact: Rage', 'Blood Pact: Ward' };
    local PUP_OUT = { 'Deploy', 'Retrieve', 'Deactivate', 'Maneuvers' };
    local DRG_OUT = { 'Spirit Link', 'Steady Wing', 'Restoring Breath', 'Smiting Breath', 'Dismiss' };
    local GEO_OUT = { 'Full Circle', 'Ecliptic Attrition', 'Lasting Emanation', 'Life Cycle', 'Radial Arcana' };

    -- BST (9): the pet out (Ready 1 charge left: 40 s on the timer), its Ready moves, the call button, the jugs
    add('bst_out', { job = 9, pet = 'Pondering Peter', tp = 1210, ptarget = 210, ready = true, cd = { { 102, 40 } }, expect = { want = BST_OUT } });
    add('bst_ready', { job = 9, pet = 'Pondering Peter', ptarget = 210, ready = true, cd = { { 102, 40 } }, pop = 'ready', expect = { want = BST_OUT, pop = 'ready' } });
    add('bst_call', { job = 9, jugs = true, expect = { want = { 'Bestial Loyalty', 'Jugs' }, call = true } });
    add('bst_jugs', { job = 9, jugs = true, pop = 'jug', expect = { want = { 'Bestial Loyalty', 'Jugs' }, call = true, pop = 'jug' } });
    add('bst_call_cd', { job = 9, cd = { { 94, 600 } }, expect = { want = { 'Call Beast', 'Jugs' }, call = true } });
    -- SMN (15): Ifrit out (Rage on its timer), the pacts, the avatar picker
    add('smn_out', { job = 15, pet = 'Ifrit', mpp = 72, tp = 300, ptarget = 210, cd = { { 173, 42 } }, expect = { want = SMN_OUT } });
    add('smn_rage', { job = 15, pet = 'Ifrit', mpp = 72, ptarget = 210, pop = 'ward', expect = { want = SMN_OUT, pop = 'ward' } });
    add('smn_call', { job = 15, pop = 'avatar', expect = { want = { 'Summon' }, call = true, pop = 'avatar' } });
    -- PUP (18): the automaton out (two Fire maneuvers up), the maneuvers, overloaded, Activate
    add('pup_out', { job = 18, pet = 'Luckiest Shot', mpp = 64, tp = 1500, ptarget = 210, buffs = { 33, 300, 300, 306 }, expect = { want = PUP_OUT } });
    add('pup_man', { job = 18, pet = 'Luckiest Shot', mpp = 64, buffs = { 33, 300, 300 }, heat = 24, pop = 'man', expect = { want = PUP_OUT, pop = 'man' } });
    add('pup_overload', { job = 18, pet = 'Luckiest Shot', mpp = 64, buffs = { 33, 299, 300, 300 }, expect = { want = { 'Deploy', 'Retrieve', 'Deactivate', 'Cooldown' } } });
    add('pup_call', { job = 18, expect = { want = { 'Activate' }, call = true } });
    -- DRG (14): the wyvern out, Call Wyvern
    add('drg_out', { job = 14, pet = 'Ziggy', ptarget = 210, expect = { want = DRG_OUT } });
    add('drg_call', { job = 14, expect = { want = { 'Call Wyvern' }, call = true } });
    -- GEO (21): a luopan out; none out: nothing
    add('geo_out', { job = 21, pet = 'Luopan', hpp = 54, expect = { want = GEO_OUT } });
    add('geo_none', { job = 21, expect = { none = true } });
    -- subjobs at 49: WAR/BST (all five), RDM/SMN (Carbuncle's wards to 49), WAR/DRG (no wyvern for a subjob)
    add('sub_bst', { job = 1, sub = 9, pet = 'Bouncing Bertha', ptarget = 210, ready = true, expect = { want = BST_OUT } });
    add('sub_smn', { job = 5, sub = 15, pet = 'Carbuncle', mpp = 90, pop = 'ward', expect = { want = SMN_OUT, pop = 'ward', sub = true } });
    add('sub_drg', { job = 1, sub = 14, expect = { none = true } });
    -- Controls on the left (mirrored), the themes, the names under the icons
    add('bst_left', { job = 9, pet = 'Pondering Peter', ptarget = 210, ready = true, left = true, expect = { want = BST_OUT } });
    add('bst_ffxi', { job = 9, pet = 'Pondering Peter', ptarget = 210, ready = true, theme = 'ffxi', expect = { want = BST_OUT } });
    add('smn_light', { job = 15, pet = 'Ifrit', mpp = 72, ptarget = 210, theme = 'light', expect = { want = SMN_OUT } });
    add('bst_labels', { job = 9, pet = 'Pondering Peter', ptarget = 210, ready = true, labels = true, expect = { want = BST_OUT } });
    -- off: the switch off, and a job with no pet (the band as it was)
    add('off', { job = 9, pet = 'Pondering Peter', off = true, expect = { none = true, same = true } });
    add('blm', { job = 4, sub = 5, expect = { none = true, same = true } });
    -- (r17f1, Onzozo on MNK: "Every job shows the pets") the game's pet-command bits read set on every job (cmds): a job with
    -- no pet has no pet bar and no Pet group / segment (petgroup = false); a pet job as main or sub keeps them
    add('mnk', { job = 2, sub = 1, cmds = true, expect = { none = true, same = true, petgroup = false } });
    add('war', { job = 1, sub = 2, cmds = true, expect = { none = true, same = true, petgroup = false } });
    add('mnk_drg', { job = 2, sub = 14, cmds = true, expect = { none = true, petgroup = false } });
    add('mnk_bst_call', { job = 2, sub = 9, cmds = true, jugs = true, expect = { want = { 'Bestial Loyalty', 'Jugs' }, call = true, petgroup = true } });
    add('mnk_smn_call', { job = 2, sub = 15, cmds = true, expect = { want = { 'Summon' }, call = true, petgroup = true } });
    add('bst_call_group', { job = 9, cmds = true, jugs = true, expect = { want = { 'Bestial Loyalty', 'Jugs' }, call = true, petgroup = true } });
    add('smn_out_group', { job = 15, pet = 'Ifrit', mpp = 72, cmds = true, expect = { want = SMN_OUT, petgroup = true } });
    add('pup_call_group', { job = 18, cmds = true, expect = { want = { 'Activate' }, call = true, petgroup = true } });
    add('drg_call_group', { job = 14, cmds = true, expect = { want = { 'Call Wyvern' }, call = true, petgroup = true } });
    add('geo_out_group', { job = 21, pet = 'Luopan', hpp = 54, cmds = true, expect = { want = GEO_OUT, petgroup = true } });
    return list;
end
