-- check_fallback_title.lua (r17n): a card titled by a fallback ("Choose one", "A question", "How many?", "Game window")
-- with no words of the game's under it must be impossible (Onzozo's empty "Choose one" after a disconnect, 2026-12-09).
--   build/luajit tools/fullui_preview/check_fallback_title.lua kraken-ui/ashita
-- 1 the host: modern.c invents no alert title (no "Choose one" literal), an alert with no words read is handed back
-- 2 Gen.fallback_empty: every fallback title with no words is a hand-back; a real question or a real title is not
-- 3 every Lua library that names a fallback title literal is on the allowed list (its body is the game's words)
package.path = 'kraken-ui/ashita/addons/libs/?.lua;' .. package.path;
local n, fails = 0, 0;
local function check(c, what) n = n + 1; if (not c) then fails = fails + 1; print('FAIL ' .. what); else print('ok   ' .. what); end end
local function read(p) local f = io.open(p, 'rb'); if (not f) then return nil; end local s = f:read('*a'); f:close(); return s; end
-- 1 the host
local mc = read('host/modern.c') or '';
check(mc ~= '', 'host/modern.c read');
check(not mc:find('"%s", "Choose one"', 1, true), 'modern.c: no invented "Choose one" alert title');
check(mc:find('fu_alert_title', 1, true) and mc:find('front == unread_win', 1, true), 'modern.c: an alert with no words read is the game\'s own window (unread_win in the pass)');
check(mc:find('kind = 0; /* (this frame too', 1, true) ~= nil, 'modern.c: not even one frame of an empty card');
-- 2 the guard
package.preload['xi_ui_ios'] = function () return { C = {}, T = {} }; end
package.preload['xi_ui_prompts'] = function () return {}; end
package.loaded['xi_ui_fallback'] = { note = function () end };
local Gen = require('xi_ui_generic');
for t in pairs(Gen.FALLBACK) do check(Gen.fallback_empty(t, false), 'fallback "' .. t .. '" over no words: handed back'); end
check(Gen.fallback_empty(nil, false) and Gen.fallback_empty('', false), 'no title over no words: handed back');
check(not Gen.fallback_empty('Choose one', true), 'a fallback title over the game\'s own question: a card');
check(not Gen.fallback_empty('Mog House', false), 'a window\'s own name (FRIENDLY) is no fallback');
-- 3 the literals: only where the body is the game's own words
-- (xi_ui_prompts: its cards are drawn only from Gen.draw, past the guard: a fallback title there has the game's words under it)
local ALLOWED = { xi_ui_generic = true, xi_ui_float = true, xi_ui_world = true, xi_ui_prompts = true };
local libs = io.popen('ls kraken-ui/ashita/addons/libs/*.lua'):read('*a');
for p in libs:gmatch('[^\n]+') do
    local s = read(p) or '';
    local mod = p:match('([%w_]+)%.lua$');
    for t in pairs(Gen.FALLBACK) do
        if (s:find("'" .. t .. "'", 1, true) and not ALLOWED[mod]) then check(false, mod .. ' names the fallback title "' .. t .. '" (not on the allowed list)'); end
    end
end
-- xi_ui_float's 'Choose one' is the NPC menu's own question over its options (m.title ~= ''): check that guard stays
local fl = read('kraken-ui/ashita/addons/libs/xi_ui_float.lua') or '';
check(fl:find("(m.title ~= '' and #m.options > 3) and 'Choose one'", 1, true) ~= nil, 'xi_ui_float: "Choose one" only over the menu\'s own question');
check(fl:find('grec.handback', 1, true) ~= nil, 'xi_ui_float: the generic\'s hand-back goes to the game\'s own window');
-- (r17n, Onzozo) our main Menu has no Check (not one of the game's menus): no entry, so its search cannot find one
local mn = read('kraken-ui/ashita/addons/libs/xi_ui_menu.lua') or '';
check(not mn:find("label = 'Check'", 1, true), 'Menu: no Check entry (its search finds none)');
local tg = read('kraken-ui/ashita/addons/libs/xi_ui_float.lua') or '';
check(tg:find("add('Check', 'gray', cmd('/check <t>'))", 1, true) ~= nil, 'Check stays on the fanned target buttons');
print(('check_fallback_title: %d checks, %d failed'):format(n, fails));
os.exit(fails == 0 and 0 or 1);
