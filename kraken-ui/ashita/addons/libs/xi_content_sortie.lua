--[[ xi_content_sortie.lua (fullui-sortie): Sortie for the content layer (xi_content). Data only: what the framework and
the content page need to run Sortie from Full UI.

Facts from BG-Wiki's Sortie page (read 2026-12-08; the objectives in our own short words, not the wiki's text) and
the chat lines of vana-client's content tracker (github.com/lenonk/vana-client, MIT). Nothing here is a place in the
world: the guide's grid squares are hints, drawn as a square on the map, and every pin on the map is a place the
radar saw (xi_content's landmarks).

GUESS marks what one live visit must confirm:
  - the zone id (133) and the area's name "Outer Ra'Kaznar [U2]"
  - the temporary items' spelling ("Ra'Kaznar key #A" or "Ra'Kaznar Key A": both read the same, xi_content.norm)
  - the key item names of the plate (case aside)
  - which of the area's maps is the ground floor (taken as the map you are on in your first two minutes) --]]
local S = {
    id = 'sortie', title = 'Sortie', short = 'Sortie', glyph = 'flag',
    zones = { 133 },                                    -- GUESS (SortieBuddy's settings key the area by 133)
    zone_names = { "Outer Ra'Kaznar [U2]" },            -- GUESS
    limit = 3600,                                       -- one hour, no extensions
    lockout = 20 * 3600,                                -- the Dull plate recharges in 20 hours from entry
    party = { 1, 6 },
    currency = { name = 'Gallimaufry', short = 'G', line = '^(.-) received (%d+) gallimaufry for a total of (%d+)%.' },
    report = '#(%u) treasure coffer status report: (%d+)/(%d+) #%?: (%d+)/(%d+)%.',
    exit = { item_pat = 'obsid' },                      -- the Obsidian Wing (in bag 3 as "Obsid. Wing")
    entry = {
        area = 'Kamihr Drifts',
        where = 'Bivouac #4, Kamihr Drifts',
        target = '^Diaphanous Transposer',
        ki_ready = "Shiny Ra'Kaznarian plate",          -- GUESS (case aside)
        ki_wait = "Dull Ra'Kaznarian plate",
        steps = {
            { 'A party of 1 to 6', 'Trusts fill the places empty as you enter' },
            { 'A Shiny plate each', 'It recharges 20 h after the last entry' },
            { 'Bivouac #4, Kamihr Drifts', 'The Diaphanous Transposer is there' },
            { 'Target it and talk', 'Target Transposer below, then Talk' },
        },
    },
};

-- the sectors: the floor, the foes (their family word), the minor and the major NM
S.sectors = {
    { key = 'A', floor = 'ground',   foe = 'Abject',      minor = 'Abject Obdella',        major = 'Ghatjot' },
    { key = 'B', floor = 'ground',   foe = 'Biune',       minor = 'Biune Porxie',          major = 'Leshonn' },
    { key = 'C', floor = 'ground',   foe = 'Cachaemic',   minor = 'Cachaemic Bhoot',       major = 'Skomora' },
    { key = 'D', floor = 'ground',   foe = 'Demisang',    minor = 'Demisang Deleterious',  major = 'Degei' },
    { key = 'E', floor = 'basement', foe = 'Esurient',    minor = 'Esurient Botulus',      major = 'Dhartok' },
    { key = 'F', floor = 'basement', foe = 'Fetid',       minor = 'Fetid Ixion',           major = 'Gartell' },
    { key = 'G', floor = 'basement', foe = 'Gyvewrapped', minor = 'Gyvewrapped Naraka',    major = 'Triboulex' },
    { key = 'H', floor = 'basement', foe = 'Haughty',     minor = 'Haughty Tulittia',      major = 'Aita' },
};

-- the objectives: id, sector, kind (chest: a traversal item; casket / coffer / aurum: rewards), what to do, the item
-- that proves it (a pattern on xi_content.norm's name), and what it gives
local O = {};
-- (a long text: what is in brackets, or after ': ', goes under it as the note; the row's title stays one short line)
local function o(id, sector, kind, text, item, gives)
    local t, note = text:match('^(.-) %((.+)%)$');
    if (not t) then t, note = text:match('^(.-): (.+)$'); end
    O[#O + 1] = { id = id, sector = sector, kind = kind, text = t or text, note = note, item = item, gives = gives };
end
-- A
o('A1', 'A', 'chest',  'Open any unlocked Gate #A',                                   '%f[%w]key a$',   'Key A');
o('A2', 'A', 'chest',  'Cast any spell next to Device #A (a Trust counts)',          '%f[%w]plate a$', 'Plate A');
o('A3', 'A', 'chest',  'Kill 3 Abject with a spell (the last hit; no DoT)',   '%f[%w]shard a$', 'Shard A');
o('A4', 'A', 'chest',  'Kill 3 more Abject foes the same way',                       '%f[%w]metal a$', 'Metal A');
o('A5', 'A', 'chest',  'Talk to Bitzer #A naked (no gear on)',                          '%f[%w]sheet a$', 'Sheet A');
o('Ac1','A', 'casket', 'Kill 5 Abject foes (not Obdella)');
o('Ac2','A', 'casket', '/heal between Gate #A1 and the leeches');
o('Ax', 'A', 'coffer', 'Kill Abject Obdella');
-- B
o('B1', 'B', 'chest',  'Open Gates #B1 to #B6 in order',                             '%f[%w]key b$',   'Key B');
o('B2', 'B', 'chest',  '/hurray at Device #B',                                       '%f[%w]plate b$', 'Plate B');
o('B3', 'B', 'chest',  'Weapon skill 5 Biune foes before they die',                  '%f[%w]shard b$', 'Shard B');
o('B4', 'B', 'chest',  'Weapon skill 5 more Biune foes',                             '%f[%w]metal b$', 'Metal B');
o('B5', 'B', 'chest',  'Walk to Bitzer #B (from the entrance, no Device warps)',      '%f[%w]sheet b$', 'Sheet B');
o('Bc1','B', 'casket', 'Kill 3 Biune fast (within about 30 s of pulling)');
o('Bc2','B', 'casket', 'Open any Locked Gate #B');
o('Bx', 'B', 'coffer', 'Kill Biune Porxie after the fast-kill casket');
-- C
o('C1', 'C', 'chest',  'Open Gate #C1 or #C2 first (before any kill in C)',          '%f[%w]key c$',   'Key C');
o('C2', 'C', 'chest',  'Kill a Cachaemic at Device #C (pull it there)',        '%f[%w]plate c$', 'Plate C');
o('C3', 'C', 'chest',  'Magic Burst 3 Cachaemic foes (before they die)',               '%f[%w]shard c$', 'Shard C');
o('C4', 'C', 'chest',  'Magic Burst 3 more Cachaemic foes',                          '%f[%w]metal c$', 'Metal C');
o('C5', 'C', 'chest',  'Materialize, then Bitzer #C (kill one first; the same player does both)', '%f[%w]sheet c$', 'Sheet C');
o('Cc1','C', 'casket', 'Kill 3 Cachaemic fast (within 15 s of pulling)');
o('Cc2','C', 'casket', 'Kill every Cachaemic foe');
o('Cx', 'C', 'coffer', 'Kill Cachaemic Bhoot in 5 min (the clock starts as you enter C)');
-- D
o('D1', 'D', 'chest',  'Open Gates #D1 and #D2 (within 2 min of each other)',          '%f[%w]key d$',   'Key D');
o('D2', 'D', 'chest',  'Drop your Obsidian Wing at Device #D (a new one comes at once)',     '%f[%w]plate d$', 'Plate D');
o('D3', 'D', 'chest',  '4-step skillchain on 3 Demisang (not as the kill)',   '%f[%w]shard d$', 'Shard D');
o('D4', 'D', 'chest',  'The same on 3 more Demisang foes',                           '%f[%w]metal d$', 'Metal D');
o('D5', 'D', 'chest',  'Bitzer #D after every Demisang (Deleterious not needed)',            '%f[%w]sheet d$', 'Sheet D');
o('Dc1','D', 'casket', 'Kill 6 Demisang foes of different jobs');
o('Dc2','D', 'casket', 'Demisang in job order: WAR MNK WHM BLM RDM THF');
o('Dx', 'D', 'coffer', 'Kill Demisang Deleterious, then any 3 Demisang');
o('ADau','A', 'aurum', 'All four minor NMs (Obdella, Porxie, Bhoot, Deleterious, and copies)');
-- E to H (the basement)
o('E1', 'E', 'chest',  'Kill Esurient Botulus (mostly weapon skills from behind)', '%f[%w]metal e$', 'Metal E');
o('Ec1','E', 'casket', 'Kill 12 Esurient (in the Bitzer\'s room)');
o('Ec2','E', 'casket', 'Kill 15 Esurient Flan (Bitzer repops count)');
o('Ex', 'E', 'coffer', 'Kill the 6 Naakuals (they come 5 min after entering E)');
o('F1', 'F', 'chest',  'Kill Fetid Ixion while its horn is broken',                   '%f[%w]metal f$', 'Metal F');
o('Fc1','F', 'casket', 'Talk to the Bitzer in 5/5 Empyrean (your job\'s, worn or lockstyled)');
o('Fc2','F', 'casket', 'Kill every Fetid Veela (Bitzer repops count)');
o('Fx', 'F', 'coffer', 'Kill the 6 Naakuals (they come when someone leaves F and returns)');
o('G1', 'G', 'chest',  'Kill Gyvewrapped Naraka',                                     '%f[%w]metal g$', 'Metal G');
o('Gc1','G', 'casket', 'Target the Bitzer 30 s (standing still within 6\')');
o('Gc2','G', 'casket', 'Kill 19 Gyvewrapped Dullahan');
o('Gx', 'G', 'coffer', 'Clear the split room, then the Naakuals (in order: Bztavian Rockfin Gabbrath Waktza Yggdreant Cehuetzi)');
o('H1', 'H', 'chest',  'Kill Haughty Tulittia (about half its HP from AoE splash)', '%f[%w]metal h$', 'Metal H');
o('Hc1','H', 'casket', 'Leave H and come back');
o('Hc2','H', 'casket', 'Kill every Haughty Paladin');
o('Hx', 'H', 'coffer', '8 Haughty jobs, then the Naakuals (A to Z: Bztavian Cehuetzi Gabbrath Rockfin Waktza Yggdreant)');
o('EHseal','E', 'chest', 'The Seal: the Gadget west of E\'s Flan room (the four basement minor NMs dead, all 4 Fragments held)', '%f[%w]seal$', 'Seal');
o('EHau', 'E', 'aurum', 'The basement list: 3 each Esurient Slime, Slug, Flan; 2 each of the 5 Fetid; 3 each Gyvewrapped Hound, Dullahan, Vampyr; 8 Haughty jobs');
S.objectives = O;

-- the basement's door: a Reive shuts it until the sector's coffer objective is done
S.reive = {
    E = 'After 5 min in E',
    F = 'When anyone leaves F and comes back',
    G = 'When the hounds and dullahans in its room are cleared',
    H = 'Kill a full party of Haughty in order: PLD DRK BST BRD RNG SAM NIN DRG',
};

-- what a temporary item is for (the Items tab's second line)
S.item_use = {
    { pat = '%f[%w]key %a$',    use = 'Opens that sector\'s Locked Gates (kept)' },
    { pat = '%f[%w]plate %a$',  use = 'Lets you use that Device: warps, Materialize (kept)' },
    { pat = '%f[%w]sheet %a$',  use = 'Lets you use that Bitzer: down to E to H (kept)' },
    { pat = '%f[%w]shard %a$',  use = 'Opens that Gadget\'s boss (used up when it dies)' },
    { pat = '%f[%w]metal %a$',  use = 'Guards against that boss\'s special moves' },
    { pat = '%f[%w]frag[%a]* %d$', use = 'One of four for the Seal and Aminon' },
    { pat = '%f[%w]seal$',      use = 'Guards against Aminon' },
    { pat = 'obsid',            use = 'Leaves Sortie now' },
};

-- landmarks the radar learns (their real place on the map) and what is shown on the pin
S.landmarks = {
    { pat = '^Diaphanous Device #?(%u)',  kind = 'device', label = 'Device %1' },
    { pat = '^Diaphanous Bitzer #?(%u)',  kind = 'bitzer', label = 'Bitzer %1' },
    { pat = '^Diaphanous Gadget #?(%u)',  kind = 'gadget', label = 'Gadget %1' },
    { pat = '^Diaphanous Gadget$',        kind = 'gadget', label = 'Gadget' },
    { pat = '^Diaphanous Transposer',     kind = 'exit',   label = 'Transposer' },
    { pat = 'Gate #?(%u%d)$',             kind = 'gate',   label = 'Gate %1' },
    { pat = '^Abject Obdella$',           kind = 'nm', roams = true },
    { pat = '^Biune Porxie$',             kind = 'nm', roams = true },
    { pat = '^Cachaemic Bhoot$',          kind = 'nm', roams = true },
    { pat = '^Demisang Deleterious$',     kind = 'nm', roams = true },
};

-- the guide's squares (BG-Wiki): hints, drawn as a square, never as a place
S.hints = {
    { grid = 'D-4',  floor = 'ground',   label = 'Gate #A', kind = 'gate' },
    { grid = 'F-2',  floor = 'ground',   label = 'Gate #A', kind = 'gate' },
    { grid = 'H-2',  floor = 'ground',   label = 'Gate #A', kind = 'gate' },
    { grid = 'J-8',  floor = 'ground',   label = 'Locked #B', kind = 'gate' },
    { grid = 'K-8',  floor = 'ground',   label = 'Locked #B', kind = 'gate' },
    { grid = 'M-8',  floor = 'ground',   label = 'Locked #B', kind = 'gate' },
    { grid = 'F-6',  floor = 'basement', label = 'Coffer E', kind = 'coffer' },
    { grid = 'G-6',  floor = 'basement', label = 'Coffer E', kind = 'coffer' },
    { grid = 'J-6',  floor = 'basement', label = 'Coffer F', kind = 'coffer' },
    { grid = 'J-10', floor = 'basement', label = 'Coffer G', kind = 'coffer' },
    { grid = 'F-10', floor = 'basement', label = 'Coffer H', kind = 'coffer' },
};

-- a pin done: a Device once its Plate was held, a Bitzer once its Sheet was (the basement's Bitzers: never)
function S.done_mark(run, name)
    local Ct = require('xi_content');
    local what, l = nil, nil;
    l = name:match('Device #?(%u)'); if (l) then what = 'plate ' .. l:lower(); end
    if (not what) then l = name:match('Bitzer #?([A-D])$'); if (l) then what = 'sheet ' .. l:lower(); end end
    if (not what) then return false; end
    for n in pairs(run.had or {}) do if (Ct.norm(n):find('%f[%w]' .. what .. '$')) then return true; end end
    return false;
end

-- more lines of its own (the framework reads the currency, the items, the clock and the report)
S.rules = {
    -- the report without the aurum half (some sectors' lines may end after the first count)
    { pat = '#(%u) treasure coffer status report: (%d+)/(%d+)%.$', fn = function (run, key, a, b) run.reports[key] = { tonumber(a), tonumber(b) }; end },
};
-- outside a run: the Ruspix's plate charge (its seconds), kept for the entry card
S.outside = {
    { pat = 'It currently has (%d+) seconds? remaining', fn = function (store, mod, n) store.ruspix = { s = tonumber(n), at = os.time() }; end },
};

-- the nearby list's names (the Now tab: tap to target)
S.near_pats = {
    { pat = '^Diaphanous Device',  kind = 'device' },
    { pat = '^Diaphanous Bitzer',  kind = 'bitzer' },
    { pat = '^Diaphanous Gadget',  kind = 'gadget' },
    { pat = 'Gate #',              kind = 'gate' },
    { pat = '^Abject Obdella$',    kind = 'nm' }, { pat = '^Biune Porxie$', kind = 'nm' },
    { pat = '^Cachaemic Bhoot$',   kind = 'nm' }, { pat = '^Demisang Deleterious$', kind = 'nm' },
    { pat = '^Esurient Botulus$',  kind = 'nm' }, { pat = '^Fetid Ixion$', kind = 'nm' },
    { pat = '^Gyvewrapped Naraka$', kind = 'nm' }, { pat = '^Haughty Tulittia$', kind = 'nm' },
};

-- the sector you are in, by the foes near you (their family word), else nil
function S.sector_here(Ct)
    local rad = (Ct.sim and Ct.sim.radar) or nil;
    if (rad == nil) then local okG, G = pcall(require, 'xi_ui_game'); if (okG and G.radar) then local ok, r = pcall(G.radar, 50); rad = ok and r or nil; end end
    if (type(rad) ~= 'table' or type(rad.list) ~= 'table') then return nil; end
    local votes = {};
    for _, e in ipairs(rad.list) do
        if (type(e) == 'table' and e.kind == 'mob' and type(e.name) == 'string') then
            local word = e.name:match('^(%a+)');
            for _, s in ipairs(S.sectors) do if (word == s.foe) then votes[s.key] = (votes[s.key] or 0) + 1; end end
        end
    end
    local best, bn = nil, 0;
    for k, n in pairs(votes) do if (n > bn) then best, bn = k, n; end end
    return best;
end

return S;
