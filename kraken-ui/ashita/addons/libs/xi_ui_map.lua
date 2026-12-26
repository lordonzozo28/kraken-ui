-- xi_ui_map.lua (round 11): Full UI's Map page, a page of the floating popover. What is around you as a remaster
-- would show it: the area's name, a north-up radar 50 yalms across (your party green, monsters red when yours,
-- purple when another's, grey when free, people blue, the town's folk teal, your target ringed), and the nearest
-- under it as rows (a tap targets one). The game's own map is a button away. Display only: the one thing it does
-- is set the target (the game's own target index, as the Targets page does) or open the game's map window.
local K = require('xi_ui_ios');
local G = require('xi_ui_game');
-- (r17i) the draw list comes from the page frame; the band's older host draws at the cursor (imgui required here: on the
-- phone `imgui` is no global, and the Nearby page failed on it - "attempt to index global 'imgui'", Onzozo's circle button)
local okIm, imgui = pcall(require, 'imgui');
if (not okIm) then imgui = nil; end

local P = { range = 50 };
-- (world-windows thread) zoom: nil follows what is near (25 or 50 yalms, as before); a step chosen with the - / +
-- buttons on the radar holds until Auto. The zone's own map under the dots once the host gives it (xi.ui.map_image)
P.STEPS = { 10, 25, 50, 100, 200 };
P.span_sel = nil;
--[[ (r17f) P.map_image(): the zone map the host loaded for where you stand, or nil (no host call yet, no map for this area):
     { image = <a texture the draw list takes>, w =, h = (its pixels), ox =, oy =, sx =, sy = } - a point of the
     world (x, y as the radar reads them, GetLocalPositionX / Y) is the pixel (ox + x * sx, oy + y * sy); sy is
     negative for a north-up map. Wanted from the host (HANDOFF-world-windows.md, A); P.sim_map in the previews. --]]
P.sim_map = nil;
function P.map_image()
    if (P.sim_map) then return P.sim_map; end
    if (not (xi and xi.ui and xi.ui.map_image)) then return nil; end
    local ok, m = pcall(xi.ui.map_image);
    if (ok and type(m) == 'table' and m.image and (m.w or 0) > 0 and (m.sx or 0) ~= 0) then return m; end
    return nil;
end
function P.step(dir)
    local cur = P.span_sel or 50;
    local k = 3;
    for i, v in ipairs(P.STEPS) do if (v == cur) then k = i; end end
    k = math.max(1, math.min(#P.STEPS, k + dir));
    P.span_sel = P.STEPS[k];
    return P.span_sel;
end

local KIND_COL = function (C, e)
    if (e.kind == 'party') then return C.green; end
    if (e.kind == 'pc') then return C.tint; end
    if (e.kind == 'npc') then return C.teal; end
    if (e.claim == 'party') then return C.red; end
    if (e.claim == 'other') then return C.purple; end
    return C.gray;
end
local KIND_WORD = { party = 'Party', pc = 'Player', npc = 'NPC', mob = 'Monster' };

-- (r17f1b) the radar's entries as the page needs them: a number for each distance and offset, a name, an index (a
-- phone read that gives nil for one must not fail the page)
local function clean(r)
    if (type(r) ~= 'table') then return nil; end
    local out = {};
    for _, e in ipairs(type(r.list) == 'table' and r.list or {}) do
        if (type(e) == 'table') then
            e.dist = tonumber(e.dist) or 999; e.dx = tonumber(e.dx) or 0; e.dy = tonumber(e.dy) or 0;
            e.idx = tonumber(e.idx) or 0; e.name = tostring(e.name or '?');
            out[#out + 1] = e;
        end
    end
    r.list = out;
    return r;
end

local function rows_of(r)
    local C = K.C;
    local rows = {};
    for _, e in ipairs((r and r.list) or {}) do
        if (#rows >= 8) then break; end
        if (e.kind ~= 'npc' or e.dist < 20) then
            local word = KIND_WORD[e.kind] or '';
            if (e.kind == 'mob') then word = (e.claim == 'party') and 'Yours' or (e.claim == 'other') and 'Claimed' or 'Monster'; end
            rows[#rows + 1] = { key = 'm' .. e.idx, title = e.name, sub = word, value = ('%.1f\''):format(e.dist),
                icon = (e.kind == 'mob') and 'target' or (e.kind == 'npc') and 'chat' or 'person', icon_bg = KIND_COL(C, e), ent = e };
        end
    end
    if (#rows == 0) then rows[1] = { key = 'none', title = 'Nothing nearby', title_col = C.label2 }; end
    return rows;
end

local HEAD_H, BTN_H = 36, 0;
local function radar_d(w, h)
    local d = math.min(w - 2 * K.T.margin, K.compact and 176 or 220);
    if (h and w < 420) then d = math.min(d, math.max(130, h - HEAD_H - 190)); end   -- (a short sheet keeps a row or two in view)
    if (h and w >= 420) then d = math.min(d, math.max(130, h - HEAD_H - 12)); end   -- (side by side: the radar fits the sheet)
    return math.floor(d);
end

function P.want_h(ctx, w)
    local r = clean(G.radar(P.range));
    local n = #rows_of(r);
    local D = radar_d(w or 360);
    if ((w or 360) >= 420) then return HEAD_H + math.max(D, 30 + n * 52) + 16; end   -- (side by side)
    return HEAD_H + D + 16 + BTN_H + 30 + n * 52 + 16;
end

function P.draw_nearby(ctx, w, h, x0, y0, dl)
    local C = K.C;
    dl = dl or imgui.GetWindowDrawList();
    if (x0 == nil) then x0, y0 = K.v2(imgui.GetCursorScreenPos()); end
    local m = K.T.margin;
    local r = clean(G.radar(math.max(P.range, P.span_sel or 0)));
    local rows = rows_of(r);
    local D = radar_d(w, h);
    -- the scale: 25 yalms when all that is near is inside it, else 50 (iOS's Maps zooms the same way, in steps)
    local far = 0;
    for _, e in ipairs((r and r.list) or {}) do if (e.kind ~= 'npc' and e.dist <= 50) then far = math.max(far, e.dist); end end
    local span = P.span_sel or ((far <= 23) and 25 or 50);
    local wide = w >= 420;   -- (round 11) wide: the radar at the left, the nearest beside it
    local total = wide and (HEAD_H + math.max(D, 30 + #rows * 52) + 16) or (HEAD_H + D + 16 + BTN_H + 30 + #rows * 52 + 16);
    local z = K.zone('##fu_map', x0, y0, w, h);
    local s = K.scroll('fu_map');
    local off = K.scroll_apply(s, z, 'y', total - h);
    local top = y0 - off;
    K.clip(dl, x0, y0, w, h);
    -- the area
    local me = G.player();
    K.text(dl, x0 + m + 4, top + 8, 13, C.label2, K.fit(((me and me.zone and me.zone ~= '') and me.zone or 'Here'):upper(), 13, w - 2 * m - 110, 'semibold'), 'semibold');
    -- the game's own map: a plain button at the header's end (iOS's trailing text button)
    local fl = P.GAME_LABEL or 'Map options';   -- (r17i) what /map shows first: the game's map with its options list
    local fw = K.tw(fl, 15) + 18;
    local fx = x0 + w - m - fw;
    local fp = K.hit(z, 'press', fx - 6, top, fw + 12, 34);
    K.text(dl, fx, top + 5, 15, fp and K.fade(C.tint, 0.5) or C.tint, fl);
    K.glyph(dl, 'chevron_r', fx + fw - 6, top + 13, 16, fp and K.fade(C.tint, 0.5) or C.tint, 1.8);
    local open_game = K.hit(z, 'tap', fx - 6, top, fw + 12, 34);
    -- the radar: rings at a fifth, half and the whole range, N at the top
    local cx, cy, R = wide and (x0 + m + D * 0.5) or (x0 + w * 0.5), top + HEAD_H + D * 0.5, D * 0.5;
    K.circle(dl, cx, cy, R, C.grouped);
    -- (world-windows thread) the zone's map under the rings: the square of 2 * span yalms around you, north up
    local zm = P.map_image();
    P.drew_map = false;
    if (zm and zm.image and r and not r.nopos and r.me_x) then
        local px, py = zm.ox + r.me_x * zm.sx, zm.oy + r.me_y * zm.sy;
        local hx, hy = math.abs(span * zm.sx), math.abs(span * zm.sy);
        local uv0 = { (px - hx) / zm.w, (py - hy) / zm.h };
        local uv1 = { (px + hx) / zm.w, (py + hy) / zm.h };
        -- (r17f1) the phone's binding has no AddImageRounded: called bare it failed the whole page ("attempt to call
        -- method 'AddImageRounded'", the red line on Onzozo's Map page); rounded when there, else the square picture
        K.image(dl, zm.image, cx - R, cy - R, 2 * R, 2 * R, K.rgba(255, 255, 255, 235), R, uv0, uv1);   -- (K.image: rounded, else square)
        K.circle(dl, cx, cy, R, K.rgba(0, 0, 0, 70));   -- (a light veil: the dots read over any map)
        P.drew_map = true;
    end
    K.circle(dl, cx, cy, R, K.rgba(255, 255, 255, 30), false, 1);
    K.circle(dl, cx, cy, R * 0.5, K.rgba(255, 255, 255, 22), false, 1);
    K.circle(dl, cx, cy, R * 0.2, K.rgba(255, 255, 255, 18), false, 1);
    K.line(dl, cx - R, cy, cx + R, cy, K.rgba(255, 255, 255, 14), 1);
    K.line(dl, cx, cy - R, cx, cy + R, K.rgba(255, 255, 255, 14), 1);
    K.circle(dl, cx, cy - R, 10, C.fill);
    K.text_c(dl, cx - 10, cy - R - 6, 20, 11, C.label, 'N', 'bold');
    local tidx = 0;
    local okt, t = pcall(G.target); if (okt and t) then tidx = t; end
    if (r and not r.nopos) then
        for i = #r.list, 1, -1 do   -- (the nearest drawn last, on top)
            local e = r.list[i];
            local k = R / span;
            local px, py = cx + e.dx * k, cy - e.dy * k;
            if ((px - cx) ^ 2 + (py - cy) ^ 2 <= (R - 4) ^ 2) then
                local col = KIND_COL(C, e);
                local rad = (e.kind == 'npc') and 3 or 4.5;
                K.circle(dl, px, py, rad + 1.5, K.rgba(0, 0, 0, 120));
                K.circle(dl, px, py, rad, col);
                if (e.idx == tidx) then K.circle(dl, px, py, rad + 5, C.label, false, 1.5); end
            end
        end
    end
    -- you: a white dot with a soft halo
    K.circle(dl, cx, cy, 11, K.rgba(255, 255, 255, 30));
    K.circle(dl, cx, cy, 5.5, C.label);
    if (r == nil) then K.text_c(dl, cx - R, cy + 18, 2 * R, 13, C.label2, 'Not in the world yet');
    elseif (r.nopos) then K.text_c(dl, cx - R, cy + 18, 2 * R, 13, C.label2, 'Nearby is listed by distance'); end   -- (round 12: no positions read)
    -- the game's map
    K.text(dl, cx + R * 0.72 + 4, cy + R * 0.72 - 6, 11, C.label3, span .. '\'');   -- (the scale, at the outer ring)
    -- (world-windows thread) zoom: - and + as Maps' stacked capsule at the radar's lower right, Auto above it once
    -- a step is chosen (back to following what is near); a 44 pt finger each
    local zx, zw = cx + R - 2, 36;
    if (zx + zw > x0 + (wide and (m + D + 8) or (w - m))) then zx = x0 + (wide and (m + D + 8) or (w - m)) - zw; end
    local zy = cy + R - 2 * 36;
    K.rect(dl, zx, zy, zw, 72, C.fill, 10);
    K.hairline(dl, zx + 6, zy + 36, zx + zw - 6, C.sep);
    K.glyph(dl, 'plus', zx + zw * 0.5, zy + 18, 22, C.label, 2);
    K.line(dl, zx + zw * 0.5 - 6, zy + 54, zx + zw * 0.5 + 6, zy + 54, C.label, 2);
    P.zoom_rects = { { zx - 4, zy - 4, zw + 8, 40, -1 }, { zx - 4, zy + 36, zw + 8, 40, 1 } };   -- (+ is in: a smaller span)
    for _, zr in ipairs(P.zoom_rects) do
        if (K.hit(z, 'tap', zr[1], zr[2], zr[3], zr[4]) and K.inside(z.tap, x0, y0, w, h)) then
            local was = span;
            P.span_sel = P.span_sel or span;   -- (from Auto: a step from the span in view)
            P.step(zr[5]);
            if (P.span_sel == was) then K.haptic('warning'); end
            if (P.flog) then P.flog('map: ' .. P.span_sel .. ' yalms'); end
        end
    end
    if (P.span_sel) then
        local al = 'Auto';
        local aw = K.tw(al, 12, 'semibold') + 16;
        local ax, ay = zx + zw - aw, zy - 30;
        K.rect(dl, ax, ay, aw, 24, C.fill, 12);
        K.text_c(dl, ax, K.vc(ay, 24, 12), aw, 12, C.tint, al, 'semibold');
        P.auto_rect = { ax - 6, ay - 10, aw + 12, 44 };
        if (K.hit(z, 'tap', ax - 6, ay - 10, aw + 12, 44) and K.inside(z.tap, x0, y0, w, h)) then P.span_sel = nil; if (P.flog) then P.flog('map: auto zoom'); end end
    else P.auto_rect = nil; end
    local by = top + HEAD_H + D + 16;
    -- the nearest
    local ly = by + BTN_H + 4;
    local lx, lw = x0 + m, w - 2 * m;
    if (wide) then lx, lw, ly = x0 + m + D + 16, w - 2 * m - D - 16, top + HEAD_H - 2; end
    K.text(dl, lx + 4, ly, 13, C.label2, 'NEARBY', 'semibold');
    ly = ly + 26;
    local chosen;
    for i, row in ipairs(rows) do
        local ry = ly + (i - 1) * 52;
        if (ry + 52 > y0 and ry < y0 + h) then
            local pressed = row.ent and K.hit(z, 'press', lx, ry, lw, 52) and K.inside(z.press, x0, y0, w, h);
            local first, last = i == 1, i == #rows;
            K.rect(dl, lx, ry, lw, 52, pressed and C.fill2 or C.grouped, (first or last) and 12 or 0);
            if (row.icon) then
                K.circle(dl, lx + 26, ry + 26, 14, row.icon_bg);
                K.glyph(dl, row.icon, lx + 26, ry + 26, 18, C.label, 1.6);
            end
            local tx = lx + 50;
            local vw = row.value and K.tw(row.value, 15) or 0;
            K.text(dl, tx, ry + (row.sub and 8 or 17), 16, row.title_col or C.label, K.fit(row.title, 16, lw - 70 - vw), 'semibold');
            if (row.sub) then K.text(dl, tx, ry + 29, 12, C.label2, row.sub); end
            if (row.value) then K.text_r(dl, lx + lw - 14, ry + 17, 15, C.label2, row.value); end
            if (not last) then K.hairline(dl, tx, ry + 52, lx + lw, C.sep); end
            if (row.ent and K.hit(z, 'tap', lx, ry, lw, 52) and K.inside(z.tap, x0, y0, w, h)) then chosen = row.ent; end
        end
    end
    K.unclip(dl);
    K.scrollbar(dl, x0 + w - 4, y0, h, off, total);
    if (chosen) then
        if (P.flog) then P.flog('map: target ' .. chosen.name); end
        G.set_target(chosen.idx);
        if (ctx.pop_close) then ctx.pop_close(); end
    elseif (open_game) then
        if (P.flog) then P.flog('map: the game\'s map'); end
        if (ctx.pop_close) then ctx.pop_close(); end
        P.game_open(nil);   -- (r17g) the current area's map, never the game's list of maps; (r17i) ours again when it closes
    end
end


-------------------------------------------------------------------------------- (fullui-map) the Map page
--[[ The area's own map, in the one page frame (xi_ui_page): the game's map picture for the area and floor you are on
     (xi.ui.map_image: the host reads the client's map table and the floor as the game's map finds it, and decodes the
     area's map DAT), you as an arrow pointing where you face, your party (green) and alliance (teal) on your floor,
     your target ringed in red, the game's grid square as <pos> gives it. A drag pans, two fingers pinch (xi.ui.pinch),
     - and + zoom, the location button follows you again. Tabs: Map, Nearby (the radar and the list, as before).
     Actions: Game map (the game's own /map) and Other maps (the game's list of maps, map0). Nothing here sends a
     packet; the one thing a tap does in the game is a Nearby row's target, as before.
     No picture for the area (none, or the floor not known): an empty state, the two actions under it. A floor the
     host cannot tell for someone: that one is not drawn (a wrong dot is worse than none). --]]
P.tab = 1;
P.v = { key = nil, rel = nil, cx = 256, cy = 256, follow = true };
P.sim_people = nil;   -- (previews) G.map_people's answer
P.sim_floor = nil;    -- (previews) { [id] = floor }
P.sim_pinch = nil;    -- (previews) { on, ratio, since }

local function people()
    if (P.sim_people) then return P.sim_people; end
    local ok, r = pcall(G.map_people);
    return ok and r or nil;
end
-- the map here, the host asked with where you and the others stand (their floors come back for floor_of)
function P.map_here(ppl)
    if (P.sim_map) then return P.sim_map; end
    if (not (xi and xi.ui and xi.ui.map_image) or ppl == nil) then return nil; end
    local pts = {};
    for _, o in ipairs(ppl.list) do if (#pts < 24) then pts[#pts + 1] = { o.id, o.x, o.y, o.z }; end end
    local ok, m, why = pcall(xi.ui.map_image, ppl.me.x, ppl.me.y, ppl.me.z, pts, P.poll_ms or 500);   -- (map2) the mini asks at most once a second
    -- (hardening) the host's lookup faulted (off for the session) or the call itself failed: the page fails, and the frame
    -- turns it off for the session and opens the game's /map
    if (not ok) then error('map: map_image: ' .. tostring(m), 0); end
    if (why == 'off') then error('map: the floor lookup faulted; off for this session', 0); end
    if (ok and type(m) == 'table' and (m.w or 0) > 0 and (m.sx or 0) ~= 0 and (m.sy or 0) ~= 0) then return m; end
    return nil;
end
local function floor_of(id)
    if (P.sim_floor) then return P.sim_floor[id]; end
    if (not (xi and xi.ui and xi.ui.map_floor)) then return nil; end
    local ok, f = pcall(xi.ui.map_floor, id);
    return ok and tonumber(f) or nil;
end
local function pinch()
    if (P.sim_pinch) then return P.sim_pinch[1], P.sim_pinch[2], P.sim_pinch[3]; end
    if (not (xi and xi.ui and xi.ui.pinch)) then return false, 1, 1e9; end
    local ok, on, ratio, since = pcall(xi.ui.pinch, true);
    if (not ok) then return false, 1, 1e9; end
    return on == true, tonumber(ratio) or 1, tonumber(since) or 1e9;
end
-- a ground point on the picture (the game's arrow: x * k + 0.5 truncated, offsets taken away; north up)
function P.to_px(m, x, y)
    local function trunc(v) return (v >= 0) and math.floor(v) or -math.floor(-v); end
    local k = m.sx;
    return trunc(x * k + 0.5) - (0.5 - m.ox), -trunc(y * k + 0.5) - (-0.5 - m.oy);
end
-- the game's grid square (<pos>): A to O across, 1 to 15 down, 32 pixels each inside a 16-pixel border
function P.grid(px, py)
    local col, row = math.floor((px - 16) / 32), math.floor((py - 16) / 32) + 1;
    if (col < 0 or col > 14 or row < 1 or row > 15) then return nil; end
    return ('%s-%d'):format(string.char(65 + col), row);
end

-- (curate 2) the Travel page (xi_pg_travel) as the Map's tab: there when the page is loaded and Customize's Short Menu
-- is on (the Curated preset); else Travel stays its own page in the Menu
function P.travel(ctx)
    local tr = type(ctx) == 'table' and ctx.pages and ctx.pages.Travel or nil;
    if (tr == nil or type(tr.draw) ~= 'function') then return nil; end
    local F = package.loaded['xi_ui_float'];
    if (not (type(F) == 'table' and type(F.cfg) == 'table' and F.cfg.menu_curated == true)) then return nil; end
    return tr;
end
function P.spec(ctx)
    local me = G.player and select(2, pcall(G.player)) or nil;
    local zone = (type(me) == 'table' and me.zone and me.zone ~= '') and me.zone or 'Map';
    -- (curate 2, Onzozo: "easing the play flow") Travel is the Map's third tab: where you are and how to get elsewhere, one page
    local tr = P.travel(ctx);
    if (tr == nil and P.tab == 3) then P.tab = 1; end
    return { title = zone, back = 'Menu', tabs = tr and { 'Map', 'Nearby', 'Travel' } or { 'Map', 'Nearby' }, tab = P.tab,
        actions = (P.tab ~= 3) and { { key = 'game', label = P.GAME_LABEL or 'Map options', style = 'gray' }, { key = 'other', label = 'Other maps', style = 'gray' } } or nil };
end

local function arrow(dl, cx, cy, yaw, C)
    -- you: a white-edged arrow, its point where you face (the game's yaw: 0 east, clockwise is +, the screen's y down)
    K.circle(dl, cx, cy, 16, K.alpha(C.tint, 50));
    if (yaw == nil) then K.circle(dl, cx, cy, 7, C.label); K.circle(dl, cx, cy, 5, C.tint); return; end
    local fx, fy = math.cos(yaw), math.sin(yaw);
    local lx, ly = -fy, fx;
    local tip = { cx + fx * 11, cy + fy * 11 };
    local l = { cx - fx * 7 + lx * 7, cy - fy * 7 + ly * 7 };
    local r = { cx - fx * 7 - lx * 7, cy - fy * 7 - ly * 7 };
    local n = { cx - fx * 3, cy - fy * 3 };
    dl:AddTriangleFilled({ tip[1] + fx * 2, tip[2] + fy * 2 }, { l[1] - fx * 1.5 + lx * 1.5, l[2] - fy * 1.5 + ly * 1.5 }, { r[1] - fx * 1.5 - lx * 1.5, r[2] - fy * 1.5 - ly * 1.5 }, C.label);
    dl:AddTriangleFilled(tip, l, n, C.tint);
    dl:AddTriangleFilled(tip, n, r, C.tint);
end

-- (fullui-sortie) the content layer's pins (xi_content): places the radar learned (a dot and its name; green once its
-- objective's item was held) and a guide's hint squares (a soft square, its name small: never a dot, it is not a place).
-- Only in an area a content module knows; hints only on the floor they are for (the run's first map is its ground floor)
P.sim_marks = nil;
function P.draw_marks(dl, m, scr, zm, me_z, fit)
    local okc, Ct = pcall(require, 'xi_content');
    if (not okc or type(Ct) ~= 'table' or not Ct.markers) then return nil; end
    local mk = P.sim_marks or Ct.markers(m.zone, me_z);
    if (type(mk) ~= 'table') then return nil; end
    local C = K.C;
    local run = Ct.active and Ct.active() or nil;
    local floor_word = nil;
    if ((m.floors or 1) <= 1) then floor_word = 'any';
    elseif (run) then
        if (run.ground_floor == nil and os.time() - (run.t0 or 0) < 120) then run.ground_floor = m.floor; end
        if (run.ground_floor ~= nil) then floor_word = (m.floor == run.ground_floor) and 'ground' or 'basement'; end
    end
    local drawn = { squares = 0, places = 0 };
    if (floor_word) then
        for _, hnt in ipairs(mk.squares or {}) do
            local col, row = tostring(hnt.grid or ''):match('^(%u)%-(%d+)$');
            if (col and (floor_word == 'any' or hnt.floor == floor_word)) then
                local px, py = 16 + (col:byte() - 65) * 32, 16 + (tonumber(row) - 1) * 32;
                local sx, sy = scr(px, py);
                local s = 32 * zm;
                K.rect(dl, sx + 1, sy + 1, s - 2, s - 2, K.alpha(C.yellow, 46), 4);
                if (s >= 40) then K.text_c(dl, sx, sy + s - 15, s, 11, C.yellow, K.fit(hnt.label or '', 11, s - 4), 'semibold'); end
                drawn.squares = drawn.squares + 1;
            end
        end
    end
    for _, pl in ipairs(mk.places or {}) do
        local px, py = P.to_px(m, pl.x, pl.y);
        local sx, sy = scr(px, py);
        local col = pl.done and C.green or (pl.kind == 'exit') and C.teal or C.yellow;
        K.rect(dl, sx - 6, sy - 6, 12, 12, K.alpha(C.bg, 150), 3);
        K.rect(dl, sx - 4.5, sy - 4.5, 9, 9, col, 2);
        if (zm >= 1.5 * (fit or 0) and pl.label) then
            local t = K.fit(pl.label, 11, 90, 'semibold');
            local tw = K.tw(t, 11, 'semibold') + 10;
            K.rect(dl, sx - tw * 0.5, sy + 8, tw, 16, K.alpha(C.surface, 220), 8);
            K.text_c(dl, sx - tw * 0.5, sy + 10, tw, 11, col, t, 'semibold');
        end
        drawn.places = drawn.places + 1;
    end
    P.marks_drawn = drawn;
    return drawn;
end

-- (1211d polish, Onzozo: tidy "Finding where you are") the map's own states without a picture: one centred line (a small
-- map glyph over it), fitted to the space; the sub line only where there is room for it (never in the mini)
P.state_drawn = nil;   -- { title, x, y, w, h }: the last state drawn (the previews' check)
local function state(dl, x, y, w, h, title, sub)
    local C = K.C;
    local small = w < 200 or h < 160;
    local fs = small and K.T.footnote or K.T.headline;
    local lines, sz = K.fit_lines(title, fs, w - 20, 'semibold', small and 11 or 13, 2);
    local lh = sz + 3;
    local gs = small and 20 or 30;
    if (not small and sub) then sub = K.fit(sub, K.T.footnote, w - 24); else sub = nil; end
    local bh = gs + 8 + #lines * lh + (sub and (K.T.footnote + 4) or 0);
    local top = y + math.floor((h - bh) * 0.5);
    K.glyph(dl, 'map', x + w * 0.5, top + gs * 0.5, gs, C.label3);
    local ty = top + gs + 8;
    for i, l in ipairs(lines) do K.text_c(dl, x, ty + (i - 1) * lh, w, sz, C.label2, l, 'semibold'); end
    if (sub) then K.text_c(dl, x, ty + #lines * lh + 4, w, K.T.footnote, C.label3, sub); end
    P.state_drawn = { title = title, x = x, y = top, w = w, h = bh, lines = #lines, sub = sub };
end
P.state = state;

local function body(ctx, dl, x, y, w, h, o)
    o = o or {};   -- (map2) o.bare: no controls or chip over the picture (the overlay's strip has them); o.mini: no fingers, follows
    local C = K.C;
    local now = G.now();
    if (P.last_draw and now - P.last_draw > 1) then P.opened = nil; end   -- (shown again after a while: a fresh first look)
    P.last_draw = now;
    P.opened = P.opened or now;
    local ppl = people();
    local m = P.map_here(ppl);
    P.cur = m;
    P.drew = nil;
    P.state_drawn = nil;
    if (ppl == nil) then state(dl, x, y, w, h, 'Not in the world yet', nil); return; end
    if (m == nil) then
        if (now - (P.opened or now) < 3) then state(dl, x, y, w, h, 'Finding where you are', nil);
        else state(dl, x, y, w, h, 'No map of this area', 'Map options shows the game\'s own'); end
        return;
    end
    if (m.have == false or m.image == nil) then
        state(dl, x, y, w, h, 'You don\'t have this map yet', 'The game shows an area\'s map once you have it');
        return;
    end
    local v = P.v;
    local key = tostring(m.zone) .. '/' .. tostring(m.floor);
    local fit = math.min(w, h) / m.w;
    local zmin, zmax = fit, fit * 6;
    -- (the zoom kept as a multiple of the fit: a turn of the phone, a taller page, keeps the same view)
    if (v.key ~= key or v.rel == nil) then v.key, v.follow, v.rel = key, true, 2; end
    v.rel = math.max(1, math.min(6, v.rel));
    v.zoom = v.rel * fit;
    local mx, my = P.to_px(m, ppl.me.x, ppl.me.y);
    -- one zone for the whole map: its controls (zoom, the location button) are rects inside it, drawn over the picture
    local bx, by = x + w - 48, y + 10;
    local lby = by + 86;
    local R = o.ctl or { plus = { bx - 4, by - 2, 46, 40 }, minus = { bx - 4, by + 38, 46, 40 }, centre = { bx - 4, lby - 2, 46, 42 } };
    P.ctl_rects = R;
    local z = o.mini and {} or K.zone(o.zone_id or '##fu_mapv', x, y, w, h);
    if (o.mini) then v.follow = true; end
    if (o.strip_z) then   -- (map2) the controls are the strip's, with its own zone
        local sz = o.strip_z;
        local function sh(r) return K.hit(sz, 'tap', r[1], r[2], r[3], r[4]); end
        if (sh(R.plus)) then P.strip_tap = 'plus'; elseif (sh(R.minus)) then P.strip_tap = 'minus'; elseif (sh(R.centre)) then P.strip_tap = 'centre'; else P.strip_tap = nil; end
    end
    local on_ctl = function (p) return p and (K.inside(p, R.plus[1], R.plus[2], R.plus[3], R.minus[2] + R.minus[4] - R.plus[2]) or K.inside(p, R.centre[1], R.centre[2], R.centre[3], R.centre[4])); end
    local zoom_to;
    if (K.hit(z, 'tap', R.plus[1], R.plus[2], R.plus[3], R.plus[4]) or P.strip_tap == 'plus') then zoom_to = v.zoom * 1.6; end
    if (K.hit(z, 'tap', R.minus[1], R.minus[2], R.minus[3], R.minus[4]) or P.strip_tap == 'minus') then zoom_to = v.zoom / 1.6; end
    if (K.hit(z, 'tap', R.centre[1], R.centre[2], R.centre[3], R.centre[4]) or P.strip_tap == 'centre') then v.follow = true; if (P.flog) then P.flog('map: follow'); end end
    P.strip_tap = nil;
    if (zoom_to) then
        local was = v.zoom;
        v.zoom = math.max(zmin, math.min(zmax, zoom_to));
        if (math.abs(v.zoom - was) < 1e-4) then K.haptic('warning'); end
        v.rel = v.zoom / fit;
    end
    local on, ratio, since = false, 1, 1e9;
    if (not o.mini) then on, ratio, since = pinch(); end
    if (on) then
        v.pinch0 = v.pinch0 or v.zoom;
        v.zoom = math.max(zmin, math.min(zmax, v.pinch0 * ratio));
        v.rel = v.zoom / fit;
    else v.pinch0 = nil; end
    local started = z.gest and { z.gest.sx, z.gest.sy } or nil;
    if (z.active and z.moved and not on and since > 0.3 and not on_ctl(started)) then
        v.cx, v.cy = v.cx - (z.dx or 0) / v.zoom, v.cy - (z.dy or 0) / v.zoom;
        if (v.follow) then v.follow = false; end
    end
    if (v.follow) then v.cx, v.cy = mx, my; end
    v.cx, v.cy = math.max(0, math.min(m.w, v.cx)), math.max(0, math.min(m.h, v.cy));
    local zm = v.zoom;
    local ox, oy = x + w * 0.5 - v.cx * zm, y + h * 0.5 - v.cy * zm;
    local function scr(px, py) return ox + px * zm, oy + py * zm; end
    -- the picture (the frame's body clip cuts it to the page)
    K.rect(dl, x, y, w, h, C.grouped, 0);
    K.image(dl, m.image, ox, oy, m.w * zm, m.h * zm, C.label);
    pcall(P.draw_marks, dl, m, scr, zm, ppl.me.z, fit);   -- (fullui-sortie) the content's pins, under the dots
    -- the others: on your floor only (a zone of several floors: as the host found theirs; not known, not drawn)
    local drawn = {};
    local tap = (z.tap and since > 0.4) and z.tap or nil;
    local picked, picked_d;
    for _, o in ipairs(ppl.list) do
        local same = (m.floors or 1) <= 1 or floor_of(o.id) == m.floor;
        if (same) then
            local px, py = P.to_px(m, o.x, o.y);
            local sx, sy = scr(px, py);
            local col = (o.kind == 'party') and C.green or (o.kind == 'ally') and C.teal or C.red;
            if (o.kind == 'target') then
                K.circle(dl, sx, sy, 9, K.alpha(C.bg, 110), false, 4);
                K.circle(dl, sx, sy, 9, col, false, 2.5);
                K.circle(dl, sx, sy, 3, col);
            else
                K.circle(dl, sx, sy, 7, K.alpha(C.bg, 130));
                K.circle(dl, sx, sy, 5.5, col);
            end
            drawn[#drawn + 1] = { o = o, x = sx, y = sy, px = px, py = py };
            local d2 = tap and ((tap[1] - sx) ^ 2 + (tap[2] - sy) ^ 2) or 1e9;
            if (d2 < 22 ^ 2 and d2 < (picked_d or 1e9)) then picked, picked_d = o, d2; end
        end
    end
    if (tap and not on_ctl(tap)) then P.sel = picked and picked.id or nil; end
    local sx, sy = scr(mx, my);
    arrow(dl, sx, sy, ppl.me.yaw, C);
    -- a name over the chosen one (a tap on a dot), and always over the target
    for _, d in ipairs(drawn) do
        if (d.o.id == P.sel or d.o.kind == 'target') then
            local t = K.fit(tostring(d.o.name), 12, 140, 'semibold');
            local tw = K.tw(t, 12, 'semibold') + 14;
            K.rect(dl, d.x - tw * 0.5, d.y - 32, tw, 20, K.alpha(C.surface, 235), 10);
            K.text_c(dl, d.x - tw * 0.5, d.y - 29, tw, 12, C.label, t, 'semibold');
        end
    end
    P.drew = { me = { sx, sy, mx, my }, dots = drawn, zoom = zm, fit = fit, follow = v.follow, grid = P.grid(mx, my), floor = m.floor, floors = m.floors };
    if (o.bare) then return; end
    -- the controls over the picture: - and + stacked, the location button under them (filled while it follows you)
    K.rect(dl, bx, by, 38, 76, K.alpha(C.surface, 235), 10);
    K.hairline(dl, bx + 6, by + 38, bx + 32, C.sep);
    K.glyph(dl, 'plus', bx + 19, by + 19, 20, C.label, 2);
    K.line(dl, bx + 13, by + 57, bx + 25, by + 57, C.label, 2);
    K.rect(dl, bx, lby, 38, 38, K.alpha(C.surface, 235), 10);
    local lc = v.follow and C.tint or C.label;
    local gx, gy = bx + 19, lby + 19;
    dl:AddTriangleFilled({ gx + 8, gy - 8 }, { gx - 9, gy - 1 }, { gx - 1, gy + 1 }, lc);
    dl:AddTriangleFilled({ gx + 8, gy - 8 }, { gx - 1, gy + 1 }, { gx + 1, gy + 9 }, lc);
    -- the floor (a zone of several) and the grid square, at the top left
    local chip = P.grid(mx, my) and ('(' .. P.grid(mx, my) .. ')') or '';
    if ((m.floors or 1) > 1) then chip = 'Map ' .. tostring(m.floor) .. '  ' .. chip; end
    if (chip ~= '') then
        local cw = K.tw(chip, 13, 'semibold') + 18;
        K.rect(dl, x + 10, y + 10, cw, 26, K.alpha(C.surface, 235), 13);
        K.text_c(dl, x + 10, y + 15, cw, 13, C.label, chip, 'semibold');
    end
    P.drew = { me = { sx, sy, mx, my }, dots = drawn, zoom = zm, fit = fit, follow = v.follow };
end

-------------------------------------------------------------------------------- (map2) the Map overlay
--[[ Onzozo: "You can't move with the map open". The Map is no longer a sheet: it floats over the game with no dimmer and
     no full-screen catch. Only its own rect takes fingers (xi.panel.hits); a touch that starts anywhere else is the
     game's (the sticks, the pad drawer, the target chips, the tray), as with nothing open.
       panel  the map, a header (the area, the grid square, the floor) and a strip under it of 44 pt buttons:
              - + (zoom), the location button (follow: lit while on), the size button (to mini), Nearby, Map options
              (/map, the game's own; r17i: ours again when it closes), Close.
              A drag on the map pans (follow off), two fingers pinch, a tap names a dot.
              (r17i) docked to a top corner, the screen's centre (the character) kept clear where there is room.
       mini   a small square (136 pt) at the top right under the status bar: follows you, takes no finger but a tap,
              which makes it the panel again. It stays up while playing until closed (from the panel).
     The size is remembered per screen and orientation (cfg.map_size); (r17i) the first time: mini. The floor lookup as before; the mini asks the
     host at most once a second. --]]
P.ov = nil;            -- { mode = 'panel' | 'mini' } while the overlay is up
P.BTN = 44;
P.MINI = 136;
P.ov_rects = nil;      -- this frame's: { panel, map, strip, btn = { minus, plus, centre, size, game, close } } (tests)
function P.ov_key(screen, land) return tostring(screen or 'inner') .. (land and '_land' or ''); end
-- the overlay's rects for a screen of W x H points (top: under the status bar; m: the margin)
-- (r17h) avoid: rects not to cover where there is room (the target plate, the party list: last frame's). Tried in
-- order: top right / left / centre, then under each rect in the way, the map a little smaller each round (160 pt the
-- least); none fits: the first place, as before
local function hits(r, avoid)
    for _, a in ipairs(avoid or {}) do
        if (type(a) == 'table' and a[3] and r[1] < a[1] + a[3] and a[1] < r[1] + r[3] and r[2] < a[2] + a[4] and a[2] < r[2] + r[4]) then return true; end
    end
    return false;
end
local function place(pw, ph, W, H, top, m, avoid, foot, land)
    -- (landscape: the middle column only, the sticks' areas either side left alone)
    local xs = land and { math.floor((W - pw) * 0.5) } or { W - m - pw, m, math.floor((W - pw) * 0.5) };
    local ys = { top + 4 };
    for _, a in ipairs(avoid or {}) do if (type(a) == 'table' and a[4]) then ys[#ys + 1] = a[2] + a[4] + 6; end end
    for _, y in ipairs(ys) do
        for _, x in ipairs(xs) do
            local r = { math.max(m, x), y, pw, ph };
            if (y + ph <= foot and not hits(r, avoid)) then return r[1], r[2]; end
        end
    end
    return nil;
end
-- (r17i, Onzozo: the panel "is covering my character") the panel docks to a top corner, the screen's centre kept clear
-- (P.centre: where the character stands), its strip of buttons wrapping under the map (two rows at least). keep: what
-- is never covered where there is any room (the thumbs' places: P.thumbs, and the pad's discs the host names). Tried, in
-- order: keep, the centre and every avoid rect clear (dropping avoid rects from the end), then keep and the centre, keep
-- and the avoid rects, keep alone, then the same without keep; each set at the biggest map that fits (shrinking to
-- 160 pt); none: the top right corner.
P.STRIP = { 'minus', 'plus', 'centre', 'size', 'nearby', 'game', 'close' };
P.GAME_LABEL = 'Map options';   -- (r17i) /map opens the game's map with its options list (Markers, Wide Scan, Change Map) in front
function P.centre(W, H)
    local cw, ch = math.max(80, math.floor(W * 0.22)), math.max(100, math.floor(H * 0.30));
    return { math.floor((W - cw) * 0.5), math.floor((H - ch) * 0.5), cw, ch };
end
-- where the thumbs rest: the left edge's lower part (the move stick's), the right edge's foot
function P.thumbs(W, H)
    local ly = math.floor(H * 0.56);
    return { { 0, ly, 64, H - ly }, { W - 64, H - 170, 64, 170 } };
end
-- the strip's buttons in rows of `wrap` points (the map's width, or wider: two rows for a small map)
local function strip_flow(s, B, GAP, wrap)
    local GW = 2 * B + GAP;   -- (the game's map: a labelled button, two wide)
    s = wrap or s;
    local pos, rx, row, wmax = {}, 0, 0, 0;
    for _, k in ipairs(P.STRIP) do
        local bw = (k == 'game') and GW or B;
        if (rx > 0 and rx + bw > s) then rx, row = 0, row + 1; end
        pos[k] = { rx, row * (B + GAP), bw };
        rx = rx + bw + GAP;
        wmax = math.max(wmax, rx - GAP);
    end
    return pos, row + 1, wmax;
end
local function panel_dims(s, B, GAP, HEAD, wrap)
    local _, rows, wmax = strip_flow(s, B, GAP, wrap);
    return math.max(s, wmax) + 2 * GAP, HEAD + s + GAP + rows * B + (rows - 1) * GAP + 2 * GAP;
end
function P.ov_layout(mode, W, H, top, m, screen, land, avoid, keep)
    m = m or 8;
    local B, HEAD, GAP = P.BTN, 30, 4;
    local kp = {};
    for _, a in ipairs(keep or {}) do if (type(a) == 'table' and a[4]) then kp[#kp + 1] = a; end end
    for _, a in ipairs(P.thumbs(W, H)) do kp[#kp + 1] = a; end
    if (mode == 'mini') then
        local s = P.MINI;
        local all = {};
        for _, a in ipairs(kp) do all[#all + 1] = a; end
        for _, a in ipairs(avoid or {}) do all[#all + 1] = a; end
        local x, y = place(s, s, W, H, top, m, all, H - m);
        if (x == nil) then x, y = place(s, s, W, H, top, m, avoid, H - m); end
        if (x == nil) then x, y = W - m - s, top + 4; end
        return { panel = { x, y, s, s }, map = { x, y, s, s } };
    end
    local s0;
    if (land) then
        -- (the thumbs' lower part of the screen kept free: the panel no taller than 70% of it)
        s0 = math.min(H - top - HEAD - B - 3 * m, math.floor(H * 0.7) - HEAD - B - 3 * GAP, 440);
    elseif (screen == 'cover') then
        s0 = math.min(W - 2 * m, 300, math.floor(H * 0.42));
    else
        s0 = math.min(W - 2 * m, math.floor(H * 0.5) - top - HEAD - B - 2 * m, 520);
    end
    s0 = math.max(160, math.floor(s0));
    local foot = H - m;   -- (H is the picture above the pad: the pad itself is never under the panel)
    local function corners(pw, ph, set)
        -- top right, then top left, under each rect in the way; the middle last (between the sticks: only where the
        -- corners cannot keep the thumbs' places, the centre clear or not)
        local xs = { W - m - pw, m, math.floor((W - pw) * 0.5) };
        local ys = { top + 4 };
        for _, a in ipairs(set) do if (type(a) == 'table' and a[4]) then ys[#ys + 1] = a[2] + a[4] + 6; end end
        table.sort(ys);
        for _, yy in ipairs(ys) do
            for _, xx in ipairs(xs) do
                local r = { math.max(m, xx), yy, pw, ph };
                if (yy >= top + 4 and yy + ph <= math.max(foot, top + 4 + ph) and not hits(r, set)) then return r[1], r[2]; end
            end
        end
        return nil;
    end
    local sets = {};
    local av = {};
    for _, a in ipairs(avoid or {}) do if (type(a) == 'table' and a[4]) then av[#av + 1] = a; end end
    local ctr = P.centre(W, H);
    for _, base in ipairs({ kp, {} }) do
        for n = #av, 0, -1 do local t = { ctr }; for _, a in ipairs(base) do t[#t + 1] = a; end for i = 1, n do t[#t + 1] = av[i]; end sets[#sets + 1] = t; end
        for n = #av, 0, -1 do
            local t = {}; for _, a in ipairs(base) do t[#t + 1] = a; end for i = 1, n do t[#t + 1] = av[i]; end
            if (#t > 0) then sets[#sets + 1] = t; end
        end
    end
    local s, x, y, pw, ph, wrap;
    local WIDE = 4 * B + 3 * GAP;   -- (the strip in two rows: wider than a small map, but shorter)
    for _, set in ipairs(sets) do
        s = s0;
        while (true) do
            for _, wv in ipairs({ s, math.max(s, WIDE) }) do
                if (x == nil) then
                    wrap = wv;
                    pw, ph = panel_dims(s, B, GAP, HEAD, wrap);
                    x, y = corners(pw, ph, set);
                end
            end
            if (x ~= nil or s <= 160) then break; end
            s = math.max(160, s - 20);
        end
        if (x ~= nil) then break; end
    end
    if (x == nil) then   -- (no room: the top right corner)
        s, wrap = s0, s0;
        pw, ph = panel_dims(s, B, GAP, HEAD, wrap);
        x, y = math.max(m, W - m - pw), top + 4;
    end
    local mx = x + math.floor((pw - s) * 0.5);
    local my = y + HEAD;
    local pos, rows, wmax = strip_flow(s, B, GAP, wrap);
    local sx, sy = x + math.floor((pw - wmax) * 0.5), my + s + GAP;
    local btn = {};
    for k, p in pairs(pos) do btn[k] = { sx + p[1], sy + p[2], p[3], B }; end
    return { panel = { x, y, pw, ph }, head = { x, y, pw, HEAD }, map = { mx, my, s, s }, strip = { sx, sy, wmax, rows * B + (rows - 1) * GAP }, btn = btn };
end
function P.ov_open(ctx, mode)
    P.ov = { mode = mode or 'mini' };
    P.opened, P.last_draw = nil, nil;
    if (P.flog) then P.flog('map: overlay ' .. P.ov.mode); end
end
function P.ov_close() P.ov = nil; P.ov_rects = nil; P.poll_ms = nil; if (P.flog) then P.flog('map: overlay closed'); end end

-------------------------------------------------------------------------------- (r17i) the game's map, a round trip
--[[ Onzozo: "How do I get back to your version of the map? Oh, I can't." The game's map (/map: its picture with its options
     list in front, map0, and the picture's frame, mapframe) is no longer a one-way door. Map options remembers the
     overlay's size (P.ret); while the game's map is in front a pill "Back to map" closes it (the game's Escape, through
     the same press the classic X uses, again every half second while a map window stays in front, 4 at most) and our
     overlay opens again in the size it had; the game's map closed any other way does the same. Never a key pressed while
     anything but the game's map windows is in front. --]]
P.ret = nil;   -- { mode, t, seen, esc, esc_t } while the game's map is ours to come back from
function P.is_game_map(front)
    local n = tostring(front or ''):gsub('^menu%s+', ''):gsub('%s+$', ''):lower();
    return n == 'map0' or n == 'mapframe' or (n:find('^map') ~= nil and n ~= 'map');
end
-- the game's map, from the overlay (mode: its size), the page or Nearby (mode nil: the saved size)
function P.game_open(mode, now)
    P.ret = { mode = mode, t = now or G.now(), seen = false };
    if (P.flog) then P.flog('map: the game\'s map (' .. tostring(mode or 'saved size') .. '), ours again when it closes'); end
    G.cmd('/map');
end
-- each frame: 'pill' while the game's map is up (ours to come back to), 'reopen' (with the size) once it closed, else nil.
-- press(k): the game's key; only while a map window is in front
function P.game_watch(front, now, press)
    local r = P.ret;
    if (r == nil) then return nil; end
    local up = P.is_game_map(front);
    if (up) then
        r.seen = true;
        if (r.esc and r.esc > 0 and r.esc < 4 and now - (r.esc_t or 0) >= 0.5 and press) then
            press('escape'); r.esc, r.esc_t = r.esc + 1, now;
        end
        return 'pill';
    end
    if (r.seen) then
        P.ret = nil;
        if (P.flog) then P.flog('map: the game\'s map closed: ours again (' .. tostring(r.mode or 'saved size') .. ')'); end
        return 'reopen', r.mode;
    end
    if (now - r.t > 4) then P.ret = nil; if (P.flog) then P.flog('map: the game\'s map never came up'); end end   -- (never seen: given up)
    return nil;
end
-- the pill's tap: the game's Escape now (and the watch presses again while a map window stays in front)
function P.game_back(front, now, press)
    local r = P.ret;
    if (r == nil or not P.is_game_map(front)) then return false; end
    if (press) then press('escape'); end
    r.esc, r.esc_t = 1, now;
    if (P.flog) then P.flog('map: Back to map'); end
    return true;
end

-- env: { W, H, top, m, screen, land, hit = function (x, y, w, h), sizes = cfg.map_size (a table), save = function (),
--   avoid = rects kept clear where there is room, keep = the pad's parts the host names (r17i) }
function P.overlay(ctx, dl, env)
    local ov = P.ov;
    if (ov == nil) then return; end
    local C = K.C;
    local key = P.ov_key(env.screen, env.land);
    local L = P.ov_layout(ov.mode, env.W, env.H, env.top, env.m, env.screen, env.land, env.avoid, env.keep);
    P.ov_rects = L;
    local pr, mr = L.panel, L.map;
    -- (1211d polish) no picture to move (finding where you are, no map here, a map not yet had): zoom and the location
    -- button have nothing to act on; the strip is Nearby, Map options, size and Close, flowed and centred under the
    -- state, the panel shorter where they take fewer rows. P.drew is the last frame's: the map arriving shows the whole strip next
    local nomap = (P.drew == nil);
    P.ov_nomap = nomap;
    local b = L.btn;
    if (nomap and ov.mode ~= 'mini' and L.strip) then
        local B, GAP = P.BTN, 4;
        local GW = 2 * B + GAP;
        local avail = math.max(L.strip[3], pr[3] - 2 * GAP);
        -- the four that act without a picture: one row where it fits, else two even ones, each row centred
        local rows;
        if (3 * B + GW + 3 * GAP <= avail) then
            rows = { { { 'nearby', B }, { 'game', GW }, { 'size', B }, { 'close', B }, w = 3 * B + GW + 3 * GAP } };
        else
            rows = { { { 'nearby', B }, { 'game', GW }, w = B + GW + GAP }, { { 'size', B }, { 'close', B }, w = 2 * B + GAP } };
        end
        local sy = L.strip[2];
        local sh = #rows * B + (#rows - 1) * GAP;
        b = {};
        local x0, x1 = math.huge, -math.huge;
        for ri, row in ipairs(rows) do
            local rx = pr[1] + math.floor((pr[3] - row.w) * 0.5);
            for _, e in ipairs(row) do
                b[e[1]] = { rx, sy + (ri - 1) * (B + GAP), e[2], B };
                x0, x1 = math.min(x0, rx), math.max(x1, rx + e[2]);
                rx = rx + e[2] + GAP;
            end
        end
        local cut = L.strip[4] - sh;
        if (cut > 0) then pr = { pr[1], pr[2], pr[3], pr[4] - cut }; end
        -- the rects as drawn (the layout itself is kept for the map's return): the panel, its buttons, its strip
        P.ov_rects = setmetatable({ panel = pr, btn = b, strip = { x0, sy, x1 - x0, sh } }, { __index = L });
    end
    env.hit(pr[1], pr[2], pr[3], pr[4]);   -- (the one rect the overlay takes: the rest is the game's)
    if (ov.mode == 'mini') then
        P.poll_ms = 1000;
        local z = K.zone('##fu_mapmini', pr[1], pr[2], pr[3], pr[4]);
        K.surface(dl, pr[1] - 2, pr[2] - 2, pr[3] + 4, pr[4] + 4, 14, 200, 1);
        if (nomap) then K.rect(dl, mr[1], mr[2], mr[3], mr[4], C.surface, 12); end   -- (1211d polish) no picture: a solid ground as the picture's, nothing of the HUD through it
        K.clip(dl, mr[1], mr[2], mr[3], mr[4]);
        body(ctx, dl, mr[1], mr[2], mr[3], mr[4], { bare = true, mini = true });
        K.unclip(dl);
        if (P.drew and P.drew.grid) then
            local t = P.drew.grid;
            local tw = K.tw(t, 11, 'semibold') + 10;
            K.rect(dl, mr[1] + 4, mr[2] + mr[4] - 22, tw, 18, K.alpha(C.surface, 220), 9);
            K.text_c(dl, mr[1] + 4, mr[2] + mr[4] - 19, tw, 11, C.label, t, 'semibold');
        end
        if (z.tap) then
            ov.mode = 'panel';
            if (env.sizes) then env.sizes[key] = 'panel'; if (env.save) then pcall(env.save); end end
            if (P.flog) then P.flog('map: mini -> panel'); end
        end
        return;
    end
    P.poll_ms = 500;
    K.surface(dl, pr[1], pr[2], pr[3], pr[4], 16, 228, 2);
    -- the header: the area, the floor and the grid square (never over the picture)
    local me = G.player and select(2, pcall(G.player)) or nil;
    local zone = (type(me) == 'table' and me.zone and me.zone ~= '') and tostring(me.zone) or 'Map';
    -- the strip's zone first (ImGui gives a press to the first item under it), then the map's
    local sr = nomap and P.ov_rects.strip or L.strip;
    local sz = K.zone('##fu_mapov_strip', sr[1], sr[2], sr[3], sr[4]);
    if (nomap) then K.rect(dl, mr[1], mr[2], mr[3], mr[4], C.surface, 12); end   -- (1211d polish) no picture: a solid ground as the picture's
    K.clip(dl, mr[1], mr[2], mr[3], mr[4]);
    body(ctx, dl, mr[1], mr[2], mr[3], mr[4], { bare = true, zone_id = '##fu_mapov', strip_z = (not nomap) and sz or nil, ctl = { plus = L.btn.plus, minus = L.btn.minus, centre = L.btn.centre } });
    K.unclip(dl);
    local chip = '';
    if (P.drew) then
        chip = P.drew.grid and ('(' .. P.drew.grid .. ')') or '';
        if ((P.drew.floors or 1) > 1) then chip = 'Map ' .. tostring(P.drew.floor) .. '  ' .. chip; end
    end
    local hx, hy, hw = L.head[1] + 12, L.head[2] + 8, L.head[3] - 24;
    local cw = (chip ~= '') and (K.tw(chip, 13, 'semibold') + 8) or 0;
    K.text(dl, hx, hy, 14, C.label, K.fit(zone, 14, hw - cw, 'semibold'), 'semibold');
    if (chip ~= '') then K.text(dl, hx + hw - cw + 8, hy, 13, C.label2 or C.label, chip, 'semibold'); end
    -- the strip: 44 pt each (Map options two wide, its words on it)
    local follow = P.v and P.v.follow;
    for k, r in pairs(b) do
        local lit = (k == 'centre' and follow);
        K.rect(dl, r[1], r[2], r[3], r[4], lit and K.alpha(C.tint, 60) or K.alpha(C.fill or C.surface, 200), 12);
    end
    local function cx(r) return r[1] + r[3] * 0.5, r[2] + r[4] * 0.5; end
    local x, y;
    if (not nomap) then
        x, y = cx(b.minus); K.line(dl, x - 8, y, x + 8, y, C.label, 2);
        x, y = cx(b.plus); K.glyph(dl, 'plus', x, y, 22, C.label, 2);
        x, y = cx(b.centre);
        local lc = follow and C.tint or C.label;
        dl:AddTriangleFilled({ x + 8, y - 8 }, { x - 9, y - 1 }, { x - 1, y + 1 }, lc);
        dl:AddTriangleFilled({ x + 8, y - 8 }, { x - 1, y + 1 }, { x + 1, y + 9 }, lc);
    end
    x, y = cx(b.size);   -- (to mini: a small square in a corner)
    K.rect(dl, x - 10, y - 10, 20, 20, K.alpha(C.label, 60), 4);
    K.rect(dl, x + 1, y - 10, 9, 9, C.label, 2);
    x, y = cx(b.nearby);   -- (r17h) Nearby: the radar and the list, the page as before (dots in rings)
    K.circle(dl, x, y, 10, C.label, false, 1.6); K.circle(dl, x, y, 3.5, C.label);   -- (1211d polish: a ring and its dot; the 1.6 went in as 'filled', a white disc)
    local g = b.game;
    K.text_c(dl, g[1], K.vc(g[2], g[4], 13), g[3], 13, C.label, K.fit(P.GAME_LABEL, 13, g[3] - 8, 'semibold'), 'semibold');
    x, y = cx(b.close); K.glyph(dl, 'xmark', x, y, 22, C.label, 2);
    local function tap(r) return r ~= nil and K.hit(sz, 'tap', r[1], r[2], r[3], r[4]); end
    P.ov_btn = b;   -- (the buttons as drawn: the previews' check)
    if (tap(b.size)) then
        ov.mode = 'mini';
        if (env.sizes) then env.sizes[key] = 'mini'; if (env.save) then pcall(env.save); end end
        if (P.flog) then P.flog('map: panel -> mini'); end
    elseif (tap(b.nearby)) then
        if (P.flog) then P.flog('map: Nearby'); end
        P.tab = 2;   -- (the page's second tab: Nearby)
        P.ov_close();
        if (env.nearby) then env.nearby(); end
    elseif (tap(b.game)) then
        local mode = ov.mode;
        P.ov_close();
        P.game_open(mode);
    elseif (tap(b.close)) then
        P.ov_close();
    end
end

-- the page frame's body (pg: xi_ui_page's), or (the band's older host) the body at the cursor: Nearby there
function P.draw(ctx, a, b, c)
    if (type(b) == 'table') then
        local pg = b;
        if (pg.tab) then P.tab = pg.tab; end
        if (P.tab == 2) then P.draw_nearby(ctx, pg.w, pg.h, pg.x, pg.y, a); return; end
        local tr = (P.tab == 3) and P.travel(ctx) or nil;
        if (tr and imgui) then imgui.SetCursorScreenPos({ pg.x, pg.y }); tr.draw(ctx, pg.w, pg.h); return; end
        body(ctx, a, pg.x, pg.y, pg.w, pg.h);
        return;
    end
    P.draw_nearby(ctx, a, b);
end

function P.handle(ctx, pg)
    if (pg.tab) then P.tab = pg.tab; end
    if (pg.action == 'game') then
        P.game_open(nil);   -- the current area's map, the game's own; (r17i) ours again when it closes
        return 'close';
    end
    if (pg.action == 'other') then
        if (P.flog) then P.flog('map: other maps'); end
        local Mn = ctx.pages and ctx.pages.Menu;
        if (Mn and Mn.open_game) then Mn.open_game(ctx, 'map0', 'Other maps');
        elseif (xi and xi.ui and xi.ui.menu_open) then pcall(xi.ui.menu_open, 'map0'); end
        return 'close';
    end
    if (pg.close) then P.opened = nil; return 'close'; end
    if (pg.back) then P.opened = nil; return 'menu'; end
    return nil;
end

return P;
