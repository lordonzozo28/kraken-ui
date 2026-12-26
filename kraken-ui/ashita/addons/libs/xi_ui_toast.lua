--[[
  xi_ui_toast -- Full UI's notification banners (addons/libs/xi_ui_toast.lua), drawn over the band's
  foot (xi.panel.toast) only while one is up:
    tell      "Name" and the words; tap: reply (/tell Name, the keyboard open); swipe it away
    invite    "Name invites you to a party": Join (/join) and Decline (/decline)
    treasure  "Treasure pool: Item (+n)"; tap: the Bags page's Treasure list
  One at a time, newest last in the queue; a tell or a treasure banner goes by itself after a while.

    local Toast = require('xi_ui_toast')
    Toast.push(t)   t = { kind = 'tell'|'invite'|'treasure', who, text, ttl }
    Toast.current() -> the banner up (or nil);  Toast.height(compact, w);  Toast.draw(ctx, w, h)
    (hot-fulltext) the body wraps to 2 lines cut at a word; a tap on a cut info / treasure banner opens it whole
--]]

local imgui = require('imgui');
local K = require('xi_ui_ios');
local G = require('xi_ui_game');
local okFi, Fi = pcall(require, 'xi_ui_floaticons');   -- (floaticons) the banner's painted icon by its kind
if (not okFi or type(Fi) ~= 'table') then Fi = nil; end

local Toast = {};
Toast.queue = {};

local TTL = { tell = 7, invite = 60, treasure = 6 };

-- (floaticons) K.banner's card with the kind's painted icon on a soft disc of its colour in place of the white glyph;
-- the icons off (or no picture): K.banner as ever
local function banner(dl, kind, x, y, w, h, glyph, gbg)
    if (Fi == nil or not Fi.on()) then return K.banner(dl, x, y, w, h, glyph, gbg); end
    local _, ref = Fi.icon(kind);
    if (ref == nil) then return K.banner(dl, x, y, w, h, glyph, gbg); end
    local C = K.C;
    K.rect(dl, x, y, w, h, K.alpha(C.shade, 90), 16);
    K.rect(dl, x + 1, y + 1, w - 2, h - 2, C.elevated, 15);
    local r = math.min(17, h * 0.3);
    local cx, cy = x + 12 + r, y + h * 0.5;
    K.circle(dl, cx, cy, r, K.fade(gbg or C.tint, 0.22));
    local s = math.floor(r * 1.7 + 0.5);
    Fi.draw(dl, kind, math.floor(cx - s * 0.5 + 0.5), math.floor(cy - s * 0.5 + 0.5), s);
    return cx + r + 10, w - (cx + r + 10 - x);
end
Toast.banner = banner;

function Toast.push(t)
    t.ttl = t.ttl or TTL[t.kind] or 6;
    t.born = G.now();
    -- one invite at a time; a newer tell from the same person replaces the older
    for i = #Toast.queue, 1, -1 do
        local o = Toast.queue[i];
        if (o.kind == t.kind and (t.kind ~= 'tell' or o.who == t.who)) then table.remove(Toast.queue, i); end
    end
    Toast.queue[#Toast.queue + 1] = t;
    if (#Toast.queue > 6) then table.remove(Toast.queue, 1); end
end

function Toast.dismiss(t)
    for i = #Toast.queue, 1, -1 do
        if (Toast.queue[i] == t) then table.remove(Toast.queue, i); end
    end
end

-- the banner up now: invites first (they ask something), else the oldest
function Toast.current()
    local now = G.now();
    for i = #Toast.queue, 1, -1 do
        local t = Toast.queue[i];
        if (t.shown_at ~= nil and now - t.shown_at > t.ttl) then table.remove(Toast.queue, i); end
    end
    local pick;
    for _, t in ipairs(Toast.queue) do if (t.kind == 'invite') then pick = t; break; end end
    pick = pick or Toast.queue[1];
    if (pick and pick.shown_at == nil) then pick.shown_at = now; end
    return pick;
end

-- (hot-fulltext, Onzozo: "you never have the option to actually read the full word wrapped message anywhere") the
-- banner's words: title, kind and body for a toast
local function words(t)
    local C = K.C;
    if (t.kind == 'tell') then return 'chat', C.purple, t.who or 'Tell', t.text or ''; end
    if (t.kind == 'invite') then return 'hand', C.green, 'Party invite', (t.who or 'Someone') .. ' invites you'; end
    if (t.kind == 'treasure') then return 'chest', C.orange, 'Treasure pool', t.text or ''; end
    if (t.kind == 'info') then return 'bell', C.orange, t.who or 'Full UI', t.text or ''; end   -- (round 12) Full UI's own word
    return 'bell', C.tint, '', '';
end

-- (hot-fulltext) the body wrapped at the banner's text width: 2 lines cut at a word (wrap_n), or the whole of it once
-- tapped open (t.open). Returns lines, cut, the banner's height, the text's width
local BODY_N = 2;
function Toast.layout(t, w, compact)
    if (compact == nil) then compact = K.compact; end
    local T = K.T;
    local base = compact and 64 or 72;
    if (t == nil) then return {}, false, base, 0; end
    local m = compact and 4 or 8;
    local bw = (w or Toast.last_w or (compact and 340 or 420)) - m * 2;
    local btn_w = (t.kind == 'invite') and (compact and 168 or 196) or 0;
    local textw = bw - 56 - btn_w - 12;   -- (the icon's disc: 12 + 34 + 10, as K.banner's)
    local _, _, _, body = words(t);
    local lines, cut = K.wrap_n(body, T.footnote, textw, (not t.open) and BODY_N or nil);
    local need = 12 + T.headline + 4 + #lines * (T.footnote + 3) + 12;
    return lines, cut, math.max(base, math.ceil(need)), textw;
end

-- the banner's height: the slot's 64 / 72, taller to fit the current banner's wrapped body (w: the slot's width)
function Toast.height(compact, w)
    local _, _, h = Toast.layout(Toast.current(), w, compact);
    return h;
end

function Toast.draw(ctx, w, h)
    local t = Toast.current();
    if (t == nil) then return; end
    local C, T = K.C, K.T;
    local dl = imgui.GetWindowDrawList();
    local x0, y0 = K.v2(imgui.GetCursorScreenPos());
    local m = K.compact and 4 or 8;
    local bx, by, bw, bh = x0 + m, y0, w - m * 2, h;
    local z = K.zone('##fu_toast', bx, by, bw, bh);
    local glyph, gbg, title = words(t);
    local lines, cut, _, ltw = Toast.layout(t, w);
    Toast.last_w = w;
    t.cut, t.lines = cut, lines;   -- (hot-fulltext) read by the checks: cut means one tap opens it whole
    Toast.rect = { bx, by, bw, bh };
    -- a drag moves it; a fling across or up sends it away
    local dx = (z.active and z.moved) and (z.tx or 0) or 0;
    local fade = 1 - math.min(1, math.abs(dx) / bw);
    bx = bx + dx;
    local tx, tw = banner(dl, Fi and Fi.cat(t.kind) or t.kind, bx, by, bw, bh, glyph, gbg);
    if (fade < 1) then K.rect(dl, bx, by, bw, bh, K.fade(C.bg, (1 - fade) * 0.6), 16); end
    local btn_w = 0;
    if (t.kind == 'invite') then btn_w = K.compact and 168 or 196; end
    local textw = ltw;   -- (the layout's width, as the wrap measured it: K.banner's tw - the buttons - 12)
    local ty = by + (bh - T.headline - 4 - #lines * (T.footnote + 3) + 3) * 0.5;
    local ago = (t.kind == 'tell') and 'now' or nil;
    local agow = (ago and btn_w == 0) and (K.tw(ago, T.caption) + 8) or 0;
    K.text(dl, tx, ty, T.headline, C.label, K.fit(title, T.headline, textw - agow, 'semibold'), 'semibold');
    if (ago and btn_w == 0) then K.text_r(dl, bx + bw - 14, ty + 2, T.caption, C.label2, ago); end
    -- (hot-fulltext) the body wrapped, 2 lines cut at a word; a tap on a cut one opens the banner to the whole text
    for i, ln in ipairs(lines) do K.text(dl, tx, ty + T.headline + 4 + (i - 1) * (T.footnote + 3), T.footnote, C.label2, ln); end
    if (t.kind == 'invite') then
        local bh2 = 44;
        local half = (btn_w - 8) / 2;
        local yb = by + (bh - bh2) * 0.5;
        local xb = bx + bw - 10 - btn_w;
        if (K.button(dl, z, xb, yb, half, bh2, 'Decline', 'gray', T.sub)) then
            G.cmd('/decline'); Toast.dismiss(t);
        elseif (K.button(dl, z, xb + half + 8, yb, half, bh2, 'Join', 'green', T.sub)) then
            G.cmd('/join'); Toast.dismiss(t);
        end
    elseif (K.hit(z, 'tap', bx, by, bw, bh)) then
        -- (hot-fulltext) a cut info / treasure banner: the first tap opens it whole (and keeps it up a while longer);
        -- the next does what a tap does (a tell's whole text is in the drawer's Communication column, a reply opens)
        if (cut and not t.open and t.kind ~= 'tell') then
            t.open = true; t.shown_at = G.now(); t.ttl = math.max(t.ttl or 6, 12);
            return;
        end
        if (t.kind == 'tell' and t.who and ctx.compose) then ctx.compose('/t ' .. t.who .. ' '); end
        if (t.kind == 'treasure' and ctx.open_treasure) then ctx.open_treasure(); end
        Toast.dismiss(t);
    end
    if (z.swipe == 'left' or z.swipe == 'right' or z.swipe == 'up') then Toast.dismiss(t); end
end

return Toast;
