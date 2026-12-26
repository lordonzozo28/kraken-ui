-- check_social.lua (pg-social): headless checks of the Friends page (xi_pg_social: Friends and Blacklist), no drawing.
--   ~/Git/xoa-fullui/build/luajit tools/fullui_preview/check_social.lua
-- Friends: no invented names, Send a tell is compose. Blacklist: the list only from a packet that passes every check
-- (GUESS layout), else the placeholder; removal armed first and named, then /blacklist delete <name>; the arm runs
-- out; Add is compose with /blacklist add; tabs, Back, Close.
package.path = 'kraken-ui/ashita/addons/libs/?.lua;' .. package.path;
local zero = setmetatable({}, { __index = function () return 0; end });
local K = setmetatable({ C = zero, T = zero, R = zero, compact = true, frame_no = 1 }, { __index = function () return function () return nil; end end });
K.rgba = function () return 0; end
package.loaded['xi_ui_ios'] = K;
package.loaded['imgui'] = {};
local G = require('xi_ui_game');
local clock = 1000;
G.now = function () return clock; end
local sent = {};
G.cmd = function (s) sent[#sent + 1] = s; end
local S = require('xi_pg_social');

local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; print('FAIL ' .. what); end end
local composed;
local ctx = { compose = function (s) composed = s; end };
local function rows() local out = {}; for _, s in ipairs(S.sections()) do for _, r in ipairs(s.rows) do out[#out + 1] = r; end end return out; end
local function find(key) for _, r in ipairs(rows()) do if (r.key == key) then return r; end end return nil; end

-- the packet (GUESS layout): 4-byte header, 12 x (id u32, name[16]) from 0x04, stat 0xF4, count 0xF5
local function pkt(names, count)
    local b = { string.char(0x41, 0x7C, 0, 0) };
    for i = 1, 12 do
        local n = names[i] or '';
        b[#b + 1] = string.char(i, 0, 0, 0) .. n .. string.rep('\0', 16 - #n);
    end
    b[#b + 1] = string.char(0, count or #names, 0, 0);
    return table.concat(b);
end

-- Friends
S.tab = 1;
for _, r in ipairs(rows()) do ok(r.name == nil, 'Friends: no names from nowhere'); end
S.act(ctx, find('tell'));
ok(composed == '/t ' and S.close, 'Send a tell: compose with /t');
S.close = nil;

-- Blacklist: nothing read yet
S.tab = 2;
ok(find('b_wait') ~= nil and S.list == nil, 'not read yet: a placeholder');
S.on_packet('in', 0x041, pkt({ 'Spammer', 'Bot' }, 2):sub(1, 100));
ok(S.list == nil, 'a short packet: ignored');
S.on_packet('in', 0x041, pkt({ 'Spammer', 'Bo t' }, 2));
ok(S.list == nil, 'a name that is not a name: the whole packet ignored');
S.on_packet('in', 0x041, pkt({ 'Spammer' }, 13));
ok(S.list == nil, 'a count past 12: ignored');
S.on_packet('out', 0x041, pkt({ 'Spammer' }));
ok(S.list == nil, 'an outgoing 0x041 (a Lot): not the list');
S.on_packet('in', 0x041, pkt({ 'Spammer', 'Goldseller' }));
ok(S.list and #S.list == 2 and S.list[1] == 'Goldseller', 'the list read, sorted');
S.on_packet('in', 0x041, pkt({}, 0));
ok(S.list and #S.list == 0 and find('b_none'), 'an empty list: Nobody blacklisted');
S.on_packet('in', 0x041, pkt({ 'Spammer', 'Goldseller' }));

-- remove: armed, named, then the command
local r = find('b:Spammer');
S.act(ctx, r);
ok(#sent == 0 and find('b:Spammer').title == 'Tap again to remove Spammer', 'the first tap arms, naming the person');
clock = clock + 4;
ok(find('b:Spammer').title == 'Spammer', 'the arm runs out after 3 s');
S.act(ctx, find('b:Spammer'));
ok(#sent == 0, 'a tap after it ran out arms again, sends nothing');
S.act(ctx, find('b:Goldseller'));
ok(#sent == 0 and find('b:Goldseller').title:find('Goldseller'), 'arming another name moves the arm');
S.act(ctx, find('b:Goldseller'));
ok(#sent == 1 and sent[1] == '/blacklist delete Goldseller', 'the second tap: /blacklist delete Goldseller');
ok(find('b:Goldseller').sub ~= nil, 'the row says it was sent (until the list is read again)');
S.act(ctx, { name = 'Bad; /say x' });
ok(#sent == 1, 'never a command with a name that is not a name');

-- add: compose
S.act(ctx, find('add'));
ok(composed == '/blacklist add ' and S.close, 'Add: compose with /blacklist add');
S.close = nil;

-- tabs, Back, Close
ok(S.spec(ctx).tabs[2] == 'Blacklist' and S.spec(ctx).tab == 2, 'two tabs');
S.armed = { name = 'Spammer', t = clock + 3 };
ok(S.handle(ctx, { tab = 1 }) == nil and S.tab == 1 and S.armed == nil, 'a tab change drops the arm');
ok(S.handle(ctx, { back = true }) == 'menu' and S.handle(ctx, { close = true }) == 'close', 'Back: the Menu; Close closes');

local src = io.open('kraken-ui/ashita/addons/libs/xi_pg_social.lua'):read('*a');
ok(not src:find('menu_open') and not src:find('Packet') and not src:find('/say'), 'no menu_open, no outgoing packets, no /say');

print(('check_social: %d checks, %d failed'):format(checks, bad));
os.exit(bad == 0 and 0 or 1);
