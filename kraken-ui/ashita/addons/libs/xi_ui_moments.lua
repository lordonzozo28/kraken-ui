--[[
  xi_ui_moments -- Full UI's moments (addons/libs/xi_ui_moments.lua), round 13: the small pieces of ceremony a
  modern remaster gives the beats of a session. None of them takes a finger. Each is drawn once over the layer and
  fades by itself.

    Zone title     a new area: its name, large and tracked, between two hairlines with a diamond, over a soft
                   shade; in 0.6 s, held 2.6 s, out 1 s.
    Engage         the fight begins: a red breath at the picture's top and foot edges (0.9 s) and a firm tap
                   under the thumb.
    Defeated       the monster you fought falls (its HP to 0 while it is still your target): a capsule with a
                   check under the plate, "<name> defeated", for 2.4 s.
    Weapon skill   TP crosses 1000 in a fight: a light tap under the thumb (the dock's rings turn gold).

  It reads only what the layer already reads (the party's zone, your status, the target, TP). Layout -> Safety
  -> Moments switches it off, and so does safe mode.

    local M = require('xi_ui_moments')
    M.update(ctx, now)               the beats seen this frame (call it every frame)
    M.draw(dl, W, H, top, plate, hud) what is showing; top: the safe top; plate, hud: the layer's rects (kept clear)
    M.zone_test(name)                show a zone title now (previews, /fullui moment zone)
--]]

local K = require('xi_ui_ios');
local G = require('xi_ui_game');
local okFi, Fi = pcall(require, 'xi_ui_floaticons');   -- (floaticons) "<name> defeated": the skull in place of the check
if (not okFi or type(Fi) ~= 'table') then Fi = nil; end

local M = { zone_id = nil, cards = {} };
local C = K.C;

local last = { status = nil, tidx = 0, hpp = nil, tp = nil, name = nil };

local function push(kind, t)
    if (M.mute) then return; end   -- (the previews: only the states about moments show them)
    t.kind, t.t0 = kind, (G.now and G.now()) or os.clock();
    -- one of a kind at a time: a new one replaces the old
    for i = #M.cards, 1, -1 do if (M.cards[i].kind == kind) then table.remove(M.cards, i); end end
    M.cards[#M.cards + 1] = t;
end

local function zone_now()
    local ok, id = pcall(function ()
        local mm = AshitaCore and AshitaCore:GetMemoryManager();
        local party = mm and mm:GetParty();
        return party and party:GetMemberZone(0);
    end);
    if (ok) then return tonumber(id) or 0; end
    return 0;
end

function M.zone_test(name) push('zone', { name = name }); end

function M.update(ctx, now)
    -- a new area (not the first one seen: Full UI turning on is no arrival)
    local z = zone_now();
    if (z ~= 0) then
        if (M.zone_id ~= nil and z ~= M.zone_id) then
            local name = G.zone_name(z);
            if (type(name) == 'string' and name ~= '') then push('zone', { name = name }); end
        end
        M.zone_id = z;
    end
    -- the fight beginning
    local st = ctx.status;
    if (st == 1 and last.status ~= nil and last.status ~= 1) then
        -- (r17f1) no red edge flash (Onzozo: "I don't like the flash of red when you get into combat"): the haptic only
        if (M.engage_flash) then push('engage', {}); end
        K.haptic('medium');
    end
    last.status = st;
    -- the monster you fought falling: the same target, its HP to 0
    local idx = tonumber(ctx.tidx) or 0;
    local e = (idx ~= 0) and (ctx.target_ent or G.entity(idx)) or nil;
    local hpp = (e and e.kind == 'mob') and tonumber(e.hpp) or nil;
    if (idx ~= 0 and idx == last.tidx and hpp ~= nil and last.hpp ~= nil and last.hpp > 0 and hpp <= 0) then
        push('defeat', { name = e.name or last.name or 'The monster' });
        K.haptic('medium');
    end
    last.tidx, last.hpp, last.name = idx, hpp, e and e.name or nil;
    -- a weapon skill ready in a fight
    local me = ctx.party and ctx.party[1];
    local tp = me and tonumber(me.tp) or nil;
    if (st == 1 and tp ~= nil and last.tp ~= nil and last.tp < 1000 and tp >= 1000) then K.haptic('light'); end
    last.tp = tp;
end

-- a card's strength now (0..1): in over fi, held, out over fo; nil when done
local function life(c, now, fi, hold, fo)
    local t = now - c.t0;
    if (t < 0) then return 0; end
    if (t < fi) then return t / fi; end
    if (t < fi + hold) then return 1; end
    if (t < fi + hold + fo) then return 1 - (t - fi - hold) / fo; end
    return nil;
end

local function ease(a) return a * a * (3 - 2 * a); end

-- text with letter spacing (tracking), centred on cx
local function tracked(dl, cx, y, size, col, s, weight, track)
    local chars = {};
    for ch in s:gmatch('[%z\1-\127\194-\244][\128-\191]*') do chars[#chars + 1] = ch; end
    local w = 0;
    for i, ch in ipairs(chars) do w = w + K.tw(ch, size, weight) + ((i < #chars) and track or 0); end
    local x = cx - w * 0.5;
    for _, ch in ipairs(chars) do
        K.text(dl, x, y, size, col, ch, weight);
        x = x + K.tw(ch, size, weight) + track;
    end
    return w;
end

local function draw_zone(dl, c, a, W, H, top, hud)
    local e = ease(a);
    local size = math.floor(math.max(24, math.min(34, W * 0.06)));
    local cy = math.floor(top + (H - top) * 0.24);
    -- clear of the HUD where the title would cross it (the cover: under the party list)
    local half_w = math.min(W - 48, size * 0.62 * #c.name + 40) * 0.5;
    for _, r in pairs(hud or {}) do
        if (type(r) == 'table' and r[4] and r[1] < W * 0.5 + half_w and r[1] + r[3] > W * 0.5 - half_w and r[2] < (H - top) * 0.6 + top) then
            cy = math.max(cy, math.floor(r[2] + r[4] + size * 1.6));
        end
    end
    local rise = K.no_motion and 0 or (1 - e) * 8;
    local y = cy + rise;
    -- a band of shade across the picture behind it, feathered top and foot (the sky never washes it out; the HUD
    -- under it quietens for the moment the title is up)
    local sh = size * 2.6;
    local mid = K.rgba(0, 0, 0, 135 * e);
    local none = K.rgba(0, 0, 0, 0);
    local y0, y1 = y - sh * 0.55, y + size + sh * 0.6;
    local ym = (y0 + y1) * 0.5;
    dl:AddRectFilledMultiColor({ 0, y0 }, { W, ym }, none, none, mid, mid);
    dl:AddRectFilledMultiColor({ 0, ym }, { W, y1 }, mid, mid, none, none);
    -- the name, tracked, with a faint shadow
    local name = c.name;
    local track = size * 0.12;
    local tw0 = 0;
    for ch in name:gmatch('[%z\1-\127\194-\244][\128-\191]*') do tw0 = tw0 + K.tw(ch, size, 'semibold') + track; end
    while (tw0 > W - 48 and size > 18) do
        size = size - 2; track = size * 0.12; tw0 = 0;
        for ch in name:gmatch('[%z\1-\127\194-\244][\128-\191]*') do tw0 = tw0 + K.tw(ch, size, 'semibold') + track; end
    end
    tracked(dl, W * 0.5 + 1, y + 1.5, size, K.rgba(0, 0, 0, 160 * e), name, 'semibold', track);
    local w = tracked(dl, W * 0.5, y, size, K.fade(C.label, e), name, 'semibold', track);
    -- the ornament under it: a hairline, a small diamond, a hairline (drawn out from the middle as it comes in)
    local oy = y + size + 12;
    local half = math.max(40, w * 0.5) * (K.no_motion and 1 or e);
    local gold = K.rgba(230, 196, 120, 220 * e);
    dl:AddLine({ W * 0.5 - 9, oy }, { W * 0.5 - 9 - half, oy }, gold, 1);
    dl:AddLine({ W * 0.5 + 9, oy }, { W * 0.5 + 9 + half, oy }, gold, 1);
    dl:AddTriangleFilled({ W * 0.5, oy - 4 }, { W * 0.5 + 4, oy }, { W * 0.5 - 4, oy }, gold);
    dl:AddTriangleFilled({ W * 0.5, oy + 4 }, { W * 0.5 - 4, oy }, { W * 0.5 + 4, oy }, gold);
end

local function draw_engage(dl, a, W, H)
    if (K.no_motion) then return; end
    local e = a * a;
    local red = K.rgba(255, 59, 48, 70 * e);
    local none = K.rgba(255, 59, 48, 0);
    local d = math.min(70, H * 0.09);
    dl:AddRectFilledMultiColor({ 0, 0 }, { W, d }, red, red, none, none);
    dl:AddRectFilledMultiColor({ 0, H - d }, { W, H }, none, none, red, red);
end

local function draw_defeat(dl, c, a, W, H, top, plate)
    local e = ease(a);
    local text = c.name .. ' defeated';
    local size = 15;
    local tw = K.tw(text, size, 'semibold');
    local cw, ch = tw + 52, 36;
    local x = math.floor((W - cw) * 0.5);
    local y = math.floor(top + (H - top) * 0.34);   -- (the picture's upper middle: clear of the plate, the buffs and the party)
    y = y + (K.no_motion and 0 or (1 - e) * -6);
    M.rect = { x, y, cw, ch };   -- (floaticons) the loot column keeps clear of it (xi_ui_float's avoid list)
    K.surface(dl, x, y, cw, ch, ch * 0.5, 236 * e, (e > 0.5) and 1 or 0);
    K.rect(dl, x, y, cw, ch, K.rgba(48, 209, 88, 40 * e), ch * 0.5);
    local ty = y + (ch - size) * 0.5 - 1;
    local s = Fi and Fi.size(size) or 0;
    if (not (Fi and Fi.draw(dl, 'defeat', x + 20 - s * 0.5, math.floor(ty + size * 0.56 - s * 0.5 + 0.5), s, { a = e }))) then
        K.glyph(dl, 'check', x + 20, y + ch * 0.5, 14, K.fade(C.green, e), 2);
    end
    K.text(dl, x + 34, ty, size, K.fade(C.label, e), text, 'semibold');
end

function M.draw(dl, W, H, top, plate, hud)
    local now = (G.now and G.now()) or os.clock();
    M.rect = nil;
    for i = #M.cards, 1, -1 do
        local c = M.cards[i];
        local a;
        if (c.kind == 'zone') then a = life(c, now, 0.6, 2.6, 1.0);
        elseif (c.kind == 'engage') then a = life(c, now, 0.12, 0.1, 0.7);
        else a = life(c, now, 0.25, 2.0, 0.5); end
        if (a == nil) then table.remove(M.cards, i);
        elseif (a > 0) then
            if (c.kind == 'zone') then draw_zone(dl, c, a, W, H, top, hud);
            elseif (c.kind == 'engage') then draw_engage(dl, a, W, H);
            elseif (c.kind == 'defeat') then draw_defeat(dl, c, a, W, H, top, plate); end
        end
    end
end

-- previews: a card held at its full strength (t0 far enough back to be in its hold)
function M.hold(kind, t)
    t = t or {};
    M.mute = false;
    push(kind, t);
    local now = (G.now and G.now()) or os.clock();
    M.cards[#M.cards].t0 = now - ((kind == 'engage') and 0.12 or 0.8);
end
function M.clear() M.cards = {}; end

return M;
