-- scenarios_logchat.lua (r17f, the log and chat lane; preview/v20/logchat): the combined log on the left (xi_ui_log).
-- A busy fight (30 lines in 5 s: hits, misses, damage taken, a weapon skill, a skillchain, a cure, a defeat, exp, a
-- drop, status, gil, an addon's notice, party chat and a tell), the same while chatting, pulled out into columns, and
-- the Chat panel while typing (above the keyboard). The fixtures are shared with run.lua's "log check (r17f)" block
-- through the global LOGCHAT.
return function (MOCK, F, REG, K, STAGE)
    local here = debug.getinfo(1, 'S').source:match('^@(.*)/') or '.';
    local Fl = require('xi_ui_float');
    local Chat = require('xi_ui_chat');
    local ok10, v10 = pcall(dofile, here .. '/scenarios10.lua');
    if (not ok10) then error(v10); end
    local fight_sc, idle_sc;
    for _, sc in ipairs(v10(MOCK, F, REG, K, STAGE)) do
        if (sc.name == 'v13/fight') then fight_sc = sc; end
        if (sc.name == 'v13/stacks_chat') then idle_sc = sc; end
    end
    local ME = 'Rinna';
    local MOB = 'the Apex Toad';
    -- 30 lines over 5 s (the clock moved line by line, so the merge window and the ages are real)
    local BUSY = {
        { 'battle', 20, ME .. ' hits ' .. MOB .. ' for 312 points of damage.' },
        { 'battle', 20, 'Torvin hits ' .. MOB .. ' for 288 points of damage.' },
        { 'battle', 20, ME .. ' hits ' .. MOB .. ' for 301 points of damage.' },
        { 'battle', 20, 'The Apex Toad misses Torvin.' },
        { 'battle', 20, ME .. ' hits ' .. MOB .. ' for 334 points of damage.' },
        { 'battle', 20, 'Torvin hits ' .. MOB .. ' for 270 points of damage.' },
        { 'battle', 20, 'The Apex Toad hits ' .. ME .. ' for 145 points of damage.' },
        { 'battle', 20, ME .. ' hits ' .. MOB .. ' for 337 points of damage.' },
        { 'battle', 20, 'Kaito casts Cure III. Torvin recovers 412 HP.' },
        { 'system', 121, ME .. ' gains the effect of Haste.' },
        { 'battle', 20, 'The Apex Toad misses Torvin.' },
        { 'battle', 20, 'Torvin misses ' .. MOB .. '.' },
        { 'party', 13, 'Torvin', 'skillchain on 3' },
        { 'battle', 20, ME .. ' uses Rampage. ' .. 'The Apex Toad takes 1204 points of damage.' },
        { 'battle', 20, 'Torvin uses Savage Blade. The Apex Toad takes 1840 points of damage.' },
        { 'battle', 20, 'Skillchain: Fragmentation. The Apex Toad takes 1650 points of damage.' },
        { 'battle', 20, 'Kaito casts Thunder IV. The Apex Toad takes 2210 points of damage.' },
        { 'battle', 20, ME .. ' hits ' .. MOB .. ' for 298 points of damage.' },
        { 'battle', 20, 'Torvin hits ' .. MOB .. ' for 301 points of damage.' },
        { 'battle', 20, 'The Apex Toad hits ' .. ME .. ' for 152 points of damage.' },
        { 'battle', 20, ME .. ' hits ' .. MOB .. ' for 315 points of damage.' },
        { 'tell', 12, 'Lyralinde', 'need a hand with the Apex toads after this?' },
        { 'battle', 20, 'Torvin hits ' .. MOB .. ' for 266 points of damage.' },
        { 'battle', 20, ME .. ' defeats ' .. MOB .. '.' },
        { 'system', 131, ME .. ' gains 312 experience points.' },
        { 'system', 131, ME .. ' gains 24 capacity points.' },
        { 'system', 121, 'You find a Beetle Shell on ' .. MOB .. '.' },
        { 'system', 121, ME .. ' obtains 120 gil.' },
        { 'system', 121, ME .. '\'s Haste effect wears off.' },
        { 'system', 207, '[trustsets] Set 2 saved.' },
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
        local lines = BUSY;
        if (opts.upto) then lines = {}; for i = 1, opts.upto do lines[i] = BUSY[i]; end end
        feed(lines, 5 * #lines / #BUSY);
    end
    local CHATTING = {
        { 'party', 13, 'Torvin', 'pulling the next one, hold TP' },
        { 'system', 121, ME .. ' obtains a Beetle Shell.' },
        { 'ls1', 14, 'Mirabelle', 'anyone up for Omen tonight?' },
        { 'battle', 20, 'Torvin hits ' .. MOB .. ' for 288 points of damage.' },
        { 'tell', 12, 'Lyralinde', 'need a hand with the Apex toads after this?' },
        { 'say', 9, 'Brakk', 'nice shield!' },
        { 'battle', 20, ME .. ' hits ' .. MOB .. ' for 312 points of damage.' },
        { 'battle', 20, ME .. ' hits ' .. MOB .. ' for 301 points of damage.' },
        { 'party', 13, 'Kaito', 'ok' },
    };
    local function chatting()
        fight_sc.setup();
        Fl.combat_out, Fl.cfg.combat_pin = false, false;
        feed(CHATTING, 3);
    end
    local function chat_page_lines()
        Chat.clear();
        Chat.add(13, '(Torvin) pulling the next one, hold TP', ME);
        Chat.add(14, '<Mirabelle> anyone up for Omen tonight?', ME);
        Chat.add(12, 'Lyralinde>> need a hand with the Apex toads after this?', ME);
        Chat.add(13, '(Kaito) ok', ME);
        Chat.add(5, '(' .. ME .. ') on my way', ME);
        Chat.add(13, '(Torvin) ready when you are', ME);
    end
    LOGCHAT = { busy = busy, chatting = chatting, chat_page_lines = chat_page_lines, ME = ME, BUSY = BUSY };
    local KB = { cover = 336, inner = 373, cover_land = 238, inner_land = 238 };
    local function off() Fl.bubbles, Fl.combat = {}, {}; if (Fl.Log) then Fl.Log.clear(); end Fl.combat_out, Fl.cfg.combat_pin = false, false; Fl.cfg.theme = 'dark'; Fl.cfg.drawer_open = false; REG.front, REG.chat_text = nil, nil; Fl.pop = nil; end
    local list = {};
    local function add(name, setup, extra)
        local sc = { name = 'v20/logchat_' .. name, float = true, frames = 3, drawer_model = true, real_band = true, setup = setup, teardown = off };
        for k, v in pairs(extra or {}) do sc[k] = v; end
        list[#list + 1] = sc;
    end
    add('busy', function () busy(); end);
    add('busy_drawer', function () busy({ drawer = true }); end);
    add('busy_ffxi', function () busy(); Fl.cfg.theme = 'ffxi'; end);
    add('busy_light', function () busy(); Fl.cfg.theme = 'light'; end);
    add('chatting', function () chatting(); end);
    add('split', function () busy(); Fl.combat_out = true; end);
    add('split_chatting', function () chatting(); Fl.combat_out = true; end);
    add('panel_typing', function ()
        idle_sc.setup(); chat_page_lines();
        Fl.open('Chat', Fl.ctx); REG.front = 'inline'; REG.chat_text = '/p on my way';
    end, { kb = KB });
    add('panel_typing_ios', function ()
        idle_sc.setup(); chat_page_lines();
        Fl.open('Chat', Fl.ctx); REG.front = 'inline'; REG.chat_text = '/p on my way'; REG.native_compose = true;
    end, { kb = KB, teardown = function () off(); REG.native_compose = nil; end });
    -- (the search follow-up) the log's search: the columns' magnifier, the drawn field (the chat line holding
    -- '/fullui logfind ...') with the keyboard up; the Chat page's, iOS's field; a hit tapped: the line lit in its tab
    local Nat = require('xi_ui_native');
    local function both() busy(); local keep = {}; for _, c in ipairs(Fl.combat) do keep[#keep + 1] = c; end
        local ks, kc = Fl.Log.sys, Fl.Log.comm; chatting(); for _, c in ipairs(keep) do table.insert(Fl.combat, 1, c); end
        for _, x in ipairs(ks) do table.insert(Fl.Log.sys, x); end for _, x in ipairs(kc) do table.insert(Fl.Log.comm, 1, x); end end
    LOGCHAT.both = both;
    local function page_lines()
        chat_page_lines();
        Chat.add(20, ME .. ' hits the Apex Toad for 312 points of damage.', ME);
        Chat.add(121, ME .. ' obtains a Beetle Shell.', ME);
        Chat.add(13, '(Kaito) apex toads are linking, careful', ME);
    end
    LOGCHAT.page_lines = page_lines;
    local function sclose() off(); if (Fl.Log) then Fl.Log.find, Fl.Log.jump = nil, nil; end local P = package.loaded['xi_ui_chatpage']; if (P) then P.jump = nil; end REG.nat = nil; Nat.reset(); end
    add('search_split', function ()
        both(); Fl.combat_out = true; Fl.Log.find_open('split', Fl.ctx);
        REG.front = 'inline'; REG.chat_text = '/fullui logfind apex';
    end, { kb = KB, teardown = sclose });
    add('search_split_light', function ()
        both(); Fl.combat_out = true; Fl.cfg.theme = 'light'; Fl.Log.find_open('split', Fl.ctx);
        REG.front = 'inline'; REG.chat_text = '/fullui logfind apex';
    end, { kb = KB, teardown = sclose });
    add('search_page_native', function ()
        idle_sc.setup(); page_lines(); Fl.open('Chat', Fl.ctx);
        REG.nat = true; Nat.reset(); Fl.Log.find = { q = '', where = 'page', via = 'nat', first = true }; REG.nat_events = 'logfind\ttext\tApex';
    end, { native_on = true, want = { 'search\tlogfind' }, teardown = sclose });
    add('search_page', function ()
        idle_sc.setup(); page_lines(); Fl.open('Chat', Fl.ctx);
        Fl.Log.find_open('page', Fl.ctx); REG.front = 'inline'; REG.chat_text = '/fullui logfind TOAD';
    end, { kb = KB, teardown = sclose });
    add('search_jump', function ()
        both(); Fl.combat_out = true;
        local target; for _, c in ipairs(Fl.combat) do if ((c.e.text or ''):find('Savage Blade')) then target = c; end end
        Fl.Log.jump = { col = 2, item = target, t = MOCK.clock + 0.3 };
    end, { teardown = sclose });
    -- (fixes 12-11) the two stacks with a busy fight and chat; the chat drawer's flow menu (the sliders); one stack
    add('two_stacks', function () both(); end);
    add('two_stacks_drawer', function () both(); Fl.cfg.drawer_open = true; end);
    add('one_stack', function () both(); Fl.cfg.log_merge = true; end, { teardown = function () off(); Fl.cfg.log_merge = nil; end });
    add('flow_menu', function () both(); Fl.combat_out = true; Fl.Log.flow_open = true; Fl.cfg.flow = { others = 'off', system = 'chat' }; end,
        { teardown = function () off(); Fl.Log.flow_open = nil; Fl.cfg.flow = {}; Fl.cfg.log_hide_others = nil; end });
    return list;
end
