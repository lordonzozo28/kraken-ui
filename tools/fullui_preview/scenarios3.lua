-- scenarios3.lua: layout V2 (the floating layer over a taller picture), round 5 (preview/v3); see run.lua (frame_float).
return function (MOCK, F, REG, K)
    local Fl = require('xi_ui_float');
    local Chat = F.Chat;
    local Toast = F.Toast;
    local Menu = require('xi_ui_menu');
    local Bags = require('xi_ui_bags');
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
        MOCK.pool_on = opts.pool == true;
        MOCK.buffs = opts.buffs or { 33, 40, 41, 43, 251, 116 };
        MOCK.buff_secs = { [33] = 178, [40] = 1720, [41] = 1690, [43] = 84, [251] = 3400, [4] = 22, [13] = 61, [116] = 412, [3] = 40, [42] = 18 };
        Toast.queue = {};
        Chat.clear();
        Chat.last_tell = nil;
        Fl.pop, Fl.search, Fl.job_up, Fl.bubbles = nil, nil, false, {};
        Fl.pins = {};
        Fl.saved = {};
        Fl.set_moving(nil);
        Fl.show_menu(nil);
        Menu.view, Bags.detail, Bags.sel = nil, nil, 0;
        K.scroll_reset('menu_grid'); K.scroll_reset('menu_view');
        G.mobs_invalidate();
        ctx.casting = {};
    end
    local function line(mode, text, age, life)
        local me = 'Rinna';
        local e = Chat.add(mode, text, me);
        Fl.add_line(e, me);
        local b = Fl.bubbles[#Fl.bubbles];
        if (b and age) then b.t = MOCK.clock - age; end
        if (b and life) then b.life = life; end
    end
    local list = {};
    local castn;
    local function add(name, setup, extra)
        local sc = { name = 'v3/' .. name, float = true, setup = setup, frames = 3 };
        for k, v in pairs(extra or {}) do sc[k] = v; end
        list[#list + 1] = sc;
    end

    -- the situations
    add('idle', function () base(); end);
    add('npc_in_range', function () base({ target = 305 }); end);
    add('mob_targeted', function () base({ target = 210 }); end);
    add('player_targeted', function () base({ target = 1300 }); end);
    add('engaged_job_page', function () base({ target = 210, status = 1 }); castn = (castn or 0) + 1; MOCK.castpct = 0.54 + castn * 0.01; ctx.mycast = 'Thunder VI'; end,   -- (a new value each screen: G.castbar drops a stalled one)
        { teardown = function () MOCK.castpct = nil; end });
    add('party_targets', function () base({ party = true, target = 214, buffs = { 33, 40, 41, 4, 13, 42 } }); end);
    add('party_member_targeted', function () base({ party = true, target = 1026 }); end);
    add('invite_treasure_tell', function ()
        base({ pool = true });
        Toast.push({ kind = 'invite', who = 'Selene' });
        line(12, 'Garm>> hey, are you still farming here?', 1);
    end);
    add('toast_tell', function () base(); Toast.push({ kind = 'tell', who = 'Garm', text = 'hey, are you still farming here? I can join after this' }); end);
    -- KO: the game's own window (layout dead: its one known caption, fullui_names.inc), its title modern.c's for it
    add('ko', function () base({ status = 2 }); end, { lifted = { kind = 1, items = { 'Back to Home Point' }, title = 'Return to your home point?' } });

    -- chat bubbles: 1, 3, the most (a tell and an own line among them), at their ages
    add('chat_1', function () base(); line(5, '(Lyralinde) Cure IV on Torvin, then I\'ll Haste Kaito', 0.5); end);
    add('chat_3', function ()
        base();
        line(14, '<Selene> Anyone up for Sortie tonight? Need a \xEF\x27Geomancer\xEF\x28', 5);
        line(12, 'Garm>> hey Rinna, are you still farming here? I can join after this one', 3);
        line(1, 'Rinna : sure, inviting in a sec', 0.4);
    end);
    add('chat_max_ages', function ()
        base();
        line(9, 'Vantablack : selling Abjuration: Hands, /tell me', 7.2);   -- near its fade (8 s)
        line(5, '(Kaito) 2950 TP!! going', 5.5);
        line(214, '[2]<Quill> LS2 event moved to Saturday, same time as last week, bring your sortie gear and something to eat', 4);
        line(12, 'Garm>> can you lend me a hand with the NM? it pops in ten minutes', 2);   -- a tell: 15 s
        line(5, '(Brakk) need Erase please', 1);
        line(4, '>>Garm : on my way', 0.6);    -- own: blue, 4 s
        line(5, '(Lyralinde) thanks!', 0.2);
    end);

    -- the popover and what it holds
    add('menu_popover', function () base(); Fl.open('Menu', ctx); end);
    add('menu_search', function () base(); Fl.open('Menu', ctx); Fl.search = 'po'; end);
    add('menu_keyitems', function () base(); Fl.open('Menu', ctx); Menu.view = 'keyitems'; end);
    add('bags_popover', function () base(); Fl.open('Bags', ctx); end);
    add('bags_item_detail', function ()
        base(); Fl.open('Bags', ctx);
        for _, e in ipairs(G.bag_items(0)) do if (e.id == 4116) then Bags.detail = e; end end
    end);
    add('chat_popover', function ()
        base(); line(5, '(Lyralinde) Cure IV on Torvin', 30); line(12, 'Garm>> are you still farming?', 20); Fl.open('Chat', ctx);
    end);

    -- the game's own windows: the host's popovers and cards
    local MAIN = { 'Status', 'Equipment', 'Magic', 'Abilities', 'Items', 'Key Items', 'Party', 'Linkshell', 'Map', 'Quests',
        'Missions', 'Config', 'Search', 'Region Info', 'Help Desk', 'Log Out' };
    local SPELLS = {};
    for i, s in ipairs({ 'Stone', 'Water', 'Aero', 'Fire', 'Blizzard', 'Thunder' }) do
        for _, t in ipairs({ '', ' II', ' III', ' IV', ' V', ' VI' }) do SPELLS[#SPELLS + 1] = s .. t; end
    end
    for _, s in ipairs({ 'Sleep', 'Sleepga', 'Stun', 'Bind', 'Drain', 'Aspir' }) do SPELLS[#SPELLS + 1] = s; end
    add('lifted_main_menu', function () base(); end, { lifted = { kind = 1, items = MAIN } });
    -- yes / no: the question the NPC asked just before (its talk line) as the alert's title; No cancels (no Back)
    add('lifted_yes_no', function () base({ target = 301 }); end, { lifted = { kind = 1, items = { 'Yes', 'No' },
        title = 'Would you like to be teleported to Upper Jeuno for 1,000 gil?' } });
    add('lifted_spell_list', function () base({ status = 1, target = 210 }); end, { lifted = { kind = 1, items = SPELLS } });
    add('talk_short', function () base({ target = 305 }); end, { lifted = { kind = 2, who = 'Rhea Myuliah', talk = 'Welcome back, adventurer.' } });
    add('talk_long', function () base({ target = 305 }); end, { lifted = { kind = 2, who = 'Rhea Myuliah',
        talk = 'The Crystal Warriors gathered here long ago, when the shadows first crept over the land. If you wish to aid us, seek out the elder in Upper Jeuno. He will know what must be done, and what it will cost.' } });

    -- pinning
    add('pinned_party_buffs', function ()
        base({ party = true, buffs = { 33, 40, 41, 43, 251, 116 }, mobs = true });
        local p = { party = { x = 8, y = 54 }, buffs = { x = 8, y = 300 } };
        Fl.pins, Fl.saved = p, { cover = p, inner = p };
    end);
    add('pin_menu', function () base({ party = true }); Fl.show_menu('party', 300, 120); end);
    -- (round 5, an extra state) a pinned element's menu: Unpin
    add('pin_menu_pinned', function ()
        base({ party = true }); local p = { party = { x = 8, y = 54 } }; Fl.pins, Fl.saved = p, { cover = p, inner = p };
        Fl.show_menu('party', 20, 120);
    end);
    -- (r17f) the party pinned, many effects: the buff chips wrap, and turned they must stop above the left disc
    add('pin_party_many_buffs', function ()
        base({ party = true, buffs = { 33, 40, 41, 43, 251, 116, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10 } });
        local p = { party = { x = 8, y = 54 } }; Fl.pins, Fl.saved = p, { cover = p, inner = p };
    end);
    add('pin_dragging', function ()
        base({ party = true }); local p = { party = { x = 170, y = 150 } }; Fl.pins, Fl.saved = p, { cover = p, inner = p }; Fl.set_moving('party');
    end, { frames = 1 });
    add('pinned_popover', function () base(); local p = { pop_Bags = { x = 9999, y = 300 } }; Fl.pins, Fl.saved = p, { cover = p, inner = p }; end);
    return list;
end
