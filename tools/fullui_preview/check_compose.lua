-- check_compose.lua (r17g): no field's text ever reaches the command queue. A host stand-in with fu_type.h's rule (a
-- field's Send is handed back, a chat's goes to the queue) and every way Full UI opens the bar: the Menu's, the log's and
-- the band's searches, a game window's field (F.text_entry), and the chat's own. Each Send's text must land in its field,
-- never in the queue; the chat's must land in the queue.
--   build/luajit tools/fullui_preview/check_compose.lua
package.path = 'kraken-ui/ashita/addons/libs/?.lua;' .. package.path;
local C = require('xi_ui_compose');
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; print('FAIL ' .. what); end end

-- the host: purpose, the bar's text, Send
local host = { purpose = 'chat', bar = '', queue = {}, handed = nil };
local ui = {
    compose_purpose = function (p) host.purpose = p; end,
    type = function (t) host.bar = t or ''; end,
    compose_take = function () local t = host.handed; host.handed = nil; return t; end,
};
local function send(text)   -- fu_compose_route: a field never queues
    if (host.purpose == 'field') then host.handed = text;
    else host.queue[#host.queue + 1] = text:sub(1, 1) == '/' and text or ('/s ' .. text); end
end
local got = {};
local h = { find = function (t) got.find = t; end, logfind = function (t) got.logfind = t; end, band = function (t) got.band = t; end,
    entry = function (t, e) got.entry = { t, e }; end, flog = function () end };

h.act = function (t) got.act = t; end; h.pagename = function (t) got.pagename = t; end; h.slotcmd = function (t) got.slotcmd = t; end
for _, case in ipairs({ { '/fullui find ', 'find' }, { '/fullui logfind ', 'logfind' }, { '/fullui band ', 'band' }, { '/fullui logfind ore', 'logfind' },
    { '/fullui act ', 'act' }, { '/fullui pagename ', 'pagename' }, { '/fullui slotcmd ', 'slotcmd' } }) do
    got = {}; host.queue = {};
    local how, kind = C.open(ui, case[1], 0);
    ok(how == 'field' and kind == case[2], case[1] .. ': opens a field');
    ok(host.purpose == 'field', case[1] .. ': the host told field');
    ok(not host.bar:find('/fullui', 1, true), case[1] .. ': no command in the bar');
    send('potion');
    ok(C.poll(ui, h) == case[2] and got[case[2]] == 'potion', case[1] .. ': the text in its field');
    ok(#host.queue == 0, case[1] .. ': nothing to the command queue');
    send('/s hello');   -- (even a line that looks like a command)
    C.poll(ui, h);
    ok(#host.queue == 0, case[1] .. ': a slash line typed in a search is not sent either');
end

-- a game window's field
got = {}; host.queue = {};
C.open_entry(ui, { item = 3, label = 'Name' }, 0);
ok(host.purpose == 'field', 'text entry: the host told field');
send('Onzozo');
ok(C.poll(ui, h) == 'entry' and got.entry and got.entry[1] == 'Onzozo' and got.entry[2].item == 3, 'text entry: the text to the window\'s field');
ok(#host.queue == 0, 'text entry: nothing to the command queue');
ok(C.field == nil, 'text entry: one line, then closed');
send('again');
ok(C.poll(ui, h) == 'dropped' and #host.queue == 0, 'a field\'s text with no field open: dropped, not sent');

-- the chat still sends
host.queue = {};
ok(C.open(ui, '/p ', 0) == 'chat' and host.purpose == 'chat' and host.bar == '/p ', 'chat: purpose chat, the prefix in the bar');
send('/p hi');
ok(#host.queue == 1 and host.queue[1] == '/p hi', 'chat: through the command queue');
ok(C.open(ui, '', 0) == 'chat' and host.purpose == 'chat', 'Type: chat');

-- (r17i-tray) the one path C.begin: a field's "/fullui" line only where the game's line types (no iOS bar); a host that
-- cannot be told a purpose opens no field at all (fail closed)
do
    local how, kind, line = C.begin(ui, '/fullui find ', 0);
    ok(how == 'field' and kind == 'find' and host.purpose == 'field', 'begin: a field');
    local ios_ui = setmetatable({ compose_text = function () return nil, true; end }, { __index = ui });
    local _, _, l2 = C.begin(ios_ui, '/fullui logfind ', 0);
    ok(l2 == nil and not host.bar:find('/fullui', 1, true), 'begin on iOS\'s bar: no "/fullui" line anywhere');
    local _, _, l3 = C.begin(ui, '/p ', 0);
    ok(l3 == '/p ' and host.purpose == 'chat', 'begin: chat keeps its prefix for the game\'s line');
    local typed = 0;
    local old_host = { type = function () typed = typed + 1; end };
    ok(C.begin(old_host, '/fullui band ', 0) == 'none' and typed == 0 and C.field == nil, 'no compose_purpose: a field opens no bar');
    ok(C.open_entry(old_host, { item = 1 }, 0) == 'none' and typed == 0, 'no compose_purpose: a window\'s field opens no bar');
end

print(('check_compose: %d checks, %d failed'):format(checks, bad));
os.exit(bad == 0 and 0 or 1);
