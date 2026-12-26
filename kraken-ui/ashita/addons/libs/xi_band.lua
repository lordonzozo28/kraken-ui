--[[
  xi_band -- the tile and page layer of the phone bands (addons/libs/xi_band.lua), used by
  ninband, pupband, bstband and jobband (each band loads its own instance). Built on the xi
  library set:
    xi_util         game reads, resources, chat, haptics       xi_actions  0x028 parser, cast lock
    xi_skillchains  properties by action id, chain rules        xi_chain    chain state per monster
    xi_skin         crystal & mythril skin                      xi_burst    magic burst nodules
    xi_ws  xi_pets  xi_ready  xi_capacity                       game data tables

  What it gives a band:
    * game reads: target, buffs, pet, equipment, abilities / spells known, recasts
    * readiness: every action helper (ja, ma, ws, pet, ra) refuses while its recast runs,
      while a spell is being cast (0x028 category 8 start / interrupt, 4 finish: bardband's
      method), during the animation lock after an ability or weapon skill, and while a status
      stops it (sleep, stun, silence, amnesia...). A refusal buzzes instead of sending.
    * SP abilities on two presses (arm, then confirm within 4 s)
    * skillchain windows on your target from 0x028 (anyone's weapon skills and skillchains)
      and what each of your weapon skills would make on them
    * crystal & mythril tiles (require('xi.crystal'), skin.lua fallback), element effects,
      the header (page name, dots, TP bar), the swipe between pages, 3 rows of 5 tiles
--]]

require('common');
local imgui = require('imgui');
local chat  = require('chat');
local skin  = require('xi_skin');
local U     = require('xi_util');
local XA    = require('xi_actions');
local XT    = require('xi_tp');
local XL    = require('xi_land');
-- (strip) Touch Controller turned: the band in the strip along the foot, its tiles one row (xi_strip, into xi_land's table)
local okst, XST = pcall(require, 'xi_strip');
if (okst and type(XST) == 'table') then pcall(XST.install, XL); else XST = nil; end
local function strip_on() return XST ~= nil and type(XST.on) == 'function' and XST.on() == true; end
-- (hot-burst) Full UI on: the magic burst nodules on its tray's top edge, as Full UI tells it (xi_ui_burstdock, into
-- xi_land's table after the strip's; xi_land's own place while Full UI is off or quiet)
do local okbd, XBD = pcall(require, 'xi_ui_burstdock'); if (okbd and type(XBD) == 'table') then pcall(XBD.install, XL); end end
local XM    = require('xi_mb');
local XB    = require('xi_burst');
local XR    = require('xi_wsready');   -- WS readiness (TP fill) and window countdowns
local okq, XQ = pcall(require, 'xi_equip');   -- what is worn: the fixed block at the band's right
if (not okq or type(XQ) ~= 'table') then XQ = nil; end
local oks, XS = pcall(require, 'xi_stats');   -- the Status box: Acc / Atk / Haste / DT ... beside the worn gear
if (not oks or type(XS) ~= 'table') then XS = nil; end
local V = require('xi_usable');   -- only what this character can use now; and the bands' switches (/bands)

local C, v2, rgba = skin.C, skin.v2, skin.rgba;

local K = { name = 'band', C = C, rgba = rgba, skin = skin, XR = XR };   -- XR: xi_wsready, for the bands that draw their own tiles
local oklay, LY = pcall(require, 'xi_layout');   -- (layout) the page editor: hold the page name
if (not oklay or type(LY) ~= 'table') then LY = nil; end
K.XL, K.LY = XL, LY;
local okvfx, VFX = pcall(require, 'xi_vfx');   -- (vfx) cinematic tile effects
if (okvfx and type(VFX) == 'table') then VFX.K = K; K.VFX = VFX; else VFX = nil; end
-- every weapon skill, chain spell, trust / monster TP move and pet ability by action id, and the
-- game's chain rules (addons/libs/xi_skillchains.lua, from Windower's SkillChains data)
local okx, SCX = pcall(require, 'xi_skillchains');   -- (xi_chain wraps the same table)
if (not okx or type(SCX) ~= 'table') then SCX = nil; end
K.SCX = SCX;
K.PROPS = {};        -- weapon skill -> skillchain properties (the band's data file)
K.st = {
    recast = {}, scan_at = 0, casting = false, cast_at = 0, finish_at = 0, lock_until = 0, sent_until = 0,
    chains = {}, arm = {}, pending = nil, tp_was = 0,
};
K.P = { page = 1, off = 0, swiping = false };
-- the worn-gear block (xi_equip): drawn at the right of the page area, gives back the width left
-- and, left of it, the Status box (xi_stats) in what was the grid's fifth column: the page keeps
-- four columns of the width five had (Onzozo 2026-12-05). A tap on the box asks the game again, or
-- runs the band's own K.stats_tap.
-- (Onzozo 2026-12-25: "get rid of the stats menu kinda wasted space") The Status box is off: the page has all five
-- columns. /bands status on brings it back (xi_usable).
function K.stats_on() return XS ~= nil and XS.on and V.cfg.status == true; end
K.COLS = 5;   -- portrait: tiles across a spec page (K.fit_pages); four beside the Status box
K.V, K.leveling = V, V.leveling;
V.shown = function () return K.shown ~= nil or (K.own_shown ~= nil and K.own_shown() == true); end   -- (own_shown: a band with its own page)
-- (fullui round 8) Full UI's floating job page, iOS look: its action tiles only - the worn gear and the Status
-- block are the popover's Status page there (xi_ui_float). Off (no iOS look, or not floating): as before.
function K.float_bare()
    if (not K.ios()) then return false; end
    local f = xi and xi.panel and xi.panel.floating;
    if (f == nil) then return false; end
    local ok, on = pcall(f);
    return ok and on == true;
end
-- A screen of its own (the Thor's lower one): one right-hand column, the worn gear at its top, the
-- Status box under it, and a foot left clear for the screen's two round buttons.
function K.dual()
    local f = xi and xi.panel and xi.panel.dual;
    if (f == nil) then return false; end
    local ok, on = pcall(f);
    return ok and on == true;
end
function K.stats_button(sx, y, col, h)
    imgui.SetCursorScreenPos({ sx, y });
    if (imgui.InvisibleButton('##xi_stats_box', { col, h })) then
        local ddx, ddy = v2(imgui.GetMouseDragDelta(0, 0));
        if (math.abs(ddx) < 12 and math.abs(ddy) < 12) then
            K.haptic('tick');
            XS.refresh();
            if (type(K.stats_tap) == 'function') then pcall(K.stats_tap); end
        end
    end
end
function K.equip_stack(dl, x, y, w, h)
    local s = math.floor(math.min(h / 4, (w * 0.30) / 4));
    local left = XQ.draw(dl, x, y, w, s * 4);
    if (left == w or not K.stats_on()) then return left; end
    local col = s * 4;
    local sy = y + col + 6;
    local sh = h - col - 6 - math.floor(col * 0.56);
    if (sh < 60) then return left; end
    XS.draw(dl, x + w - col, sy, col, sh);
    K.stats_button(x + w - col, sy, col, sh);
    return left;
end
function K.equip(dl, x, y, w, h)
    if (K.MT ~= nil and K.MT.on() and V.cfg.gear ~= true and not K.stats_on()) then return w; end   -- (the Matte black look: the tiles alone; /bands gear on)
    if (K.float_bare()) then return w; end
    if (K.dual() and XQ ~= nil and XQ.on) then return K.equip_stack(dl, x, y, w, h); end
    if (XQ ~= nil) then w = XQ.draw(dl, x, y, w, h); end
    if (not K.stats_on()) then return w; end
    local col = math.floor((w - 4 * 4) / 5);
    if (col < 40) then return w; end
    local sx = x + w - col;
    XS.draw(dl, sx, y, col, h);
    imgui.SetCursorScreenPos({ sx, y });
    if (imgui.InvisibleButton('##xi_stats_box', { col, h })) then
        local ddx, ddy = v2(imgui.GetMouseDragDelta(0, 0));
        if (math.abs(ddx) < 12 and math.abs(ddy) < 12) then
            K.haptic('tick');
            XS.refresh();
            if (type(K.stats_tap) == 'function') then pcall(K.stats_tap); end
        end
    end
    return w - col - 4;
end
K.XS = XS;

-- Portrait: spec pages (K.spec_page) laid out K.COLS across. A page that fits in three rows flows
-- into them in its own order; a bigger one keeps each row's first K.COLS tiles and its rows'
-- remainders go on a page of their own right after it ("FIGHT 2"), so no tile is ever lost.
local function page_rows(p, st)
    local out = {};
    for r = 1, #p.rows do
        local specs = p.rows[r];
        if (type(specs) == 'function') then specs = specs(st); end
        out[r] = specs or {};
    end
    return out;
end
local function flow_draw(name, cells)
    return function (dl, x, y, w, rh, st)
        local at = K.row(x, w, K.COLS, 4);
        for _, c in ipairs(cells) do
            local tx, tw = at(c.col, c.span);
            K.spec_tile(dl, c.id, tx, y + (c.row - 1) * (rh + 4), tw, rh, c.t, st);
        end
    end;
end
function K.fit_pages(pages, st)
    local cols = K.COLS;
    local out = {};
    for _, p in ipairs(pages) do
        if (p.rows == nil) then
            out[#out + 1] = p;
        else
            local rows = page_rows(p, st);
            local total, items = 0, {};
            for r, list in ipairs(rows) do
                for i, t in ipairs(list) do
                    local span = math.min(t.span or 1, cols);
                    total = total + span;
                    items[#items + 1] = { t = t, span = span, id = ('##%s_r%d_%d'):format(p.name, r, i), r = r };
                end
            end
            if (total <= cols * 3) then   -- flows into three rows, in order
                local cells, row, col = {}, 1, 1;
                for _, it in ipairs(items) do
                    if (col + it.span - 1 > cols) then row, col = row + 1, 1; end
                    cells[#cells + 1] = { t = it.t, id = it.id, row = row, col = col, span = it.span };
                    col = col + it.span;
                end
                out[#out + 1] = { name = p.name, draw = flow_draw(p.name, cells), base = p };
            else                          -- row by row; what is past the fourth column goes on "<name> 2"
                local a, b = {}, {};
                for r, list in ipairs(rows) do
                    local col, colb = 1, 1;
                    for i, t in ipairs(list) do
                        local span = math.min(t.span or 1, cols);
                        local c = { t = t, id = ('##%s_r%d_%d'):format(p.name, r, i), row = r, span = span };
                        if (col + span - 1 <= cols and colb == 1) then c.col = col; a[#a + 1] = c; col = col + span;
                        elseif (colb + span - 1 <= cols) then c.col = colb; b[#b + 1] = c; colb = colb + span; end
                    end
                end
                out[#out + 1] = { name = p.name, draw = flow_draw(p.name, a), base = p };
                if (#b > 0) then out[#out + 1] = { name = p.name .. ' 2', draw = flow_draw(p.name .. '2', b), base = p }; end
            end
        end
    end
    return out;
end

---------------------------------------------------------------------------
-- Basics
---------------------------------------------------------------------------
function K.msg(text) U.msg(K.name, text); end
K.send, K.clean, K.haptic = U.send, U.clean, U.haptic;
local clean = U.clean;
local function mm() return AshitaCore:GetMemoryManager(); end
K.my_id, K.my_index, K.entity_by_id, K.is_monster = U.my_id, U.my_index, U.entity_by_id, U.is_monster;
K.target_info, K.pet, K.item_name, K.equipped, K.count_items = U.target_info, U.pet, U.item_name, U.equipped, U.count_items;
K.job_abbr, K.main_job, K.sub_job, K.read_buffs = U.job_abbr, U.main_job, U.sub_job, U.read_buffs;

---------------------------------------------------------------------------
-- Abilities, spells, recasts
---------------------------------------------------------------------------
K.ability, K.knows, K.has_ws = U.ability, U.knows, U.has_ws;
-- seconds left on an ability's recast timer (timer id from the resource)
function K.recast(name)
    local a = K.ability(name);
    if (a == nil) then return 0; end
    return K.st.recast[a.timer] or 0;
end
function K.timer(id) return K.st.recast[id] or 0; end
function K.timer_raw(id) return (K.st.recast_raw or {})[id] or 0; end

K.spell_id, K.knows_spell, K.spell_cd, K.spell_name, K.can_cast = U.spell_id, U.knows_spell, U.spell_cd, U.spell_name, U.can_cast;

function K.scan() K.st.recast, K.st.recast_raw = U.scan_recast(); end

---------------------------------------------------------------------------
-- What stops an action right now (bardband's checks, plus the animation lock)
---------------------------------------------------------------------------
local STOP_ALL = { [2] = 'asleep', [19] = 'asleep', [7] = 'petrified', [10] = 'stunned', [14] = 'charmed', [17] = 'charmed', [28] = 'terror' };
local STOP_MA  = { [6] = 'silenced', [29] = 'muted' };
local STOP_JA  = { [16] = 'amnesia' };

function K.busy(kind)
    local s, now = K.st, os.clock();
    if (s.casting and now - s.cast_at < 12) then return 'casting'; end
    if (now < s.lock_until) then return 'busy'; end
    if (now < s.sent_until) then return 'wait'; end
    local b = K.buffs or {};
    for id, w in pairs(STOP_ALL) do if (b[id]) then return w; end end
    if (kind == 'ma') then for id, w in pairs(STOP_MA) do if (b[id]) then return w; end end end
    if (kind == 'ja' or kind == 'ws' or kind == 'pet') then for id, w in pairs(STOP_JA) do if (b[id]) then return w; end end end
    return nil;
end

-- sends a command (and holds further sends a moment, so a double tap is one action)
local function fire(command, hold)
    K.send(command);
    K.st.sent_until = os.clock() + (hold or 0.8);
    K.haptic('tick');
end
K.fire = fire;
local okQ, BQ = pcall(require, 'xi_burstq');
local function refuse(why)
    -- a queued burst asking (xi_burstq): not now, quietly; it asks again in a moment and shows why
    if (okQ and BQ ~= nil and BQ.sending) then return false, why; end
    K.haptic('error'); K.st.refused, K.st.refused_at = why, os.clock(); return false;
end
K.refuse = refuse;

function K.two_press(key, fn)
    local t = K.st.arm[key];
    if (t ~= nil and os.clock() - t < 4.0) then K.st.arm[key] = nil; fn(); return true; end
    K.st.arm[key] = os.clock(); K.haptic('armed');
    return false;
end
function K.armed(key) local t = K.st.arm[key]; return t ~= nil and os.clock() - t < 4.0; end

-- Each returns true when the command went out
function K.ja(name, tgt)
    local cd = K.recast(name);
    if (cd > 0) then return refuse(('%s %ds'):format(name, cd)); end
    local why = K.busy('ja'); if (why) then return refuse(why); end
    if (tgt == '<stpt>') then local at, no = U.aim(name); if (at == nil) then return refuse(name .. ' ' .. no); end tgt = at; end
    fire(('/ja "%s" %s'):format(name, tgt or '<me>'));
    return true;
end
function K.ma(name, tgt)
    local cd = K.spell_cd(name);
    if (cd > 0) then return refuse(('%s %ds'):format(name, cd)); end
    local why = K.busy('ma'); if (why) then return refuse(why); end
    if (tgt == '<stpt>') then local at, no = U.aim(name); if (at == nil) then return refuse(name .. ' ' .. no); end tgt = at; end
    fire(('/ma "%s" %s'):format(name, tgt or '<t>'), 1.2);
    return true;
end
function K.ws(name, tp)
    if ((tp or 0) < 1000) then return refuse('TP'); end
    local why = K.busy('ws'); if (why) then return refuse(why); end
    if (XR.wsq ~= nil) then   -- engaged: /ws as typed; not engaged on a monster: the packet, then /attack (xi_wsq)
        XR.wsq.fire(name, K.send);
        K.st.sent_until = os.clock() + 0.8;
        K.haptic('tick');
        return true;
    end
    fire(('/ws "%s" %s'):format(name, (U.ws_target and U.ws_target(name) or '<t>')));   -- engaged or not: Myrkr / Dagan <me>, the rest <t>
    return true;
end
-- pet commands are job abilities on their own timers (Ready, Blood Pact, Deploy...)
function K.pet_cmd(name, tgt, timer_id)
    local cd = timer_id and K.timer(timer_id) or K.recast(name);
    if (cd > 0) then return refuse(('%s %ds'):format(name, cd)); end
    local why = K.busy('pet'); if (why) then return refuse(why); end
    fire(('/pet "%s" %s'):format(name, tgt or '<t>'));
    return true;
end
function K.ra()
    local why = K.busy('ra'); if (why) then return refuse(why); end
    fire('/ra <t>', 1.5);
    return true;
end
function K.item(name, tgt)
    local why = K.busy('item'); if (why) then return refuse(why); end
    fire(('/item "%s" %s'):format(name, tgt or '<me>'), 1.5);
    return true;
end
-- the LuAshitacast profile's own commands; K.lacmirror (set by the band) follows them
function K.lac(command)
    K.send('/lac fwd ' .. command);
    K.haptic('tick');
    if (K.lacmirror ~= nil) then pcall(K.lacmirror, command); end
end

-- a follow-up after the first command has gone off
function K.then_send(first, second, delay)
    K.send(first);
    K.st.pending = { at = os.clock() + (delay or 1.3), command = second };
end

---------------------------------------------------------------------------
-- Skillchains
---------------------------------------------------------------------------
local CHART = {
    Transfixion   = { Compression = 'Compression', Scission = 'Distortion', Reverberation = 'Reverberation' },
    Compression   = { Transfixion = 'Transfixion', Detonation = 'Detonation' },
    Liquefaction  = { Scission = 'Scission', Impaction = 'Fusion' },
    Scission      = { Liquefaction = 'Liquefaction', Reverberation = 'Reverberation', Detonation = 'Detonation' },
    Reverberation = { Induration = 'Induration', Impaction = 'Impaction' },
    Detonation    = { Compression = 'Gravitation', Scission = 'Scission' },
    Induration    = { Compression = 'Compression', Reverberation = 'Fragmentation', Impaction = 'Impaction' },
    Impaction     = { Liquefaction = 'Liquefaction', Detonation = 'Detonation' },
    Gravitation   = { Distortion = 'Darkness', Fragmentation = 'Fragmentation' },
    Distortion    = { Gravitation = 'Darkness', Fusion = 'Fusion' },
    Fusion        = { Gravitation = 'Gravitation', Fragmentation = 'Light' },
    Fragmentation = { Distortion = 'Distortion', Fusion = 'Light' },
    Light         = { Light = 'Light' },
    Darkness      = { Darkness = 'Darkness' },
};
K.LEVEL = { Light = 3, Darkness = 3, Radiance = 4, Umbra = 4, Gravitation = 2, Distortion = 2, Fusion = 2, Fragmentation = 2 };
local SC_NAMES = {
    'Light', 'Darkness', 'Gravitation', 'Fragmentation', 'Distortion', 'Fusion', 'Compression',
    'Liquefaction', 'Induration', 'Reverberation', 'Transfixion', 'Scission', 'Detonation', 'Impaction',
};
local SC_MSG = { [767] = 'Radiance', [768] = 'Umbra', [769] = 'Radiance', [770] = 'Umbra' };
for i, n in ipairs(SC_NAMES) do SC_MSG[287 + i] = n; SC_MSG[384 + i] = n; end
K.SC_COLOR = require('xi_fx').SC_COLOR;
K.FX_OF = require('xi_fx').FX_OF;

-- what a closer with these properties makes on an open chain (the strongest pairing), or nil
function K.chain_result_props(open_props, cp)
    if (cp == nil or open_props == nil) then return nil; end
    if (SCX ~= nil) then return (SCX.result(open_props, cp)); end
    local best, best_lv = nil, 0;
    for _, o in ipairs(open_props) do
        local row = CHART[o];
        if (row ~= nil) then
            for _, c in ipairs(cp) do
                local r = row[c];
                if (r ~= nil and (K.LEVEL[r] or 1) > best_lv) then best, best_lv = r, K.LEVEL[r] or 1; end
            end
        end
    end
    return best;
end
function K.chain_result(open_props, ws_name)
    return K.chain_result_props(open_props, (SCX and SCX.by_name[ws_name]) or K.PROPS[ws_name]);
end
if (SCX ~= nil) then K.LEVEL = SCX.LEVEL; end

K.parse_action = XA.parse;

local WS_MISS = { [188] = true, [31] = true };
-- Pet moves that open chains are found by name: the band sets K.PET_PROPS (move name -> props)
K.PET_PROPS = {};

-- 0x028: cast-lock and chain windows. Returns the parsed action for the band.
function K.on_action(e)
    local me = K.my_id();
    if (me == nil or me == 0) then return nil; end
    local act = K.parse_action(e);
    local now = os.clock();
    local s = K.st;
    if (act.actor == me) then
        if (act.category == 8) then        -- casting: 24931 start, 28787 interrupted
            if (act.param == 24931) then s.casting, s.cast_at = true, now;
            elseif (act.param == 28787) then s.casting, s.finish_at = false, now; end
        elseif (act.category == 4) then    -- a spell finished
            s.casting, s.finish_at, s.lock_until = false, now, now + 2.5;
        elseif (act.category == 3 or act.category == 6 or act.category == 14 or act.category == 15) then
            s.lock_until = math.max(s.lock_until, now + 1.2);   -- weapon skill / ability animation
        elseif (act.category == 2) then
            s.lock_until = math.max(s.lock_until, now + 1.0);   -- ranged attack
        elseif (act.category == 9 or act.category == 12) then
            if (act.param == 24931) then s.lock_until = now + 3.5; end  -- item or ranged start
        end
    end
    -- chain windows: every resolution, every target, every action, from anyone (xi_skillchains)
    if (SCX ~= nil) then
        local landed = SCX.on_action(act, now, s.chains, function (id) local idx = K.entity_by_id(id); return idx ~= nil and K.is_monster(idx); end);
        if (landed ~= nil and landed.by == me) then K.haptic('fire'); end
    end
    return act;
end

local DEATH_MSG = { [6] = true, [20] = true, [113] = true, [406] = true, [605] = true, [646] = true };
function K.on_message(e)
    local target = struct.unpack('I', e.data, 0x08 + 1);
    local message = struct.unpack('H', e.data, 0x18 + 1) % 32768;
    if (DEATH_MSG[message]) then K.st.chains[target] = nil; end
end

function K.active_chain(st)
    for id, c in pairs(K.st.chains) do if (st.now >= c.till) then K.st.chains[id] = nil; end end
    if (st.target == nil) then return nil; end
    local c = K.st.chains[st.target.id];
    if (c ~= nil and st.now < c.till) then
        c.closable = st.now >= (c.at or 0);   -- a closer lands only from about 3 s after the hit
        return c;
    end
    return nil;
end

---------------------------------------------------------------------------
-- Drawing: crystal tiles (meleeband's ptile), element effects
---------------------------------------------------------------------------
local TH = (function () local ok, t = pcall(require, 'xi_theme'); return ok and t or nil; end)();   -- jobskin: the skin's colours (crystal: as before)
K.theme = function () return TH and TH() or nil; end
-- (Full UI, round 7) iOS's look for the tiles and the header while Full UI is on with its iOS pad (the host's
-- xi.ui.fullui_ios; an older host has none: false). Off, every line below draws as it always has.
function K.ios()
    if (K.ios_broken) then return false; end   -- (round 9) an iOS draw threw once: the classic look for the session
    local f = xi and xi.ui and xi.ui.fullui_ios;
    if (f == nil) then return false; end
    local ok, on = pcall(f);
    return ok and on == true;
end
-- iOS's dark colours: the tile (secondarySystemBackground's raised grey), pressed, and the system tints
local IOS = { tile = { 44, 44, 46 }, down = { 72, 72, 74 }, rim = { 84, 84, 88 }, blue = { 10, 132, 255 }, green = { 48, 209, 88 },
    orange = { 255, 159, 10 }, purple = { 191, 90, 242 }, red = { 255, 69, 58 }, label = { 255, 255, 255 }, label2 = { 235, 235, 245 } };
K.IOS = IOS;
-- The Matte black pad, upright (xi_matte): its own header and tiles, two rows of six. The alts' and the shops' pages are
-- laid out by hand and keep the look they have.
local okmt, MT = pcall(require, 'xi_matte');
if (not okmt or type(MT) ~= 'table') then MT = nil; end
K.MT = MT;
local MATTE_NOT = { boxband = true, sellband = true };
function K.matte()
    if (MT == nil or K.matte_broken or MATTE_NOT[addon and addon.name or '']) then return false; end
    return MT.on() or MT.strip();
end
local ART = nil;
local function art()
    local sp = xi and xi.panel;   -- jobskin: a new skin (xi.panel.set_skin) makes the pictures again
    local sg = (sp ~= nil and sp.skin ~= nil) and select(2, sp.skin()) or nil;
    if (sg ~= K.art_gen) then ART, K.art_gen = nil, sg; end
    if (ART == nil) then
        ART = {};
        local okc, crystal = pcall(require, 'xi.crystal');
        local shared = okc and type(crystal) == 'table' and crystal.available ~= nil and crystal.available();
        for _, n in ipairs({ 'tile_normal', 'tile_ready', 'tile_lit', 'tile_dim', 'dot', 'dot_off' }) do
            local ref = nil;
            if (shared) then ref = crystal.art(n); end
            if (ref == nil) then
                local ok, r = pcall(skin.asset, n);
                ref = ok and r or nil;
            end
            ART[n] = ref;
        end
    end
    return ART;
end
K.art = art;

local NINE_UV = 36 / 167;
local function nine(dl, ref, x, y, w, h)
    local c = math.floor(math.max(8, math.min(14, h * 0.24)));
    local xs = { x, x + c, x + w - c, x + w };
    local ys = { y, y + c, y + h - c, y + h };
    local us = { 0, NINE_UV, 1 - NINE_UV, 1 };
    for j = 1, 3 do
        for i = 1, 3 do
            dl:AddImage(ref, { xs[i], ys[j] }, { xs[i + 1], ys[j + 1] }, { us[i], us[j] }, { us[i + 1], us[j + 1] }, rgba(255, 255, 255, 255));
        end
    end
end

local function otext(dl, x, y, color, str)
    local k = rgba(0, 0, 0, 210);
    for _, d in ipairs({ { -1, -1 }, { 0, -1 }, { 1, -1 }, { -1, 0 }, { 1, 0 }, { -1, 1 }, { 0, 1 }, { 1, 1 } }) do
        dl:AddText({ x + d[1], y + d[2] }, k, str);
    end
    dl:AddText({ x, y }, skin.with_alpha(color, 255), str);
end
local function otext_center(dl, x, y, w, color, str) otext(dl, x + math.floor((w - skin.text_w(str)) / 2), y, color, str); end
local function otext_right(dl, xr, y, color, str) otext(dl, xr - skin.text_w(str), y, color, str); end
K.otext, K.otext_center, K.otext_right = otext, otext_center, otext_right;

local FXL = require('xi_fx');
local XI = require('xi_icons');
K.XI = XI;   -- (icons) the bands with their own tiles look their pictures up through these
-- (icon audit) a tile with no picture: the generated one for o.pic, else for its label (xi_icons
-- I.label: the map's x table, gen/x/<slug>). o.pic = false keeps a tile bare (an info card).
-- (fan paging) a band that draws its own pages (meleeband, archmage, bardband, geoband): in landscape's
-- fans a page of more than ten tiles is cut into tens a swipe goes through, as K.draw_band does. Call
-- after the band's own swipe (it has already turned P.page by one on a release past 50: undone here,
-- then stepped by tens). Returns the ten to draw (XL.begin's sub), nil when not in the fans.
function K.fan_step(P, npages, dx)
    if (not XL.fan() and not strip_on()) then P.sub = nil; return nil; end   -- (strip: its rows, as the tens)
    P.sub = P.sub or 1;
    if (imgui.IsMouseReleased(0) and math.abs(dx or 0) > 50) then
        P.page = ((P.page - 1 - (dx < 0 and 1 or -1)) % npages) + 1;
        if (dx < 0) then
            if (P.sub < XL.subs(P.page)) then P.sub = P.sub + 1; else P.page, P.sub = P.page % npages + 1, 1; end
        else
            if (P.sub > 1) then P.sub = P.sub - 1; else P.page = (P.page - 2) % npages + 1; P.sub = XL.subs(P.page); end
        end
    end
    P.off = 0;   -- (the fans fill the panel: no neighbour page slides in beside)
    P.sub = math.max(1, math.min(P.sub, XL.subs(P.page)));
    return P.sub;
end
-- the strip's dots for those tens: how many in all, and which is shown
function K.fan_dots(P, npages)
    local n, cur = 0, 1;
    for i = 1, npages do
        for sb = 1, XL.subs(i) do
            n = n + 1;
            if (i == P.page and sb == (P.sub or 1)) then cur = n; end
        end
    end
    return n, cur;
end
function K.pic(o)
    if (o == nil or o.icon ~= nil or o.pic == false or XI.label == nil) then return; end
    local n = o.pic or o.label;
    if (type(n) == 'string' and n ~= '') then o.icon = XI.label(n); end
end
function K.icon_ma(n) return type(n) == 'string' and XI.ma(n) or nil; end
function K.icon_ja(n) return type(n) == 'string' and XI.ja(n) or nil; end
function K.icon_ws(n) return type(n) == 'string' and XI.ws(n) or nil; end
function K.icon_cast(cmd) return K.icon_ma(type(cmd) == 'string' and cmd:match('"(.-)"') or nil); end
K.fx = FXL.fx;

-- A round tile (landscape's fans, xi_land): a picture in a ring, no name. o as K.tile's, and
-- o.icon (xi_icons; else o.ref, else two letters), o.sc ({r,g,b}: a weapon skill's first property,
-- a dot at its upper right, so three skills of one weapon can be told apart).
local RING = { gold = { 255, 207, 107 }, violet = { 176, 136, 255 }, red = { 240, 96, 84 }, green = { 120, 235, 180 } };
local SEG = 40;
local can_round = nil;
local function round_image(dl, ref, x, y, s, tint)
    if (can_round == nil) then can_round = pcall(function () return dl.AddImageRounded ~= nil and true or error('none'); end); end
    if (can_round) then
        local ok = pcall(function () dl:AddImageRounded(ref, { x, y }, { x + s, y + s }, { 0, 0 }, { 1, 1 }, tint, s / 2); end);
        if (ok) then return; end
        can_round = false;
    end
    local q = math.floor(s * 0.146);   -- the square inside the circle
    dl:AddImage(ref, { x + q, y + q }, { x + s - q, y + s - q }, { 0, 0 }, { 1, 1 }, tint);
end
-- The tile's name along the top of its ring (Onzozo: the pictures alone don't say what a tile is):
-- each letter upright, placed along an arc centred at 12 o'clock just inside the rim, outlined so it
-- reads over the game. Too long for the arc: the name is cut down (vowels after the first letter,
-- then the end), never past the arc. Returns whether it drew.
local ARC_SPAN = math.rad(150);
local function arc_short(str, room)
    local function width(t) local n = 0; for ch in t:gmatch('.') do n = n + skin.text_w(ch); end return n; end
    if (width(str) <= room) then return str; end
    local t = str:sub(1, 1) .. str:sub(2):gsub('[aeiou]', '');   -- 'Thunder' -> 'Thndr'
    if (width(t) <= room) then return t; end
    while (#t > 1 and width(t .. '.') > room) do t = t:sub(1, -2); end
    return #t > 1 and (t .. '.') or t;
end
function K.arc_label(dl, cx, cy, r, str, color)
    if (type(str) ~= 'string' or str == '') then return false; end
    local fs = imgui.GetFontSize();
    local rt = r - math.floor(fs * 0.62);          -- the letters' middles, just inside the rim
    if (rt < fs) then return false; end
    str = arc_short((str:gsub('%s+', ' ')), rt * ARC_SPAN);
    local total = 0;
    for ch in str:gmatch('.') do total = total + skin.text_w(ch); end
    local a = math.pi / 2 + (total / rt) / 2;      -- the first letter's start, left of 12 o'clock
    for ch in str:gmatch('.') do
        local cw = skin.text_w(ch);
        local mid = a - (cw / rt) / 2;
        if (ch ~= ' ') then
            otext(dl, math.floor(cx + math.cos(mid) * rt - cw / 2), math.floor(cy - math.sin(mid) * rt - fs / 2), color, ch);
        end
        a = a - cw / rt;
    end
    return true;
end

function K.round_tile(dl, id, x, y, w, h, o)
    K.pic(o);
    local r = math.floor(math.min(w, h) / 2);
    local cx, cy = x + math.floor(w / 2), y + math.floor(h / 2);
    imgui.SetCursorScreenPos({ x, y });
    local clicked = imgui.InvisibleButton(id, { w, h });
    local down = imgui.IsItemActive();
    local fs = imgui.GetFontSize();
    local cd = o.cd ~= nil and o.cd > 0;
    local dim = o.dim or cd;
    local dk = (K.theme() or {}).disc or { 8, 12, 34 };
    dl:AddCircleFilled({ cx, cy }, r, skin.with_alpha(dk, down and 225 or 150), SEG);
    if (o.on) then dl:AddCircleFilled({ cx, cy }, r - 1, rgba(40, 150, 100, 110), SEG); end
    local icon = o.icon or o.ref;
    local named = type(o.label) == 'string' and o.label ~= '';
    if (icon ~= nil) then   -- with a name over it: the picture a little smaller and lower, the arc's room above
        local s = named and math.floor((r - 3) * 2 * 0.74) or (r - 3) * 2;
        local ix, iy = cx - math.floor(s / 2), named and (cy - math.floor(s / 2) + math.floor(r * 0.14)) or (cy - r + 3);
        round_image(dl, icon, ix, iy, s, rgba(255, 255, 255, dim and 90 or 255));
    elseif (not cd) then
        local str = o.fallback or (o.label and K.letters(o.label)) or '?';
        otext_center(dl, x, cy - math.floor(fs / 2), w, o.fallback_color or C.gold, str);
        if (dim) then dl:AddCircleFilled({ cx, cy }, r - 1, rgba(4, 4, 16, 120), SEG); end
    end
    if (down) then dl:AddCircleFilled({ cx, cy }, r - 1, rgba(255, 255, 255, 46), SEG); end
    if (o.fx ~= nil) then
        K.drawn_closer = true;
        local c = K.SC_COLOR[o.fx_sc or ''] or { 140, 230, 170 };
        local q = math.floor(r * 0.7);
        dl:AddCircleFilled({ cx, cy }, r - 1, rgba(c[1], c[2], c[3], 60), SEG);
        K.fx(dl, o.fx, cx - q, cy - q, q * 2, q * 2, os.clock(), o.fx_amount or 1.4);
        local p = math.sin(os.clock() * 5);
        dl:AddCircle({ cx, cy }, r + 1, rgba(c[1], c[2], c[3], math.floor(190 + 65 * p)), SEG, 3);
        dl:AddCircle({ cx, cy }, r + 4 + p, rgba(c[1], c[2], c[3], math.floor(90 + 50 * p)), SEG, 2);
    else
        local c = RING[o.tone or ''] or (o.on and RING.green) or { 176, 190, 232 };
        local a, t = 160, 1.5;
        if (o.lit or o.on) then c, a, t = (o.on and RING.green or RING.gold), 255, 2.5; end
        if (o.tone == 'gold' and not dim) then a, t = 255, 2; end
        if (dim) then a = 80; end
        dl:AddCircle({ cx, cy }, r - 1, rgba(c[1], c[2], c[3], a), SEG, t);
    end
    if (o.outline ~= nil) then dl:AddCircle({ cx, cy }, r - 3, skin.with_alpha(o.outline, 230), SEG, 2); end
    if (o.tp ~= nil) then XR.round_tp(dl, cx, cy, r, o.tp, o.tp_bonus); end
    if (o.win ~= nil) then XR.round_window(dl, cx, cy, r, o.win, K.SC_COLOR[o.fx_sc or ''] or C.green); end
    if (o.wsv ~= nil) then XR.round_status(dl, cx, cy, r, o.wsv); end
    if (cd) then
        dl:AddCircleFilled({ cx, cy }, r - 1, rgba(4, 4, 16, 130), SEG);
        otext_center(dl, x, cy - math.floor(fs / 2), w, C.white, skin.fmt_cd(o.cd));
    end
    if (o.sc ~= nil) then   -- upper right; with a name along the top it would sit on the name's end: lower right
        local dx, dy, dr = cx + math.floor(r * 0.72), cy - math.floor(r * 0.72) * (named and -1 or 1), math.max(3, math.floor(r * 0.2));
        dl:AddCircleFilled({ dx, dy }, dr + 1, rgba(0, 0, 0, 220), 16);
        dl:AddCircleFilled({ dx, dy }, dr, rgba(o.sc[1], o.sc[2], o.sc[3], dim and 150 or 255), 16);
    end
    -- the name along the top of the ring (after the glow and the recast shade: on top, outlined)
    local arced = named and K.arc_label(dl, cx, cy, r, o.label_short or o.label, dim and C.dim or (o.label_color or C.white));
    if (o.badge ~= nil and o.fx == nil) then otext_center(dl, x, y + h - fs, w, o.badge_color or C.white, o.badge);
    elseif (o.tag ~= nil and icon ~= nil and not arced) then otext_center(dl, x, y + h - fs - 1, w, C.white, o.tag); end   -- (skills of one weapon share its picture)
    if (o.pips ~= nil) then
        local n = #o.pips;
        -- along the top of the ring; with a name there: along the foot (or the left side, over a badge)
        local at = (not named) and 90 or (o.badge ~= nil and 180 or 270);
        for i, p in ipairs(o.pips) do
            local a = math.rad(at + (i - (n + 1) / 2) * 20 * (at == 270 and -1 or 1));
            local px, py = cx + math.cos(a) * (r - 6), cy - math.sin(a) * (r - 6);
            local col = skin.with_alpha(p[1], p[2] and 255 or 90);
            if (p[2]) then dl:AddCircleFilled({ px, py }, 2.5, col, 10); else dl:AddCircle({ px, py }, 2.5, col, 10, 1); end
        end
    end
    if (o.bar ~= nil) then
        local f = math.max(0, math.min(1, o.bar[1]));
        local bw = r;
        dl:AddRectFilled({ cx - bw / 2, y + h - 5 }, { cx + bw / 2, y + h - 2 }, rgba(0, 0, 0, 190), 1);
        dl:AddRectFilled({ cx - bw / 2, y + h - 5 }, { cx - bw / 2 + bw * f, y + h - 2 }, skin.with_alpha(o.bar[2] or C.green, 255), 1);
    end
    if (o.alert ~= nil and o.alert > 0) then dl:AddCircle({ cx, cy }, r + 2, rgba(255, 90, 70, math.floor(255 * o.alert)), SEG, 2.5); end
    return clicked and not K.P.swiping;
end

-- A square tile's picture filling it (icons: xi_icons' generated set): inside the crystal frame,
-- the square picture's middle band as wide as the tile, dark under the name along the foot, and
-- a ring in the state's colour (gold: a ready WS; blue: lit / on; tone). Dim: the picture greyed;
-- the recast's shade is drawn over it by the caller, as on any tile. Bands with their own tiles
-- (geoband, meleeband, bardband, archmage) call it too.
-- iOS: a rounded grey button (lighter while pressed); a tone tints it and rims it in the system colour.
-- K.tile's face in iOS mode; bands that draw their own tiles (geoband, meleeband, bardband, archmage)
-- call it in place of their crystal face when K.ios() is on.
function K.ios_face(dl, x, y, w, h, o, down)
    local tone = (o.tone == 'armed') and 'gold' or o.tone;
    local tc = ({ gold = IOS.orange, violet = IOS.purple, red = IOS.red, green = IOS.green })[tone or ''] or (o.on and IOS.green or nil);
    dl:AddRectFilled({ x, y }, { x + w, y + h }, skin.with_alpha(down and IOS.down or IOS.tile, 255), 10);
    if (tc ~= nil) then
        dl:AddRectFilled({ x, y }, { x + w, y + h }, skin.with_alpha(tc, o.dim and 26 or 52), 10);
        dl:AddRect({ x, y }, { x + w, y + h }, skin.with_alpha(tc, o.dim and 90 or 220), 10, 0, 1.5);
    end
end
-- iOS: the dim and recast shades, rounded as the face is.
function K.ios_shade(dl, x, y, w, h, a)
    dl:AddRectFilled({ x, y }, { x + w, y + h }, rgba(0, 0, 0, a), 10);
end

function K.icon_fill(dl, ref, x, y, w, h, o, down, ios)
    if (ios == nil) then ios = K.ios(); end   -- a band's own tile passes none: K.ios() decides (off: false, as before)
    local ins = 3;
    local x0, y0, x1, y1 = x + ins, y + ins, x + w - ins, y + h - ins;
    local iw, ih = x1 - x0, y1 - y0;
    if (iw < 4 or ih < 4) then return; end
    local u0, u1, v0, v1 = 0, 1, 0, 1;
    if (iw >= ih) then local v = ih / iw; v0 = math.max(0, (1 - v) / 2 - 0.04); v1 = v0 + v;
    else local u = iw / ih; u0 = (1 - u) / 2; u1 = u0 + u; end
    local cd = o.cd ~= nil and o.cd > 0;
    local tint = o.dim and rgba(110, 110, 130, 255) or (cd and rgba(175, 175, 190, 255)) or rgba(255, 255, 255, 255);
    local rr = math.max(2, math.floor(math.min(iw, ih) * (ios and 0.2 or 0.12)));
    if (can_round == nil) then can_round = pcall(function () return dl.AddImageRounded ~= nil and true or error('none'); end); end
    local drawn = false;
    if (can_round) then
        drawn = pcall(function () dl:AddImageRounded(ref, { x0, y0 }, { x1, y1 }, { u0, v0 }, { u1, v1 }, tint, rr); end);
        if (not drawn) then can_round = false; end
    end
    if (not drawn) then dl:AddImage(ref, { x0, y0 }, { x1, y1 }, { u0, v0 }, { u1, v1 }, tint); end
    local gy = y1 - math.floor(ih * (ios and 0.28 or 0.42));   -- (fullui round 10, iOS: a short soft fade under the name, the picture bright)
    local clear, dark = rgba(4, 6, 20, 0), rgba(4, 6, 20, ios and 150 or 205);
    dl:AddRectFilledMultiColor({ x0, gy }, { x1, y1 }, clear, clear, dark, dark);
    local c, a, t = { 176, 190, 232 }, 150, 1;
    if (o.tone == 'gold' and not o.dim) then c, a, t = { 255, 207, 107 }, 255, 2;
    elseif (o.on) then c, a, t = { 120, 235, 180 }, 255, 2;
    elseif (o.lit) then c, a, t = { 150, 215, 255 }, 255, 2;
    elseif (RING[o.tone or ''] ~= nil) then c, a, t = RING[o.tone], 230, 2; end
    if (ios) then   -- (iOS: the system colours, a hairline at rest)
        c, a, t = IOS.rim, 200, 1;
        if (o.tone == 'gold' and not o.dim) then c, a, t = IOS.orange, 255, 2;
        elseif (o.on) then c, a, t = IOS.green, 255, 2;
        elseif (o.lit) then c, a, t = IOS.blue, 255, 2;
        elseif (o.tone == 'violet') then c, a, t = IOS.purple, 230, 2;
        elseif (o.tone == 'red') then c, a, t = IOS.red, 230, 2; end
    end
    if (o.dim) then a = 90; end
    dl:AddRect({ x0, y0 }, { x1, y1 }, rgba(c[1], c[2], c[3], a), rr, 0, t);
    if (down) then dl:AddRectFilled({ x0, y0 }, { x1, y1 }, rgba(255, 255, 255, 40), rr); end
end

-- A tile. o: label, sub, ref (icon), fallback (letters), cd (seconds), dim, on, lit, tone
-- ('gold'|'violet'|'red'|'green'), badge, badge_color, alert (0-1), fx, fx_sc, wide, right,
-- chips ({ {text, color}, ... } drawn small under the label), outline (color)
function K.tile(dl, id, x, y, w, h, o)
    K.pic(o);
    -- landscape (xi_land): the page's next cell of its 4 by 4 grid, the small text dropped
    local lx, ly, lw, lh = XL.cell();
    if (lx == false) then
        if (o.fx ~= nil) then XL.mark_closer(); end   -- on another page of ten: its dot glows
        return false;
    end
    if (lx ~= nil and XL.matte()) then
        return MT.tile(dl, id, lx, ly, lw, o) and not K.P.swiping;
    end
    if (lx ~= nil and XL.round()) then return K.round_tile(dl, id, lx, ly, lw, lh, o); end
    if (lx ~= nil) then x, y, w, h = lx, ly, lw, lh; o.sub, o.right, o.wide = nil, nil, nil; o.label = XL.fit(o.label, lw); end
    imgui.SetCursorScreenPos({ x, y });
    local clicked = imgui.InvisibleButton(id, { w, h });
    local down = imgui.IsItemActive();
    local fs = imgui.GetFontSize();
    local top, bot = { 58, 70, 124 }, { 20, 26, 62 };
    if (o.on) then top, bot = { 54, 132, 100 }, { 16, 60, 44 }; end
    if (o.tone == 'gold') then top, bot = { 150, 104, 40 }, { 66, 40, 12 }; end
    if (o.tone == 'violet') then top, bot = { 92, 66, 170 }, { 34, 22, 80 }; end
    if (o.tone == 'red') then top, bot = { 150, 52, 48 }, { 60, 16, 20 }; end
    if (o.tone == 'green') then top, bot = { 54, 132, 100 }, { 16, 60, 44 }; end
    local ios = K.ios();
    local A = ios and {} or art();   -- (iOS: no crystal faces)
    local face = A.tile_normal;
    if (o.on or o.lit) then face = A.tile_lit or face; end
    if (o.tone == 'gold' and not o.dim) then face = A.tile_ready or face; end
    if (o.dim or (o.cd ~= nil and o.cd > 0)) then face = A.tile_dim or face; end
    local T, TC, TR = skin.text, skin.text_center, skin.text_right;
    if (ios) then
        K.ios_face(dl, x, y, w, h, o, down);
    elseif (face ~= nil) then
        nine(dl, face, x, y, w, h);
        local tint = ({ violet = { 120, 70, 220 }, red = { 220, 60, 50 }, green = { 60, 200, 130 } })[o.tone or ''];
        if (tint ~= nil) then dl:AddRectFilled({ x + 3, y + 3 }, { x + w - 3, y + h - 3 }, rgba(tint[1], tint[2], tint[3], 70), 4); end
        if (down) then dl:AddRectFilled({ x + 2, y + 2 }, { x + w - 2, y + h - 2 }, rgba(255, 255, 255, 40), 4); end
        T, TC, TR = otext, otext_center, otext_right;
    else
        skin.gradient(dl, x, y, w, h, top, bot, 255);
        dl:AddRect({ x, y }, { x + w, y + h }, skin.with_alpha(o.on and { 170, 245, 205 } or ((K.theme() or {}).gilt or skin.GILT), down and 255 or 190), 5, 0, down and 2 or 1);
    end
    local fill = o.icon ~= nil and not o.wide;   -- (icons) the picture fills the tile, the name on its dark foot
    if (fill) then K.icon_fill(dl, o.icon, x, y, w, h, o, down, ios); T, TC, TR = otext, otext_center, otext_right; end
    if (o.fx ~= nil) then
        K.drawn_closer = true;
        local c = K.SC_COLOR[o.fx_sc or ''];
        if (c ~= nil) then dl:AddRectFilled({ x + 2, y + 2 }, { x + w - 2, y + h - 2 }, rgba(c[1], c[2], c[3], 55), 4); end
        K.fx(dl, o.fx, x + 2, y + 2, w - 4, h - 4, os.clock(), o.fx_amount or 1.4);
        if (c ~= nil) then dl:AddRect({ x, y }, { x + w, y + h }, rgba(c[1], c[2], c[3], math.floor(170 + 85 * math.sin(os.clock() * 5))), 6, 0, 2); end
    end
    if (o.tp ~= nil) then XR.tile_tp(dl, x, y, w, h, o.tp, o.tp_bonus); end   -- a WS: fills with TP under its name, rim at 1000
    if (VFX ~= nil) then pcall(VFX.tile, dl, id, x, y, w, h, o, clicked and not K.P.swiping); end   -- (vfx) over the icon, under the name
    if (o.outline ~= nil) then dl:AddRect({ x + 1, y + 1 }, { x + w - 1, y + h - 1 }, skin.with_alpha(o.outline, 230), 5, 0, 2); end
    local label = o.label;
    local badge, badge_color = o.badge, o.badge_color;
    if (o.wide) then
        local isz = math.min(h - 6, 30);
        local ix, iy = x + 6, y + math.floor((h - isz) / 2);
        local tx = x + 8;
        local wref = o.icon or o.ref;   -- (icons)
        -- a card too narrow for its picture and two lines of text beside it (PUP's stances): text only
        if (wref ~= nil and (x + w - (ix + isz + 6) - 6) < 44) then wref = nil; end
        if (wref ~= nil) then skin.image(dl, wref, ix, iy, isz, isz); tx = ix + isz + 6; end
        local avail = x + w - tx - 6;
        local right = o.right;
        local right_w = right and (skin.text_w(right) + 10) or 0;
        -- a narrow card (PUP's stances, four across): the right-hand note does not fit beside the
        -- text. The name takes line 1 (label_short), the sub line 2, and the note goes to a small
        -- corner badge (right_short) or away: never over the text (jobskin sweep)
        if (right ~= nil and right_w > avail * 0.4) then
            label = o.label_short or label;
            if (badge == nil and o.right_short ~= nil) then badge, badge_color = o.right_short, o.right_color; end
            right, right_w = nil, 0;
        end
        local room = avail - right_w;
        local line1 = (o.sub ~= nil) and (y + math.floor(h / 2) - fs) or (y + math.floor((h - fs) / 2));
        if (label ~= nil) then K.shrink_text(T, dl, tx, line1, C.white, label, room); end
        if (o.sub ~= nil) then K.shrink_text(T, dl, tx, y + math.floor(h / 2), o.sub_color or C.dim, o.sub, room); end
        if (right ~= nil) then TR(dl, x + w - 6, y + math.floor((h - fs) / 2), o.right_color or C.gold, right); end
    else
        -- a badge (Pet AI's "passive", Auto's "off") has its own line at the top: the icon starts under it
        local btop = (badge ~= nil and not fill) and math.floor(fs * K.SMALL) or 0;
        local room = h - btop - ((label ~= nil) and (fs + 2) or 4);
        local isz = math.max(8, math.min(room - 2, w - 8, 34));
        local ix, iy = x + math.floor((w - isz) / 2), y + btop + 2 + math.floor((room - isz) / 2);
        if (fill) then   -- (icons) the status icon only as a small badge, while its buff is on
            if (o.ref ~= nil and o.lit) then local b = math.max(8, math.floor(math.min(w, h) * 0.26)); skin.image(dl, o.ref, x + 5, y + 5, b, b); end
        elseif (o.ref ~= nil) then skin.image(dl, o.ref, ix, iy, isz, isz);
        elseif (o.fallback ~= nil and not (o.cd ~= nil and o.cd > 0)) then TC(dl, x, iy + math.floor((isz - fs) / 2), w, o.fallback_color or C.gold, o.fallback); end
        if (label ~= nil) then   -- a long name: smaller (down to 80%) before it is shortened ("Activate", not "Activat.")
            local tw = skin.text_w(label);
            if (tw <= w - 4) then TC(dl, x, y + h - fs - 1, w, o.label_color or C.white, label);
            else
                local base = K.font_scale or 0.62;
                imgui.SetWindowFontScale(base * math.max(0.8, (w - 4) / tw));
                local fs2 = imgui.GetFontSize();
                pcall(TC, dl, x, y + h - fs2 - 1, w, o.label_color or C.white, skin.fit(label, w - 4));
                imgui.SetWindowFontScale(base);
            end
        end
    end
    if (o.dim and face == nil) then
        if (ios) then dl:AddRectFilled({ x, y }, { x + w, y + h }, rgba(0, 0, 0, 130), 10);
        else dl:AddRectFilled({ x + 1, y + 1 }, { x + w - 1, y + h - 1 }, rgba(6, 6, 22, 150), 5); end
    end
    if (o.win ~= nil) then XR.tile_window(dl, x, y, w, h, o.win, K.SC_COLOR[o.fx_sc or ''] or C.green); end   -- a closer: time left
    if (o.wsv ~= nil) then XR.tile_status(dl, x, y, w, h, o.wsv); end   -- not engaged: the WS queue's step (xi_wsq)
    if (o.cd ~= nil and o.cd > 0) then
        if (ios) then dl:AddRectFilled({ x, y }, { x + w, y + h }, rgba(0, 0, 0, 150), 10);
        else dl:AddRectFilled({ x + 1, y + 1 }, { x + w - 1, y + h - 1 }, rgba(4, 4, 16, face and 90 or 175), 5); end
        TC(dl, x, y + math.floor((h - fs) / 2), w, C.white, skin.fmt_cd(o.cd));
    end
    if (badge ~= nil) then   -- small, kept inside the tile and clear of the pips
        local pw = (o.pips ~= nil) and (#o.pips * 8 + 6) or 4;
        K.small(function () TR(dl, x + w - 3, y + 1, badge_color or C.white, skin.fit(badge, w - pw - 4)); end);
    end
    if (o.badge_left ~= nil) then T(dl, x + 4, y + 2, o.badge_left_color or C.white, o.badge_left); end
    if (o.pips ~= nil) then   -- small dots across the top: { {color, filled}, ... }
        local px = x + 5;
        for _, p in ipairs(o.pips) do
            local col = skin.with_alpha(p[1], p[2] and 255 or 90);
            if (p[2]) then dl:AddCircleFilled({ px + 3, y + 5 }, 3, col); else dl:AddCircle({ px + 3, y + 5 }, 3, col, 10, 1); end
            px = px + 8;
        end
    end
    if (o.bar ~= nil) then   -- a thin gauge along the foot: { frac, color }
        local f = math.max(0, math.min(1, o.bar[1]));
        dl:AddRectFilled({ x + 4, y + h - 4 }, { x + w - 4, y + h - 2 }, rgba(0, 0, 0, 160));
        dl:AddRectFilled({ x + 4, y + h - 4 }, { x + 4 + math.floor((w - 8) * f), y + h - 2 }, skin.with_alpha(o.bar[2] or C.green, 255));
    end
    if (o.lit and face == nil) then
        if (ios) then dl:AddRect({ x, y }, { x + w, y + h }, skin.with_alpha(IOS.blue, 255), 10, 0, 2);
        else dl:AddRect({ x, y }, { x + w, y + h }, rgba(255, 226, 130, 255), 6, 0, 2); end
    end
    if (o.alert ~= nil and o.alert > 0) then
        dl:AddRect({ x - 1, y - 1 }, { x + w + 1, y + h + 1 }, rgba(255, 90, 70, math.floor(255 * o.alert)), 7, 0, 2);
    end
    return clicked and not K.P.swiping;
end

-- small text (badges): the band's font at K.SMALL, for fn's drawing
K.SMALL = 0.8;
K.font_scale = 0.62;
function K.small(fn)
    local base = K.font_scale or 0.62;
    imgui.SetWindowFontScale(base * K.SMALL);
    pcall(fn);
    imgui.SetWindowFontScale(base);
end
-- a line of text in w: drawn smaller (down to 80%) when it would not fit, and only then shortened
function K.shrink_text(T, dl, x, y, color, str, w)
    local tw = skin.text_w(str);
    if (tw <= w) then T(dl, x, y, color, str); return; end
    local base = K.font_scale or 0.62;
    local fs = imgui.GetFontSize();
    imgui.SetWindowFontScale(base * math.max(0.8, w / tw));
    local fs2 = imgui.GetFontSize();
    pcall(T, dl, x, y + math.floor((fs - fs2) / 2), color, skin.fit(str, w));
    imgui.SetWindowFontScale(base);
end

function K.row(x, w, n, gap)
    gap = gap or 4;
    local cw = (w - gap * (n - 1)) / n;
    return function (i, span) span = span or 1; return math.floor(x + (i - 1) * (cw + gap)), math.floor(cw * span + gap * (span - 1)); end;
end

function K.letters(name)
    local s = name:gsub('[^%a ]', '');
    local a, b = s:match('^(%a)%a*%s+(%a)');
    if (a ~= nil) then return (a .. b):upper(); end
    return s:sub(1, 2);
end

function K.short(name, max)
    max = max or 10;
    if (#name <= max) then return name; end
    local s = name:gsub('^Blade: ', ''):gsub('^Tachi: ', ''):gsub(' Maneuver$', ''):gsub('^Utsusemi: ', 'Utsu '):gsub('Curing Waltz', 'C.Waltz');
    if (#s <= max) then return s; end
    return s:sub(1, max - 1) .. '.';
end

---------------------------------------------------------------------------
-- Header and pages
---------------------------------------------------------------------------
-- pages: list of { name, draw = function (dl, x, y, w, rh, st) }
function K.header(dl, x, y, w, st, pages, extra, o)
    o = o or {};
    local fs = imgui.GetFontSize();
    local P = K.P;
    imgui.SetCursorScreenPos({ x, y });
    if (imgui.InvisibleButton('##bk_name', { 74, fs + 2 }) and not P.swiping) then P.page = 1; end
    if (LY ~= nil and not o.own) then pcall(LY.hold_name, K); end   -- (layout) held: the page editor
    local title = pages[P.page] and pages[P.page].name or '';
    local th = K.theme();
    local ios = K.ios();
    skin.text(dl, x, y, ios and IOS.label or (th and th.title or C.gold), title);
    local dx = x + skin.text_w(title) + 8;
    local A = art();
    if (ios) then A = { }; end   -- (iOS: the page dots plain, no crystal)
    -- the page to point at while a chain is open and this page has nothing that closes it
    local hint = nil;
    if (st.chain ~= nil and st.chain.closable and not P.here_closer) then
        local any = false;
        for _, n in ipairs(o.ws_list or {}) do if (K.chain_result(st.chain.props, n)) then any = true; break; end end
        local best = nil;
        for i, t in pairs(P.page_closer or {}) do
            if (i ~= P.page and st.now - t < 60 and (best == nil or t > P.page_closer[best])) then best = i; end
        end
        if (best == nil and any) then
            for i, pg in ipairs(pages) do if (pg.name == 'FIGHT' and i ~= P.page) then best = i; end end
        end
        hint = best;
    end
    for i = 1, #pages do
        local on = i == P.page;
        local dot = on and A.dot or A.dot_off;
        if (dot ~= nil) then
            local d = math.floor(fs * 0.8);
            dl:AddImage(dot, { dx, y + math.floor((fs - d) / 2) }, { dx + d, y + math.floor((fs - d) / 2) + d }, { 0, 0 }, { 1, 1 }, rgba(255, 255, 255, 255));
            dx = dx + d + 3;
        else
            if (ios) then
                dl:AddRectFilled({ dx, y + fs / 2 - 2 }, { dx + (on and 10 or 4), y + fs / 2 + 2 }, skin.with_alpha(IOS.label2, on and 235 or 90), 2);
            else
            dl:AddRectFilled({ dx, y + fs / 2 - 2 }, { dx + (on and 10 or 4), y + fs / 2 + 2 }, skin.with_alpha(on and (th and th.accent or { 255, 207, 107 }) or (th and th.accent_dim or { 86, 102, 156 }), 255), 2);
            end
            dx = dx + (on and 13 or 7);
        end
        if (hint == i) then   -- a small pulsing dot in the chain's colour, and the page's name
            local c = K.SC_COLOR[st.chain.props[1]] or { 140, 230, 170 };
            dl:AddCircleFilled({ dx + 2, y + 2 }, 2.5, rgba(c[1], c[2], c[3], math.floor(150 + 105 * st.pulse)));
            local word = '>' .. (pages[i].name or '');
            skin.text(dl, dx + 6, y, c, word);
            dx = dx + 8 + skin.text_w(word);
        end
    end
    -- right side: a note (casting, a refusal), then TP with a bar
    local right = XT.text(st.tp, st.tp_bonus);
    local note = extra;
    local note_color = C.amber;
    if (note == nil and st.chain ~= nil) then   -- the open chain: its name and seconds left, in its colour
        local win = XR.window(st.chain, st.now);
        note = win and (win.open and ('%s %.1fs'):format(st.chain.sc or st.chain.name or '', win.left)
            or ('%s in %.1fs'):format(st.chain.sc or st.chain.name or '', win.left)) or nil;
        note_color = XR.col(win, K.SC_COLOR[st.chain.props[1]] or C.green);
    end
    if (K.st.casting and st.now - K.st.cast_at < 12) then note, note_color = 'casting', C.amber; end
    if (K.st.refused ~= nil and st.now - (K.st.refused_at or 0) < 1.5) then note, note_color = K.st.refused, C.amber; end
    local rw = skin.text_w(right) + 8 + (note and (skin.text_w(note) + 10) or 0);
    local bx = math.max(dx + 6, x + 110);
    local bw = math.max(30, w - (bx - x) - rw);
    local by = y + math.floor(fs / 2) - 3;
    local frac = math.min(1, st.tp / 3000);
    local ready = st.tp >= 1000;
    if (ios) then   -- iOS's progress bar: a grey capsule, filled blue (orange from 1000)
        dl:AddRectFilled({ bx, by }, { bx + bw, by + 6 }, skin.with_alpha(IOS.rim, 255), 3);
        if (frac > 0) then dl:AddRectFilled({ bx, by }, { bx + math.max(6, bw * frac), by + 6 }, skin.with_alpha(ready and IOS.orange or IOS.blue, 255), 3); end
    else
    skin.strip(dl, bx, by, bw, 6, frac, ready and C.tpws_a or C.tp_a, ready and C.tpws_b or C.tp_b);
    end
    XT.stripe(dl, bx, by, bw, st.tp, st.tp_bonus, st.now);   -- the weapons' TP bonus (and Moonshade), striped
    local fxk = st.chain and K.FX_OF[st.chain.props[1]] or (ready and 'tp' or nil);
    if (fxk ~= nil) then K.fx(dl, fxk, bx - 2, y - 1, bw + 4, fs + 3, st.now, st.chain and 1.6 or 1); end
    for k = 1, 2 do
        local nx = bx + math.floor(bw * k / 3);
        dl:AddLine({ nx, by - 1 }, { nx, by + 7 }, rgba(255, 255, 255, 150), 1);
    end
    skin.text_right(dl, x + w, y, ios and (ready and IOS.orange or IOS.label2) or (ready and C.gold or C.dim), right);
    if (note ~= nil) then skin.text_right(dl, x + w - skin.text_w(right) - 10, y, note_color, note); end
    if (st.chain ~= nil) then   -- the chain's time left: a line under the header, the whole width
        XR.bar(dl, x, y + fs + 1, w, XR.window(st.chain, st.now), K.SC_COLOR[st.chain.props[1]] or C.green, 2);
    end
    return y + fs + 4;
end

-- The Matte black look's band (xi_matte): the tabs (xi_tabs), then the open one's groups of square tiles, two rows upright and
-- one in the strip. More than fits goes on to the right: a drag slides it, and a swipe from its end (or on a tab that fits)
-- turns to the next tab. A drag is never a tap. Every band's tabs go through here: tabs { name, groups | draw }, P the band's
-- own place and swipe. o: MT.header's, and chain (props, closable), ws_list. False: it could not be drawn (said once), and
-- the band draws as it always has.
local SLOP = 14;
function K.matte_pages(w, h, P, tabs, st, o)
    local ok, err = pcall(function ()
        local dl = imgui.GetWindowDrawList();
        local x, y = v2(imgui.GetCursorScreenPos());
        local x0, y0, w0 = x, y, w;
        local strip = MT.strip();
        if (strip) then   -- (the app lays its metal behind a turned screen's band: the black ground is ours)
            local ds = imgui.GetIO().DisplaySize;
            local sw, sh = ds.x or ds[1], ds.y or ds[2];
            dl:PushClipRect({ 0, 0 }, { sw, sh }, false); dl:AddRectFilled({ 0, 0 }, { sw, sh }, rgba(9, 9, 11, 255), 0); dl:PopClipRect();
            h = h - require('xi_strip').foot();
        end
        x, w, y, h = x + 4, w - 8, y + 2, h - 4;
        for _, t in ipairs(tabs) do if (t.groups == nil) then t.groups = { { draw = t.draw, key = t.name } }; end end
        local at = 1;
        for i, t in ipairs(tabs) do if (t.name == P.tab) then at = i; end end
        if (P.tab ~= tabs[at].name) then P.tab, P.slide, P.off = tabs[at].name, 0, 0; end
        local k = MT.scale(w, h);
        local head = (strip and h < 70) and 17 or (strip and h < 88) and 20 or MT.HEAD * k;   -- (the cover's strip: every unit to the tiles)
        local top, avail = y + head, h - head;
        local pw = strip and w or K.equip(dl, x, top, w, avail);   -- (off here unless /bands gear on or status on)
        local function name_for(g, room)
            if (g.label == nil) then return nil; end
            if (g.abbr ~= nil and MT.w('bold', 11, g.label) > room) then return g.abbr; end
            return MT.fit('bold', 11, g.label, room);
        end
        local function layout(t)
            local ns, lw = {}, {};
            for i, g in ipairs(t.groups) do
                ns[i] = math.max(1, g.list ~= nil and #g.list or XL.matte_seen(g.key) or 12);
                if (g.label ~= nil and (not strip or i > 1)) then lw[i] = strip and MT.w('bold', 11, name_for(g, 62)) or 0; end
            end
            return XL.matte_layout(pw, avail - (strip and 1 or 2), ns, lw, strip, k);
        end
        local lay = layout(tabs[at]);
        local sig = P.tab;
        for _, g in ipairs(tabs[at].groups) do sig = sig .. '/' .. tostring(g.key); end
        if (P.sig ~= sig) then P.sig, P.slide, P.vel, P.from = sig, 0, 0, nil; end   -- (another tab, or one of its menus)
        P.slide = math.max(0, math.min(lay.max, P.slide or 0));

        -- the finger
        local dx = 0;
        local held, let = imgui.IsMouseDown(0) == true, imgui.IsMouseReleased(0) == true;
        if (held or let) then dx = v2(imgui.GetMouseDragDelta(0, 0)); end
        P.swiping = math.abs(dx) > SLOP;
        K.P.swiping = P.swiping;
        local span, turn = pw + 16, 0;
        if (held or let) then
            if (P.from == nil) then P.from, P.vel, P.dx = P.slide, 0, dx; end
            if (P.swiping) then
                local want = P.from - (dx - (dx > 0 and SLOP or -SLOP));
                P.slide = math.max(0, math.min(lay.max, want));
                local past = P.slide - want;   -- (beyond an end: the next tab comes in, if the drag began there)
                local ends = (past < 0 and P.from >= lay.max - 1) or (past > 0 and P.from <= 1);
                P.off = ends and past or past * 0.3;
                P.vel = dx - P.dx;
                if (let and ends and math.abs(past) > 36) then turn = past < 0 and 1 or -1; end
            end
            P.dx = dx;
            if (let) then P.from = nil; end
        else
            P.from = nil;
            P.off = (P.off or 0) * 0.72; if (math.abs(P.off) < 0.5) then P.off = 0; end
            if (math.abs(P.vel or 0) > 0.5) then P.slide = math.max(0, math.min(lay.max, P.slide - P.vel)); P.vel = P.vel * 0.93; else P.vel = 0; end
        end
        local function go(i)
            at = i; P.tab, P.slide, P.vel, P.from = tabs[i].name, 0, 0, nil;
            lay = layout(tabs[i]); P.sig = nil;
        end
        if (turn ~= 0 and #tabs > 1) then go((at - 1 + turn) % #tabs + 1); P.off = P.off + turn * span; end

        -- the tab to point at while a chain is open and what is shown has nothing that closes it
        P.closer = P.closer or {};
        local hint = nil;
        if (o.chain ~= nil and o.chain.closable ~= false and not P.here_closer) then
            local best = nil;
            for i, t in ipairs(tabs) do
                local c = P.closer[t.name];
                if (i ~= at and c ~= nil and os.clock() - c < 60 and (best == nil or c > best)) then hint, best = i, c; end
            end
            if (hint == nil and tabs[at].name ~= 'FIGHT') then
                for _, n in ipairs(o.ws_list or {}) do
                    if (K.chain_result(o.chain.props, n)) then
                        for i, t in ipairs(tabs) do if (t.name == 'FIGHT') then hint = i; end end
                        break;
                    end
                end
            end
        end
        o.tabs, o.cur, o.swiping, o.k, o.head = {}, at, P.swiping, k, head;
        for i, t in ipairs(tabs) do o.tabs[i] = { name = t.name, hint = hint == i and (K.SC_COLOR[o.chain.props[1]] or C.green) or nil }; end
        local _, tab = MT.header(dl, x, y, w, '', o);
        if (tab ~= nil) then go(tab); P.off = 0; K.haptic('tick'); end

        local rh = math.max(24, math.floor((avail - 8) / 3));
        local function draw_tab(i, px, lay, slide)
            local t = tabs[i];
            MT.closer = false;
            for gi, g in ipairs(t.groups) do
                local gx = px - slide;
                imgui.PushID('mt_' .. tostring(g.key));
                XL.matte_group(lay, gi, gx, top, g.key, px, px + pw);
                local okp, errp = pcall(function ()
                    if (g.list == nil) then g.draw(dl, px - 20000, top, pw, rh, st); return; end   -- (what is not a tile: off the panel)
                    for c, spec in ipairs(g.list) do K.spec_tile(dl, ('##%s_%d'):format(g.key, c), px - 20000, top, pw, rh, spec, st); end
                end);
                XL.finish();
                imgui.PopID();
                if (not okp) then error(errp, 0); end
                -- the group's name: over it, and at the edge while the group slides by; before it in the strip
                if (g.label ~= nil and strip and gi > 1) then
                    local nx = gx + lay.at[gi].name;
                    dl:AddRectFilled({ nx - 7, top + 6 }, { nx - 6, top + lay.s - 4 }, rgba(70, 70, 76, 255), 0);
                    MT.text(dl, 'bold', 11, nx, top + lay.s / 2 - 7, MT.NAME, name_for(g, 62));
                elseif (g.label ~= nil and not strip) then
                    local a, b = gx + lay.at[gi].x, gx + lay.at[gi].x + lay.col[gi] * lay.px - (lay.px - lay.s);
                    local s = name_for(g, (gi == #t.groups and lay.max == 0) and math.max(b, px + pw) - a or b - a);   -- (the last one has the room beside it)
                    local tw = MT.w('bold', 11, s);
                    local nx = math.max(a, math.min(px, b - tw));
                    if (nx + tw > px and nx < px + pw) then
                        MT.text(dl, 'bold', 11, nx, top - 2, MT.NAME, s);
                        if (b - nx - tw > 14) then dl:AddRectFilled({ nx + tw + 6, top + 5 }, { b, top + 6 }, rgba(58, 58, 62, 255), 0); end
                    end
                end
            end
            if (lay.max > 0) then   -- where you are in it
                local f, by = pw / lay.total, top + avail + 0.5;
                dl:AddRectFilled({ px, by }, { px + pw, by + 1.5 }, rgba(44, 44, 46, 255), 0.7);
                dl:AddRectFilled({ px + (pw - pw * f) * slide / lay.max, by }, { px + (pw - pw * f) * slide / lay.max + pw * f, by + 1.5 }, rgba(150, 150, 158, 255), 0.7);
            end
            if (MT.closer) then P.closer[t.name] = os.clock(); end
        end
        local off = math.floor(P.off or 0);
        imgui.PushClipRect({ x - 4, top - 4 }, { x + pw + 4, top + avail + 4 }, true);
        local okd, errd = pcall(function ()
            draw_tab(at, x + off, lay, P.slide);
            P.here_closer = MT.closer;
            if (math.abs(off) > 2 and #tabs > 1) then
                local i = (at - 1 + (off < 0 and 1 or -1)) % #tabs + 1;
                draw_tab(i, x + off + (off < 0 and span or -span), layout(tabs[i]), 0);
            end
        end);
        imgui.PopClipRect();
        imgui.SetCursorScreenPos({ x0, y0 });
        imgui.Dummy({ w0, 1 });
        if (not okd) then error(errd, 0); end
    end);
    if (not ok) then K.matte_broken = true; K.msg('matte: ' .. tostring(err)); end
    return ok;
end
-- The five tabs for a band's pages (xi_tabs), or the pages as they are if that fails (said once)
function K.tabs(pages, st, own)
    local ok, t = pcall(function () return require('xi_tabs').tabs(K, pages, st, own); end);
    if (ok and type(t) == 'table' and #t > 0) then return t; end
    if (K.st.tabs_err == nil) then K.st.tabs_err = true; K.msg('tabs: ' .. tostring(t)); end
    if (type(pages) == 'function') then pages = pages(); end
    return pages;
end

-- The band: header, then the page under the finger (swipe between pages). A skillchain
-- never replaces the page: closers glow in place (K.tile's fx) and the header shows it.
function K.draw_band(w, h, st, pages, o)
    o = o or {};
    imgui.SetWindowFontScale(0.62); K.font_scale = 0.62;
    if (st == nil or #pages == 0) then imgui.TextDisabled(K.name .. ': waiting for the game.'); return; end
    if (LY ~= nil and not o.own) then   -- (layout) the page editor while open; else your layout of the band's pages
        if (K.dual() and xi.panel.dual_edit ~= nil and xi.panel.dual_edit()) then   -- the Kraken sheet's "Edit band"
            if (LY.editing) then pcall(LY.close); else pcall(LY.open, K); end
        end
        if (LY.editing) then
            local okE, errE = pcall(LY.draw_editor, K, w, h, st, pages);
            if (not okE) then LY.editing = false; K.msg('page editor: ' .. tostring(errE)); end
            return;
        end
        local okL, lp = pcall(LY.pages, K, pages, st);
        if (okL and type(lp) == 'table' and #lp > 0) then pages = lp; end
    end
    local matte = K.matte();
    local okV, vp = false, nil;
    if (matte) then okV, vp = true, K.tabs(pages, st, o.tabs_own);   -- the Matte black look: Fight, Job abilities, Magic, Items, Pet (xi_tabs)
    else okV, vp = pcall(V.pages, K, pages, st); end   -- only what works now (xi_usable)
    if (okV and type(vp) == 'table' and #vp > 0) then pages = vp;
    elseif (not okV and K.st.usable_err == nil) then K.st.usable_err = true; K.msg('usable: ' .. tostring(vp)); end
    if (matte) then   -- its tabs across the top, square tiles
        local win = st.chain and XR.window(st.chain, st.now) or nil;
        local wc = win and XR.col(win, K.SC_COLOR[st.chain.props[1]] or C.green) or nil;
        local note, nc = o.note, C.amber;
        if (note == nil and win ~= nil) then note, nc = XR.note(st.chain, st.now, wc); end
        if (K.st.casting and st.now - K.st.cast_at < 12) then note, nc = 'casting', C.amber; end
        if (K.st.refused ~= nil and st.now - (K.st.refused_at or 0) < 1.5) then note, nc = K.st.refused, C.amber; end
        if (K.matte_pages(w, h, K.P, pages, st, { note = note, note_color = nc, win = win, win_color = wc, extra = o.extra, extra_color = o.extra_color,
            chain = st.chain, ws_list = o.ws_list, on_name = (LY ~= nil and not o.own) and function () LY.hold_name(K); end or nil })) then return; end
    end
    K.COLS = K.stats_on() and not K.float_bare() and 4 or 5;
    if (not XL.on() and not XL.fan() and not K.dual()) then   -- portrait: five across (four beside the Status box)
        local okf, fitted = pcall(K.fit_pages, pages, st);
        if (okf and fitted ~= nil and #fitted > 0) then pages = fitted; end
    end
    local P = K.P;
    if (P.page > #pages) then P.page = 1; end
    local ok, err = pcall(function ()
        local dl = imgui.GetWindowDrawList();
        local x, y = v2(imgui.GetCursorScreenPos());
        local dx = 0;
        local held = imgui.IsMouseDown(0);
        if (held or imgui.IsMouseReleased(0)) then dx = v2(imgui.GetMouseDragDelta(0, 0)); end
        if (K.filter_dx ~= nil) then dx = K.filter_dx(dx) or dx; end   -- a page that takes drags (xi_skygrid) keeps them from the swipe
        P.swiping = math.abs(dx) > 22;
        local span = w + 12;
        -- A skillchain never takes the band over: the page stays, every tile stays live, and the
        -- tiles that would close it glow where they are. The header shows the chain and, when this
        -- page has no closer, points at the page that does.
        if (imgui.IsMouseReleased(0) and math.abs(dx) > 50) then
            P.page = ((P.page - 1 + (dx < 0 and 1 or -1)) % #pages) + 1;
            P.off = dx - (dx > 0 and 22 or -22) + (dx < 0 and span or -span);
        elseif (held and P.swiping) then
            P.off = dx - (dx > 0 and 22 or -22);
        else
            P.off = (P.off or 0) * 0.72;
            if (math.abs(P.off) < 0.5) then P.off = 0; end
        end
        if (XL.fan()) then   -- landscape's fans (xi_land): ten round tiles, pages of ten, the strip
            local ds = imgui.GetIO().DisplaySize;
            local pw, ph = (ds.x or ds[1] or w), (ds.y or ds[2] or h);
            P.sub = P.sub or 1;
            if (imgui.IsMouseReleased(0) and math.abs(dx) > 50) then   -- (the page above already turned: back, then by tens)
                P.page = ((P.page - 1 - (dx < 0 and 1 or -1)) % #pages) + 1;
                if (dx < 0) then
                    if (P.sub < XL.subs(P.page)) then P.sub = P.sub + 1; else P.page, P.sub = P.page % #pages + 1, 1; end
                else
                    if (P.sub > 1) then P.sub = P.sub - 1; else P.page = (P.page - 2) % #pages + 1; P.sub = XL.subs(P.page); end
                end
                K.haptic('tick');
            end
            P.off = 0;
            P.sub = math.max(1, math.min(P.sub, XL.subs(P.page)));
            local dots, cur = {}, 1;
            for i = 1, #pages do
                for sb = 1, XL.subs(i) do
                    dots[#dots + 1] = { closer = XL.closer_recent(i, sb) };
                    if (i == P.page and sb == P.sub) then cur = #dots; end
                end
            end
            imgui.SetWindowFontScale(0.62); K.font_scale = 0.62;
            imgui.PushClipRect({ 0, 0 }, { pw, ph }, false);
            if (K.stats_on() and XL.geometry ~= nil) then   -- the Status line, just above the strip
                local okg, g = pcall(XL.geometry, pw, ph);
                if (okg and g and g.strip) then XS.compact(dl, g.strip[1], g.strip[2] - imgui.GetFontSize() - 8, g.strip[3], true); end
            end
            XL.strip(dl, pw, ph, dots, cur, st.tp, st.tp_bonus, st.chain and {
                win = XR.window(st.chain, st.now), col = XR.col(XR.window(st.chain, st.now), K.SC_COLOR[st.chain.props[1]] or C.green), name = st.chain.sc or st.chain.props[1] } or nil);
            P.page_closer = P.page_closer or {};
            imgui.PushID('bk_page' .. P.page);
            K.drawn_closer = false;
            XL.begin(0, 0, pw, ph, P.page, P.sub);
            pages[P.page].draw(dl, x - 20000, y, w, math.max(24, math.floor((h - 10) / 3)), st);   -- (what is not a tile: off the panel)
            XL.finish();
            if (K.drawn_closer) then P.page_closer[P.page] = st.now; end
            P.here_closer = K.drawn_closer;
            imgui.PopID();
            imgui.PopClipRect();
            imgui.SetCursorScreenPos({ x, y });
            imgui.Dummy({ w, 1 });
            return;
        end
        local land = XL.on();
        if (land) then imgui.SetWindowFontScale(XL.FONT); K.font_scale = XL.FONT; end   -- landscape's narrow tiles
        local avail;
        local ssub, npg, cpg = nil, #pages, P.page;   -- (strip) a page cut into rows a swipe goes through, a dot each
        if (land and strip_on()) then
            ssub = K.fan_step(P, #pages, dx);
            if (ssub ~= nil) then npg, cpg = K.fan_dots(P, #pages); end
        end
        if (land) then   -- landscape: the bar (dots, TP and its bonus) and a 4 by 4 page; no header strip
            y = XL.bar(dl, x, y, w, npg, cpg, st.tp, st.tp_bonus);
            avail = h - XL.BAR - 2;
            if (K.stats_on() and ssub == nil) then local used = XS.compact(dl, x, y, w) + 2; y = y + used; avail = avail - used; end   -- (the strip: no room)
        else
            y = K.header(dl, x, y, w, st, pages, o.note, o);
            avail = h - (imgui.GetFontSize() + 4) - 2;
        end
        if (not land) then w = K.equip(dl, x, y, w, avail); end   -- worn gear: stays while the pages swipe
        local rh = math.max(24, math.floor((avail - 8) / 3));
        P.page_closer = P.page_closer or {};
        local function draw_page(i, px)
            imgui.PushID('bk_page' .. i);
            K.drawn_closer = false;
            if (land) then XL.begin(px, y, w, avail, i, ssub); end
            pages[i].draw(dl, px, y, w, rh, st);
            XL.finish();
            if (K.drawn_closer) then P.page_closer[i] = st.now; end
            imgui.PopID();
        end
        local off = math.floor(P.off or 0);
        imgui.PushClipRect({ x - 2, y - 2 }, { x + w + 2, y + avail + 2 }, true);
        draw_page(P.page, x + off);
        P.here_closer = K.drawn_closer;
        if (off < 0) then draw_page(P.page % #pages + 1, x + off + span); end
        if (off > 0) then draw_page((P.page - 2) % #pages + 1, x + off - span); end
        imgui.PopClipRect();
        imgui.SetCursorScreenPos({ x, y });
        imgui.Dummy({ w, 1 });
    end);
    if (not ok) then imgui.TextColored({ 1, 0.5, 0.4, 1 }, K.name .. ': ' .. tostring(err)); end
end

---------------------------------------------------------------------------
-- Tiles from a spec (the bands' page tables are lists of these, 5 to a row)
--   { t = 'ja', n = 'Berserk', tgt = '<me>', sp = true }    job ability (sp: two presses)
--   { t = 'ma', n = 'Cure IV', tgt = '<stpt>' }               spell
--   { t = 'ws', n = 'Savage Blade' }                          weapon skill (chain glow)
--   { t = 'pet', n = 'Fight', tgt = '<t>', timer = 102 }      pet command
--   { t = 'lac', cmd = 'naegling', label = 'Naegling', on = fn() }   profile command
--   { t = 'fn', label = '...', fn = fn(st), dim = fn(st), on = fn(st), sub = ... }
--       (for landscape's round tiles, what its picture is: ws = 'Savage Blade' | ra = true | item = 'Naegling' | icon = name)
--   { t = 'ra' }  { t = 'item', n = 'Remedy' }  { t = 'lockstyle' }  { t = 'top', list = ws }
-- span = 2 makes a tile two wide.
---------------------------------------------------------------------------
K.ICON = {};    -- name -> status icon id (bands add theirs)
local function icon_ref(name) local id = K.ICON[name]; return id and skin.status_icon(id) or nil; end

local function val(v, st) if (type(v) == 'function') then return v(st); end return v; end

function K.spec_tile(dl, id, x, y, w, h, t, st)
    local o = { label = val(t.label, st) or K.short(t.n or '?'), fallback = t.n and K.letters(t.n) or nil, wide = t.span ~= nil and t.span > 1 };
    o.sub = val(t.sub, st);
    o.badge, o.badge_color = val(t.badge, st), t.badge_color;
    if (t.extra) then local ex = t.extra(st) or {}; for k, v in pairs(ex) do o[k] = v; end end
    local act;
    if (t.t == 'ja' or t.t == 'sp') then
        local sp = t.sp or t.t == 'sp';
        local known = t.always or K.knows(t.n);
        o.cd, o.ref = K.recast(t.n), icon_ref(t.n);
        o.lit = o.ref ~= nil and st.buffs[K.ICON[t.n]] ~= nil;
        if (sp) then o.tone = 'violet'; if (K.armed(t.n)) then o.label, o.label_color, o.alert = 'Sure?', C.amber, st.pulse; end end
        o.dim = o.dim or not known;
        act = function () if (not known) then return K.refuse('not learned'); end
            if (sp) then K.two_press(t.n, function () K.ja(t.n, val(t.tgt, st)); end) else K.ja(t.n, val(t.tgt, st)); end end;
    elseif (t.t == 'ma') then
        local known, why = K.can_cast(t.n);
        o.cd = K.spell_cd(t.n);
        o.dim = o.dim or not known or (K.st.casting and st.now - K.st.cast_at < 12);
        o.ref = icon_ref(t.n);
        act = function () if (not known) then return K.refuse(why or 'not learned'); end K.ma(t.n, val(t.tgt, st)); end;
    elseif (t.t == 'ws' or t.t == 'top') then
        local n = t.n;
        if (t.t == 'top') then n = (val(t.list, st) or {})[1]; end
        if (n == nil) then o.label, o.dim = 'No WS', true; act = function () K.refuse('no WS'); end
        else
            local res = st.chain and st.chain.closable and K.chain_result(st.chain.props, n) or nil;
            o.label = t.t == 'top' and n or K.short(n);
            local wsok = t.t == 'top' or K.has_ws(n);   -- a fixed WS tile dims (in place) when the weapon in hand lacks it
            o.tone, o.dim = 'gold', not wsok;   -- under 1000 TP: not dimmed, it fills (xi_wsready)
            if (st.tp < 1000) then o.tone = nil; end
            o.lit = wsok and st.tp >= 1000 and res ~= nil;
            if (wsok) then XR.ws_opts(o, st.tp, st.tp_bonus, res and XR.window(st.chain, st.now) or nil, n); end
            if (res) then o.fx, o.fx_sc, o.badge, o.badge_color = K.FX_OF[res], res, res:sub(1, 4), C.green; end
            if (t.t == 'top') then o.wide = true; o.sub = res and ('closes ' .. res) or (st.tp >= 1000 and 'ready' or 'needs 1000 TP'); o.sub_color = res and C.green or nil; o.right = st.tp >= 1000 and tostring(st.tp) or nil; end
            act = function () if (not wsok) then return K.refuse('not with this weapon'); end K.ws(n, st.tp); end;
        end
    elseif (t.t == 'pet') then
        o.cd = t.timer and K.timer(t.timer) or K.recast(t.n);
        o.dim = o.dim or (t.needs_pet ~= false and st.pet == nil);
        if (t.sp) then o.tone = 'violet'; if (K.armed(t.n)) then o.label, o.label_color, o.alert = 'Sure?', C.amber, st.pulse; end end
        act = function ()
            if (t.needs_pet ~= false and st.pet == nil) then return K.refuse('no pet'); end
            if (t.sp) then K.two_press(t.n, function () K.pet_cmd(t.n, val(t.tgt, st), t.timer); end) else K.pet_cmd(t.n, val(t.tgt, st), t.timer); end
        end;
    elseif (t.t == 'lac') then
        o.on = val(t.on, st);
        act = function () K.lac(t.cmd); end;
    elseif (t.t == 'ra') then
        o.label = t.label or 'Shoot'; o.fallback = 'RA';
        act = function () K.ra(); end;
    elseif (t.t == 'item') then
        local c = st.items and st.items[t.n];
        if (c ~= nil) then o.badge = tostring(c); o.dim = c == 0; end
        act = function () K.item(t.n, val(t.tgt, st)); end;
    elseif (t.t == 'fn') then
        o.on, o.dim, o.lit, o.cd = val(t.on, st), val(t.dim, st), val(t.lit, st), val(t.cd, st);
        if (t.sp) then o.tone = 'violet'; if (K.armed(t.key or t.label)) then o.label, o.label_color, o.alert = 'Sure?', C.amber, st.pulse; end end
        act = function () if (t.sp) then K.two_press(t.key or t.label, function () t.fn(st); end) else t.fn(st); end end;
    elseif (t.t == 'lockstyle') then
        local okl, lockstyle = pcall(require, 'lockstyle');
        if (okl and type(lockstyle) == 'table' and lockstyle.tile ~= nil) then
            local lx, ly, lw, lh = XL.cell();
            if (lx ~= nil and lx ~= false) then x, y, w, h = lx, ly, lw, lh; end
            if (lx ~= false) then lockstyle.tile(id, x, y, w, h, { swiping = K.P.swiping }); end
        else
            K.tile(dl, id, x, y, w, h, { label = 'Lockstyle', dim = true });
        end
        return;
    elseif (t.t == 'blank') then
        return;
    end
    if (t.tone and o.tone == nil) then o.tone = t.tone; end
    if (o.icon == nil) then   -- (icons) every tile's picture: xi_icons' generated set, else XIVHotbar2's
        local n = t.n;
        if (t.t == 'top') then n = (val(t.list, st) or {})[1]; end
        o.icon = XI.for_tile(t, n, val(t.icon, st), val(t.item, st), o.label);
        local wsn = ((t.t == 'ws' or t.t == 'top') and n) or (t.t == 'fn' and t.ws) or nil;
        if (wsn ~= nil and XL.fan()) then   -- the fans: the first property's dot, so a weapon's skills can be told apart
            o.tag = K.letters(wsn);
            local p = K.PROPS and K.PROPS[wsn] and K.PROPS[wsn][1] or nil;
            o.sc = p and K.SC_COLOR[p] or nil;
        end
    end
    if (XL.matte() and o.label_color == nil and type(t.n) == 'string' and (t.full ~= nil or o.label == K.short(t.n))) then
        o.label = t.full or t.n;   -- (the Matte black look has two lines for a name: not cut at ten letters)
    end
    if (K.tile(dl, id, x, y, w, h, o) and act ~= nil) then act(); end
end

-- one row of up to 5 slots from specs (a span-2 spec takes two)
function K.spec_row(dl, idp, x, y, w, h, specs, st, slots)
    slots = slots or 5;
    local at = K.row(x, w, slots, 4);
    local col = 1;
    for i, t in ipairs(specs) do
        if (col > slots) then break; end
        local span = math.min(t.span or 1, slots - col + 1);
        local tx, tw = at(col, span);
        K.spec_tile(dl, idp .. i, tx, y, tw, h, t, st);
        col = col + span;
    end
end

-- A page's three rows of specs (each row a list, or a function (st) -> list), slots across.
-- A screen of its own (K.dual): the same tiles in their order, K.DUAL_COLS across and as many rows
-- as that takes, so each is wide and short: a bigger target, its name whole.
K.DUAL_COLS = 3;
function K.spec_rows(dl, name, rows, x, y, w, rh, st, slots)
    if (not K.dual()) then
        for r = 1, 3 do
            local specs = rows[r];
            if (type(specs) == 'function') then specs = specs(st); end
            if (specs ~= nil) then K.spec_row(dl, ('##%s_r%d_'):format(name, r), x, y + (r - 1) * (rh + 4), w, rh, specs, st, slots); end
        end
        return;
    end
    local cols, gap = K.DUAL_COLS, 6;
    local cells = {};
    for r = 1, 3 do
        local specs = rows[r];
        if (type(specs) == 'function') then specs = specs(st); end
        for i, t in ipairs(specs or {}) do
            if (i > (slots or 5)) then break; end
            cells[#cells + 1] = { t = t, id = ('##%s_r%d_%d'):format(name, r, i) };
        end
    end
    local n = math.max(4, math.ceil(#cells / cols));
    local ch = math.floor((3 * rh + 8 - (n - 1) * gap) / n);
    local at = K.row(x, w, cols, gap);
    for i, c in ipairs(cells) do
        local tx, tw = at((i - 1) % cols + 1, 1);
        K.spec_tile(dl, c.id, tx, y + math.floor((i - 1) / cols) * (ch + gap), tw, ch, c.t, st);
    end
end
function K.spec_page(name, rows)
    return { name = name, rows = rows, draw = function (dl, x, y, w, rh, st)
        K.spec_rows(dl, name, rows, x, y, w, rh, st);
    end };
end

-- weapon skills you have from a list, in its order, up to max
function K.ws_known(list, max)
    local out = {};
    for _, n in ipairs(list) do
        if (K.has_ws(n)) then out[#out + 1] = n; end
        if (#out >= (max or 99)) then break; end
    end
    return V.other_ws(out, max or 99);   -- leveling: the ones the list does not name, too
end
function K.ws_specs(list) local out = {}; for _, n in ipairs(list) do out[#out + 1] = { t = 'ws', n = n }; end return out; end

---------------------------------------------------------------------------
-- The per-frame state every band builds on
---------------------------------------------------------------------------
function K.frame()
    local now = os.clock();
    if (now - K.st.scan_at >= 0.2) then K.st.scan_at = now; pcall(K.scan); end
    if (K.st.pending ~= nil and now >= K.st.pending.at) then K.send(K.st.pending.command); K.st.pending = nil; end
    local idx = K.my_index();
    local ent = mm():GetEntity();
    local st = {
        now = now, pulse = 0.5 + 0.5 * math.sin(now * 8),
        tp = mm():GetParty():GetMemberTP(0) or 0,
        mpp = mm():GetParty():GetMemberMPPercent(0) or 0,
        buffs = K.read_buffs(),
        target = K.target_info(),
        engaged = idx ~= nil and idx ~= 0 and ent:GetStatus(idx) == 1,
        pet = K.pet(),
        sub = K.sub_job(),
    };
    K.buffs = st.buffs;
    -- the TP bonus of the weapons in hand, and Moonshade where the job's weapon skill sets wear it
    st.main_w, st.sub_w, st.range_w = K.item_name(K.equipped(0)), K.item_name(K.equipped(1)), K.item_name(K.equipped(2));
    local moon = K.MOONSHADE;
    if (type(moon) == 'function') then moon = moon(st); end
    if (moon ~= false and V.leveling() and not V.owns('Moonshade Earring')) then moon = false; end
    st.tp_bonus = XT.bonus(st.main_w, st.sub_w, st.range_w, moon ~= false);
    st.chain = K.active_chain(st);
    if (st.tp >= 1000 and K.st.tp_was < 1000) then K.haptic('tick'); end
    K.st.tp_was = st.tp;
    return st;
end

---------------------------------------------------------------------------
-- Magic burst nodules (xi_burst): whenever the skillchain that landed on your target can be burst
-- by something your main or sub job casts (xi_mb), nodules rise out of the band's top edge. Call
-- K.draw_nodules(st, o) from the band's d3d_present every frame. o:
--   o.items(sc, st) -> items   the band's own choice list (Ninja's San / Ni / Futae), else xi_mb's
--   o.more(sc, st) -> items    extra items after them
--   o.ring(st) -> { r, g, b }  a ring on every nodule (SCH: Immanence up)
--   o.on_tap(item, st)         before the cast (burst gear on)
---------------------------------------------------------------------------
K.NODULES = XB.new('##' .. tostring(K.name) .. '_burst');
function K.burst_items(st, o)
    o = o or {};
    local c = st.chain;
    if (c == nil or c.sc == nil or st.now >= c.till) then return nil; end
    local items = o.items and o.items(c.sc, st) or XM.options(c.sc, { avatar = st.avatar });
    for _, it in ipairs(o.more and o.more(c.sc, st) or {}) do items[#items + 1] = it; end
    if (#items == 0) then return nil; end
    return items;
end
function K.draw_nodules(st, o)
    o = o or {};
    if (K.NODULES.id == '##band_burst') then K.NODULES.id = '##' .. tostring(K.name) .. '_burst'; end
    local items = (st ~= nil) and K.burst_items(st, o) or nil;
    local ring = (st ~= nil and o.ring) and o.ring(st) or nil;
    for _, it in ipairs(items or K.NODULES.items or {}) do
        it.cd = it.cd_fn and it.cd_fn() or XM.cd(it, K.timer);
        if (ring and it.ring == nil) then it.ring = ring; end
        if (it.tap == nil) then
            it.tap = function (item)
                local why = K.busy(item.pact and 'pet' or 'ma'); if (why) then return K.refuse(why); end
                if (o.on_tap) then pcall(o.on_tap, item, st); end
                K.fire(item.cmd, 1.2);
            end;
        end
    end
    K.NODULES:draw(items ~= nil, items, { pulse = st and st.pulse or 0.5,
        win = (st ~= nil and st.chain ~= nil and st.chain.sc ~= nil) and { left = st.chain.till - st.now, span = st.chain.till - (st.chain.hit or st.chain.at or st.now) } or nil,
        refuse = function (it) K.refuse((it.spell or it.pact or '') .. ' ' .. tostring(it.cd) .. 's'); end,
        on_error = function (e) K.msg('burst nodules: ' .. e); end });
end

-- (Onzozo 2026-12-25) A band that draws its own pages (meleeband, archmage, bardband, geoband), while leveling: the
-- shared pages instead, only what works now (xi_usable). The band calls K.level_page in its phone_draw, before its
-- own drawing, and K.level_packet in its packet_in. false: not leveling, the band draws as ever.
function K.level_page(w, h, job)
    if (job == nil or not V.leveling()) then return false; end
    if (K.level_job ~= job) then K.level_job = job; K.reset(); end
    K.st.tp_was = 3000;   -- (the band itself buzzes at 1000 TP)
    local st = K.frame();
    K.draw_band(w, h, st, V.job_pages(K, job), { own = true, ws_list = K.ws_known({}, 8) });
    return true;
end
-- The same bands at 99, in the Matte black look: the five tabs, with the band's own drawing in them (own: xi_tabs)
function K.own_tabs(w, h, job, P, own, o)
    if (job == nil or not K.matte()) then return false; end
    if (K.level_job ~= job) then K.level_job = job; K.reset(); end
    K.st.tp_was = 3000;
    local st = K.frame();
    if (K.st.refused ~= nil and st.now - (K.st.refused_at or 0) < 1.5) then o.note, o.note_color = K.st.refused, C.amber; end
    return K.matte_pages(w, h, P, K.tabs(function () return V.job_pages(K, job); end, st, own), st, o);
end
function K.level_packet(e)
    if (not V.leveling()) then return; end
    if (e.id == 0x028) then K.on_action(e); elseif (e.id == 0x029) then K.on_message(e); elseif (e.id == 0x00A) then K.st.chains = {}; end
end

function K.reset()
    K.st.chains, K.st.arm, K.st.pending = {}, {}, nil;
    K.st.casting = false;
    K.P.page, K.P.off = 1, 0;
end

-- One page in the band, named for the job, while you are one of the band's jobs
K.shown = nil;
function K.sync(page_name, draw)
    if (xi == nil or xi.panel == nil or xi.panel.page == nil) then return; end
    if (K.shown ~= nil and K.shown ~= page_name) then xi.panel.remove(K.shown); K.shown = nil; end
    if (page_name ~= nil and K.shown == nil) then
        if (xi.panel.page(page_name, draw, 5)) then K.shown = page_name; end
    end
end
function K.unload()
    if (xi ~= nil and xi.panel ~= nil and K.shown ~= nil) then xi.panel.remove(K.shown); end
    K.shown = nil;
    skin.release();
end

-- (round 9) fail safe: with the iOS look on, an error in one of these is logged once and the classic look is
-- drawn from then on (K.ios() false for the session). Off: the function itself, called as ever.
for _, name in ipairs({ 'tile', 'header', 'icon_fill', 'ios_face', 'ios_shade' }) do
    local f = K[name];
    if (type(f) == 'function') then
        K[name] = function (...)
            if (not K.ios()) then return f(...); end
            local r = { pcall(f, ...) };
            if (r[1]) then return unpack(r, 2, table.maxn(r)); end
            K.ios_broken = true;
            local msg = ('xi_band: the iOS %s failed, using the classic look: %s'):format(name, tostring(r[2]));
            if (xi and xi.log) then pcall(xi.log, msg); end
            print('[xi_band] ' .. msg);
            if (name == 'ios_face' or name == 'ios_shade') then return nil; end
            return f(...);
        end
    end
end

return K;
