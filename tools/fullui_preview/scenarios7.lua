-- scenarios7.lua: round 9's states (preview/v7) - every effect as compact chips (debuffs first), the readout's iOS
-- card on a mob (the staged readout.lua on phone-shaped fonts), the compose bar over the game's chat line, the game's
-- item list and main menu replaced by our Bags and Menu pages, the one Status tab (character, vitals, attributes,
-- the job's stats, the gear), the Party tab, and a lifted list of names: one column, its page arrows the pager.
return function (MOCK, F, REG, K, STAGE)
    local Fl = require('xi_ui_float');
    local Chat = F.Chat;
    local Toast = F.Toast;
    local G = require('xi_ui_game');
    local ctx = F.ctx;
    local function base(opts)
        opts = opts or {};
        MOCK.clock = MOCK.clock + 10;
        MOCK.solo = opts.party ~= true;
        MOCK.alliance_on = false;
        MOCK.my_status = opts.status or 0;
        MOCK.target_index = opts.target or 0;
        MOCK.castpct = nil;
        MOCK.pool_on = false;
        -- Haste, Protect, Shell, Refresh, Regen, Indi-, Geo-, Sneak, Invisible ...; debuffs: Slow, Paralysis, Dia, Poison
        MOCK.buffs = opts.buffs or { 33, 40, 41, 43, 42, 612, 580, 71, 69, 251, 116, 13, 4, 134, 3 };
        Toast.queue = {};
        Chat.clear();
        Fl.pop, Fl.search, Fl.job_up, Fl.bubbles = nil, nil, false, {};
        Fl.pins, Fl.saved = {}, {};
        Fl.buffs_folded = false;
        Fl.set_moving(nil); Fl.show_menu(nil);
        REG.trusts = false;
        REG.front, REG.replace, REG.chat_text = nil, nil, nil;
        G.mobs_invalidate();
        ctx.casting = {};
    end
    local list = {};
    local function add(name, setup, extra)
        local sc = { name = 'v7/' .. name, float = true, setup = setup, frames = 3 };
        for k, v in pairs(extra or {}) do sc[k] = v; end
        list[#list + 1] = sc;
    end
    add('idle_buffs', function () base({ party = true }); end);
    add('mob_readout', function () base({ target = 210, party = true }); end, { real_band = true });
    add('engaged_buffs', function () base({ target = 210, status = 1, party = true }); end, { real_band = true });
    add('compose_party', function () base(); REG.front = 'inline'; REG.chat_text = '/p Pulling the next one, ready?'; end,
        { teardown = function () REG.front, REG.chat_text = nil, nil; end });
    add('compose_say_empty', function () base(); REG.front = 'inline'; REG.chat_text = ''; end,
        { teardown = function () REG.front, REG.chat_text = nil, nil; end });
    -- (step B) typing with iOS's keyboard up: no pad, the compose bar right over the keyboard, the picture down to it
    -- (the keyboard's height over the screen's foot, home indicator in it: cover 336, inner 320 points)
    local KB = { cover = 336, inner = 320 };
    add('compose_kb_party', function () base({ party = true }); REG.front = 'inline'; REG.chat_text = '/p Pulling the next one, ready?'; end,
        { kb = KB, teardown = function () REG.front, REG.chat_text = nil, nil; end });
    add('compose_kb_empty', function () base({ target = 210, status = 1, party = true }); REG.front = 'inline'; REG.chat_text = ''; end,
        { kb = KB, teardown = function () REG.front, REG.chat_text = nil, nil; end });
    add('items_to_bags', function () base({ party = true }); REG.front = 'inventor'; REG.replace = 'Bags'; end,
        { teardown = function () REG.front = nil; end });
    add('menu_to_menu', function () base({ party = true }); REG.front = 'menuwind'; REG.replace = 'Menu'; end,
        { teardown = function () REG.front = nil; end });
    add('status_tab', function () base({ party = true }); Fl.open('Status', ctx); end);
    -- (round 10) Full UI's Layout page; the first-run tips (their second card)
    add('layout_page', function () base({ party = true }); Fl.open('Layout', ctx); end);
    add('coach', function () base({ party = true }); Fl.cfg.coached = false; Fl.coach_i = 2; end,
        { teardown = function () Fl.cfg.coached = true; Fl.coach_i = 1; end });
    -- (round 10) our Equipment page: the sixteen slots; a slot's picker (Body: the coats in the bags)
    add('equipment_grid', function () base({ party = true }); Fl.open('Equipment', ctx); end);
    add('equipment_pick', function () base({ party = true }); Fl.open('Equipment', ctx); ctx.pages.Equipment.slot = 5; end);
    -- (round 10) a window Full UI has no page for: the classic-view sheet, the window waiting under it
    add('classic_sheet', function () base({ party = true }); REG.front = 'shopbuy'; REG.classic = true; end,
        { lifted = { kind = 3 }, teardown = function () REG.front, REG.classic = nil, nil; end });
    add('party_tab', function () base({ party = true }); Fl.open('Party', ctx); end);
    add('quest_list_one_column', function () base({ party = true }); end,
        { lifted = { kind = 1, one_col = true, pager = true, items = { 'Twinstone Bonding', 'As Thick as Thieves', 'Escort for Hire (Windurst)' } } });
    -- (step B) the game's magic / ability lists replaced by our pages from data; a tap runs the game's own command
    local A = require('xi_ui_actions');
    add('magic_black', function () base({ target = 210, party = true }); A.Magic.kind = 2; REG.front = 'mgcmenu'; REG.replace = 'Magic'; end,
        { teardown = function () REG.front = nil; end });
    add('magic_white', function () base({ target = 210, party = true }); A.Magic.kind = 1; Fl.open('Magic', ctx); end);
    add('magic_trusts', function () base({ party = true }); A.Magic.kind = 8; Fl.open('Magic', ctx); end);
    add('abilities_ja', function () base({ target = 210, party = true }); A.Abilities.seg = 'ja'; REG.front = 'abimenu'; REG.replace = 'Abilities'; end,
        { teardown = function () REG.front = nil; end });
    add('abilities_ws', function () base({ target = 210, party = true }); A.Abilities.seg = 'ws'; MOCK.members[0].tp = 1340; Fl.open('Abilities', ctx); end,
        { teardown = function () MOCK.members[0].tp = 640; end });
    -- (step B) the Party tab's actions for the situation: solo, a player targeted, an invite waiting
    add('party_solo_invite', function () base({ target = 1300 }); Chat.add(121, 'Vantablack invites you to join a party.', 'Rinna'); Fl.open('Party', ctx); end);
    add('party_member_lead', function () base({ party = true, target = 1026 }); Fl.open('Party', ctx); end);
    -- (round 10) our action menu in place of the game's (playermo / attackmo), its rows for the target
    add('actions_mob', function () base({ target = 210, party = true }); REG.front = 'playermo'; REG.replace = 'Actions'; end,
        { teardown = function () REG.front = nil; end });
    add('actions_engaged', function () base({ target = 210, status = 1, party = true }); Fl.open('Actions', ctx); end);
    add('actions_player', function () base({ target = 1300 }); Fl.open('Actions', ctx); end);
    add('actions_self', function () base({ party = true }); Fl.open('Actions', ctx); end);
    -- (round 11) the story card (gui.cpp's talk card: a name plate, the lines typed out) and the choices after it
    -- (the game's query window: an alert with the NPC's question; its rows are the window's own text, not decoded)
    add('talk_card', function () base({ target = 305 }); end, { lifted = { kind = 2, who = 'Rhea Myuliah',
        talk = 'The Crystal Warriors gathered here long ago, when the shadows first crept over the land. If you wish to aid us, seek out the elder in Upper Jeuno.' } });
    add('talk_typing', function () base({ target = 305 }); end, { lifted = { kind = 2, who = 'Rhea Myuliah', reveal = 0.45,
        talk = 'The Crystal Warriors gathered here long ago, when the shadows first crept over the land. If you wish to aid us, seek out the elder in Upper Jeuno.' } });
    add('talk_choices', function () base({ target = 305 }); end, { lifted = { kind = 1, items = { 'I will help.', 'Tell me more.', 'Not now.' },
        title = 'Will you carry this letter to the elder in Upper Jeuno?' } });
    -- (round 11) our Map page: what is around you on a north-up radar, the nearest as rows
    -- (round 11) Key Items as Contacts lists them: a section a letter
    add('key_items', function () base({ party = true }); Fl.open('Menu', ctx); require('xi_ui_menu').view = 'keyitems'; end,
        { teardown = function () require('xi_ui_menu').view = nil; end });
    add('map_page', function () base({ target = 210, status = 1, party = true }); Fl.open('Map', ctx); end);
    -- (round 10) our Trusts page from trustsets' data and saved sets (stand-ins here); two trusts out
    local TR = require('xi_ui_trusts');
    TR.DATA = { trusts = {
        { name = 'Shantotto', job = 'BLM', role = 'nuker' }, { name = 'Kupipi', job = 'WHM', role = 'healer' },
        { name = 'Joachim', job = 'BRD', role = 'support' }, { name = 'AAEV', job = 'PLD', role = 'tank', party = 'ArkEV' },
        { name = 'Koru-Moru', job = 'RDM', role = 'support' }, { name = 'Tenzen', job = 'SAM', role = 'melee' } } };
    -- (round 11) trustsets' real list (the phone's data.lua, read only) when it is here: every trust a card with its
    -- portrait; a stand-in spell for each, two of three learned, a few on recast
    local sets = {};
    local MIX = { { 'AAEV', 'Kupipi', 'Joachim', 'Shantotto', 'Koru-Moru' }, { 'Amchuchu', 'Apururu (UC)', 'Qultada', 'Tenzen', 'Ulmia' }, { 'Valaineral', 'Kupipi', 'Koru-Moru', 'Shantotto', 'Ajido-Marujido' } };
    for i = 1, 14 do sets[i] = { name = ({ 'Standard', 'Melee burn', 'Caster' })[(i - 1) % 3 + 1] .. ((i > 3) and (' ' .. i) or ''), trusts = MIX[(i - 1) % 3 + 1] }; end
    TR.STORE = { sets = sets };
    local STAND_IN = TR.DATA;
    local function load_real()
        local real = PREVIEW_ADDONS and loadfile(PREVIEW_ADDONS .. '/trustsets/data.lua');
        local ok_, rd = pcall(function () return real and real(); end);
        local added = {};
        if (ok_ and type(rd) == 'table' and rd.trusts) then
            TR.DATA = rd;
            for i, t in ipairs(rd.trusts) do
                local have = nil;
                for _, sp_ in pairs(MOCK.SPELLS) do if (sp_.Name[1] == t.name) then have = sp_; end end
                if (have == nil) then
                    local id = 3000 + i;
                    local lv = {}; for j = 1, 24 do lv[j] = -1; end
                    MOCK.SPELLS[id] = { Name = { t.name, t.name }, Type = 8, ManaCost = 0, Targets = 1, LevelRequired = lv, Index = id,
                        known = (i % 3 ~= 0) or t.role == 'tank' };
                    added[#added + 1] = id;
                    if (i % 11 == 4) then MOCK.spell_cd[id] = 340 + i; end
                end
            end
        end
        TR.added_spells = added;
        TR.flush();
    end
    local function unload_real()
        for _, id in ipairs(TR.added_spells or {}) do MOCK.SPELLS[id] = nil; MOCK.spell_cd[id] = nil; end
        TR.added_spells = nil; TR.DATA = STAND_IN; TR.flush();
    end
    local keep = {};
    local function trusts_out()
        keep[1], keep[2] = MOCK.members[1], MOCK.members[2];
        MOCK.members[1] = { name = 'Kupipi', job = 3, lvl = 99, sub = 0, slvl = 0, hp = 1200, hpp = 100, mp = 900, mpp = 100, tp = 0, zone = 133, sid = 0x01000101, tidx = 1801 };
        MOCK.members[2] = { name = 'Joachim', job = 10, lvl = 99, sub = 0, slvl = 0, hp = 1500, hpp = 88, mp = 600, mpp = 90, tp = 0, zone = 133, sid = 0x01000102, tidx = 1802 };
    end
    local function trusts_back() MOCK.members[1], MOCK.members[2] = keep[1], keep[2]; unload_real(); end
    add('trusts_page', function () base({ party = true }); trusts_out(); load_real(); TR.set = 9; TR.role = 'all'; Fl.open('Trusts', ctx); end, { teardown = trusts_back });
    add('trusts_page_support', function () base({ party = true }); trusts_out(); load_real(); TR.set = 1; TR.role = 'support'; Fl.open('Trusts', ctx); K.scroll('fu_trusts').y = 260; end, { teardown = trusts_back });
    return list;
end
