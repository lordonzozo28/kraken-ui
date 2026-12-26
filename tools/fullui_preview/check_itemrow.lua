-- (12-11l, Onzozo's mark on the Items list: "x1" written by a row that showed only a red circle-slash) every item row shows
-- its count, x1 included, right-aligned; the flags are worded tags (Rare / Ex / Aug) left of the count, never in its place.
--   build/luajit tools/fullui_preview/check_itemrow.lua
package.path = 'kraken-ui/ashita/addons/libs/?.lua;' .. package.path;
local fails, n = 0, 0;
local function check(ok, what) n = n + 1; if (not ok) then fails = fails + 1; print('FAIL ' .. what); end end
local function src(p) local h = io.open(p, 'rb'); local s = h:read('*a'); h:close(); return s; end
local bags = src('kraken-ui/ashita/addons/libs/xi_ui_bags.lua');
check(bags:find("local cnt = (o.trail_w == nil) and ('x' .. n) or '';", 1, true) ~= nil, 'drawn rows: the count always (x1 too)');
check(bags:find("trailing = 'x' .. (e.count or 1),", 1, true) ~= nil, 'native rows: the count always');
check(bags:find("K.text_c(dl, x, cy - ts * 0.5 - 1, tw, ts, c, f, 'bold');", 1, true) ~= nil, 'flags: worded tags');
check(not bags:find('count > 1) and', 1, true), 'bags: no count hidden at 1');
check(src('kraken-ui/ashita/addons/libs/xi_ui_trade.lua'):find("trailing = it.gil and fmt(it.count) or ('x' .. (it.count or 1)),", 1, true) ~= nil, 'trade rows: the count always');
check(not src('kraken-ui/ashita/addons/libs/xi_ui_aucpk.lua'):find('count > 1) and', 1, true), 'auction picker: no count hidden at 1');
-- drawn: a row with count 1 and Ex + Rare: the tags sit left of the count, and the count is drawn
local drawn = {};
local K = { C = { red = 'red', orange = 'orange', teal = 'teal' } };
K.tw = function (s, size) return #tostring(s) * size * 0.6; end
K.stroke = function () end
K.text_c = function (dl, x, y, w, size, col, s) drawn[#drawn + 1] = { x = x, s = s }; end
local fn = loadstring(bags:match('(local function draw_flags%(dl, e, rx, cy, size%).-\nend)\n') .. '\nreturn draw_flags');
check(fn ~= nil, 'draw_flags found');
if (fn) then
    local Bags = { FLAG_KEY = { Rare = 'orange', Ex = 'red', Aug = 'teal' } };
    Bags.flags = function (e) local t = {}; if (e.rare) then t[#t + 1] = 'Rare'; end if (e.ex) then t[#t + 1] = 'Ex'; end return t; end
    setfenv(fn, setmetatable({ K = K, Bags = Bags }, { __index = _G }));
    local df = fn();
    local rx = 300;
    local used = df(nil, { rare = true, ex = true }, rx, 20, 9);
    check(#drawn == 2 and drawn[1].s == 'Ex' and drawn[2].s == 'Rare', 'both tags worded');
    for _, d in ipairs(drawn) do check(d.x + 1 < rx, d.s .. ' left of the count'); end
    check(used > 0, 'width used');
end
print(('check_itemrow: %d checks, %d failed'):format(n, fails));
os.exit(fails == 0 and 0 or 1);
