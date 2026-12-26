--[[
  xi_ui_frames -- the group pack's drawing pieces (addons/libs/xi_ui_frames.lua), shared by the HUD's party stack
  (xi_ui_float draw_party), the Party page (xi_pg_party) and the target plate:
    Fr.icons(dl, buffs, x, y, w, s, opts)   a row of status icons (debuffs first, a red underline under each), at most what
                                            fits; opts.times: the time left under each (approximate ones with "~")
    Fr.sug_col(sug)                         the colour of a one-tap action: a Raise red, a debuff's cure orange, a Cure green
    Fr.cap(dl, z, x, y, h, sug, opts)       a capsule with the spell's name (the one tap), drawn right-aligned at x;
                                            returns its width and whether it was tapped
    Fr.heal_dot(dl, z, cx, cy, r, sug, hr, urgent)   the HUD's round one-tap button (a plus, or the debuff's glyph); returns tapped
    Fr.ally_grid(ctx, dl, z, x, y, w, groups, busy)   the alliance's other parties as cells (name, HP); returns height
    Fr.timer_chips(dl, list, x, y, w)       the target plate's debuff timers (name and time), one row; returns height
--]]

local K = require('xi_ui_ios');
local G = require('xi_ui_game');
local C = K.C;
local okArt, Art = pcall(require, 'xi_ui_art');
if (not okArt) then Art = nil; end

local Fr = {};

function Fr.icons(dl, buffs, x, y, w, s, opts)
    opts = opts or {};
    local gap = opts.gap or 3;
    local n = 0;
    local cx = x;
    local max = opts.max or 99;
    local cellw = s + gap;
    if (opts.times) then cellw = math.max(s, 26) + gap; end
    for _, b in ipairs(buffs or {}) do
        if (cx + cellw - gap > x + w + 0.5 or n >= max) then break; end
        local ix = cx + (cellw - gap - s) * 0.5;
        local name = G.buff_name(b.id);
        if (Art) then Art.status(dl, G.status_icon(b.id), ix, y, s, b.debuff, name);
        else K.circle(dl, ix + s * 0.5, y + s * 0.5, s * 0.45, b.debuff and C.red or C.teal); end
        if (b.debuff) then K.rect(dl, ix + 1, y + s + 1, s - 2, 2, C.red, 1); end
        if (opts.times and b.secs) then
            local t = G.fmt_secs(b.secs);
            if (b.approx) then t = '~' .. t; end
            local fs = opts.tsize or 10;
            K.text_c(dl, cx, y + s + 3, cellw - gap, fs, (b.secs <= 15) and C.orange or C.label2, t);
        end
        n = n + 1;
        cx = cx + cellw;
    end
    return n, cx - x;
end

function Fr.sug_col(sug)
    if (sug == nil) then return C.fill; end
    if (sug.why == 'KO' or sug.why == 'Doom') then return C.red; end
    local fam = tostring(sug.spell or ''):gsub(' [IVX]+$', '');
    if (fam == 'Cure' or fam == 'Curaga') then return C.green; end
    return C.orange;
end

function Fr.cap(dl, z, xr, y, h, sug, opts)
    opts = opts or {};
    local fs = opts.size or (K.T and K.T.footnote) or 13;
    local label = sug.spell;
    local tw = K.tw(label, fs, 'semibold');
    local w = tw + 20;
    local x = xr - w;
    local col = Fr.sug_col(sug);
    local pressed = K.hit(z, 'press', x - 4, y - 6, w + 8, h + 12);
    K.rect(dl, x, y, w, h, pressed and K.fade(col, 0.7) or col, h * 0.5);
    K.text_c(dl, x, K.vc(y, h, fs), w, fs, K.on(col), label, 'semibold');
    local tapped = K.hit(z, 'tap', x - 4, y - 6, w + 8, h + 12);
    return w, tapped, { x - 4, y - 6, w + 8, h + 12 };
end

-- (hud review) urgent: the member to heal first, in red
function Fr.heal_dot(dl, z, cx, cy, r, sug, hr, urgent)
    local col = urgent and C.red or Fr.sug_col(sug);
    hr = hr or r;
    local pressed = K.hit(z, 'press', cx - hr, cy - hr, hr * 2, hr * 2);
    K.circle(dl, cx, cy, r, pressed and K.fade(col, 0.6) or col);
    local fam = tostring(sug.spell or ''):gsub(' [IVX]+$', '');
    local glyph = (fam == 'Cure' or fam == 'Curaga') and 'plus' or (sug.why == 'KO' and 'chevron_u' or 'sparkle');
    K.glyph(dl, glyph, cx, cy, r * 1.5, K.on(col), 2);
    return K.hit(z, 'tap', cx - hr, cy - hr, hr * 2, hr * 2);
end

-- the alliance's two other parties: a caption, then three rows of two cells (name, HP bar), 18 pt a row
Fr.CELL_H = 18;
function Fr.ally_h(groups)
    local h = 0;
    for gi = 2, #groups do
        local n = #groups[gi].members;
        if (n > 0) then h = h + 14 + math.ceil(n / 2) * Fr.CELL_H + 4; end
    end
    return h;
end
function Fr.ally_grid(ctx, dl, z, x, y, w, groups, busy)
    local cy = y;
    local tapped = nil;
    for gi = 2, #groups do
        local g = groups[gi];
        if (#g.members > 0) then
            K.text(dl, x + 2, cy, 10, C.label2, g.label:upper(), 'semibold');
            cy = cy + 14;
            local cw = (w - 4) / 2;
            for i, m in ipairs(g.members) do
                local col, row = (i - 1) % 2, math.floor((i - 1) / 2);
                local cx, ry = x + col * (cw + 4), cy + row * Fr.CELL_H;
                local on = ctx.tidx ~= 0 and ctx.tidx == m.tidx and (m.tidx or 0) > 0;
                local pressed = (not busy) and K.hit(z, 'press', cx, ry, cw, Fr.CELL_H);
                if (on or pressed) then K.rect(dl, cx - 1, ry, cw + 2, Fr.CELL_H - 1, on and K.fade(C.tint, 0.25) or C.fill, 5); end
                local a = m.away and 0.62 or 1;   -- (polish r1: 0.45 read under 3:1 in Light glass)
                local low = (m.hpp or 1) < 0.5 or m.dead;
                K.text(dl, cx + 2, ry + 1, 10, K.fade(low and C.red or C.label, a), K.fit(m.name or '?', 10, cw - 4, 'semibold'), 'semibold');
                K.bar(dl, cx + 2, ry + 13, cw - 4, 2.5, m.hpp or 0, K.fade(K.hp_col(m.hpp or 0), a));
                if (not busy and K.hit(z, 'tap', cx, ry, cw, Fr.CELL_H)) then tapped = m; end
            end
            cy = cy + math.ceil(#g.members / 2) * Fr.CELL_H + 4;
        end
    end
    return cy - y, tapped;
end

-- the target's debuffs from the party, with the time left: "Dia II ~1:42  Slow ~2:58" as chips
function Fr.timer_chips(dl, list, x, y, w)
    if (list == nil or #list == 0) then return 0; end
    local h = 18;
    local cx = x;
    local fs = 11;
    for _, t in ipairs(list) do
        local label = t.name .. ' ' .. (t.approx and '~' or '') .. G.fmt_secs(math.floor(t.left + 0.5));
        local cw = K.tw(label, fs, 'semibold') + 14;
        if (cx + cw > x + w) then break; end
        local deb = G.DEBUFF[t.id or -1] == true;
        local col = deb and C.red or C.teal;
        -- (polish r1) the time running out shows in the chip's ring, never in its text: the label reads 4.5:1 in every theme
        K.tag(dl, cx, y, cw, h, (t.left <= 10) and C.orange or col, label, fs, t.left <= 10);
        cx = cx + cw + 4;
    end
    return h;
end

return Fr;
