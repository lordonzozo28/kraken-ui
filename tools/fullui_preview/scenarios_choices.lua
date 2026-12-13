-- scenarios_choices.lua (fullui-choices): an NPC's event menu ("menu    query") as a native list, every option, named
-- from the zone's dialog file by the host (xi.ui.event_menu, mocked here through xi_ui_choices.sim). Onzozo: "The choice
-- menus is a little awkward as I have to pull up the dpad". States (preview/choices):
--   choices/yesno        Eauvague, T.K.: "Brave the wilds?" Yes. / No. (Southern San d'Oria 11125): the alert card
--   choices/four         Rasdinice: "Will you participate in an operation today?" 4 options (11599), the window
--                        showing the question and the first two: the list, all four
--   choices/nine         Rasdinice's 9 categories (11607), cursor on the third: the list, scrolled to the cursor
--   choices/homepoint    "Teleport where?" (Eastern Adoulin 8337): Nowhere. and two home points the event fills, read
--                        from the rows; three more not on screen: not the choices page (never a guess), the rows
--                        the game shows named (the router's own list of them)
--   choices/homepoint_unread  the same with a row not read: the game's own window and our Back
--   choices/four_light   the four in Light glass
-- Real lines from Onzozo's fullui.log (2026-12-06..08); the options are the dialog files' own (tests/fullui_choices_test.c).
return function (MOCK, F, REG, K, STAGE)
    local here = debug.getinfo(1, 'S').source:match('^@(.*)/') or '.';
    local ok7, v7 = pcall(dofile, here .. '/scenarios7.lua');
    if (not ok7) then error(v7); end
    local base_sc;
    for _, sc in ipairs(v7(MOCK, F, REG, K, STAGE)) do if (sc.name == 'v7/idle_buffs') then base_sc = sc; end end
    local Fl = require('xi_ui_float');
    local Gen = require('xi_ui_generic');
    local Ch = require('xi_ui_choices');
    local list = {};
    -- the window's rows as the host gives them once named (xi.ui.items: the three rows, item ids from 0)
    local function rows(caps, cur)
        local t = { name = 'menu    query', kind = 1, pager = false };
        for i, c in ipairs(caps) do t[i] = { item = i - 1, cap = c, cursor = i == cur, x0 = 16, y0 = 742 + (i - 1) * 22, x1 = 382, y1 = 760 + (i - 1) * 22 }; end
        return t;
    end
    local function menu(title, opts, first, cursor, known)
        local m = { title = title, entry = 0, first = first, title_row = first == 0, cursor = cursor, options = {} };
        for i, o in ipairs(opts) do m.options[i] = { text = o, known = (known == nil) or known[i] == true }; end
        return m;
    end
    local function add(name, win, m, o)
        list[#list + 1] = { name = 'choices/' .. name, float = true, frames = 3, lifted = { kind = 1, items = {} }, choices = o.check, menus_default = o.menus_default,
            setup = function (scr)
                base_sc.setup(scr);
                MOCK.my_status = 0;
                REG.front = win.name;
                REG.classic = true;
                Gen.sim = win; Ch.sim = m; Ch.walk = nil;
                REG.talk_who, REG.talk_say = o.who, o.say;
                Gen.said = {}; Gen.clear(); Gen.GRACE = 0;
                if (Fl.save_ctx) then Fl.save_ctx.classic_pass = nil; end
                if (o.theme) then Fl.cfg.theme = o.theme; if (Fl.Theme) then Fl.Theme.apply(o.theme); end end
            end,
            teardown = function ()
                REG.front, REG.classic, REG.talk_who, REG.talk_say = nil, nil, nil, nil;
                Gen.sim = nil; Ch.sim = nil; Ch.walk = nil; Gen.clear(); Gen.GRACE = 0.25; Gen.drawn = nil;
                if (o.theme) then Fl.cfg.theme = 'dark'; if (Fl.Theme) then Fl.Theme.apply('dark'); end end
            end };
    end
    add('yesno', rows({ 'Yes.', 'No.', '' }, 1), menu('Brave the wilds?', { 'Yes.', 'No.' }, 1, 1),
        { who = 'Eauvague, T.K.', say = 'Or would you rather stay within the city walls?', check = { shape = 'alert', n = 2 } });
    local FOUR = { 'Yes, if possible.', 'What exactly are Op Credits?', "View your nation's information.", 'Not at this time.' };
    add('four', rows({ 'Will you participate in an operation today?', FOUR[1], FOUR[2] }, 2), menu('Will you participate in an operation today?', FOUR, 0, 1),
        { who = 'Rasdinice', say = 'Let me see... Ah yes, Rinna of the Knights of the Iron Ram. It seems you possess 7 Op Credits.', check = { shape = 'talk', n = 4 } });
    local NINE = { 'Resource procurement.', 'Supply transport.', 'Security.', 'Supply manufacture.', 'Offensive operations.', 'Defensive operations.',
        'Intel gathering.', 'Military training.', 'None of the above.' };
    add('nine', rows({ NINE[2], NINE[3], NINE[4] }, 2), menu('Please select a category.', NINE, 2, 3),
        { who = 'Rasdinice', say = 'Yes, I see you have been cleared for participation in the following operations:', check = { shape = 'list', n = 9 } });
    add('homepoint', rows({ 'Nowhere.', 'Home Point #1 (M).', 'Home Point #2.' }, 1),
        menu('Teleport where?', { 'Nowhere.', 'Home Point #1 \1.', 'Home Point #2 \1.', 'Home Point #3 \1.', 'Home Point #4 \1.', 'Home Point #5 \1.' }, 1, 1,
            { true, false, false, false, false, false }),
        { say = 'You may teleport from here to any other home point you have registered.', check = { visible_only = true } });
    add('homepoint_unread', rows({ 'Nowhere.', 'Home Point #1 (M).', '' }, 1),
        menu('Teleport where?', { 'Nowhere.', 'Home Point #1 \1.', 'Home Point #2 \1.' }, 1, 1, { true, false, false }),
        { say = 'You may teleport from here to any other home point you have registered.', check = { original = true } });
    -- (r17n) Onzozo's Home Point #2 (2026-12-09): "What will you do?" with the warps lane on and the home point's event
    -- open: Travel to another home point opens our Travel page (the warp list), the other three pick in the game
    do
        local W = require('xi_warp');
        local S = require('xi_ui_send');
        local function le(v, n) return S.le(v, n); end
        local function pkt(id, body) local size = math.ceil((#body + 4) / 4) * 4; body = body .. string.rep('\0', size - 4 - #body); return le(id + (size / 4) * 512, 2) .. '\0\0' .. body; end
        local HP = { 'Travel to another home point.', 'Set this as your home point.', 'Other settings.', 'On second thought, never mind.' };
        add('homepoint_menu', rows({ HP[1], HP[2], HP[3] }, 1), menu('What will you do?', HP, 1, 1),
            { say = "A home point can be set as a spot for you to return to Vana'diel when you have been knocked out.", check = { warp = true, n = 4 } });
        local sc = list[#list];
        local setup0, teardown0 = sc.setup, sc.teardown;
        sc.setup = function (scr)
            setup0(scr);
            W.on_packet('in', 0x00B, pkt(0x00B, string.rep('\0', 0x20)));
            W.state = nil;
            W.sim = { names = { [303] = 'Home Point #2' }, me = 1024, ki = {} };
            local p = {}; for i = 1, 32 do p[i] = 0; end
            local function setbit(x) local b = math.floor(x / 8) + 1; p[b] = p[b] + 2 ^ (x % 8); end
            local function put(o, s_) for i = 1, #s_ do p[o + i] = s_:byte(i); end end
            for _, i in ipairs({ 31, 37, 0, 1, 2, 5, 8, 13, 19, 25, 65, 70 }) do setbit(32 + i); end
            setbit(24 * 8 + 3);
            put(20, le(184250, 4));
            local ev = le(0x01000123, 4) .. string.char(unpack(p)) .. le(303, 2) .. le(252, 2) .. le(8701, 2) .. le(8, 2) .. le(252, 2) .. '\0\0';
            W.on_packet('in', 0x034, pkt(0x034, ev));
            Fl.pop, Fl.warp_hold = nil, nil;
        end
        sc.teardown = function ()
            teardown0();
            W.on_packet('in', 0x00B, pkt(0x00B, string.rep('\0', 0x20)));
            W.sim, W.state = nil, nil;
            Fl.pop, Fl.warp_hold = nil, nil;
        end
    end
    add('four_light', rows({ 'Will you participate in an operation today?', FOUR[1], FOUR[2] }, 2), menu('Will you participate in an operation today?', FOUR, 0, 1),
        { who = 'Rasdinice', say = 'Let me see...', theme = 'light', check = { shape = 'talk', n = 4 } });
    -- (r17o, the default: no /fullui menus auto) the same NPC menus, named whole and held still: the game's own window with
    -- the cluster, the host told (game_draws), no card of ours, no claim, one fallbacks line
    add('default_yesno', rows({ 'Yes.', 'No.', '' }, 1), menu('Brave the wilds?', { 'Yes.', 'No.' }, 1, 1),
        { who = 'Eauvague, T.K.', say = 'Or would you rather stay within the city walls?', check = { native_default = true }, menus_default = true });
    add('default_four', rows({ 'Will you participate in an operation today?', FOUR[1], FOUR[2] }, 2), menu('Will you participate in an operation today?', FOUR, 0, 1),
        { who = 'Rasdinice', say = 'Let me see... Ah yes, Rinna of the Knights of the Iron Ram. It seems you possess 7 Op Credits.', check = { native_default = true }, menus_default = true });
    add('default_nine', rows({ NINE[2], NINE[3], NINE[4] }, 2), menu('Please select a category.', NINE, 2, 3),
        { who = 'Rasdinice', say = 'Yes, I see you have been cleared for participation in the following operations:', check = { native_default = true }, menus_default = true });
    return list;
end
