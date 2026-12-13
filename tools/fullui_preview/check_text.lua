-- (r17m) Full UI's text: the one converter (xi_text) and the places that must go through it.
--   build/luajit tools/fullui_preview/check_text.lua
-- 1. xi_text unit tests: hiragana, katakana, half-width kana, kanji, mixed, auto-translate, colour codes, a truncated
--    last byte, input that is already UTF-8 (idempotent), the draw net, UTF-8-safe cuts and wraps.
--    The previews have no host: kanji go through the host's res.c table there (tests/sjis_test.c covers it), so a
--    stand-in xi.sjis_to_utf8 is given a few pairs here to test the Lua side's routing; kana use xi_text's own rules.
-- 2. Bypass grep: every read of game text in Full UI's files goes through xi_text (Tx.game / require('xi_text')) or
--    is on the allow list below with its reason; every command goes out through G.cmd (Tx.to_game).
-- 3. The touched files load.
package.path = 'kraken-ui/ashita/addons/libs/?.lua;' .. package.path;
package.preload.imgui = function ()
    return setmetatable({}, { __index = function () return function () return 0, 0; end; end });
end
local fails, n = 0, 0;
local function check(ok, what) n = n + 1; if (not ok) then fails = fails + 1; print('FAIL ' .. what); end end
local function eq(got, want, what) check(got == want, what .. (got == want and '' or (': got ' .. ('%q'):format(tostring(got)) .. ' want ' .. ('%q'):format(tostring(want))))); end
local function hex(h) return (h:gsub('..', function (x) return string.char(tonumber(x, 16)); end)); end

local T = require('xi_text');
-- the sim (no host): kana by rule
eq(T.game(hex('82b182f182c982bf82cd')), 'こんにちは', 'hiragana');
eq(T.game(hex('834a835e834a8369')), 'カタカナ', 'katakana');
eq(T.game(hex('b6c0b6c5')), 'ｶﾀｶﾅ', 'half-width kana');
eq(T.game('Hi ' .. hex('8175') .. 'OK' .. hex('8176')), 'Hi 「OK」', 'mixed ASCII and punctuation');
eq(T.game(hex('ef2748656c6c6fef28')), '{Hello}', 'auto-translate braces');
eq(T.game(hex('1e0248691e01')), 'Hi', 'colour codes out');
eq(T.game('Hi' .. hex('82')), 'Hi\239\191\189', 'a truncated last byte becomes U+FFFD');
check(T.valid_utf8(T.game(hex('ff4142fe'))), 'bytes that are nothing: still valid UTF-8 out');
eq(T.game('Lv99 WHM'), 'Lv99 WHM', 'ASCII unchanged');
for _, s in ipairs({ 'こんにちは', '漢字とカナ', 'ｶﾀｶﾅ', 'Kenji: よろしく!' }) do
    eq(T.game(s), s, 'already UTF-8 unchanged: ' .. s);
    eq(T.game(T.game(s)), s, 'idempotent: ' .. s);
    eq(T.u8(s), s, 'draw net leaves UTF-8: ' .. s);
end
eq(T.u8(hex('82b182f1')), 'こん', 'draw net converts raw Shift-JIS');
-- kanji through the host's converter (stand-in table: the real one is res.c, tested by tests/sjis_test.c)
local real_xi = rawget(_G, 'xi');
xi = { sjis_to_utf8 = function (s, flags)
    local map = { [hex('8abf')] = '漢', [hex('8e9a')] = '字', [hex('90a2')] = '世', [hex('8a45')] = '界' };
    return (s:gsub('[\129-\159\224-\252].', function (p) return map[p] or '\239\191\189'; end));
end, utf8_to_sjis = function (s) return (s:gsub('漢', hex('8abf')):gsub('字', hex('8e9a'))); end };
eq(T.game(hex('8abf8e9a')), '漢字', 'kanji via the host converter');
eq(T.game('Hello ' .. hex('90a28a45') .. '!'), 'Hello 世界!', 'mixed kanji and ASCII');
eq(T.to_game('漢字'), hex('8abf8e9a'), 'to_game: UTF-8 to Shift-JIS via the host');
eq(T.to_game('/p Hello'), '/p Hello', 'to_game: ASCII unchanged');
eq(T.to_game(hex('8abf8e9a')), hex('8abf8e9a'), 'to_game: the game\'s bytes left alone');
xi = real_xi;
-- cuts
eq(T.cut('あいう', 4), 'あ', 'cut never splits a character');
eq(T.cut('abc', 2), 'ab', 'cut ASCII');
eq(#T.chars('aあｶ漢'), 4, 'chars counts characters');
-- the page kit: wrap and fit never split a character (a measuring stand-in: 10 px a character)
local K = require('xi_ui_ios');
local real_tw = K.tw;
K.tw = function (s) local c = 0; for _ in tostring(s):gmatch('[%z\1-\127\194-\244][\128-\191]*') do c = c + 1; end return c * 10; end
local lines = K.wrap('あいうえおかきくけこ', 13, 35);
local ok = #lines > 1;
for _, l in ipairs(lines) do ok = ok and T.valid_utf8(l); end
check(ok, 'wrap cuts Japanese (no spaces) into valid lines: ' .. table.concat(lines, '|'));
eq(table.concat(lines), 'あいうえおかきくけこ', 'wrap keeps every character');
local f = K.fit('ポーションを手に入れた', 13, 60);
check(T.valid_utf8(f) and f:sub(-3) == '...', 'fit cuts Japanese whole: ' .. f);
K.tw = real_tw;

-- 2. bypass grep
local function src(p) local h = io.open(p, 'rb'); if (not h) then return nil; end local s = h:read('*a'); h:close(); return s; end
local files = {};
local p = io.popen("ls kraken-ui/ashita/addons/libs/xi_ui_*.lua kraken-ui/ashita/addons/libs/xi_pg_*.lua kraken-ui/ashita/addons/libs/xi_content*.lua kraken-ui/ashita/addons/fullui/fullui.lua");
for l in p:lines() do files[#files + 1] = l; end
p:close();
-- reads allowed without conversion, each with why
local ALLOW = {
    ['fullui.lua:GetMemberName'] = 'only tested for being non-empty (in game or not)',
    ['xi_ui_float.lua:xi.chat.input#2'] = 'only the line\'s open flag is read (compose pending)',
    ['xi_ui_float.lua:xi.chat.input#2b'] = 'the guard of the same call',
    ['fullui.lua:xi.chat.input'] = 'only the line\'s open flag is read',
};
local PAT = { 'GetMemberName%(', 'GetName%(', '%.Name%[', 'pcall%(xi%.chat%.input%)', ':GetString%(' };
local bad = {};
for _, fp in ipairs(files) do
    local s = src(fp);
    local base = fp:match('[^/]+$');
    local L = {};
    for line in (s .. '\n'):gmatch('([^\n]*)\n') do L[#L + 1] = line; end
    for ln, line in ipairs(L) do
        for _, pat in ipairs(PAT) do
            if (line:find(pat) and not line:find('xi_text') and not line:find('Tx%.')) then
                local key = base .. ':' .. (pat:find('chat') and 'xi.chat.input' or pat:gsub('%%', ''):gsub('%(', ''));
                local allowed = ALLOW[key] ~= nil;
                -- a read whose result is converted in the next 3 lines (local x = ...; then Tx.game(x) / xi_text) counts
                local nextl = (L[ln + 1] or '') .. (L[ln + 2] or '') .. (L[ln + 3] or '');   -- (converted within 3 lines)
                if (nextl:find('xi_text') or nextl:find('Tx%.')) then allowed = true; end
                -- open-flag-only reads: "local ok, _, open = pcall(xi.chat.input)"
                if (line:find('local ok, _, open = pcall%(xi%.chat%.input%)')) then allowed = true; end
                if (not allowed) then bad[#bad + 1] = fp .. ':' .. ln .. ': ' .. line:gsub('^%s+', ''); end
            end
        end
        if (line:find('QueueCommand') and base ~= 'xi_ui_game.lua' and not (base == 'fullui.lua' and line:find('act%.cmd'))) then
            bad[#bad + 1] = fp .. ':' .. ln .. ': a command not through G.cmd: ' .. line:gsub('^%s+', '');
        end
    end
end
for _, b in ipairs(bad) do print('BYPASS ' .. b); end
check(#bad == 0, ('no game-text read bypasses xi_text (%d found)'):format(#bad));
local game = src('kraken-ui/ashita/addons/libs/xi_ui_game.lua');
check(game:find('s = Tx.to_game%(s%);%s+%-%-[^\n]*\n%s+pcall%(function %(%) AshitaCore:GetChatManager%(%):QueueCommand') ~= nil, 'G.cmd converts to Shift-JIS before the queue');
local ios = src('kraken-ui/ashita/addons/libs/xi_ui_ios.lua');
check(ios:find("function K.text%(") and ios:find('Tx%.u8%(tostring%(s or \'\'%)%)') ~= nil, 'K.text / K.tw use the draw net');
-- the host side: the paths that hand game text to Lua, and the bar's text to the game
local modern, host64 = src('host/modern.c'), src('host/host64.c');
check(not modern:find('Shift%-JIS: its two bytes left out'), 'modern.c NPC lines keep Japanese');
check(modern:find('fu_game_utf8%(%(const uint8_t%*%)s') ~= nil, 'modern_fullui_text converts through res_utf8');
check(modern:find('fu_game_utf8%(raw %+ start') ~= nil, 'fu_choices lines convert through res_utf8');
local _, sends = host64:gsub('fu_to_game%(', '');
check(sends >= 5, 'host64.c compose: every send / edit converts (' .. sends .. ' fu_to_game)');
check(not host64:find('xi_chat_queue%(1, cmd%)') and not host64:find('xi_chat_set_input%(cmd%)') and not host64:find('xi_chat_set_input%(t%)'), 'host64.c: no raw UTF-8 to the game');

-- 3. touched files load
for _, f in ipairs({ 'xi_text', 'xi_ui_ios', 'xi_ui_chat', 'xi_ui_game', 'xi_ui_aucpk', 'xi_ui_actions', 'xi_ui_fallback', 'xi_ui_equip', 'xi_ui_find', 'xi_ui_float', 'xi_ui_log' }) do
    local fn, e = loadfile('kraken-ui/ashita/addons/libs/' .. f .. '.lua');
    check(fn ~= nil, f .. '.lua loads: ' .. tostring(e));
end
print(('check_text: %d checks, %d failed'):format(n, fails));
os.exit(fails == 0 and 0 or 1);
