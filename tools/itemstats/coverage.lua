-- coverage.lua: how much of the game's equipment text xi_item_info's parser reads, over every equippable item of the
-- client (an export made by tools/itemstats/export.lua through the host's own res.c: see that file).
--   luajit tools/itemstats/coverage.lua kraken-ui/ashita <items.lua> [show=<n>]
-- Counts: "full" every line read as stats (a pet's apart); "cond" the stats read and the rest conditional lines shown as
-- text (latent effects, sets, enchantments ...: never totalled); "text" at least one piece shown as plain text unread;
-- "empty" no description. Prints a few unread pieces of each kind and the most common unread ones.
local STAGE, FILE = arg[1], arg[2];
local SHOW = tonumber((arg[3] or ''):match('show=(%d+)') or '') or 0;
package.path = STAGE .. '/addons/libs/?.lua;' .. package.path;
local I = require('xi_item_info');
local items = dofile(FILE);
local n, full, cond, text, empty, stats = 0, 0, 0, 0, 0, 0;
local lines, lines_ok = 0, 0;
local unread, shown = {}, 0;
local ids = {};
for id in pairs(items) do ids[#ids + 1] = id; end
table.sort(ids);
for _, id in ipairs(ids) do
    local r = items[id];
    n = n + 1;
    local it = { Description = { [0] = r.d, r.d }, Type = r.type, Level = r.lv, Jobs = r.jobs };
    local p = I.parse(I.desc(it));
    lines, lines_ok = lines + p.n_lines, lines_ok + p.n_ok;
    stats = stats + #p.stats;
    if (p.n_lines == 0) then empty = empty + 1;
    elseif (#p.text > 0) then
        text = text + 1;
        for _, t in ipairs(p.text) do
            local k = t:gsub('%d+', '#');
            unread[k] = (unread[k] or 0) + 1;
        end
        if (shown < SHOW) then shown = shown + 1; print(id, r.n, '| ' .. table.concat(p.text, ' | ')); end
    elseif (#p.cond > 0) then cond = cond + 1;
    else full = full + 1; end
end
local function pc(x, t) return ('%d (%.1f%%)'):format(x, 100 * x / math.max(1, t)); end
print(('equippable items: %d'):format(n));
print(('  every line read as stats:              %s'):format(pc(full, n)));
print(('  stats read, conditional lines as text: %s'):format(pc(cond, n)));
print(('  some text not read (shown as is):      %s'):format(pc(text, n)));
print(('  no description:                        %s'):format(pc(empty, n)));
print(('  fully understood (full + cond, of those with text): %s'):format(pc(full + cond, n - empty)));
print(('lines: %d, read whole or conditional-free: %s; stats read: %d'):format(lines, pc(lines_ok, lines), stats));
local top = {};
for k, c in pairs(unread) do top[#top + 1] = { k, c }; end
table.sort(top, function (a, b) return a[2] > b[2]; end);
print('most common unread pieces:');
for i = 1, math.min(25, #top) do print(('  %5d  %s'):format(top[i][2], top[i][1])); end
