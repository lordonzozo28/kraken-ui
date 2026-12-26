--[[ check_text_codes.lua (r17n2, Onzozo 2026-12-09: "There is a 1 at the end of every thing"): xi_text.game on the phone's own
raw chat lines (session tapes 20261208-*, 20261209-090952, pulled read-only; bytes as the game gave them), through the
REAL host converter (host/addons/res.c res_utf8, built as build/libres_utf8.dylib and loaded with LuaJIT's FFI) and through
the previews' stand-in. Exact output asserted; no line may end in a digit the game's text does not end with.
  cc -std=c11 -O1 -w -shared -fPIC -Ihost/addons -Iruntime -Iruntime/portable host/addons/res.c \
     runtime/portable/vfs.c runtime/portable/plat_posix.c -o build/libres_utf8.dylib
  build/luajit tools/fullui_preview/check_text_codes.lua kraken-ui/ashita
  (r17o: the host's converter alone is checked too; HOST_R17O=0 skips that against an r17n res.c)   ]]
local root = arg[1] or 'kraken-ui/ashita';
package.path = root .. '/addons/libs/?.lua;' .. package.path;
local ffi = require('ffi');
ffi.cdef [[ size_t res_utf8(const char* in, size_t len, char* out, size_t cap, int flags); ]]
local okl, lib = pcall(ffi.load, './build/libres_utf8.dylib');
local n, bad = 0, 0;
local function ok(c, what) n = n + 1; if (not c) then bad = bad + 1; print('FAIL ' .. what); end end
if (not okl) then print('FAIL build/libres_utf8.dylib not built (see the head): ' .. tostring(lib)); os.exit(1); end
local function host(s, flags)
    local cap = #s * 3 + 64;
    local buf = ffi.new('char[?]', cap);
    local w = lib.res_utf8(s, #s, buf, cap, flags or 0);
    return ffi.string(buf, math.min(tonumber(w), cap - 1));
end
xi = { sjis_to_utf8 = host };
local T = require('xi_text');
local Chat = require('xi_ui_chat');

-- { raw bytes (the tape's), what the page must show (Chat.clean), source }
local CASES = {
    { 'Floazel uses a \30\2copy of Marjory\'s thesis\30\1.\1271', 'Floazel uses a copy of Marjory\'s thesis.', 'tape 20261209-090952, mode 90: an item name' },
    { 'Rinna starts casting Cure IV on Rinna.\1271', 'Rinna starts casting Cure IV on Rinna.', 'tape 20261208, mode 52: casting start' },
    { '\31\136Executing logout in 30 seconds.\7Cancel healing to remain logged in.\1271', 'Executing logout in 30 seconds. Cancel healing to remain logged in.', 'tape, mode 136: a line colour + a line break' },
    { 'Moogle : \31\141Chaaange...job! Kupopopooo!\1271', 'Moogle : Chaaange...job! Kupopopooo!', 'tape, mode 141: NPC line, colour mid-line' },
    { 'You have undertaken the limited-time Records of Eminence challenge \135\178\30\8Vanquish Plantoids\30\1.\135\179\1271', 'You have undertaken the limited-time Records of Eminence challenge \226\128\156Vanquish Plantoids.\226\128\157', 'tape, mode 121: the game\'s brackets' },
    { '\31\161This area is currently affected by the Super Kupower: \135\178Thrifty Transit\135\179!', 'This area is currently affected by the Super Kupower: \226\128\156Thrifty Transit\226\128\157!', 'tape, mode 161' },
    { 'Floazel uses a \30\2Trust magic tome\30\1.\7\129\168Floazel receives 100 alter ego points.\1271', 'Floazel uses a Trust magic tome. \226\134\146Floazel receives 100 alter ego points.', 'tape, mode 127: a CP932 arrow' },
    { 'Select \30\5Campaign Ops\30\1 within the Missions menu to view operation orders.', 'Select Campaign Ops within the Missions menu to view operation orders.', 'tape, mode 151' },
    { 'The Yagudo Theomilitary\'s Divine Martyrs have suffered defeat and withdrawn from Garlaige Citadel.\1271', 'The Yagudo Theomilitary\'s Divine Martyrs have suffered defeat and withdrawn from Garlaige Citadel.', 'tape, mode 161' },
    { 'Thanks for the adventures everyone <3  Making the move to Shiva (Nov. 13, 2026 4:28:27am)', 'Thanks for the adventures everyone <3 Making the move to Shiva (Nov. 13, 2026 4:28:27am)', 'tape, mode 217: plain ASCII' },
    -- not on the tapes (no Japanese line or auto-translate phrase was recorded): made the way the game makes them
    { 'Rinna : \130\177\130\241\130\201\130\191\130\205\1271', 'Rinna : \227\129\147\227\130\147\227\129\171\227\129\161\227\129\175', 'SYNTHETIC: a Japanese say line (CP932 hiragana) with the end code' },
    { 'The DEX Down effect wears off.\1271', 'The DEX Down effect wears off.', 'SYNTHETIC from Onzozo\'s screenshot words: effect wears off' },
    { 'Rinna misses the Eschan Worm.\1271', 'Rinna misses the Eschan Worm.', 'SYNTHETIC from Onzozo\'s screenshot words: a miss' },
};
for _, c in ipairs(CASES) do
    local got = Chat.clean(c[1]);
    ok(got == c[2], ('%s:\n   got  [%s]\n   want [%s]'):format(c[3], got, c[2]));
    local digit = got:match('%d$');
    ok(digit == nil or c[2]:match('%d$') ~= nil, c[3] .. ': ends in a stray digit');
    ok(not got:find('\239\191\189', 1, true), c[3] .. ': a U+FFFD');
    -- the previews' stand-in agrees with the host
    local save = xi; xi = nil; local sim = Chat.clean(c[1]); xi = save;
    ok(sim == got or c[3]:find('Japanese') or c[3]:find('arrow'), c[3] .. ': the previews\' stand-in differs [' .. sim .. ']');
end
-- (r17o) the host's converter alone (res.c, the r17o app: its talk card and dialog lines never pass through xi_text):
-- the same lines, the same words (spaces aside)
if (os.getenv('HOST_R17O') ~= '0') then
    for _, c in ipairs(CASES) do
        local h = host(c[1]):gsub('%s+', ' '):gsub('^%s+', ''):gsub('%s+$', '');
        ok(h == c[2], ('host alone, %s:\n   got  [%s]\n   want [%s]'):format(c[3], h, c[2]));
    end
end
-- an auto-translate phrase (0xFD block) reaches the host whole: not split by the code pass
local at = 'Rinna : \253\2\2\1\3\253 please\1271';
ok(T.codes_out(at) == 'Rinna : \253\2\2\1\3\253 please', 'an auto-translate block passed whole, the end code out (' .. T.codes_out(at) .. ')');
-- idempotent
for _, c in ipairs(CASES) do ok(T.game(T.game(c[1])) == T.game(c[1]), c[3] .. ': T.game twice'); end
-- a code byte inside a Shift-JIS pair is never taken as a code (0x7F is never a trail byte; 0x1E/0x1F never)
ok(T.codes_out('\131\128\1271') == '\131\128', 'a pair stepped over whole');
-- (r17n2) the talk card's line: the host's copy (res.c in the r17n app) as the phone logged it at 09:10 / 09:24, fixed
-- from Full UI's own cleaned copy of the same chat line
Chat.clear();
local raw1 = 'Nomad Moogle : I\'m a traveling moogle, kupo. I help adventurers in the Outlands access items they have stored in a Mog House elsewhere, kupo.\1271';
Chat.add(144, raw1, 'Rinna');
local hw, hs = Chat.talk_fix('Nomad Moogle', host(raw1):gsub('^Nomad Moogle : ', ''));
ok(hs == 'I\'m a traveling moogle, kupo. I help adventurers in the Outlands access items they have stored in a Mog House elsewhere, kupo.', 'the talk line from our copy [' .. tostring(hs) .. ']');
local raw2 = 'Moogle : \31\141Chaaange...job! Kupopopooo!\1271';
Chat.add(141, raw2, 'Rinna');   -- (141: not a talk mode: not kept)
Chat.add(144, raw2, 'Rinna');
local _, hs2 = Chat.talk_fix('Moogle', (host(raw2):gsub('^Moogle : ', '')));
ok(hs2 == 'Chaaange...job! Kupopopooo!', 'a letter the host ate: our copy [' .. tostring(hs2) .. ']');
Chat.clear();
local _, hs3 = Chat.talk_fix('Moogle', 'Is my assistance reaching you, Master? kupo!1');
ok(hs3 == 'Is my assistance reaching you, Master? kupo!', 'no copy of ours: the stray end taken off [' .. tostring(hs3) .. ']');
local _, hs4 = Chat.talk_fix('Guard', 'Come back at 11');
ok(hs4 == 'Come back at 11', 'a real end digit kept [' .. tostring(hs4) .. ']');
print(('check_text_codes: %d checks, %d failed'):format(n, bad));
os.exit(bad == 0 and 0 or 1);
