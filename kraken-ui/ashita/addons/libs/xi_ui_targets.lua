--[[
  xi_ui_targets -- Full UI's Targets page (addons/libs/xi_ui_targets.lua): one inset grouped list.
    Nearby   - attackable monsters in 30 yalms: name, distance, HP bar, claim colour (gray free,
               red the party's, purple someone else's), what it is casting / readying (action
               packets 0x028, read only); the target checked. Tap: target it (xi.game.set_target_index).
    Casting  - the own cast bar (also a line under the own rail card), and others casting who are
               not in the Nearby list (party members, monsters out of range)
    Buffs    - own buffs and debuffs: the game's status icon (xi_skin, as the bands draw them) when the
               host gives one, the effect's name from the resources (Haste, Protect...) and the time
               left beside it
    Party    - the other members' status icons (party icons in memory; no timers there); an effect
               without an icon as its short name
    The peek (ctx.peek: the band at its own height): the Nearby rows alone, no section headers.

    local Page = require('xi_ui_targets')
    Page.draw(ctx, w, h)
--]]

local imgui = require('imgui');
local K = require('xi_ui_ios');
local G = require('xi_ui_game');

local Page = {};

local function claim_col(c)
    if (c == 'party') then return K.C.red; end
    if (c == 'other') then return K.C.purple; end
    return K.C.gray;
end

-- an effect's name for a chip: the resource's, capitalised ("paralysis" -> "Paralysis")
local function nice(name)
    name = tostring(name or '');
    return (name:gsub('^%l', string.upper));
end
Page.nice = nice;
-- (1211d polish) an effect with neither a picture nor a name the game knows: the generic status glyph, no label
local Art_ = nil;
local function generic(dl, x, y, s, deb)
    if (Art_ == nil) then local ok, a = pcall(require, 'xi_ui_art'); Art_ = ok and a or false; end
    if (Art_) then Art_.status(dl, nil, x, y, s, deb, nil); else K.circle(dl, x + s * 0.5, y + s * 0.5, s * 0.45, deb and K.C.red or K.C.teal); end
end

-- buff chips laid out in rows: [icon] Name 2:58; returns the height for width w
local CHIP_H = 28;
local function buff_chips(dl, buffs, x, y, w, draw)
    local T = K.T;
    local cx, cy = x, y;
    for _, b in ipairs(buffs) do
        local time = (b.secs ~= nil) and G.fmt_secs(b.secs) or '';
        local icon = G.status_icon(b.id);
        local name = K.fit(nice(b.name), T.caption, 96);
        local nw = K.tw(name, T.caption);
        local tw = (time ~= '') and (K.tw(time, T.caption, 'semibold') + 5) or 0;
        local unnamed = (name == '' and icon == nil);   -- (1211d polish) no name, no picture: the generic glyph alone
        local iw = (icon ~= nil or unnamed) and 24 or 0;
        local cw = 10 + iw + nw + tw + 10;
        if (unnamed and tw == 0) then cw = 10 + 20 + 8; end
        if (cx + cw > x + w and cx > x) then cx = x; cy = cy + CHIP_H + 6; end
        if (draw) then
            local bg = b.debuff and K.fade(K.C.red, 0.24) or K.C.elevated;
            K.rect(dl, cx, cy, cw, CHIP_H, bg, CHIP_H * 0.5);
            if (b.debuff) then K.stroke(dl, cx, cy, cw, CHIP_H, K.fade(K.C.red, 0.7), CHIP_H * 0.5, 1); end   -- (polish: the ring says debuff, the text stays readable)
            local tx = cx + 10;
            if (icon ~= nil and K.image(dl, icon, cx + 5, cy + 4, 20, 20)) then
                tx = cx + 30;
            elseif (unnamed) then
                generic(dl, cx + 5, cy + 4, 20, b.debuff);
                tx = cx + 30;
            end
            local ty = K.vc(cy, CHIP_H, T.caption);
            K.text(dl, tx, ty, T.caption, K.C.label, name);
            if (time ~= '') then
                local low = (b.secs ~= nil and b.secs < 30);
                K.text(dl, tx + nw + 5, ty, T.caption, low and K.C.orange or K.C.label2, time, 'semibold');
            end
        end
        cx = cx + cw + 6;
    end
    return (cy - y) + CHIP_H;
end

-- a party member's effects: icons (the game's), or short name capsules where there is no icon
local function icon_row(dl, ids, x, y, w, h)
    local sz = math.min(22, h - 8);
    local cx = x;
    local T = K.T;
    for _, id in ipairs(ids) do
        local icon = G.status_icon(id);
        local deb = G.DEBUFF[id];
        local cw = sz;
        local label;
        if (icon == nil) then
            label = K.fit(nice(G.buff_name(id)), 11, 70);
            cw = (label == '') and sz or (K.tw(label, 11) + 12);   -- (1211d polish) no name: the generic glyph, no "Status N"
        end
        if (cx + cw > x + w) then
            K.text(dl, cx, K.vc(y, h, T.caption), T.caption, K.C.label2, '+' .. tostring(#ids));
            break;
        end
        if (icon ~= nil and K.image(dl, icon, cx, y + (h - sz) * 0.5, sz, sz)) then
            -- (drawn: K.image, the one image path)
        elseif (label == '') then
            generic(dl, cx, y + (h - sz) * 0.5, sz, deb);
        else
            K.rect(dl, cx, y + (h - sz) * 0.5, cw, sz, deb and K.fade(K.C.red, 0.3) or K.C.fill, sz * 0.5);
            K.text_c(dl, cx, K.vc(y, h, 11), cw, 11, deb and K.C.red or K.C.label, label);
        end
        cx = cx + cw + 4;
    end
end

function Page.draw(ctx, w, h)
    local C, T = K.C, K.T;
    local dl = imgui.GetWindowDrawList();
    local x0, y0 = K.v2(imgui.GetCursorScreenPos());
    local z = K.zone('##fu_targets', x0, y0, w, h);
    if (z.swipe == 'left' or z.swipe == 'right') then ctx.swiped = z.swipe; end
    local m = T.margin;
    local inner = w - m * 2;
    local sections = {};
    for _, c in ipairs(ctx.casting or {}) do c.shown = nil; end
    -- nearby
    local mobs = ctx.mobs or G.mobs();
    local rows = {};
    local by_sid = {};
    for _, c in ipairs(ctx.casting or {}) do by_sid[c.sid] = c; end
    for _, mob in ipairs(mobs) do
        local cast = by_sid[mob.sid];
        if (cast) then cast.shown = true; end
        local targeted = (ctx.tidx ~= 0 and mob.idx == ctx.tidx);
        rows[#rows + 1] = { key = mob, h = T.row, check = targeted, mob = mob, cast = cast,
            draw = function (dl2, x, y, rw, rh, row)
                local mb = row.mob;
                K.circle(dl2, x + 5, y + rh * 0.5, 5, claim_col(mb.claim));
                local tx = x + 18;
                local dist = ('%.1f\''):format(mb.dist);
                local dw = K.tw('99.9\'', T.footnote) + 8;
                K.text(dl2, tx, y + 6, T.body, targeted and C.tint or C.label, K.fit(mb.name, T.body, rw - 18 - dw, targeted and 'semibold' or nil), targeted and 'semibold' or nil);
                K.text_r(dl2, x + rw, y + 8, T.footnote, C.label2, dist);
                local bw = rw - 18 - 44;
                local cs = row.cast;
                if (cs) then
                    -- what it is casting / readying, over the HP bar's left part
                    local verb = (cs.kind == 'ready') and 'readying ' or 'casting ';
                    local lw = math.min(bw * 0.62, K.tw(verb .. cs.what, T.caption) + 4);
                    K.text(dl2, tx, y + rh - 17, T.caption, C.orange, K.fit(verb .. cs.what, T.caption, lw));
                    K.bar(dl2, tx + lw + 6, y + rh - 12, bw - lw - 6, 4, mb.hpp, K.hp_col(mb.hpp));
                else
                    K.bar(dl2, tx, y + rh - 12, bw, 4, mb.hpp, K.hp_col(mb.hpp));
                end
                K.text_r(dl2, x + rw, y + rh - 17, T.caption, C.label2, ('%d%%'):format(math.floor(mb.hpp * 100 + 0.5)));
            end };
    end
    if (#rows == 0) then
        rows[1] = { title = 'Nobody to fight nearby', title_col = C.label2, h = T.row };
    end
    if (ctx.peek) then
        -- the peek: the nearest, no headers
        local tapped = K.list(dl, z, K.scroll('targets_peek'), x0, y0, w, h, { { rows = rows } }, { top = -6 });   -- (r17f: the first row clear of the title bar)
        if (tapped and tapped.mob) then Page.pick(ctx, tapped.mob); G.mobs_invalidate(); end
        return;
    end
    sections[#sections + 1] = { header = 'Nearby', rows = rows };
    -- casting
    local cast_rows = {};
    if (ctx.castpct) then
        cast_rows[#cast_rows + 1] = { title = ctx.mycast and ('Casting ' .. ctx.mycast) or 'Casting', h = T.row,
            draw = function (dl2, x, y, rw, rh)
                K.text(dl2, x, y + 7, T.body, C.label, K.fit(ctx.mycast and ('Casting ' .. ctx.mycast) or 'Casting', T.body, rw));
                K.bar(dl2, x, y + rh - 13, rw, 5, ctx.castpct, C.tint);
            end };
    end
    for _, c in ipairs(ctx.casting or {}) do
      if (not c.shown) then
        local verb = (c.kind == 'ready') and 'readying' or ((c.kind == 'item') and 'using' or 'casting');
        cast_rows[#cast_rows + 1] = { title = c.who, sub = verb .. ' ' .. c.what, icon = (c.kind == 'ready') and 'bolt' or 'sparkle',
            icon_col = c.hostile and C.orange or C.teal, value = c.ago and (c.ago .. 's') or nil };
      end
    end
    if (#cast_rows > 0) then sections[#sections + 1] = { header = 'Casting', rows = cast_rows }; end
    -- own buffs
    local buffs = ctx.buffs or G.my_buffs();
    if (#buffs > 0) then
        local bh = buff_chips(dl, buffs, 0, 0, inner - 24, false) + 16;
        sections[#sections + 1] = { header = 'Buffs', rows = { { h = bh, buffs = buffs,
            draw = function (dl2, x, y, rw, rh, row) buff_chips(dl2, row.buffs, x - 4, y + 8, rw + 12, true); end } } };
    else
        sections[#sections + 1] = { header = 'Buffs', rows = { { title = 'No buffs', title_col = C.label2, h = T.row } } };
    end
    -- party buffs
    local pb = ctx.party_buffs or G.party_buffs();
    local prow = {};
    for _, mbr in ipairs(ctx.party or G.party()) do
        local ids = pb[mbr.sid];
        if (mbr.slot ~= 0 and ids ~= nil and #ids > 0) then
            prow[#prow + 1] = { h = T.row, name = mbr.name, ids = ids,
                draw = function (dl2, x, y, rw, rh, row)
                    local nw = math.min(rw * 0.32, 110);
                    K.text(dl2, x, K.vc(y, rh, T.body), T.body, C.label, K.fit(row.name, T.body, nw - 6));
                    icon_row(dl2, row.ids, x + nw, y, rw - nw, rh);
                end };
        end
    end
    if (#prow > 0) then sections[#sections + 1] = { header = 'Party', rows = prow }; end
    local tapped = K.list(dl, z, K.scroll('targets'), x0, y0, w, h, sections, { top = -6 });
    if (tapped and tapped.mob) then
        Page.pick(ctx, tapped.mob);
        G.mobs_invalidate();
    end
end

-- (actions, K4) a monster tapped here goes through the float layer's one rule (xi_ui_actions' A.pick_target: engaged on
-- another monster, auto-attack follows; the one you fight, nothing); without the float layer, the cursor alone
function Page.pick(ctx, mob)
    local Fl = package.loaded['xi_ui_float'];
    if (type(Fl) == 'table' and Fl.pick_target) then return Fl.pick_target(ctx, { idx = mob.idx, kind = 'mob', claim = mob.claim, name = mob.name }); end
    G.set_target(mob.idx);
    return 'cursor';
end

return Page;
