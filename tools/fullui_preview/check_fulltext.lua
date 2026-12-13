-- check_fulltext.lua (hot-fulltext, Onzozo: "The cut off happens way to soon and you never have the option to actually read
-- the full word wrapped message anywhere", then "I think the cutoff makes some sense. But just not in this
-- implementation"). The rule: text wraps in full; where room is tight a cap cuts at a word (never mid-word) and one tap
-- shows the whole, word-wrapped. On the REAL floating layer (run.lua's fake game, as check_hotchat), a ~200-character
-- sentence in each surface the lane touched:
--   toast info / treasure   the body wraps (2 lines, the banner taller); cut at a word with an ellipsis, and one tap on
--                           the banner opens it whole (every word drawn); a second tap does what a tap did
--   toast tell              the body wraps to 2 lines cut at a word; the whole tell is in the drawer's Communication
--                           column (a tap on the tell still opens the reply)
--   item record             the description whole on a page tall enough; on a short page cut at a word with "More",
--                           one tap on the words opens the reader with every word
--   ability card            the description whole (wrapped, the card scrolls)
--   RENDER=<dir> also writes the renders' recordings there (render.py draws them)
--   build/luajit tools/fullui_preview/check_fulltext.lua [kraken-ui/ashita]
local STAGE = arg and arg[1] or 'kraken-ui/ashita';
local HERE = (arg and arg[0] or ''):match('^(.*)/') or 'tools/fullui_preview';
local f = assert(io.open(HERE .. '/run.lua', 'rb'));
local src = f:read('*a'); f:close();
local cut = src:find('\n%-+ scenarios\nlocal SC0');
assert(cut, 'check_fulltext: run.lua has no scenarios marker to cut at');
local body = [==[
ERRORS = ERRORS or {};
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; io.stdout:write('FAIL ', what, '\n'); end end
local Fl = require('xi_ui_float');
local Lg = require('xi_ui_log');
local Chat = require('xi_ui_chat');
local Toast = require('xi_ui_toast');
local Bg = require('xi_ui_bags');
local Dt = require('xi_ui_detail');
local ME = 'Rinna';
local LONG = 'The Apex toads by the second ramp keep linking with the bats, so pull them one at a time to the tunnel mouth, wait for the healer to rest, and call your weapon skills in party chat please.';
local ITEM = 'Enchantment: Teleport to the last home point you set. Worn on either hand, it hums faintly in the dark, and its band is etched with the names of every traveller who carried it before you.';
local RENDER = os.getenv('RENDER');
SEEN = {};
local O = { name = 'fulltext', float = true, drawer_model = true, real_band = true };
local cmds, geo;
local function frames(scr, n, o) for _ = 1, n or 1 do cmds, geo = frame_float(scr, o or O); end end
local function drawn_text()
    local t = {};
    for _, c in ipairs(cmds or {}) do if (c[1] == 'text' and type(c[5]) == 'string') then t[#t + 1] = c[5]; end end
    return (table.concat(t, ' '):gsub('%s+', ' '));
end
local function has(text) return drawn_text():find(text, 1, true) ~= nil; end
local function tap(scr, r, o) o = o or O; frame_float(scr, setmetatable({ press = { r[1] + r[3] * 0.5, r[2] + r[4] * 0.5 } }, { __index = o })); frame_float(scr, setmetatable({ keep_touch = true }, { __index = o })); frames(scr, 2, o); end
local function save_as(name, scr) if (RENDER) then save(name, scr, cmds, geo); end end
-- a cut's last line: ends " ..." and its words are the message's (never a split word)
local function cut_at_word(lines, want, tag)
    local last = lines[#lines] or '';
    ok(last:find(' \226\128\166$') ~= nil, tag .. ': the cut is not at a word: ' .. last);
    local stem = last:gsub(' \226\128\166$', '');
    ok(want:find(stem, 1, true) ~= nil and (want:find(stem .. ' ', 1, true) ~= nil or want:sub(-#stem) == stem), tag .. ': the cut line\'s words not the message\'s: ' .. stem);
end
local function reset()
    Toast.queue = {}; Fl.bubbles, Fl.combat = {}, {}; Lg.clear(); Fl.combat_out = false; Fl.pop = nil;
    MOCK.target_index, MOCK.my_status = nil, 0;
end

for _, sn in ipairs({ 'inner', 'cover', 'inner_land', 'cover_land' }) do
    local scr = SCREENS[sn];
    K.frame(scr.W - 12);
    -- toasts: info and treasure, cut at a word, one tap opens them whole
    for _, kind in ipairs({ 'info', 'treasure' }) do
        reset();
        Toast.push({ kind = kind, who = 'Full UI', text = LONG, ttl = 30 });
        frames(scr, 2);
        local t = Toast.current();
        local tag = sn .. ' toast ' .. kind;
        ok(t ~= nil and Toast.rect ~= nil, tag .. ': not drawn');
        if (t and Toast.rect) then
            ok(#(t.lines or {}) == 2, ('%s: %d body lines (2 wanted)'):format(tag, #(t.lines or {})));
            ok(Toast.rect[4] >= 72 - 8, tag .. ': the banner not grown');
            if (t.cut) then
                SEEN.toast_cut = (SEEN.toast_cut or 0) + 1;
                cut_at_word(t.lines, LONG, tag);
                if (sn == 'inner') then save_as('hotfix/fulltext_toast_' .. kind .. '_cut', scr); end
                local nq = #Toast.queue;
                tap(scr, Toast.rect);
                ok(Toast.current() == t and t.open == true, tag .. ': a tap on the cut banner did not open it');
                ok(has(LONG), tag .. ': the opened banner does not draw every word');
                ok(not t.cut, tag .. ': still cut when opened');
                ok(Toast.rect[2] + Toast.rect[4] <= scr.H, tag .. ': the opened banner past the screen\'s foot');
                if (sn == 'inner') then save_as('hotfix/fulltext_toast_' .. kind .. '_open', scr); end
                tap(scr, Toast.rect);
                ok(#Toast.queue == nq - 1, tag .. ': the second tap did not do what a tap does (dismiss / open)');
            else
                ok(has(LONG), tag .. ': not cut and not whole');
            end
        end
    end
    -- the tell: 2 lines cut at a word; the whole in the drawer's Communication column
    reset();
    local e = Chat.add(12, 'Torvin>> ' .. LONG, ME);
    Fl.add_line(e, ME);
    Toast.push({ kind = 'tell', who = 'Torvin', text = LONG });
    frames(scr, 2);
    local t = Toast.current();
    local tag = sn .. ' toast tell';
    ok(t ~= nil and #(t.lines or {}) == 2, tag .. ': not 2 lines');
    if (t and t.cut) then cut_at_word(t.lines, LONG, tag); end
    if (sn == 'inner') then save_as('hotfix/fulltext_toast_tell', scr); end
    Toast.queue = {};
    Fl.combat_out = true; frames(scr, 3);
    ok(has(LONG), tag .. ': the whole tell not in the drawer');
    reset();
    -- the item record: whole, or cut at a word and one tap from the reader
    local PN = dofile(HERE .. '/scenarios_panels.lua')(MOCK, F, REG, K, STAGE);
    local rsc; for _, x in ipairs(PN) do if (x.name == 'v20/panels_items_record') then rsc = x; end end
    ok(rsc ~= nil, 'no items_record scenario');
    if (rsc) then
        for _, txt in ipairs({ ITEM, ITEM .. ' ' .. LONG .. ' ' .. LONG }) do
            rsc.setup(scr);
            local it = Bg.detail and Bg.detail.it;
            ok(it ~= nil, sn .. ' record: no item');
            if (it) then
                -- (a fresh record: xi_item_info caches a description by its record)
                local it2 = {}; for k, v in pairs(it) do it2[k] = v; end
                it2.Description = { txt, txt };
                Bg.detail.it = it2;
                for _ = 1, 3 do cmds, geo = frame_float(scr, rsc); end
                local tagr = sn .. ' record (' .. #txt .. ' chars)';
                if (Bg.desc_cut) then
                    SEEN.record_cut = (SEEN.record_cut or 0) + 1;
                    ok(Bg.desc_rect ~= nil, tagr .. ': cut, and no words to tap');
                    ok(has('More'), tagr .. ': cut without "More"');
                    if (sn == 'cover_land') then save_as('hotfix/fulltext_record_cut', scr); end
                    if (Bg.desc_rect) then
                        local r = Bg.desc_rect;
                        frame_float(scr, setmetatable({ press = { r[1] + r[3] * 0.5, r[2] + r[4] * 0.5 } }, { __index = rsc }));
                        frame_float(scr, setmetatable({ keep_touch = true }, { __index = rsc }));
                        for _ = 1, 2 do cmds, geo = frame_float(scr, rsc); end
                        ok(Bg.reading ~= nil, tagr .. ': a tap on the cut words did not open the reader');
                        local s = table.concat(Bg.read_lines or {}, ' ');
                        ok(s:gsub('%s+', ' ') == txt, tagr .. ': the reader\'s lines are not the whole text');
                        ok(has(txt) or #txt > 300, tagr .. ': the reader does not draw every word');
                        if (sn == 'cover_land') then save_as('hotfix/fulltext_record_reader', scr); end
                        Bg.reading = nil;
                    end
                else
                    SEEN.record_whole = (SEEN.record_whole or 0) + 1;
                    ok(has(txt), tagr .. ': not cut and not whole');
                    if (sn == 'inner' and txt == ITEM) then save_as('hotfix/fulltext_record_whole', scr); end
                end
                Bg.detail.it = it;
            end
            rsc.teardown(scr);
        end
    end
    -- the ability card: the description whole (wrapped; the card scrolls)
    local sp = MOCK.SPELLS[148];
    local was = sp.Description;
    sp.Description = { LONG, LONG };
    Dt.open({ k = 'ma', name = 'Fire V', id = 148 });
    frames(scr, 2);
    ok(Dt.rect ~= nil, sn .. ' ability card: not drawn');
    ok(has(LONG), sn .. ' ability card: the description not whole');
    if (sn == 'inner') then save_as('hotfix/fulltext_ability_card', scr); end
    Dt.close(); sp.Description = was;
    reset();
end
for _, k in ipairs({ 'toast_cut', 'record_cut', 'record_whole' }) do ok((SEEN[k] or 0) > 0, 'never exercised: ' .. k); end
if (os.getenv('DBG')) then for k, v in pairs(SEEN) do io.stdout:write(k, ' ', v, '\n'); end end
io.stdout:write(('check_fulltext: %d checks, %d failed\n'):format(checks, bad));
os.exit(bad == 0 and 0 or 1);
]==];
arg = { [0] = HERE .. '/run.lua', STAGE, os.getenv('RENDER') or ((os.getenv('TMPDIR') or '/tmp') .. '/fullui_fulltext') };
local chunk = assert(loadstring(src:sub(1, cut) .. body, '=run.lua+check_fulltext'));
chunk();
