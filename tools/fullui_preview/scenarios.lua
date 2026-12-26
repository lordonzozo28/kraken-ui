-- scenarios.lua: the pages and states the preview records (see run.lua).
return function (MOCK, F, REG, K)
    local Chat = F.Chat;
    local ChatPage = require('xi_ui_chatpage');
    local Rail = F.Rail;
    local Toast = F.Toast;
    local ctx = F.ctx;

    local LINES = {
        { 13, '(Lyralinde) Cure IV on Torvin, then I\'ll Haste Kaito' },
        { 5, '(Rinna) Burst window after Kaito\'s WS' },
        { 14, '<Selene> Anyone up for Sortie tonight? Need a \xEF\x27Geomancer\xEF\x28' },
        { 36, 'Rinna defeats the Apex Toad.' },
        { 20, 'Rinna casts Thunder VI. Apex Toad takes 48211 points of damage.' },
        { 12, 'Garm>> hey, are you still farming here? I can join after this' },
        { 4, '>>Garm : sure, inviting in a sec' },
        { 9, 'Vantablack : selling Abjuration: Hands, /tell me' },
        { 121, 'You obtain 3 \x1E\x02Fire Crystals\x1E\x01.' },
        { 13, '(Kaito) \x1F\x0F2950 TP!! going' },
        { 28, 'The Apex Toad uses Frog Chorus. Torvin is charmed.' },
        { 214, '[2]<Quill> LS2 event moved to Saturday' },
        { 13, '(Brakk) need Erase please' },
        { 5, '(Rinna) on it' },
    };
    local function feed()
        Chat.clear();
        Chat.last_tell = nil;
        for _, l in ipairs(LINES) do F.on_text({ mode = l[1], message = l[2] }); end
        Toast.queue = {};
        for _, page in ipairs({ 1, 2, 3, 4, 5, 6, 7 }) do K.scroll_reset('chat' .. page); end
    end
    local function base()
        MOCK.clock = MOCK.clock + 10;   -- an armed (two-tap) entry from the last state has run out
        MOCK.alliance_on = false;
        Rail.page = 1;
        ChatPage.tab = 1;
        ChatPage.sheet = false;
        MOCK.castpct = nil;
        ctx.casting = {};
        Toast.queue = {};
        MOCK.target_index = 1026;
        ctx.expand(false);
        REG.expanded = false;
    end
    -- a full page: the band raised over the game (the grabber / chevron, or a sheet that raises it)
    local function full() ctx.expand(true); end

    local list = {
        { name = 'phase1/chat_all', page = 'Chat', setup = function () base(); feed(); end },
        { name = 'phase1/chat_all_full', page = 'Chat', setup = function () base(); feed(); full(); end },
        { name = 'phase1/chat_party', page = 'Chat', setup = function () base(); feed(); ChatPage.tab = 2; full(); end },
        { name = 'phase1/chat_battle', page = 'Chat', setup = function () base(); feed(); ChatPage.tab = 7; full(); end },
        { name = 'phase1/chat_ls2_empty', page = 'Chat', setup = function () base(); Chat.clear(); ChatPage.tab = 4; full(); end },
        { name = 'phase1/chat_compose_sheet', page = 'Chat', setup = function () base(); feed(); ChatPage.sheet = true; full(); end },
        { name = 'phase1/chat_scrolled_up', page = 'Chat', frames = 1, setup = function () base(); feed(); full();
            local s = K.scroll('chat1'); s.stick = false; s.y = 30; s.seen = Chat.seq - 3; end },
        { name = 'phase1/targets', page = 'Targets', setup = function ()
            base(); MOCK.castpct = 0.62; ctx.mycast = 'Thunder VI';
            MOCK.target_index = 210;
        end, teardown = function () MOCK.castpct = nil; end },
        { name = 'phase1/targets_full', page = 'Targets', setup = function ()
            base(); full(); MOCK.castpct = 0.62; ctx.mycast = 'Thunder VI';
            MOCK.target_index = 210;
            table.insert(ctx.casting, { sid = 0x01085000 + 210, who = 'Apex Toad', what = 'Frog Chorus', kind = 'ready', hostile = true, t = MOCK.clock - 1 });
        end, teardown = function () MOCK.castpct = nil; end },
        { name = 'phase1/targets_scrolled', page = 'Targets', frames = 1, setup = function ()
            base(); full(); local s = K.scroll('targets'); s.y = 9999; end },
        { name = 'phase1/targets_buffs', page = 'Targets', frames = 1, setup = function (scr)
            base(); full(); local s = K.scroll('targets'); s.y = (scr.W < 520) and 190 or 170; end },
        { name = 'phase1/rail_alliance', page = 'Targets', setup = function () base(); MOCK.alliance_on = true; Rail.page = 2; end,
            teardown = function () MOCK.alliance_on = false; end },
        { name = 'phase1/rail_pressed', page = 'Chat', frames = 1, setup = function (scr) base(); feed(); end,
            press_fn = true },
        { name = 'phase1/toast_tell', page = 'Targets', toast = true, setup = function () base(); Toast.push({ kind = 'tell', who = 'Garm', text = 'hey, are you still farming here? I can join after this one finishes' }); end },
        { name = 'phase1/toast_invite', page = 'Chat', toast = true, setup = function () base(); feed(); Toast.queue = {}; Toast.push({ kind = 'invite', who = 'Selene' }); end },
        { name = 'phase1/toast_treasure', page = 'Targets', toast = true, setup = function () base(); Toast.push({ kind = 'treasure', text = 'Ruby (+2 more)' }); end },
    };
    -- a finger on the third card of the rail (pressed state)
    for _, sc in ipairs(list) do
        if (sc.press_fn) then
            local setup = sc.setup;
            sc.setup = function (scr) setup(scr); local by = F_layout(scr, false); local each = (scr.W - 12 - 44) / 6;
                sc.press = { 6 + each * 2.5, by + 4 + REG.strip_h * 0.5 }; end
        end
    end
    local ok, extra = pcall(dofile, (arg[0]:match('^(.*)/') or '.') .. '/scenarios2.lua');
    if (ok and type(extra) == 'function') then
        for _, sc in ipairs(extra(MOCK, F, REG, K, base, full)) do list[#list + 1] = sc; end
    end
    return list;
end
