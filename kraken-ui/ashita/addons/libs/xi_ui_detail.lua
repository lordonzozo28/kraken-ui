--[[
  xi_ui_detail -- a spell's, an ability's, a weapon skill's or a pet command's own card (r17r1, Onzozo: "I need ability and
  spell descriptions somewhere"). Opened by a long press on a tray tile (the hold's callout shows while the finger stays;
  the lift opens this, never the action) and by the info button / a long press on the Magic and Abilities pages' rows.

    local Dt = require('xi_ui_detail')
    Dt.open(it)         it: { k = 'ma' | 'ja' | 'ws' | 'pet', name, id } (a tray slot, a page row's spell / ability)
    Dt.close()
    Dt.info(it, job)    -> { name, kind, desc, facts = { { label, value } }, sc = 'Fusion · Compression' | nil } | nil
    Dt.draw(dl, ctx, W, H, TOP) -> 'use' | 'close' | nil   (xi_ui_float draws it over the rest; K.block keeps its taps)

  The text is the game's own: the description the client's resources carry for the spell or the ability (the host's
  res.c, spells.descriptions / abilities.descriptions, through Ashita's GetSpellById / GetAbilityById .Description), made
  UTF-8 by xi_text (Japanese safe). Facts only from the same records (MP, cast and recast times, the level for the main
  job, element, skill, whom it takes, TP), the weapon skill's skillchain properties from xi_ws, the recast left now and
  what stops it now (xi_ui_dock's own reasons). Nothing written by us about what a spell does.
--]]

local K = require('xi_ui_ios');
local okG, G = pcall(require, 'xi_ui_game');
if (not okG) then G = nil; end
local okT, Tx = pcall(require, 'xi_text');
if (not okT) then Tx = nil; end

local Dt = { cur = nil, rect = nil, last = nil };

local function rm() return AshitaCore and AshitaCore:GetResourceManager() or nil; end
local function pc(f, ...) local ok, r = pcall(f, ...); if (ok) then return r; end return nil; end
local function txt(t)
    if (type(t) ~= 'table') then return (type(t) == 'string') and t or nil; end
    local s = t[1] or t[0];
    if (s == nil or s == '') then return nil; end
    return (Tx and Tx.game) and Tx.game(s) or s;
end

-- the game's element order (the resources' Element byte)
Dt.ELEMENT = { [0] = 'Fire', 'Ice', 'Wind', 'Earth', 'Lightning', 'Water', 'Light', 'Dark' };
-- the spells' Skill byte (the game's skill ids)
Dt.SKILL = { [32] = 'Divine Magic', [33] = 'Healing Magic', [34] = 'Enhancing Magic', [35] = 'Enfeebling Magic',
    [36] = 'Elemental Magic', [37] = 'Dark Magic', [38] = 'Summoning Magic', [39] = 'Ninjutsu', [40] = 'Singing',
    [41] = 'Stringed Instrument', [42] = 'Wind Instrument', [43] = 'Blue Magic', [44] = 'Geomancy', [45] = 'Handbell' };
Dt.KIND = { ma = 'Spell', ja = 'Job ability', ws = 'Weapon skill', pet = 'Pet command' };

-- whom it takes, from the Targets bits (1 self, 2 player, 4 party, 8 ally, 16 NPC, 32 enemy)
function Dt.targets(bits)
    bits = tonumber(bits) or 0;
    local o = {};
    if (bit.band(bits, 32) ~= 0) then o[#o + 1] = 'Enemy'; end
    if (bit.band(bits, 4) ~= 0 or bit.band(bits, 8) ~= 0) then o[#o + 1] = 'Party'; end
    if (bit.band(bits, 2) ~= 0) then o[#o + 1] = 'Player'; end
    if (bit.band(bits, 1) ~= 0) then o[#o + 1] = 'Self'; end
    if (bit.band(bits, 16) ~= 0) then o[#o + 1] = 'NPC'; end
    return (#o > 0) and table.concat(o, ', ') or nil;
end

local function secs(q)   -- the resources' quarter seconds
    q = tonumber(q) or 0;
    if (q <= 0) then return nil; end
    local s = q / 4;
    if (s >= 60) then return ('%d:%02d'):format(math.floor(s / 60), math.floor(s % 60)); end
    return ((s == math.floor(s)) and ('%d s'):format(s) or ('%.2f s'):format(s):gsub('0 s$', ' s'));
end

local function rec_ok(x)   -- (a record: a table with a name; anything else a lookup gave back is none)
    if (type(x) ~= 'table' and type(x) ~= 'userdata') then return nil; end
    local ok, n = pcall(function () return x.Name; end);
    return (ok and n ~= nil) and x or nil;
end
local function spell_rec(it)
    local r = rm();
    if (r == nil) then return nil; end
    local s = (it.id and it.id > 0) and pc(r.GetSpellById, r, it.id) or nil;
    s = rec_ok(s);
    if (s == nil and it.name) then s = rec_ok(pc(function () return r:GetSpellByName(it.name, 0); end)); end
    return s;
end
local function ability_rec(it)
    local r = rm();
    if (r == nil) then return nil; end
    local aid = tonumber(it.aid or it.id);
    local a = (aid and aid >= 0) and pc(r.GetAbilityById, r, aid) or nil;
    a = rec_ok(a);
    if (a == nil and it.name) then a = rec_ok(pc(function () return r:GetAbilityByName(it.name, 0); end)); end
    return a;
end

local function main_job()
    local j = 0;
    pcall(function () j = tonumber(AshitaCore:GetMemoryManager():GetPlayer():GetMainJob()) or 0; end);
    return j;
end

function Dt.info(it, job)
    if (type(it) ~= 'table' or it.name == nil) then return nil; end
    local k = it.k or 'ja';
    local o = { name = it.name, kind = Dt.KIND[k] or 'Action', facts = {} };
    local function fact(l, v) if (v ~= nil and v ~= '') then o.facts[#o.facts + 1] = { l, tostring(v) }; end end
    if (k == 'ma') then
        local s = spell_rec(it);
        if (s) then
            o.name = txt(s.Name) or o.name;
            o.desc = txt(s.Description);
            fact('MP', ((tonumber(s.ManaCost) or 0) > 0) and tostring(s.ManaCost) or nil);
            fact('Casting time', secs(s.CastTime));
            fact('Recast', secs(s.RecastDelay));
            local j = job or main_job();
            local lv = s.LevelRequired and s.LevelRequired[j + 1];
            if (lv and lv > 0) then fact('Level', tostring(lv)); end
            fact('Element', Dt.ELEMENT[tonumber(s.Element) or -1]);
            fact('Skill', Dt.SKILL[tonumber(s.Skill) or -1]);
            fact('Target', Dt.targets(s.Targets));
        end
    else
        local a = ability_rec(it);
        if (a) then
            o.name = txt(a.Name) or o.name;
            o.desc = txt(a.Description);
            if (k == 'ws') then fact('TP', '1000 or more');
            elseif ((tonumber(a.TPCost) or 0) > 0) then fact('TP', tostring(a.TPCost)); end
            if ((tonumber(a.ManaCost) or 0) > 0) then fact('MP', tostring(a.ManaCost)); end
            fact('Element', Dt.ELEMENT[tonumber(a.Element) or -1]);
            fact('Target', Dt.targets(a.Targets));
        end
        if (k == 'ws') then
            local okD, D = pcall(require, 'xi_ui_dock');
            local p = (okD and D and D.ws_props) and D.ws_props(it.name) or nil;
            if (type(p) == 'table' and #p > 0) then o.sc = table.concat(p, ' · '); o.sc_list = p; end
        end
    end
    return o;
end

function Dt.open(it)
    if (type(it) ~= 'table' or it.name == nil or it.k == 'util' or it.k == 'cmd' or it.k == 'item') then return false; end
    Dt.cur = it;
    Dt.data = nil;   -- (Dt.from: the page it was opened from, kept by xi_ui_float while it is up)
    K.haptic('light');
    return true;
end
function Dt.close() Dt.cur, Dt.data, Dt.rect, Dt.from = nil, nil, nil, nil; end

-- the card: centred over the lower half (the thumb's), the game's text scrolled when long; Use and Close at its foot
local FOOT = 56;
function Dt.draw(dl, ctx, W, H, TOP)
    local it = Dt.cur;
    if (it == nil) then Dt.rect = nil; return nil; end
    local C, T = K.C, K.T;
    if (Dt.data == nil) then Dt.data = Dt.info(it) or { name = it.name, kind = Dt.KIND[it.k] or 'Action', facts = {} }; end
    local d = Dt.data;
    local M = 12;
    local w = math.min(W - 2 * M, 420);
    -- its height: the heading, the facts (two a row), the text (wrapped), the foot
    local tw = w - 32;
    local lines = {};
    local desc = d.desc or 'The game has no description for this.';
    for para in (desc .. '\n'):gmatch('([^\n]*)\n') do
        for _, l in ipairs(K.wrap and K.wrap(para, 14, tw) or { para }) do lines[#lines + 1] = l; end
    end
    local nf = math.ceil(#d.facts / 2);
    local body = 58 + ((d.sc and 30) or 0) + nf * 38 + 12 + #lines * 19 + 12;
    local h = math.min(H - (TOP or 0) - 2 * M, body + FOOT);
    local x = math.floor((W - w) * 0.5);
    local y = math.floor(math.max((TOP or 0) + M, (H - h) * 0.62));
    Dt.rect = { x, y, w, h };
    K.rect(dl, 0, 0, W, H, C.dim, 0);   -- (the rest dimmed: a card of its own, nothing behind it read through)
    K.rect(dl, x, y, w, h, C.grouped, 18);
    local z = K.zone('##fu_detail', x, y, w, h);
    local bh = h - FOOT;
    local s = K.scroll('fu_detail');
    local off = K.scroll_apply(s, z, 'y', body - bh);
    K.clip(dl, x, y, w, bh);
    local cy = y + 14 - off;
    K.text(dl, x + 16, cy, 18, C.label, K.fit(d.name, 18, tw, 'semibold'), 'semibold');
    K.text(dl, x + 16, cy + 24, 13, C.label2, d.kind);
    cy = cy + 52;
    if (d.sc) then   -- the skillchain properties, each a dot in its colour
        local okD, D = pcall(require, 'xi_ui_dock');
        local px = x + 16;
        for _, p in ipairs(d.sc_list or {}) do
            local col = (okD and D and D.SC_COL and D.SC_COL[p]) or C.label2;
            K.circle(dl, px + 5, cy + 9, 5, col);
            K.text(dl, px + 14, cy + 2, 13, C.label, p, 'semibold');
            px = px + 14 + K.tw(p, 13, 'semibold') + 14;
        end
        cy = cy + 30;
    end
    local fw = (w - 32 - 10) * 0.5;
    for i, f in ipairs(d.facts) do
        local col, row = (i - 1) % 2, math.floor((i - 1) / 2);
        local fx, fy = x + 16 + col * (fw + 10), cy + row * 38;
        K.text(dl, fx, fy, 11, C.label2, f[1]:upper(), 'semibold');
        K.text(dl, fx, fy + 14, 15, C.label, K.fit(f[2], 15, fw), 'semibold');
    end
    cy = cy + nf * 38 + 8;
    K.hairline(dl, x + 16, cy, x + w - 16, C.sep);
    cy = cy + 10;
    for _, l in ipairs(lines) do K.text(dl, x + 16, cy, 14, d.desc and C.label or C.label3, l); cy = cy + 19; end
    K.unclip(dl);
    if (off < body - bh - 1) then K.edge_fade(dl, x, y + bh - 14, w, 14, 'bottom'); end
    -- the foot: Use / Cast (the tray's own path) and Close
    local fy = y + h - FOOT + 6;
    K.hairline(dl, x + 8, fy - 6, x + w - 8, C.sep);
    local m, gap = 10, 10;
    local bw = (w - 2 * m - gap) * 0.5;
    local res;
    local okD, D = pcall(require, 'xi_ui_dock');
    local why = nil;
    if (okD and D and D.not_ready and ctx) then
        local me = (ctx.party and ctx.party[1]) or {};
        local okw, w1 = pcall(D.not_ready, it, me.tp or 0, me.mp or 0);
        if (okw) then why = w1; end
    end
    local lbl = (it.k == 'ma') and 'Cast' or 'Use';
    if (why) then
        K.rect(dl, x + m, fy, bw, 40, K.fade(C.fill, 0.5), 20);
        K.text_c(dl, x + m, K.vc(fy, 40, 13), bw, 13, C.orange, K.fit(why, 13, bw - 12, 'semibold'), 'semibold');
    elseif (K.button(dl, z, x + m, fy, bw, 40, lbl, 'filled', T.body)) then res = 'use'; end
    if (K.button(dl, z, x + m + bw + gap, fy, bw, 40, 'Close', 'gray', T.body)) then res = 'close'; end
    if (z.swipe == 'down') then res = 'close'; end
    Dt.last = { rect = Dt.rect, use = { x + m, fy, bw, 40, off = why ~= nil, why = why }, close = { x + m + bw + gap, fy, bw, 40 }, lines = lines, data = d };
    return res;
end

return Dt;
