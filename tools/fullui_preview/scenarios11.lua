-- scenarios11.lua: round 15's states (preview/v14), the coordinator's audit of v13: typing in the full-screen model on
-- the four screens (the phone log's keyboard frames), the slim equipment drawer, density everywhere, the pad drawer as
-- two clusters, the toggle capsule, the band as a paged grid (and the job bands' first rows), the stacks' backing,
-- the HUD nits (unknown status pictures, the Bags chips, one low member's detail).
return function (MOCK, F, REG, K, STAGE)
    local Fl = require('xi_ui_float');
    local Dk = require('xi_ui_dock');
    local Toast = F.Toast;
    local G = require('xi_ui_game');
    local ctx = F.ctx;
    -- the keyboard over the window, from the phone's own log (host64.log, 7 Dec): the inner screen upright 373 points
    -- (327 without the predictive row; the Tab / arrows bar is inside it); turned, SDL's own reading 238. The cover's are
    -- not in any log yet: 336 upright (iPhone-class with the bar) and 238 turned, both estimates
    local KB = { cover = 336, inner = 373, cover_land = 238, inner_land = 238 };
    local function base(opts)
        opts = opts or {};
        MOCK.clock = MOCK.clock + 10;
        MOCK.solo = opts.party ~= true;
        MOCK.alliance_on = false;
        MOCK.my_status = opts.status or 0;
        MOCK.target_index = opts.target or 0;
        MOCK.castpct = nil;
        MOCK.pool_on = false;
        MOCK.main_job, MOCK.sub_job = opts.job or 4, opts.sub or 5;
        MOCK.members[0].job = MOCK.main_job;
        MOCK.buffs = opts.buffs or { 33, 40, 41, 43, 42, 116, 170, 432 };
        Toast.queue = {};
        Fl.pop, Fl.search, Fl.job_up, Fl.bubbles = nil, nil, false, {};
        Fl.combat = {};
        Fl.set_moving(nil); Fl.show_menu(nil);
        Fl.cfg.drawer_open = opts.drawer == true;
        Fl.cfg.band_pin = opts.pin == true;
        Fl.cfg.hinted = opts.hint ~= true; Fl.hint_acc, Fl.hint_last = 0, nil;
        Fl.cfg.band_labels = opts.labels ~= false;
        Fl.band_full = opts.full == true;
        Fl.combat_out, Fl.cfg.combat_pin = false, false;
        Dk.board.edit, Dk.board.query, Dk.board.page = opts.edit == true, opts.query or '', 1;
        K.scroll_reset('fu_band_grid'); K.scroll_reset('fu_band_row');
        REG.trusts = false;
        REG.front, REG.replace, REG.chat_text = nil, nil, nil;
        G.mobs_invalidate();
        ctx.casting = {};
        ctx.chain = nil;
    end
    -- (round 15) the other jobs' spells and abilities on the fake game (the mock's own are a BLM's): GEO, NIN, BRD, WAR,
    -- each known only on that main job, so each job's band shows what that job really has
    do
        local function sp(name, typ, mp, targets, job, lvl, id)
            local lv = {}; for j = 1, 24 do lv[j] = -1; end
            lv[job + 1] = lvl or 1;
            MOCK.SPELLS[id] = { Name = { name, name }, Type = typ, ManaCost = mp, Targets = targets, LevelRequired = lv, Index = id };
        end
        local function ab(name, id, job, timer, targets)
            MOCK.ABILS[id] = { Name = { name, name }, TPCost = 0, ManaCost = 0, Targets = targets or 1, RecastTimerId = timer or -1, job = job };
        end
        local id = 1000;
        local function spells(job, typ, names, targets) for _, n in ipairs(names) do id = id + 1; sp(n, typ, 30, targets or 1, job, 1, id); end end
        spells(21, 7, { 'Indi-Fury', 'Indi-Acumen', 'Indi-Haste', 'Indi-Precision', 'Geo-Frailty', 'Geo-Malaise', 'Geo-Torpor', 'Geo-Wilt' });
        spells(21, 2, { 'Stone V', 'Aspir III', 'Thunder V' }, 32);
        spells(13, 4, { 'Utsusemi: San', 'Utsusemi: Ni', 'Utsusemi: Ichi', 'Migawari: Ichi', 'Kurayami: Ni', 'Hojo: Ni', 'Katon: San', 'Hyoton: San' }, 1);
        spells(10, 5, { 'Honor March', 'Victory March', 'Valor Minuet V', 'Valor Minuet IV', 'Blade Madrigal', 'Mage\'s Ballad III',
            'Mage\'s Ballad II', 'Knight\'s Minne V', 'Sentinel\'s Scherzo', 'Horde Lullaby II', 'Foe Lullaby II', 'Carnage Elegy' }, 1);
        local aid = 0x400;
        local function abils(job, names) for _, n in ipairs(names) do aid = aid + 1; ab(n, aid, job, 100 + (aid % 60)); end end
        abils(21, { 'Full Circle', 'Blaze of Glory', 'Ecliptic Attrition', 'Life Cycle', 'Entrust', 'Radial Arcana', 'Dematerialize' });
        abils(13, { 'Yonin', 'Innin', 'Futae', 'Issekigan', 'Sange', 'Mijin Gakure' });
        abils(10, { 'Nightingale', 'Troubadour', 'Soul Voice', 'Pianissimo', 'Marcato', 'Clarion Call' });
        abils(1, { 'Berserk', 'Warcry', 'Aggressor', 'Restraint', 'Blood Rage', 'Retaliation', 'Provoke', 'Mighty Strikes' });
        local wid = 0x100;
        local function ws(job, names) for _, n in ipairs(names) do wid = wid + 1; ab(n, wid, job, -1, 32); end end
        ws(21, { 'Exudation', 'Realmrazer', 'Black Halo' });
        ws(13, { 'Blade: Hi', 'Blade: Metsu', 'Blade: Shun', 'Blade: Ten', 'Blade: Chi' });
        ws(10, { 'Rudra\'s Storm', 'Mordant Rime', 'Evisceration' });
        ws(1, { 'Upheaval', 'Ukko\'s Fury', 'King\'s Justice', 'Fell Cleave', 'Steel Cyclone' });
    end
    local list = {};
    local function add(name, setup, extra)
        local sc = { name = 'v14/' .. name, float = true, setup = setup, frames = 3 };
        for k, v in pairs(extra or {}) do sc[k] = v; end
        list[#list + 1] = sc;
    end
    local function with(a, b) local o = {}; for k, v in pairs(a) do o[k] = v; end for k, v in pairs(b or {}) do o[k] = v; end return o; end
    local fight = { target = 210, status = 1, party = true };
    local function lines(n_battle)
        local me = 'Milet';
        Fl.bubbles, Fl.combat = {}, {};
        Fl.add_line({ ch = 'party', mode = 13, who = 'Torvin', text = 'pulling the next one, hold TP' }, me);
        Fl.add_line({ ch = 'tell', mode = 12, who = 'Lyralinde', text = 'need a hand with the Apex toads after this?' }, me);
        Fl.add_line({ ch = 'party', mode = 13, who = 'Kaito', text = 'ok' }, me);
        local B = { 'Milet hits the Apex Toad for 312 points of damage.', 'The Apex Toad misses Torvin.',
            'Torvin uses Savage Blade. The Apex Toad takes 1840 points of damage.', 'Kaito casts Cure III. Torvin recovers 412 HP.',
            'The Apex Toad uses Frog Chorus.', 'The Apex Toad hits Milet for 186 points of damage.', 'Torvin is afflicted with Poison.',
            'Skillchain: Fusion. The Apex Toad takes 2402 points of damage.',
            'Milet casts Thunder IV. Magic Burst! The Apex Toad takes 2210 points of damage.',
            'Milet hits the Apex Toad for 288 points of damage.' };
        for i, t in ipairs(B) do if (i <= (n_battle or #B)) then Fl.add_line({ ch = 'battle', mode = 20, text = t }, me); end end
    end
    local function typing(text) REG.front = 'inline'; REG.chat_text = text; end
    local untype = function () REG.front, REG.chat_text = nil, nil; end

    -- the drawer model: idle, the pad's two clusters, a fight, the first-run hint on the capsule, the chat button
    add('idle', function () base({ party = true }); end, { real_band = true });
    add('drawer_open', function () base({ party = true, drawer = true }); end, { real_band = true });
    add('fight', function () base(fight); end, { real_band = true });
    add('fight_drawer', function () base(with(fight, { drawer = true })); end, { real_band = true });
    add('capsule_hint', function () base({ party = true, hint = true }); end, { real_band = true });
    add('chat_button', function () base({ party = true }); end, { real_band = true });

    -- (item 1) typing: the compose bar on the keyboard, the picture above it, the band and the drawer away, the chat
    -- stack above the bar (a reply in view); an empty line, a tell being answered, a party line with the stacks up
    add('type_empty', function () base(fight); typing(''); end, { kb = KB, teardown = untype });
    add('type_reply', function () base({ party = true }); lines(0); typing('/t Lyralinde sure, after this pull'); end, { kb = KB, teardown = untype });
    add('type_party', function () base(fight); lines(); typing('/p on my way'); end, { kb = KB, teardown = untype });
    add('type_drawer', function () base(with(fight, { drawer = true, pin = true })); lines(0); typing('/p ready'); end, { kb = KB, teardown = untype });

    -- (item 6) the band: the paged grid; labels off; Edit; a search; Utility; pinned over the drawer (icons only)
    add('band_full', function () base(with(fight, { full = true })); end, { real_band = true });
    add('band_full_nolabels', function () base(with(fight, { full = true, labels = false })); end, { real_band = true });
    add('band_edit', function () base(with(fight, { full = true, edit = true })); end, { real_band = true });
    add('band_search', function () base(with(fight, { full = true, query = 'cu' })); end, { real_band = true });
    add('band_utility', function () base(with(fight, { full = true })); Dk.board.page = 1e6; end, { real_band = true, teardown = function () Dk.board.page = nil; end });
    add('band_pinned_drawer', function () base({ party = true, pin = true, drawer = true }); end, { real_band = true });
    add('band_chain', function () base(fight); MOCK.members[0].tp = 1240; ctx.chain = { who = 'Torvin', ws = 'Savage Blade', t = MOCK.clock - 4 }; end,
        { real_band = true, teardown = function () MOCK.members[0].tp = 640; ctx.chain = nil; end });
    -- the job bands' first rows (GEO, NIN, BRD, WAR as the melee jobs' case), in a fight
    for _, j in ipairs({ { 'geo', 21, 4 }, { 'nin', 13, 6 }, { 'brd', 10, 3 }, { 'war', 1, 12 } }) do
        add('band_' .. j[1], function () base(with(fight, { job = j[2], sub = j[3] })); MOCK.members[0].tp = 1100; end,
            { real_band = true, teardown = function () MOCK.main_job, MOCK.sub_job = 4, 5; MOCK.members[0].job = 4; MOCK.members[0].tp = 640; end });
    end

    -- (item 7) the stacks: chat at the left edge (combat tucked away), both, pinned with the drawer open
    add('stacks_chat', function () base({ party = true }); lines(); Fl.combat_out = false; end, { real_band = true });
    add('stacks_both', function () base(fight); lines(); Fl.combat_out = true; Fl.combat_out_t = MOCK.clock; end, { real_band = true, teardown = function () Fl.combat_out = false; end });
    add('stacks_pinned', function () base({ party = true, drawer = true }); lines(); Fl.cfg.combat_pin = true; end, { real_band = true, teardown = function () Fl.cfg.combat_pin = false; end });

    -- (item 3) density: the side drawer's pages
    local Eq = require('xi_ui_equip');
    local Bg = require('xi_ui_bags');
    add('side_status', function () base({ party = true }); Fl.open('Status', ctx); end);
    add('side_party', function () base({ party = true }); Fl.open('Party', ctx); end);
    add('side_menu', function () base({ party = true }); Fl.open('Menu', ctx); end);
    add('side_trusts', function () base({ party = true }); Fl.open('Trusts', ctx); end);
    add('side_magic', function () base({ party = true }); Fl.open('Magic', ctx); end);
    add('side_abilities', function () base({ party = true }); Fl.open('Abilities', ctx); end);
    add('side_map', function () base({ party = true, target = 210 }); Fl.open('Map', ctx); end);
    add('side_layout', function () base({ party = true }); Fl.open('Layout', ctx); end);
    add('side_keyitems', function () base({ party = true }); Fl.open('Menu', ctx); local Mn = ctx.pages and ctx.pages.Menu; if (Mn) then Mn.view = 'keyitems'; end end,
        { teardown = function () local Mn = ctx.pages and ctx.pages.Menu; if (Mn) then Mn.view = nil; end end });

    -- (item 2) the equipment drawer: slim, a slot's bubble beside it, an empty slot, Change
    add('equip', function () base({ party = true }); Eq.sel = nil; Eq.slot = nil; Fl.open('Equipment', ctx); end);
    add('equip_slot', function () base({ party = true }); Eq.slot = nil; Fl.open('Equipment', ctx); Eq.sel = 4; end, { teardown = function () Eq.sel = nil; end });
    add('equip_slot_weapon', function () base({ party = true }); Eq.slot = nil; Fl.open('Equipment', ctx); Eq.sel = 0; end, { teardown = function () Eq.sel = nil; end });
    add('equip_slot_empty', function () base({ party = true }); Eq.slot = nil; Fl.open('Equipment', ctx); Eq.sel = 2; end, { teardown = function () Eq.sel = nil; end });
    add('equip_change', function () base({ party = true }); Fl.open('Equipment', ctx); Eq.sel = nil; Eq.slot = 5; end, { teardown = function () Eq.slot = nil; end });

    -- items (density), the Bags chips scrolling with a fade
    add('items', function () base({ party = true }); Fl.open('Bags', ctx); Bg.sel = 0; Bg.filter = 1; Bg.detail = nil; Bg.selecting = false; end);
    add('items_record', function () base({ party = true }); Fl.open('Bags', ctx); Bg.sel = 0; Bg.selecting = false;
        for _, e in ipairs(G.bag_items(0)) do if (e.name == 'Warp Ring') then Bg.detail = e; end end end, { teardown = function () Bg.detail = nil; end });
    add('items_bags_scrolled', function () base({ party = true }); Fl.open('Bags', ctx); Bg.sel = 5; Bg.filter = 1; Bg.detail = nil; Bg.selecting = false; end,
        { teardown = function () Bg.sel = 0; end });

    -- (item 8) the HUD: unknown status pictures (a generic glyph each, told apart), three members under half HP
    add('hud_unknown_buffs', function () base(with(fight, { buffs = { 33, 40, 612, 580, 71, 41 } })); end, { real_band = true });
    add('hud_party_low', function () base(fight); MOCK.members[1].hpp = 38; end, { real_band = true, teardown = function () MOCK.members[1].hpp = 100; end });
    return list;
end
