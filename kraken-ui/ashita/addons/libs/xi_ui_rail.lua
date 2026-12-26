--[[
  xi_ui_rail -- Full UI's party rail (addons/libs/xi_ui_rail.lua): the strip across the band's top on
  every page (xi.panel.strip). One row of up to six cards: name, HP bar, MP | TP bar (the inner screen:
  the job and the HP / TP numbers too), dimmed out of zone, the target outlined in tint blue, the own
  cast as a thin line under the player's card. The cards keep their look; each one's target is its
  column across the strip's whole height (40 pt on the cover screen: invisible padding above and
  below the 26 pt card). Tap a card: /target <pN>. Swipe across: the alliance's other parties, one per
  swipe, as slimmer cells (name and HP; tap one: /target <aNN>).

  The sheet: while a Full UI list page is up (ctx.can_expand) a grabber sits at the strip's top and a
  round chevron button at its right end pulls the band up over the game (xi.panel.expand) and back;
  a swipe up or down on the rail does the same.

    local Rail = require('xi_ui_rail')
    Rail.height(compact) -> the cards' height;  Rail.strip_height(compact) -> the strip's (the targets')
    Rail.draw(ctx, w, h)
--]]

local imgui = require('imgui');
local K = require('xi_ui_ios');
local G = require('xi_ui_game');

local Rail = {};
Rail.page = 1;   -- 1: the party, 2 and 3: the alliance's other parties

function Rail.height(compact) return compact and 26 or 44; end
function Rail.strip_height(compact) return compact and 40 or 52; end

local BTN_W = 44;   -- the sheet's button at the right end (its target: 44 wide, the strip's height)

-- a party card at (x, y) w by h; its target: the column x..x+w over the zone's height
local function card(dl, z, ctx, m, x, y, w, h, compact)
    local C = K.C;
    local targeted = (ctx.tsid ~= 0 and m.sid == ctx.tsid);
    local pressed = K.hit(z, 'press', x, z.y, w, z.h);
    local a = m.away and 0.4 or 1.0;
    local r = compact and 7 or 10;
    K.rect(dl, x, y, w, h, pressed and C.fill or C.grouped, r);
    if (targeted) then K.stroke(dl, x + 0.5, y + 0.5, w - 1, h - 1, C.tint, r, 2); end
    local pad = compact and 5 or 7;
    local iw = w - pad * 2;
    local hc = K.hp_col(m.hpp);
    local tpc = K.tp_col(m.tp);
    if (compact) then
        -- one line: the name (and TP once it is 1000+), then HP over MP | TP
        local tps = (m.tp >= 1000) and tostring(m.tp) or nil;
        local tpw = tps and (K.tw(tps, 11, 'semibold') + 4) or 0;
        K.text(dl, x + pad, y + 2, 12, K.fade(C.label, a), K.fit(m.name, 12, iw - tpw, 'semibold'), 'semibold');
        if (tps) then K.text_r(dl, x + w - pad, y + 3, 11, K.fade(tpc, a), tps, 'semibold'); end
        K.bar(dl, x + pad, y + h - 10, iw, 4, m.hpp, K.fade(hc, a), K.fade(C.fill, a));
        local mw = math.floor(iw * 0.62);
        K.bar(dl, x + pad, y + h - 5, mw - 2, 3, m.mpp, K.fade(K.mp_col, a), K.fade(C.fill, a));
        K.bar(dl, x + pad + mw + 1, y + h - 5, iw - mw - 1, 3, math.min(1, m.tp / 1000), K.fade(tpc, a), K.fade(C.fill, a));
    else
        local job = (m.job ~= '' and m.lvl > 0) and (m.job .. m.lvl) or m.job;
        local jw = (job ~= '') and (K.tw(job, 12) + 6) or 0;
        if (iw - jw < 40) then jw = 0; end
        K.text(dl, x + pad, y + 3, 13, K.fade(C.label, a), K.fit(m.name, 13, iw - jw, 'semibold'), 'semibold');
        if (jw > 0) then K.text_r(dl, x + w - pad, y + 4, 12, K.fade(C.label2, a), job); end
        local hps = tostring(m.hp);
        local nw = math.max(K.tw('9999', 12), K.tw(hps, 12)) + 5;
        K.bar(dl, x + pad, y + 23, iw - nw, 5, m.hpp, K.fade(hc, a), K.fade(C.fill, a));
        K.text_r(dl, x + w - pad, y + 19, 12, K.fade(hc, a), hps);
        K.bar(dl, x + pad, y + 35, iw - nw, 4, m.mpp, K.fade(K.mp_col, a), K.fade(C.fill, a));
        K.text_r(dl, x + w - pad, y + 31, 12, K.fade(tpc, a), tostring(m.tp));
    end
    if (m.slot == 0 and ctx.castpct) then
        K.rect(dl, x + 4, y + h - 2, (w - 8) * ctx.castpct, 2, C.tint, 1);
    end
    if (K.hit(z, 'tap', x, z.y, w, z.h)) then
        G.cmd('/target ' .. G.slot_token(m.slot));
    end
end

local function slim(dl, z, ctx, m, x, y, w, h, compact)
    local C = K.C;
    local targeted = (ctx.tsid ~= 0 and m.sid == ctx.tsid);
    local pressed = K.hit(z, 'press', x, z.y, w, z.h);
    local a = m.away and 0.4 or 1.0;
    K.rect(dl, x, y, w, h, pressed and C.fill or C.grouped, 6);
    if (targeted) then K.stroke(dl, x + 0.5, y + 0.5, w - 1, h - 1, C.tint, 6, 1.5); end
    local size = compact and 12 or 13;
    K.text(dl, x + 6, y + (compact and 2 or 5), size, K.fade(C.label, a), K.fit(m.name, size, w - 12, 'semibold'), 'semibold');
    K.bar(dl, x + 6, y + h - (compact and 8 or 13), w - 12, compact and 4 or 5, m.hpp, K.fade(K.hp_col(m.hpp), a), K.fade(C.fill, a));
    if (K.hit(z, 'tap', x, z.y, w, z.h)) then G.cmd('/target ' .. G.slot_token(m.slot)); end
end

function Rail.draw(ctx, w, h)
    local dl = imgui.GetWindowDrawList();
    local x0, y0 = K.v2(imgui.GetCursorScreenPos());
    local C = K.C;
    local compact = K.compact;
    local rh = math.min(h, Rail.height(compact));
    local cy = y0 + math.floor((h - rh) * 0.5);   -- the cards centred: the rest is their targets' padding
    local party = ctx.party or G.party();
    local ally = ctx.ally or G.alliance();
    local pages = { party };
    for _, p in ipairs(ally) do if (#p > 0) then pages[#pages + 1] = p; end end
    if (Rail.page > #pages) then Rail.page = 1; end
    local sheet = ctx.can_expand;
    local bw = sheet and BTN_W or 0;
    local gutter = (#pages > 1) and 10 or 0;
    -- the sheet's button first (its zone wins), then the cards' zone
    local zb;
    if (sheet) then zb = K.zone('##fu_rail_sheet', x0 + w - bw, y0, bw, h); end
    local z = K.zone('##fu_rail', x0, y0, w - bw, h);
    if (z.swipe == 'left' and Rail.page < #pages) then Rail.page = Rail.page + 1; end
    if (z.swipe == 'right' and Rail.page > 1) then Rail.page = Rail.page - 1; end
    if (sheet and ctx.expand) then
        if (z.swipe == 'up') then ctx.expand(true); elseif (z.swipe == 'down') then ctx.expand(false); end
    end
    local cw = w - gutter - bw - (sheet and 4 or 0);
    local gap = 4;
    local list = pages[Rail.page];
    if (#list == 0) then
        K.text(dl, x0 + 8, K.vc(y0, h, 13), 13, C.label2, 'No party');
    else
        local n = math.max(#list, 3);
        if (Rail.page > 1) then n = 6; end
        local each = (cw - gap * (n - 1)) / n;
        for i, m in ipairs(list) do
            local fn = (Rail.page == 1) and card or slim;
            fn(dl, z, ctx, m, x0 + (i - 1) * (each + gap), cy, each, rh, compact);
        end
    end
    if (#pages > 1) then
        -- page dots down the gutter
        local gx = x0 + cw + gutter * 0.5;
        local top = y0 + h * 0.5 - (#pages - 1) * 4;
        for p = 1, #pages do
            K.circle(dl, gx, top + (p - 1) * 8, 2, (p == Rail.page) and C.label or C.label3);
        end
    end
    if (sheet) then
        -- the grabber at the band's top edge, the chevron button at the right
        K.grabber(dl, x0 + (w - bw) * 0.5, y0 + 1, C.label3);
        local up = not ctx.expanded;
        local r = compact and 13 or 15;
        local bx, by = x0 + w - bw * 0.5, y0 + h * 0.5;
        local pressed = K.hit(zb, 'press', zb.x, zb.y, zb.w, zb.h);
        K.circle(dl, bx, by, r, pressed and C.fill2 or C.fill);
        K.glyph(dl, up and 'chevron_u' or 'chevron_d', bx, by + (up and -1 or 1), r * 1.7, C.label, 2.2);
        if (K.hit(zb, 'tap', zb.x, zb.y, zb.w, zb.h) and ctx.expand) then ctx.expand(up); end
    end
    return z;
end

return Rail;
