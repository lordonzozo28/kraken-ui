--[[ xi_text.lua (r17m): the one text conversion of Full UI. Game text is Shift-JIS (Windows code page 932) with
FFXI's own codes (0x1E/0x1F colours, 0x7F controls, 0xEF element icons and { } braces, 0xFD auto-translate phrases);
ImGui draws UTF-8. Every string Full UI draws goes through here (K.text / K.tw call T.u8 as the net), and the sources
that read game text call T.game at the source (chat lines, resource names, party / entity names, the game's menus).

    local T = require('xi_text')
    T.game(s)    game text to UTF-8: codes out, auto-translate phrases as {phrase}, Shift-JIS converted; text that is
                 already UTF-8 (and not Shift-JIS) or plain ASCII comes back as it is (idempotent). Never fails: a
                 byte that cannot be read becomes U+FFFD.
    T.u8(s)      the draw net: ASCII and valid UTF-8 as they are, anything else through T.game. Cached.
    T.valid_utf8(s), T.valid_sjis(s)
    T.to_game(s) UTF-8 to the game's Shift-JIS for a command (the host's converter; emoji as '?')
    T.cut(s, n)  s cut to at most n bytes at a character boundary (never half a character)
    T.chars(s)   the UTF-8 characters of s, an array

The conversion itself is the host's (xi.sjis_to_utf8: res.c's CP932 table, the same on every host); the previews have
no host, so a Lua copy of the single-byte rules and a small table stand in there (T.sim_sjis). ]]
local T = {};

local byte, char, sub, concat = string.byte, string.char, string.sub, table.concat

-- a valid UTF-8 string (no overlong forms, no surrogates, nothing past U+10FFFF)
function T.valid_utf8(s)
    local i, n = 1, #s;
    while (i <= n) do
        local c = byte(s, i);
        if (c < 0x80) then i = i + 1;
        else
            local k, lo;
            if (c >= 0xC2 and c <= 0xDF) then k = 1;
            elseif (c >= 0xE0 and c <= 0xEF) then k = 2;
            elseif (c >= 0xF0 and c <= 0xF4) then k = 3;
            else return false; end
            if (i + k > n) then return false; end
            local c2 = byte(s, i + 1);
            if (c2 < 0x80 or c2 > 0xBF) then return false; end
            if (c == 0xE0 and c2 < 0xA0) or (c == 0xED and c2 > 0x9F) or (c == 0xF0 and c2 < 0x90) or (c == 0xF4 and c2 > 0x8F) then return false; end
            for j = 2, k do local cj = byte(s, i + j); if (cj < 0x80 or cj > 0xBF) then return false; end end
            i = i + k + 1;
        end
    end
    return true;
end

-- a string the game could have written: every high byte a Shift-JIS lead with its trail, a half-width kana, or one of
-- FFXI's codes (0xEF xx, 0xFD .. 0xFD)
function T.valid_sjis(s)
    local i, n = 1, #s;
    while (i <= n) do
        local c = byte(s, i);
        if (c < 0x80) then i = i + 1;
        elseif (c >= 0xA1 and c <= 0xDF) then i = i + 1;
        elseif (c == 0xFD and i + 5 <= n and byte(s, i + 5) == 0xFD) then i = i + 6;
        elseif ((c >= 0x81 and c <= 0x9F) or (c >= 0xE0 and c <= 0xFC)) then
            local t = byte(s, i + 1);
            if (t == nil or t < 0x40 or t == 0x7F or t > 0xFC) then return false; end
            i = i + 2;
        else return false; end
    end
    return true;
end

local function has_high(s) return s:find('[\128-\255]') ~= nil; end
local function has_codes(s) return s:find('[%z\1-\8\11-\31\127]') ~= nil; end

-- (previews: no host) the rules the host's converter has for single bytes and codes, and a few common characters
T.SIM = {
    ['\129\64'] = '\227\128\128', ['\129\65'] = '\227\128\129', ['\129\66'] = '\227\128\130',   -- 　、。
    ['\129\103'] = '\226\128\156', ['\129\104'] = '\226\128\157',   -- “ ” (r17n2: the game's brackets 0x87B2 / 0x87B3)
    ['\129\91'] = '\227\131\188', ['\129\117'] = '\227\128\140', ['\129\118'] = '\227\128\141',   -- ー「」
};
T.ELEMENTS = { 'Fire', 'Ice', 'Wind', 'Earth', 'Lightning', 'Water', 'Light', 'Dark' };   -- (res.c g_elements, EF 1F..26)
local function sim_sjis(s)
    local out, i, n = {}, 1, #s;
    while (i <= n) do
        local c = byte(s, i);
        if (c == 0x1E or c == 0x1F or c == 0x7F) then i = i + 2;
        elseif (c == 0xEF and (byte(s, i + 1) == 0x27 or byte(s, i + 1) == 0x28)) then out[#out + 1] = (byte(s, i + 1) == 0x27) and '{' or '}'; i = i + 2;
        elseif (c == 0xEF and (byte(s, i + 1) or 0) >= 0x1F and (byte(s, i + 1) or 0) <= 0x26) then   -- (r17o) element icons: res.c's names
            out[#out + 1] = T.ELEMENTS[byte(s, i + 1) - 0x1E]; i = i + 2;
        elseif (c == 0xFD and i + 5 <= n and byte(s, i + 5) == 0xFD) then out[#out + 1] = '{?}'; i = i + 6;
        elseif (c == 0x07 or c == 0x0A) then out[#out + 1] = '\n'; i = i + 1;
        elseif (c < 0x20 and c ~= 0x09) then i = i + 1;
        elseif (c < 0x80) then out[#out + 1] = char(c); i = i + 1;
        elseif (c >= 0xA1 and c <= 0xDF) then   -- half-width kana: U+FF61 + (c - 0xA1)
            local cp = 0xFF61 + (c - 0xA1);
            out[#out + 1] = char(0xE0 + math.floor(cp / 4096), 0x80 + math.floor(cp / 64) % 64, 0x80 + cp % 64); i = i + 1;
        elseif (((c >= 0x81 and c <= 0x9F) or (c >= 0xE0 and c <= 0xFC)) and i < n) then
            local pair = sub(s, i, i + 1);
            local hira = (c == 0x82 and byte(s, i + 1) >= 0x9F and byte(s, i + 1) <= 0xF1) and (0x3041 + byte(s, i + 1) - 0x9F) or nil;
            local kata = (c == 0x83 and byte(s, i + 1) >= 0x40 and byte(s, i + 1) <= 0x96) and (0x30A1 + byte(s, i + 1) - 0x40 - ((byte(s, i + 1) > 0x7F) and 1 or 0)) or nil;
            local cp = hira or kata;
            if (T.SIM[pair]) then out[#out + 1] = T.SIM[pair];
            elseif (cp) then out[#out + 1] = char(0xE0 + math.floor(cp / 4096), 0x80 + math.floor(cp / 64) % 64, 0x80 + cp % 64);
            else out[#out + 1] = '\239\191\189'; end
            i = i + 2;
        else out[#out + 1] = '\239\191\189'; i = i + 1; end
    end
    return concat(out);
end
T.sim_sjis = sim_sjis;

-- bytes that are not UTF-8 as U+FFFD (the last resort: the result is always valid UTF-8)
local function repair(s)
    if (T.valid_utf8(s)) then return s; end
    local out, i, n = {}, 1, #s;
    while (i <= n) do
        local c = byte(s, i);
        local k = (c < 0x80) and 0 or (c >= 0xC2 and c <= 0xDF) and 1 or (c >= 0xE0 and c <= 0xEF) and 2 or (c >= 0xF0 and c <= 0xF4) and 3 or -1;
        if (k >= 0 and T.valid_utf8(sub(s, i, i + k))) then out[#out + 1] = sub(s, i, i + k); i = i + k + 1;
        else out[#out + 1] = '\239\191\189'; i = i + 1; end
    end
    return concat(out);
end
T.repair = repair;

-- (r17n2, Onzozo: "There is a 1 at the end of every thing") FFXI's control sequences, each removed WHOLE (the lead byte and
-- its parameter) before the host's converter sees the line. r17m handed lines to res.c's res_utf8, which takes 0x7F as a
-- three-byte dialog code and only when three bytes remain: the chat line's last two bytes 0x7F 0x31 lost the 0x7F and kept
-- "1"; and 0x1E / 0x1F were dropped alone, their parameter (0x88, 0x8D...) then read as a Shift-JIS lead with the next
-- letter ("Executing" -> "\239\191\189xecuting", "Chaaange" -> a kanji + "haaange"). The table (lengths in bytes; source):
--   0x1E xx   colour (01 normal, 02 item, 08 objective...)       2   phone tape 2026-12-09 (90 "uses a <1E 02>popper<1E 01>")
--   0x1F xx   colour of the whole line (88, 8D, A1...)             2   phone tape (136 "<1F 88>Executing logout"); r17l Chat.clean
--   0x7F xx   control: 0x7F 0x31 ends a chat / dialog line         2   phone tape (every line ends <7F>1); r17l Chat.clean
--   0x07      line break (the game's \n)                           1   phone tape (127 "...<07><81 A8>Floazel receives")
--   0x0A 0x0D line break                                           1   r17l Chat.clean
--   0xEF xx   element icon (1F-26) / auto-translate brace (27, 28) 2   res.c (host's converter, kept: it expands them)
--   0xFD ... 0xFD auto-translate phrase, 6 bytes                    6   res.c (host's converter, kept: phrase as {text})
--   0x87 0xB2 / 0x87 0xB3 the game's own open / close bracket      2   phone tape (121 "<87 B2>...<87 B3>", Records of
--             Eminence); not in CP932 (U+FFFD from res.c): shown as the quotes U+201C / U+201D (CP932 0x8167 / 0x8168)
--   0x81 0x40 the full-width space (CP932)                         2   CP932: kept, res.c gives U+3000
-- Shift-JIS pairs are stepped over whole (a trail byte is 0x40-0xFC, never 0x7F nor a code byte), so a code is never
-- found inside a character. Other C0 bytes but tab: dropped alone (no parameter known).
local function codes_out(s)
    if (not s:find('[\7\10\13\30\31\127\135]')) then return s; end
    local out, i, n = {}, 1, #s;
    while (i <= n) do
        local c = byte(s, i);
        if (c == 0x1E or c == 0x1F or c == 0x7F) then i = i + 2;
        elseif (c == 0x07 or c == 0x0A or c == 0x0D) then out[#out + 1] = '\n'; i = i + 1;
        elseif (c == 0x87 and (byte(s, i + 1) == 0xB2 or byte(s, i + 1) == 0xB3)) then
            out[#out + 1] = (byte(s, i + 1) == 0xB2) and '\129\103' or '\129\104'; i = i + 2;   -- CP932 0x8167 / 0x8168
        elseif (c == 0xFD) then   -- an auto-translate phrase: to the host whole (6 bytes), or the byte alone
            local e = (i + 5 <= n and byte(s, i + 5) == 0xFD) and i + 5 or i;
            out[#out + 1] = sub(s, i, e); i = e + 1;
        elseif (((c >= 0x81 and c <= 0x9F) or (c >= 0xE0 and c <= 0xFC)) and i < n) then out[#out + 1] = sub(s, i, i + 1); i = i + 2;
        else out[#out + 1] = char(c); i = i + 1; end
    end
    return concat(out);
end
T.codes_out = codes_out;

local function convert(s)
    s = codes_out(s);
    local x = rawget(_G, 'xi');
    if (x and x.sjis_to_utf8) then
        local ok, r = pcall(x.sjis_to_utf8, s, 0);   -- flags 0: codes dropped, phrases expanded, unknown pairs U+FFFD
        if (ok and type(r) == 'string') then return repair(r); end
    end
    return repair(sim_sjis(s));
end

-- FFXI's codes out of text that is already UTF-8 (colours 0x1E/0x1F xx, controls 0x7F xx, other C0 bytes but tab)
local function strip_codes(s)
    s = s:gsub('[\30\31\127].', ''):gsub('[\7\10]', '\n'):gsub('[%z\1-\8\11-\31]', '');
    return s;
end
-- game text to UTF-8 (see the head). Plain ASCII without codes: as it is. Valid UTF-8 is taken as UTF-8 (already
-- converted, so T.game(T.game(s)) == T.game(s)): Shift-JIS almost never reads as UTF-8, its common leads 0x81-0x9F
-- being UTF-8 continuation bytes; Japanese UTF-8 on the other hand often reads as Shift-JIS.
function T.game(s)
    if (type(s) ~= 'string') then s = tostring(s or ''); end
    if (not has_high(s)) then
        if (not has_codes(s)) then return s; end
        return convert(s);
    end
    if (T.valid_utf8(s)) then return has_codes(s) and strip_codes(s) or s; end
    return convert(s);
end

-- the draw net: ASCII (codes and all, the band's own strings never change) and valid UTF-8 as they are
local cache, ncache = {}, 0;
function T.u8(s)
    if (type(s) ~= 'string') then s = tostring(s or ''); end
    if (not has_high(s)) then return s; end
    local r = cache[s];
    if (r) then return r; end
    if (T.valid_utf8(s)) then r = s; else r = convert(s); end
    ncache = ncache + 1;
    if (ncache > 2000) then cache = {}; ncache = 0; end
    cache[s] = r;
    return r;
end

-- Full UI's UTF-8 back to the game's Shift-JIS for a command (G.cmd: "/item "<name>" <me>", a tell typed in a page): the
-- host's one converter (an emoji as '?'). ASCII as it is; text that is not UTF-8 is taken as the game's already.
function T.to_game(s)
    if (type(s) ~= 'string' or not has_high(s) or not T.valid_utf8(s)) then return s; end
    local x = rawget(_G, 'xi');
    if (x and x.utf8_to_sjis) then
        local ok, r = pcall(x.utf8_to_sjis, s);
        if (ok and type(r) == 'string') then return r; end
    end
    return s;
end

-- s cut to at most n bytes, never inside a UTF-8 character
function T.cut(s, n)
    s = tostring(s or '');
    if (#s <= n) then return s; end
    local k = n;
    while (k > 0 and byte(s, k + 1) and byte(s, k + 1) >= 0x80 and byte(s, k + 1) < 0xC0) do k = k - 1; end
    return sub(s, 1, k);
end

function T.chars(s)
    local out = {};
    for ch in tostring(s or ''):gmatch('[%z\1-\127\194-\244][\128-\191]*') do out[#out + 1] = ch; end
    return out;
end

return T;
