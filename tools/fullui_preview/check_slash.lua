-- check_slash.lua (jobicons lane): the "/" key's command line (xi_ui_compose). On iOS's bar every "/" opening is the
-- 'slash' field ("/" in the bar, the host told a field, so its channel never touches it); Send comes back to Lua and
-- becomes a command with "/" first, or nothing; on the Mac the game's line gets "/" as before.
--   build/luajit tools/fullui_preview/check_slash.lua [kraken-ui/ashita]
local STAGE = arg and arg[1] or 'kraken-ui/ashita';
package.path = STAGE .. '/addons/libs/?.lua;' .. package.path;
local C = require('xi_ui_compose');
local bad, n = 0, 0;
local function ok(c, what) n = n + 1; if (not c) then bad = bad + 1; print('FAIL ' .. what); end end
local function host(ios)
    local h = { typed = nil, purpose = 'chat', taken = nil, closed = 0 };
    h.ui = {
        type = function (t) h.typed = t; end,
        compose_purpose = function (p) h.purpose = p; return true; end,
        compose_text = function () return nil, ios; end,
        compose_take = function () local t = h.taken; h.taken = nil; return t; end,
        compose_close = function () h.closed = h.closed + 1; end,
    };
    return h;
end
-- the lines
ok(C.slash_line('') == nil, 'empty: nothing');
ok(C.slash_line('/') == nil, '"/" alone: nothing');
ok(C.slash_line('  //  ') == nil, 'slashes alone: nothing');
ok(C.slash_line('/ja "Provoke" <t>') == '/ja "Provoke" <t>', 'a command as typed');
ok(C.slash_line('ma "Cure" <me>') == '/ma "Cure" <me>', 'a "/" added where it was deleted');
ok(C.slash_line('  /sit\n') == '/sit', 'trimmed, one line');
-- iOS's bar
local h = host(true);
local how, kind, line = C.begin(h.ui, '/', 1);
ok(how == 'field' and kind == 'slash', 'iOS: "/" opens the slash field (' .. tostring(how) .. ' ' .. tostring(kind) .. ')');
ok(h.purpose == 'field', 'iOS: the host told a field purpose');
ok(h.typed == '/', 'iOS: the bar starts with "/" only (' .. tostring(h.typed) .. ')');
ok(line == nil, 'iOS: nothing for the game\'s chat line');
local ran;
h.taken = 'ja "Provoke" <t>';
local went = C.poll(h.ui, { slash = function (t) ran = C.slash_line(t); end });
ok(went == 'slash' and ran == '/ja "Provoke" <t>', 'iOS: Send runs the command with "/" first');
ok(C.field == nil, 'iOS: the command line is one line: closed after Send');
h.taken = 'hello';
ok(C.poll(h.ui, { slash = function () end }) == 'dropped', 'iOS: text after it closed is dropped, never said');
-- the Mac
local m = host(false);
local how2, _, line2 = C.begin(m.ui, '/', 1);
ok(how2 == 'chat' and line2 == '/' and m.typed == '/', 'Mac: the game\'s own line with "/"');
print(('check_slash: %d checks, %d failed'):format(n, bad));
os.exit(bad == 0 and 0 or 1);
