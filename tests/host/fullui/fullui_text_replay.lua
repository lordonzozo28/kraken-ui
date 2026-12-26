-- fullui_text_replay.lua (fullui-model): a "model:" line of fullui.log (host/fullui_text.h fut_record) replayed into the
-- router as the gallery does (R.sim): it loads, it has the contract's shape, the router routes it.
--   build/luajit tests/fullui_text_replay.lua build/fullui_text_record.txt
package.path = 'stage/ashita/addons/libs/?.lua;' .. package.path;
local R = require('xi_ui_router');
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; print('FAIL ' .. what); end end

local windows = {};
for line in io.lines(arg[1] or 'build/fullui_text_record.txt') do
    local rec = line:match(' model: ({.*})$');
    if (rec) then
        local f = load('return ' .. rec);
        ok(f ~= nil, 'the record loads');
        if (f) then windows[#windows + 1] = f(); end
    end
end
ok(#windows == 1, 'one model recorded');
local w = windows[1] or {};
ok(type(w.name) == 'string' and type(w.n) == 'number' and type(w.items) == 'table' and type(w.texts) == 'table', 'the shape');
ok(w.scroll == nil and w.value == nil and w.input == nil, 'scroll, value, input nil (not read)');
for _, it in ipairs(w.items or {}) do
    ok(type(it.item) == 'number' and type(it.x0) == 'number' and type(it.y1) == 'number' and type(it.grey) == 'boolean', 'an item\'s fields');
end
ok(w.items[1].text == 'Hi-Potion', 'item 1 text');
ok(w.items[2].text and w.items[2].text:find('\239\191\189', 1, true) ~= nil, 'item 2 carries U+FFFD');
ok(w.items[3].text == nil, 'item 3: no letters, text nil');
ok(w.items[4].grey == true, 'item 4 grey');
ok(w.texts[1] and w.texts[1].s == 'Delivery Box', 'the title in texts');

R.sim = windows;
local m = R.model();
ok(m == windows, 'R.model gives the replay');
local route = R.route(windows[1]);
ok(type(route) == 'table' and type(route.how) == 'string', 'the router routes it');
print(('%d checks, %d failed; route %s'):format(checks, bad, route and route.how or '?'));
os.exit(bad == 0 and 0 or 1);
