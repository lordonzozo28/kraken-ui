-- (r17o) equipment stats and compare: xi_item_info's reading of the game's item text and the item's extra bytes.
--   build/luajit tools/fullui_preview/check_compare.lua [kraken-ui/ashita] [items export]
-- 1. The stat parser: the shapes the game writes (DEF:12, STR+5, Haste+3%, "Subtle Blow"+5, Parrying skill +3,
--    DMG:+5, Spell interruption rate down 10%), a pet's lines apart (Pet:, and the lines under it), conditions shown and
--    never totalled (Latent effect:, Unity Ranking:, While asleep:), sentences kept as text (never guessed into a stat).
-- 2. The differences: signs, a stat only one has, the same stat twice in one item added.
-- 3. Augments: the extra bytes decoded (system 1), an id the table lacks shown as its number, not augmented -> nil.
-- 4. Who wears it: level and job, the "Lv.74 WAR MNK" line, All Jobs. Text: Shift-JIS through xi_text, the wave dash.
-- 5. With an export (tools/itemstats/export.lua), the coverage numbers over every equippable item (printed only).
local STAGE = arg[1] or 'kraken-ui/ashita';
package.path = STAGE .. '/addons/libs/?.lua;' .. package.path;
package.preload.imgui = function ()
    return setmetatable({}, { __index = function () return function () return 0, 0; end; end });
end
local fails, n = 0, 0;
local function check(ok, what) n = n + 1; if (not ok) then fails = fails + 1; print('FAIL ' .. what); end end
local function eq(got, want, what) check(got == want, what .. (got == want and '' or (': got ' .. ('%q'):format(tostring(got)) .. ' want ' .. ('%q'):format(tostring(want))))); end

local I = require('xi_item_info');
local function stats(lines, opts)
    local p = I.parse(lines, opts);
    local t = {};
    for _, s in ipairs(p.stats) do t[#t + 1] = (s.scope and (s.scope .. ': ') or '') .. s.name .. '=' .. s.v .. (s.pct and '%' or ''); end
    return table.concat(t, ' | '), p;
end

-- 1. the parser
eq(stats({ 'DEF:4 STR+3 Accuracy+5', '"Store TP"+1' }), 'DEF=4 | STR=3 | Accuracy=5 | "Store TP"=1', 'plain stats');
eq(stats({ 'Haste+1% "Subtle Blow"+5' }), 'Haste=1% | "Subtle Blow"=5', 'percent and a quoted name');
eq(stats({ 'Parrying skill +3 Evasion-5' }), 'Parrying skill=3 | Evasion=-5', 'a value as its own word, a minus');
eq(stats({ 'DMG:+5 Delay:-10' }), 'DMG=5 | Delay=-10', 'DMG:+5');
eq(stats({ 'DMG:45 Delay:240' }), 'DMG=45 | Delay=240', 'DMG:45');
eq(stats({ 'Spell interruption rate down 10%' }), 'Spell interruption rate down=10%', 'a direction word');
eq(stats({ 'Dark-10 Accuracy+10' }), 'Dark=-10 | Accuracy=10', 'an element (its icon named by the host)');
do
    local s, p = stats({ 'DEF:10 Accuracy+5', 'Pet: Accuracy+20', 'Ranged Accuracy+20', 'Magic Accuracy+20' });
    eq(s, 'DEF=10 | Accuracy=5 | Pet: Accuracy=20 | Pet: Ranged Accuracy=20 | Pet: Magic Accuracy=20', 'a pet\'s lines (and the lines under them) apart');
    eq(#p.text + #p.cond, 0, 'a pet\'s lines read whole');
end
do
    local s, p = stats({ 'DEF:5 MP+10', 'Latent effect: Adds "Refresh" effect' });
    eq(s, 'DEF=5 | MP=10', 'a latent effect is not totalled');
    eq(p.cond[1], 'Latent effect: Adds "Refresh" effect', 'the latent line shown as written');
end
do
    local s, p = stats({ 'DEF:10 VIT+8', 'Unity Ranking: Accuracy+1~5' });
    eq(s, 'DEF=10 | VIT=8', 'Unity Ranking not totalled');
    eq(p.cond[1], 'Unity Ranking: Accuracy+1~5', 'its line kept');
end
do
    local s, p = stats({ 'DEX+1 Lightning+3', 'While asleep: "Regain"+25' });
    eq(s, 'DEX=1 | Lightning=3', 'While asleep: not totalled');
    eq(#p.cond, 1, 'While asleep: shown');
end
do
    local s, p = stats({ 'Enhances "Fast Cast" effect Enmity-3' });
    eq(s, 'Enmity=-3', 'a sentence before a stat: the stat');
    eq(p.text[1], 'Enhances "Fast Cast" effect', 'the sentence kept as text');
end
do
    local s, p = stats({ 'Converts 3% of damage taken to MP', 'Increases attack and Haste+5' });
    eq(s, '', 'sentences are never guessed into stats');
    eq(#p.text, 2, 'both shown as written');
end
do
    local s, p = stats({ 'Potency of "Cure" effect', 'received +10%' });
    eq(s, '', 'a stat broken over two lines is not guessed');
    eq(#p.text, 2, 'its two lines shown');
end
eq(stats({ '\227\131\152\227\130\164\227\130\185\227\131\136+1% \227\131\162\227\130\175\227\130\183\227\131\163+5' }),
    '\227\131\152\227\130\164\227\130\185\227\131\136=1% | \227\131\162\227\130\175\227\130\183\227\131\163=5', 'Japanese stat names');
eq(stats({ '\227\131\154\227\131\131\227\131\136:\232\162\171\227\131\128\227\131\161\227\131\188\227\130\184-2%' }), 'Pet: \232\162\171\227\131\128\227\131\161\227\131\188\227\130\184=-2%', 'the Japanese Pet:');

-- 2. the differences
do
    local a = I.parse({ 'DEF:4 STR+3', 'STR+2 Haste+1%' });
    local b = I.parse({ 'DEF:10 Accuracy+5', 'Haste+1' });
    local rows = I.diff(a, b);
    local t = {};
    for _, r in ipairs(rows) do t[#t + 1] = r.label .. ' ' .. I.fmt(r.d, r.pct) .. (r.only and (' only ' .. r.only) or ''); end
    eq(table.concat(t, ', '), 'DEF -6, STR +5 only a, Haste +1% only a, Accuracy -5 only b, Haste -1 only b', 'the difference rows (Haste% and Haste apart)');
end

-- 3. augments
do
    local G = require('xi_ui_game');
    local it = { Type = 5 };
    local x = string.char(2, 0, 0x00, 0x02 + 2 * 8, 0x8E, 2 * 8, 0x60, 4 * 8, 0x61, 3 * 8, 0, 0) .. ('\0'):rep(16);
    local a = I.augments(it, x);
    eq(a and table.concat(a, ', '), 'STR+3, "Store TP"+3, Pet: Accuracy+5, Pet: Rng. Acc.+5, Pet: Attack+4, Pet: Rng.Atk.+4', 'system 1 decoded');
    local u = I.augments(it, string.char(2, 0, 0xFE, 0x07 + 8, 0, 0, 0, 0, 0, 0, 0, 0));
    check(u and u[1] and u[1]:find('value', 1, true) ~= nil or (u and u[1] and u[1] ~= ''), 'an id at the table\'s edge: shown, never dropped (' .. tostring(u and u[1]) .. ')');
    eq(I.augments(it, ('\0'):rep(28)), nil, 'not augmented: nil');
    eq(I.augments(it, string.char(1, 5) .. ('\0'):rep(26)), nil, 'enchanted (charges), not augmented: nil');
    eq(I.augments({ Type = 7 }, x), nil, 'not gear: nil');
    local tb = {}; for i = 0, 27 do tb[i] = x:byte(i + 1); end
    eq(table.concat(I.augments(it, tb) or {}, ', '), table.concat(a or {}, ', '), 'Ashita\'s byte array read the same');
    local tr = I.augments(it, string.char(2, 64, 0x00, 0x02 + 2 * 8, 0, 0, 0, 0, 0, 0, 0x34, 0x92));
    eq(tr and tr[#tr], 'Trial 4660 (complete)', 'a trial number');
    check(G ~= nil, 'xi_ui_game loads');
end

-- 4. who wears it, the text
do
    local it = { Level = 74, Jobs = 0x4F2A44 };
    eq(I.jobs_text(it), 'Lv.74 MNK THF BST RNG NIN BLU COR PUP DNC RUN', 'the level and jobs line');
    eq(I.jobs_text({ Level = 1, Jobs = 0x7FFFFE }), 'Lv.1 All Jobs', 'All Jobs');
    eq(I.wear(it, 9, 75), true, 'BST 75 wears a Lv.74 BST item');
    local ok, why = I.wear(it, 9, 70);
    eq(why, 'Needs Lv.74 (BST is 70)', 'too low a level');
    ok, why = I.wear({ Level = 50, Jobs = 0x180 }, 9, 75);
    eq(why, 'Not for BST', 'not for the job');
    local d = I.desc({ Description = { [0] = 'x', 'Unity Ranking: Accuracy+1\129`5\nEnmity+9\n.' } });
    eq(table.concat(d, '|'), 'Unity Ranking: Accuracy+1~5|Enmity+9', 'Shift-JIS wave dash, lines, a "." line dropped');
    eq(#I.desc({ Description = { [0] = '.', '.' } }), 0, 'a "." placeholder: no text');
    eq(I.summary({ Description = { [0] = '', '\227\131\152\227\130\164\227\130\185\227\131\136+1%' } }, 5), '\227\131\152', 'the summary cut at a character');
    local j = I.desc({ Description = { [0] = '', '\131w\131C\131X\131g+1% \131\130\131N\131V\131\131+5' } });
    eq(j[1], '\227\131\152\227\130\164\227\130\185\227\131\136+1% \227\131\162\227\130\175\227\130\183\227\131\163+5', 'Shift-JIS text through xi_text');
    eq(I.desc({ Description = { [0] = '', '\239&-10 Accuracy+10' } })[1], 'Dark-10 Accuracy+10', 'an element icon named as the host does');
end

-- 5. coverage over an export, when there is one
local EXP = arg[2] or os.getenv('ITEM_EXPORT');
if (EXP) then
    local ok, items = pcall(dofile, EXP);
    if (ok and type(items) == 'table') then
        local full, cond, text, empty, all = 0, 0, 0, 0, 0;
        for _, r in pairs(items) do
            all = all + 1;
            local p = I.parse(I.desc({ Description = { [0] = r.d, r.d } }));
            if (p.n_lines == 0) then empty = empty + 1; elseif (#p.text > 0) then text = text + 1; elseif (#p.cond > 0) then cond = cond + 1; else full = full + 1; end
        end
        print(('coverage: %d equippable items: %d every line read, %d read with conditional lines shown, %d with text not read, %d no description'):format(all, full, cond, text, empty));
    end
end

-- the touched files load
for _, f in ipairs({ 'xi_item_info', 'xi_augment_data', 'xi_ui_compare', 'xi_ui_equip', 'xi_ui_bags', 'xi_ui_gearbuilder' }) do
    local okf, e = loadfile(STAGE .. '/addons/libs/' .. f .. '.lua');
    check(okf ~= nil, f .. ' loads: ' .. tostring(e));
end
print(('check_compare: %d checks, %d failed'):format(n, fails));
os.exit(fails == 0 and 0 or 1);
