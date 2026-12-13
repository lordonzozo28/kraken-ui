-- scenarios_bubble.lua (r17n, Onzozo: "We should make the NPC dialog box look like FF14's chat window. That kind of looks
-- like a speech bubble."): the host's talk card (modern.c MODERN_FU_TALK, gui.cpp) as our own talk bubble, drawn here by
-- run.lua host_pop's kind 2 branch (gui.cpp's port), every shape (preview/r17n/bubble):
--   bubble/short_<theme>     one short line, the speaker's tab (dark, light, ffxi)
--   bubble/three_<theme>     three lines, the game's own line breaks kept (dark, light, ffxi)
--   bubble/longname          a long speaker name: the tab cut with "...", never wider than the bubble
--   bubble/japanese          a Japanese speaker and line (UTF-8 as modern.c gives it after fu_game_utf8)
--   bubble/system_<theme>    a line with no "Name : " in it: no tab (no name guessed) (dark, light, ffxi)
--   bubble/typing            the typewriter part way (no chevron until all is out)
--   bubble/menu_after        the NPC's menu that follows a talk (choices/four): the game's query window is its own kind,
--                            never under a bubble (modern.c: talk only while "menu    rem4" is in front)
--   bubble/unreadable        a line with U+FFFD in it: no bubble (modern.c hands it to the game's own talk window)
--   bubble/empty             no line read: no bubble either
-- The lines are written for the preview (the shapes of the game's own talk lines; not captured text).
return function (MOCK, F, REG, K, STAGE)
    local here = debug.getinfo(1, 'S').source:match('^@(.*)/') or '.';
    local function find(file, name)
        local ok, v = pcall(dofile, here .. '/' .. file);
        if (not ok) then error(v); end
        for _, sc in ipairs(v(MOCK, F, REG, K, STAGE)) do if (sc.name == name) then return sc; end end
        error('scenarios_bubble: no ' .. name .. ' in ' .. file);
    end
    local Fl = require('xi_ui_float');
    local base_sc = find('scenarios7.lua', 'v7/idle_buffs');
    local list = {};
    local function theme(th)
        Fl.cfg.theme = th;
        local Th = Fl.Theme or package.loaded['xi_ui_theme'];
        if (Th and Th.apply) then Th.apply(th); end
    end
    local function add(name, lifted, th)
        list[#list + 1] = { name = 'bubble/' .. name, float = true, frames = 3, theme = th, lifted = lifted,
            setup = function (scr) base_sc.setup(scr); MOCK.target_index = 305; theme(th or 'dark'); end,
            teardown = function () theme('dark'); end };
    end
    local THREE = 'The Crystal Warriors gathered here long ago,\nwhen the shadows first crept over the land.\nSeek out the elder in Upper Jeuno.';
    local SYSTEM = 'The door is firmly locked.\nYou will need a key to open it.';
    for _, th in ipairs({ 'dark', 'light', 'ffxi' }) do
        add('short_' .. th, { kind = 2, who = 'Rhea Myuliah', talk = 'Welcome back, adventurer.' }, th);
        add('three_' .. th, { kind = 2, who = 'Rhea Myuliah', talk = THREE }, th);
        add('system_' .. th, { kind = 2, talk = SYSTEM }, th);
    end
    add('longname', { kind = 2, who = 'Chief Archivist Mhaura Rhinnaferr of the Grand Duchy Library', talk = 'Ah, a visitor. Mind the shelves; some of these tomes are older than the city itself.' });
    add('japanese', { kind = 2, who = '冒険者アシスタント', talk = 'ようこそ、冒険者さん。\n今日はどちらへ行きますか？ジュノへもサンドリアへも、すぐにご案内できますよ。' });
    add('typing', { kind = 2, who = 'Rhea Myuliah', reveal = 0.45, talk = THREE });
    add('unreadable', { kind = 2, who = 'Rhea Myuliah', talk = 'Welcome to \239\191\189\239\191\189, adventurer.' });
    add('empty', { kind = 2, who = 'Rhea Myuliah', talk = '' });
    -- the menu after a talk: the choices state as it is (its own card: the host shows no bubble while it is up)
    local four = find('scenarios_choices.lua', 'choices/four');
    local m = {};
    for k, v in pairs(four) do m[k] = v; end
    m.name = 'bubble/menu_after';
    list[#list + 1] = m;
    return list;
end
