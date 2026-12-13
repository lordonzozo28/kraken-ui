-- scenarios_stacks.lua (12-11e stacks, preview/v21): Onzozo's "2 smokestacks horizontally on the same plane, scrolling up,
-- with the combat being farthest left and then to the right being chat", every hit its own line, the combat text cut
-- to "character first 2 letters or first 3 letters, and then an icon ... and then the number".
--   v21/stacks_busy           a party of six in a busy fight: hits, misses, crits, a ranged shot, spells of four
--                             elements, a magic burst, heals, weapon skills, a skillchain, damage taken, shadows, a
--                             foe that is not the target defeated, exp; party, linkshell, say and a tell at once
--   v21/stacks_busy_drawer    the same with the pad's drawer out
--   v21/stacks_names2         the names cut to 2 letters
--   v21/stacks_stacked        the old arrangement kept (Customize: Stacks side by side off): combat above chat
--   v21/stacks_combined       Customize: Combine repeated hits on
--   v21/stacks_icons_off      Customize: Floating text icons off (the drawn marks; on, the float icons lane's painted ones)
--   v21/stacks_pkt            (12-11e cpk) the busy fight from its action packets (0x028): the rows the packet path's,
--                             the game's own lines dropped as duplicates; the defeat and the chat by the text path
--   v21/stacks_pkt_drawer     the same with the pad's drawer out
-- The fixture is shared with check_stacks.lua through the global STACKS.
return function (MOCK, F, REG, K, STAGE)
    local here = debug.getinfo(1, 'S').source:match('^@(.*)/') or '.';
    local Fl = require('xi_ui_float');
    local ok10, v10 = pcall(dofile, here .. '/scenarios10.lua');
    if (not ok10) then error(v10); end
    local fight_sc;
    for _, sc in ipairs(v10(MOCK, F, REG, K, STAGE)) do if (sc.name == 'v13/fight') then fight_sc = sc; end end
    local ME, MOB = 'Rinna', 'the Apex Toad';
    -- { ch, mode, text } or { ch, mode, who, text }: fed over 4 s
    local FIGHT = {
        { 'battle', 20, ME .. ' hits ' .. MOB .. ' for 312 points of damage.' },
        { 'battle', 20, 'Torvin hits ' .. MOB .. ' for 288 points of damage.' },
        { 'battle', 20, 'Brakk hits ' .. MOB .. ' for 276 points of damage.' },
        { 'battle', 20, 'The Apex Toad misses Torvin.' },
        { 'party', 13, 'Torvin', 'ws at 1000, close with fire pls' },
        { 'battle', 20, 'Torvin hits ' .. MOB .. ' for 301 points of damage.' },
        { 'battle', 20, '1 of Torvin\'s shadows absorbs the damage and disappears.' },
        { 'battle', 20, 'Lyralinde casts Stone V. The Apex Toad resists the spell.' },
        { 'battle', 20, 'Kaito casts Aero IV. The Apex Bat takes 940 points of damage.' },
        { 'ls1', 14, 'Mirabelle', 'anyone up for Omen tonight?' },
        { 'battle', 20, 'Kaito defeats the Apex Bat.' },
        { 'battle', 20, 'Torvin dodges the attack.' },
        { 'battle', 20, 'Mirabelle\'s ranged attack misses.' },
        { 'battle', 20, ME .. ' hits ' .. MOB .. ' for 298 points of damage.' },
        { 'battle', 20, 'Brakk scores a critical hit! The Apex Toad takes 611 points of damage.' },
        { 'battle', 20, 'Mirabelle\'s ranged attack hits ' .. MOB .. ' for 402 points of damage.' },
        { 'battle', 20, ME .. ' misses ' .. MOB .. '.' },
        { 'say', 9, 'Gorrim', 'nice shield!' },
        { 'battle', 20, 'The Apex Toad hits Torvin for 145 points of damage.' },
        { 'battle', 20, 'Kaito casts Cure IV. Torvin recovers 612 HP.' },
        { 'battle', 20, 'Lyralinde casts Thunder V. The Apex Toad takes 1830 points of damage.' },
        { 'tell', 12, 'Lyralinde', 'need a hand with the Apex toads after this?' },
        { 'battle', 20, ME .. ' scores a critical hit! The Apex Toad takes 702 points of damage.' },
        { 'battle', 20, 'Torvin uses Savage Blade. The Apex Toad takes 1840 points of damage.' },
        { 'battle', 20, ME .. ' uses Rampage. The Apex Toad takes 1204 points of damage.' },
        { 'battle', 20, 'Skillchain: Fusion. The Apex Toad takes 1650 points of damage.' },
        { 'battle', 20, 'Lyralinde casts Fire V. Magic Burst! The Apex Toad takes 3120 points of damage.' },
        { 'party', 13, 'Kaito', 'mp 30%, need a refresh' },
        { 'battle', 20, 'The Apex Toad uses Frog Song. Brakk takes 340 points of damage.' },
        { 'battle', 20, 'Kaito casts Curaga III. Brakk recovers 488 HP.' },
        { 'battle', 20, 'Brakk misses ' .. MOB .. '.' },
        { 'battle', 20, 'Lyralinde casts Blizzard V. The Apex Toad takes 1702 points of damage.' },
        { 'battle', 20, 'The Apex Toad hits ' .. ME .. ' for 152 points of damage.' },
        { 'battle', 20, 'Mirabelle\'s ranged attack scores a critical hit! The Apex Toad takes 822 points of damage.' },
        { 'battle', 20, 'Torvin hits ' .. MOB .. ' for 266 points of damage.' },
        { 'battle', 20, 'Kaito casts Cure III. ' .. ME .. ' recovers 380 HP.' },
        { 'battle', 20, ME .. ' hits ' .. MOB .. ' for 330 points of damage.' },
        { 'party', 13, 'Brakk', 'toad at 10%' },
    };
    local function feed(lines, span)
        Fl.bubbles, Fl.combat = {}, {};
        if (Fl.Log) then Fl.Log.clear(); end
        local t0 = MOCK.clock;
        for i, l in ipairs(lines) do
            MOCK.clock = t0 + (i - 1) * (span / #lines);
            local e = { ch = l[1], mode = l[2] };
            if (l[4]) then e.who, e.text = l[3], l[4]; if (l[1] == 'tell') then e.peer = l[3]; end else e.text = l[3]; end
            Fl.add_line(e, ME);
        end
    end
    local function busy(opts)
        opts = opts or {};
        fight_sc.setup();
        Fl.cfg.drawer_open = opts.drawer == true;
        Fl.combat_out, Fl.cfg.combat_pin = false, false;
        feed(FIGHT, 4);
    end
    -- (12-11e cpk) the same fight driven by the action packets (0x028, built bit by bit: pkt028) through the shared
    -- parser, each before the game's own line (which the dedupe then drops); FIGHT's index -> { actor, category, param,
    -- { { target, { message, number, added effect message, its number } } } }. The lines with no packet behind them (a
    -- defeat: the game sends it as a message packet, 0x029; the chat) stay on the text path
    local pkt = dofile(here .. '/pkt028.lua');
    local Ax = require('xi_action');
    local SID = { Rinna = 0x10001, Lyralinde = 0x10002, Torvin = 0x10003, Kaito = 0x10004, Mirabelle = 0x10005, Brakk = 0x10006 };
    local MOBID, BAT = 0x01085000 + 210, 0x01085000 + 214;
    local PK = {
        [1] = { SID.Rinna, 1, 0, { { MOBID, 1, 312 } } }, [2] = { SID.Torvin, 1, 0, { { MOBID, 1, 288 } } }, [3] = { SID.Brakk, 1, 0, { { MOBID, 1, 276 } } },
        [4] = { MOBID, 1, 0, { { SID.Torvin, 15 } } }, [6] = { SID.Torvin, 1, 0, { { MOBID, 1, 301 } } }, [7] = { MOBID, 1, 0, { { SID.Torvin, 31, 1 } } },
        [8] = { SID.Lyralinde, 4, 163, { { MOBID, 85 } } }, [9] = { SID.Kaito, 4, 157, { { BAT, 2, 940 } } }, [12] = { MOBID, 1, 0, { { SID.Torvin, 32 } } },
        [13] = { SID.Mirabelle, 2, 0, { { MOBID, 354 } } }, [14] = { SID.Rinna, 1, 0, { { MOBID, 1, 298 } } }, [15] = { SID.Brakk, 1, 0, { { MOBID, 67, 611 } } },
        [16] = { SID.Mirabelle, 2, 0, { { MOBID, 352, 402 } } }, [17] = { SID.Rinna, 1, 0, { { MOBID, 15 } } }, [19] = { MOBID, 1, 0, { { SID.Torvin, 1, 145 } } },
        [20] = { SID.Kaito, 4, 4, { { SID.Torvin, 7, 612 } } }, [21] = { SID.Lyralinde, 4, 168, { { MOBID, 2, 1830 } } }, [23] = { SID.Rinna, 1, 0, { { MOBID, 67, 702 } } },
        [24] = { SID.Torvin, 3, 42, { { MOBID, 185, 1840 } } }, [25] = { SID.Rinna, 3, 88, { { MOBID, 185, 1204, 293, 1650 } } },
        [27] = { SID.Lyralinde, 4, 148, { { MOBID, 252, 3120 } } }, [29] = { MOBID, 11, 300, { { SID.Brakk, 185, 340 } } }, [30] = { SID.Kaito, 4, 9, { { SID.Brakk, 7, 488 } } },
        [31] = { SID.Brakk, 1, 0, { { MOBID, 15 } } }, [32] = { SID.Lyralinde, 4, 153, { { MOBID, 2, 1702 } } }, [33] = { MOBID, 1, 0, { { SID.Rinna, 1, 152 } } },
        [34] = { SID.Mirabelle, 2, 0, { { MOBID, 353, 822 } } }, [35] = { SID.Torvin, 1, 0, { { MOBID, 1, 266 } } }, [36] = { SID.Kaito, 4, 3, { { SID.Rinna, 7, 380 } } },
        [37] = { SID.Rinna, 1, 0, { { MOBID, 1, 330 } } },
    };
    local NAMES = {
        spell = { [163] = 'Stone V', [157] = 'Aero IV', [4] = 'Cure IV', [168] = 'Thunder V', [148] = 'Fire V', [9] = 'Curaga III', [153] = 'Blizzard V', [3] = 'Cure III' },
        ws = { [42] = 'Savage Blade', [88] = 'Rampage' }, mob = { [300] = 'Frog Song' },
    };
    local function packet_of(k)
        local d = PK[k];
        if (d == nil) then return nil; end
        local ts = {};
        for _, t in ipairs(d[4]) do
            ts[#ts + 1] = { id = t[1], r = { { reaction = 8, animation = 0, message_id = t[2], damage = t[3] or 0,
                add_effect = t[4] and { animation = 3, effect = 0, param = t[5], message_id = t[4] } or nil } } };
        end
        return pkt(d[1], d[2], d[3], ts);
    end
    -- opts.order 'line_first': the game's line before its packet (the row then takes the line's place)
    local function feed_pkt(lines, span, opts)
        opts = opts or {};
        Fl.bubbles, Fl.combat = {}, {};
        if (Fl.Log) then Fl.Log.clear(); end
        if (Fl.combat_R) then
            Fl.combat_R.spell = function (id) return NAMES.spell[id]; end
            Fl.combat_R.ws = function (id) return NAMES.ws[id]; end
            Fl.combat_R.mob = function (id) return NAMES.mob[id]; end
        end
        if (Fl.cdedupe) then Fl.cdedupe.rows = {}; end
        local t0 = MOCK.clock;
        local fed = 0;
        for i, l in ipairs(lines) do
            MOCK.clock = t0 + (i - 1) * (span / #lines);
            local e = { ch = l[1], mode = l[2] };
            if (l[4]) then e.who, e.text = l[3], l[4]; if (l[1] == 'tell') then e.peer = l[3]; end else e.text = l[3]; end
            local d = (l[1] == 'battle') and packet_of(i) or nil;
            if (d and opts.order ~= 'line_first') then Ax.feed(d); fed = fed + 1; end
            Fl.add_line(e, ME);
            if (d and opts.order == 'line_first') then Ax.feed(d); fed = fed + 1; end
        end
        return fed;
    end
    local function busy_pkt(opts)
        opts = opts or {};
        fight_sc.setup();
        Fl.cfg.drawer_open = opts.drawer == true;
        Fl.combat_out, Fl.cfg.combat_pin = false, false;
        return feed_pkt(FIGHT, 4, opts);
    end
    -- (hot-stacks) Onzozo's phone log 14:10-14:13 (fullui_1412.log): engaged with an Apollyon Spider, the trusts fighting
    -- beside him, his own Aero V at 46%, the game's action menu (playermo 16,428-128,548) and chat window (logwindo
    -- 16,550-382,652) kept off in the game's menu-layer pixels, limit points and two Records of Eminence arriving
    local SPIDER = 'the Apollyon Spider';
    local LOG14 = {
        { 'battle', 20, ME .. ' hits ' .. SPIDER .. ' for 412 points of damage.' },
        { 'battle', 25, 'Iroha hits ' .. SPIDER .. ' for 388 points of damage.' },
        { 'battle', 32, 'The Apollyon Spider hits Monberaux for 120 points of damage.' },
        { 'battle', 25, 'Iroha scores a critical hit! The Apollyon Spider takes 802 points of damage.' },
        { 'party', 13, 'Kaito', 'pulling the next one' },
        { 'battle', 20, ME .. ' casts Aero VI. Magic Burst! The Apollyon Spider takes 3120 points of damage.' },
        { 'battle', 25, 'Iroha uses Amatsu: Kyori. The Apollyon Spider takes 1201 points of damage.' },
    };
    local function log14(opts)
        opts = opts or {};
        fight_sc.setup();
        MOCK.mobs[210].name, MOCK.mobs[210].hpp = 'Apollyon Spider', opts.hpp or 46;
        Fl.cfg.drawer_open = opts.drawer == true;
        Fl.combat_out, Fl.cfg.combat_pin = false, false;
        feed(LOG14, 3);
        MOCK.castpct = 0.46 + (MOCK.clock % 1) * 0.001; F.ctx.mycast = 'Aero V';
    end
    -- the game's kept windows, as the phone kept them engaged (screen rects, 669-high menu layer scaled to the screen)
    local function keep14(W, H)
        local sx, sy = W / 950, H / 668;
        return { { 12 * sx, 414 * sy, 120 * sx, 138 * sy, name = 'playermo' }, { 12 * sx, 536 * sy, 374 * sx, 120 * sy, name = 'logwindo' } };
    end
    STACKS = { busy = busy, FIGHT = FIGHT, ME = ME, busy_pkt = busy_pkt, PK = PK, log14 = log14, keep14 = keep14, SID = SID, MOBID = MOBID, pkt = pkt, Ax = Ax };
    local function off()
        Fl.bubbles, Fl.combat = {}, {}; if (Fl.Log) then Fl.Log.clear(); end
        Fl.combat_out, Fl.cfg.combat_pin = false, false; Fl.cfg.drawer_open = false;
        Fl.cfg.log_stacks, Fl.cfg.log_combine_hits, Fl.cfg.log_actor, Fl.cfg.float_icons = 'side', false, 3, true;
        MOCK.castpct = nil; MOCK.mobs[210].name, MOCK.mobs[210].hpp = 'Apex Toad', 72;
    end
    local list = {};
    local function add(name, setup)
        list[#list + 1] = { name = 'v21/stacks_' .. name, float = true, frames = 3, drawer_model = true, real_band = true, setup = setup, teardown = off };
    end
    add('busy', function () busy(); end);
    add('busy_drawer', function () busy({ drawer = true }); end);
    add('names2', function () busy(); Fl.cfg.log_actor = 2; end);
    add('stacked', function () busy(); Fl.cfg.log_stacks = 'stacked'; end);
    add('combined', function () busy(); Fl.cfg.log_combine_hits = true; end);
    add('icons_off', function () busy(); Fl.cfg.float_icons = false; end);
    add('pkt', function () busy_pkt(); end);   -- (12-11e cpk) the busy fight from the action packets
    add('pkt_drawer', function () busy_pkt({ drawer = true }); end);
    add('log14', function () log14(); end);   -- (hot-stacks) Onzozo's 14:12 fight
    add('log14_pad', function () log14({ drawer = true }); end);   -- (Customize: Floating text icons off: the drawn marks)
    return list;
end
