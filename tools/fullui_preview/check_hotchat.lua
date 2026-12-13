-- check_hotchat.lua (hot-chat, Onzozo's phone screenshots: the chat drawer open on the inner screen turned, the moogle's
-- "The lease on your Mog Locker has expired, kupo. Please trade an Imperial..." cut after two lines, twice, in System
-- under the toolbar's icons, the drawer over the action tray; then the same line floating as a 20-letter pill over the
-- chat tab and the quill with the moogle's menu card up). On the REAL floating layer, every shape:
--   wrap       the moogle's sentence whole in the drawer (no ellipsis, every word drawn); floating, 'full' whole, 2 / 3
--              cut at a word and one tap from the whole (the drawer opened at that line)
--   200 chars  a ~200-character line in every surface of this renderer (a chat bubble, a system line, the drawer's
--              Communication / System columns): whole, or one tap from whole
--   header     the column headers never share space with the toolbar's icons (filter / search / back)
--   tray       the drawer never overlaps the action tray (or the pet bar's capsule)
--   routing    the moogle's line (an NPC's words on a system mode) in Communication tagged NPC, not System; addon
--              chatter ([LuAshitacast], [Builder], [ui]) in System only; a talk-window line (mode 144) in Communication,
--              never floating
--   dedupe     one line once is one row; the game's own repeat collapses to one row "x2" (never dropped)
--   float      the floating lines never touch the chat tab or the quill, inside the safe area with a margin; with an
--              NPC's menu card up too
--   RENDER=<dir> also writes the renders' recordings there (render.py draws them)
--   build/luajit tools/fullui_preview/check_hotchat.lua [kraken-ui/ashita]
local STAGE = arg and arg[1] or 'kraken-ui/ashita';
local HERE = (arg and arg[0] or ''):match('^(.*)/') or 'tools/fullui_preview';
local f = assert(io.open(HERE .. '/run.lua', 'rb'));
local src = f:read('*a'); f:close();
local cut = src:find('\n%-+ scenarios\nlocal SC0');
assert(cut, 'check_hotchat: run.lua has no scenarios marker to cut at');
local body = [==[
ERRORS = ERRORS or {};
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; io.stdout:write('FAIL ', what, '\n'); end end
local Fl = require('xi_ui_float');
local Lg = require('xi_ui_log');
local Chat = require('xi_ui_chat');
local ME = 'Rinna';
local MOOGLE = 'The lease on your Mog Locker has expired, kupo. Please trade an Imperial Bronze Piece to me to extend it.';
local LONG = 'Torvin: the Apex toads by the second ramp keep linking with the bats, so pull them one at a time to the tunnel mouth, wait for the healer to rest, and call your weapon skills in party chat please.';
local ADDONS = { '[LuAshitacast] Loaded profile BLM.lua', '[Builder] engine ready: 15 jobs', '[ui] Mode: Combat' };
local RENDER = os.getenv('RENDER');
local O = { name = 'hotchat', float = true, drawer_model = true, real_band = true };
local cmds, geo;
local function frames(scr, n, o) for _ = 1, n or 1 do cmds, geo = frame_float(scr, o or O); end end
local function over(a, b) return a and b and a[1] < b[1] + b[3] - 0.5 and b[1] < a[1] + a[3] - 0.5 and a[2] < b[2] + b[4] - 0.5 and b[2] < a[2] + a[4] - 0.5; end
local function reset()
    Fl.bubbles, Fl.combat = {}, {}; Lg.clear(); Lg.jump, Lg.find, Lg.flow_open = nil, nil, nil;
    Fl.combat_out, Fl.cfg.combat_pin = false, false; Fl.pins = {}; Fl.pop = nil; Fl.band_full = false;
    Fl.cfg.float_lines = nil; Fl.cfg.chat_tap = nil; Fl.cfg.log_stacks = nil; Fl.cfg.log_merge = nil;
    MOCK.target_index, MOCK.my_status = nil, 0;
end
local function line(mode, text)
    local e = Chat.add(mode, text, ME);
    Fl.add_line(e, ME);
    local b = Fl.bubbles[#Fl.bubbles];
    if (b) then b.t = MOCK.clock; b.life = 60; end
    for _, s in ipairs(Lg.sys) do s.t = G and G.now and G.now() or s.t; end
    return e;
end
-- every text the frame drew, in order, joined (a row's lines are consecutive draws)
local function drawn_text()
    local t = {};
    for _, c in ipairs(cmds or {}) do if (c[1] == 'text' and type(c[5]) == 'string') then t[#t + 1] = c[5]; end end
    return (table.concat(t, ' '):gsub('%s+', ' '));
end
local function has(text) return drawn_text():find(text, 1, true) ~= nil; end
local function ellipsis() local s = drawn_text(); return s:find('\226\128\166', 1, true) ~= nil or s:find('...', 1, true) ~= nil; end
local function tap(scr, r) frame_float(scr, setmetatable({ press = { r[1] + r[3] * 0.5, r[2] + r[4] * 0.5 } }, { __index = O })); frame_float(scr, setmetatable({ keep_touch = true }, { __index = O })); frames(scr, 2); end
local function save_as(name, scr) if (RENDER) then save(name, scr, cmds, geo); end end

for _, sn in ipairs({ 'inner_land', 'cover_land', 'inner', 'cover' }) do
    local scr = SCREENS[sn];
    K.frame(scr.W - 12);
    -- routing and dedupe
    reset();
    line(121, MOOGLE);
    for _, a in ipairs(ADDONS) do line(121, a); end
    local nc, nsys = 0, 0;
    for _, c in ipairs(Lg.comm) do if (c.e.text == MOOGLE) then nc = nc + 1; ok(c.npc == true, sn .. ': the moogle\'s line not tagged NPC'); end end
    for _, s in ipairs(Lg.sys) do if (s.e.text == MOOGLE and not s.npc) then nsys = nsys + 1; end end
    ok(nc == 1, ('%s: the moogle\'s line %d times in Communication'):format(sn, nc));
    ok(nsys == 0, sn .. ': the moogle\'s line in System');
    for _, a in ipairs(ADDONS) do
        local inc, ins = false, false;
        for _, c in ipairs(Lg.comm) do if (c.e.text == a) then inc = true; end end
        for _, s in ipairs(Lg.sys) do if (s.e.text == a) then ins = true; end end
        ok(ins and not inc, sn .. ': addon chatter not in System only: ' .. a);
    end
    line(121, MOOGLE);   -- the game's own repeat
    nc = 0; local rep;
    for _, c in ipairs(Lg.comm) do if (c.e.text == MOOGLE) then nc = nc + 1; rep = c.rep; end end
    ok(nc == 1 and rep == 2, ('%s: the repeat not one row x2 (%d rows, x%s)'):format(sn, nc, tostring(rep)));
    local nb = #Fl.bubbles;
    line(144, 'Nomad Moogle : I\'m a traveling moogle, kupo.');
    local talk = Lg.comm[#Lg.comm];
    ok(talk and talk.npc and talk.e.mode == 144, sn .. ': the talk line not in Communication');
    ok(#Fl.bubbles == nb, sn .. ': the talk line floated (the NPC card has it)');
    -- the drawer: the sentence whole, x2, no ellipsis; headers off the toolbar; off the tray
    Fl.combat_out = true;
    frames(scr, 3);
    ok(has(MOOGLE), sn .. ': the drawer does not draw the moogle\'s sentence whole');
    ok(has('x2'), sn .. ': the drawer does not show the repeat\'s x2');
    ok(not ellipsis(), sn .. ': an ellipsis in the drawer: ' .. drawn_text():sub(1, 200));
    ok(Lg.toolbar ~= nil and #(Lg.split_cols_head or {}) >= 2, sn .. ': no toolbar / headers');
    for i, hr in ipairs(Lg.split_cols_head or {}) do
        ok(not over(hr, Lg.toolbar), ('%s: header %d (%d,%d %dx%d) under the toolbar (%d,%d %dx%d)'):format(sn, i, hr[1], hr[2], hr[3], hr[4], Lg.toolbar[1], Lg.toolbar[2], Lg.toolbar[3], Lg.toolbar[4]));
        for _, b in ipairs({ Lg.find_btn, Lg.flow_btn }) do ok(not over(hr, b), sn .. ': a header under an icon'); end
    end
    if (sn == 'inner_land') then save_as('hotchat/chat_drawer_' .. sn, scr); end
    -- the drawer and the tray: engaged, the tray up
    MOCK.target_index, MOCK.my_status = 210, 1;
    local B = setmetatable({ name = 'board' }, { __index = O });
    Fl.band_full = true; Fl.combat_out = true;
    frames(scr, 3, B);
    local jr = Fl.frame_rects and Fl.frame_rects.job;
    if (Lg.split_rect and jr) then
        ok(not over(Lg.split_rect, jr), ('%s: the drawer %d,%d %dx%d over the tray %d,%d %dx%d'):format(sn, Lg.split_rect[1], Lg.split_rect[2], Lg.split_rect[3], Lg.split_rect[4], jr[1], jr[2], jr[3], jr[4]));
        TRAY_SEEN = (TRAY_SEEN or 0) + 1;
    end
    local pr = Fl.PetBar and Fl.PetBar.rect;
    if (Lg.split_rect and pr) then ok(not over(Lg.split_rect, pr), sn .. ': the drawer over the pet bar'); end
    if (sn == 'inner_land') then save_as('hotchat/chat_drawer_tray_' .. sn, scr); end
    Fl.band_full = false; MOCK.target_index, MOCK.my_status = nil, 0;
    -- 200 characters: the drawer's columns
    reset();
    line(13, '(Torvin) ' .. LONG:gsub('^Torvin: ', ''));
    line(121, 'Rinna obtains a temporary item: ' .. LONG);
    Fl.combat_out = true; frames(scr, 3);
    ok(has(LONG:gsub('^Torvin: ', '')), sn .. ': a 200-character party line not whole in Communication');
    ok(has('Rinna obtains a temporary item: ' .. LONG), sn .. ': a 200-character system line not whole in System');
    ok(not ellipsis(), sn .. ': an ellipsis in the drawer (200 characters)');
    -- floating: the moogle line in each setting; the line never on the tab / the quill, inside the safe area
    reset(); ok(Lg.float_n(Fl) == nil, sn .. ': floating lines not Full by default (Onzozo picked C, 12 Dec)');
    for _, fl in ipairs({ 'full', 3, 2 }) do
        for _, which in ipairs({ 'moogle', 'long' }) do
            reset(); Fl.cfg.float_lines = fl;
            if (which == 'moogle') then line(121, MOOGLE); else line(13, '(Torvin) ' .. LONG:gsub('^Torvin: ', '')); end
            frames(scr, 3);
            local want = (which == 'moogle') and MOOGLE or LONG:gsub('^Torvin: ', '');
            local d;
            if (os.getenv('DBG')) then io.stdout:write(sn, ' ', tostring(fl), ' drawn ', #(Lg.drawn or {}), ' sys ', #Lg.sys, ' dbg ', tostring(Lg.dbg and (Lg.dbg.n .. ' ' .. Lg.dbg.top .. ' ' .. Lg.dbg.sfoot)), ' side ', tostring(Lg.side_live), ' drawer ', tostring(Fl.drawer ~= nil), '\n'); end
            for _, x in ipairs(Lg.drawn or {}) do if ((x.stack or 'chat') == 'chat') then d = x; end end
            local tag = ('%s float %s (%s)'):format(sn, tostring(fl), which);
            ok(d ~= nil, tag .. ': not drawn');
            if (d) then
                local r = d.rect;
                local edge = scr.land and (Fl.EDGE or 12) or 0;
                ok(r[1] >= edge - 0.5 and r[1] + r[3] <= scr.W - edge + 0.5, ('%s: the line at x %d..%d, outside the safe margin'):format(tag, r[1], r[1] + r[3]));
                for _, c in ipairs({ Lg.grip or false, Lg.ctl_row or false }) do if (c) then ok(not over(r, c), ('%s: the line %d,%d %dx%d on the tab / quill %d,%d %dx%d'):format(tag, r[1], r[2], r[3], r[4], c[1], c[2], c[3], c[4])); end end
                if (Lg.slash) then local s = Lg.slash; ok(not over(r, { s[1] - s[3], s[2] - s[3], 2 * s[3], 2 * s[3] }), tag .. ': the line on the quill'); end
                if (fl == 'full') then
                    ok(not d.cut and has(want), tag .. ': not whole with Floating lines Full');
                else
                    ok(#(d.lines or {}) <= fl, ('%s: %d lines (at most %d)'):format(tag, #(d.lines or {}), fl));
                    if (d.cut) then
                        local last = d.lines[#d.lines];
                        ok(last:find(' \226\128\166$') ~= nil, tag .. ': the cut is not at a word: ' .. last);
                        local stem = last:gsub(' \226\128\166$', '');
                        ok(want:find(stem, 1, true) ~= nil, tag .. ': the cut line\'s words not the message\'s: ' .. stem);
                        -- one tap: the drawer, at that line, the whole message
                        tap(scr, r);
                        ok(Fl.combat_out == true and Lg.reader_opened and Lg.reader_opened.item ~= nil, tag .. ': a tap on the cut line did not open it whole');
                        ok(has(want), tag .. ': the drawer opened by the tap does not show the whole message');
                    else
                        ok(has(want), tag .. ': not cut and not whole');
                    end
                end
                if (sn == 'inner_land') then save_as('hotchat/chat_float_' .. ((which == 'moogle') and '' or (which .. '_')) .. tostring(fl), scr); end
            end
        end
    end
    -- an NPC's menu card up (the moogle's), a floating line: never on the tab / quill, inside the margin
    local CH = dofile(HERE .. '/scenarios_choices.lua')(MOCK, F, REG, K, STAGE);
    local csc; for _, x in ipairs(CH) do if (x.name == 'choices/yesno') then csc = x; end end
    if (csc) then
        reset();
        Fl.cfg.menus = 'auto';
        csc.setup(scr);
        line(121, MOOGLE);
        for _ = 1, 3 do cmds, geo = frame_float(scr, csc); end
        for _, d in ipairs(Lg.drawn or {}) do
            local r = d.rect;
            local edge = scr.land and (Fl.EDGE or 12) or 0;
            ok(r[1] >= edge - 0.5, ('%s (menu card): a line at x %d'):format(sn, r[1]));
            for _, c in ipairs({ Lg.grip or false, Lg.ctl_row or false }) do if (c) then ok(not over(r, c), sn .. ' (menu card): a line on the tab / quill'); end end
        end
        if (sn == 'inner_land' or sn == 'inner') then save_as('hotchat/chat_menu_card_' .. sn, scr); end
        csc.teardown(); Fl.cfg.menus = nil;
    end
end
ok((TRAY_SEEN or 0) > 0, 'the tray never drawn with the drawer open (the tray test did not run)');
reset();
io.stdout:write(('check_hotchat: %d checks, %d failed\n'):format(checks, bad));
os.exit(bad == 0 and 0 or 1);
]==];
arg = { [0] = HERE .. '/run.lua', STAGE, os.getenv('RENDER') or ((os.getenv('TMPDIR') or '/tmp') .. '/fullui_hotchat') };
local chunk = assert(loadstring(src:sub(1, cut) .. body, '=run.lua+check_hotchat'));
chunk();
