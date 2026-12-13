--[[ xi_ui_gamemenu.lua - (r17j, Onzozo on the r17i query menu: "would it be so much easier if we just allowed them to live how
they live, and then you could move the D-pad controls and such outside of that window area, maybe to the right-hand side
next to the chat or above it"; and "I cannot scroll the list without the d-pad") the control cluster for a game window
Full UI leaves to the game (xi.ui.items().game_draws, the router's 'original', a failed release): Up, Down, OK, Back
(Left / Right only for a paged or many-columned window), docked beside the window, never on it, and a drag on the
window that steps its cursor.

  GM.win_rect(rows, t, W, H) -> { x, y, w, h } | nil: the window on the screen: the host's own rect when it gives one
      (t.wx0..t.wy1, in screen points), else its rows (xi_ui_rowtap RT.rows) with the frame's margin round them
  GM.wants_lr(t, rows) -> bool: Left / Right are the window's (a pager, or rows side by side)
  GM.layout(env) -> { rect = {x,y,w,h}, btns = { { key, x, y, w, h }... }, side } : env = { W, H, M, top, foot, win,
      hard = {rects}, soft = {rects}, lr }. Docked on the side away from the window, low (the thumb), clear of the
      window always, of `hard` (vitals, target bar, clock corner, home / tray handle, the pad's parts) and, where
      there is room, of `soft` (the rest of the HUD)
  GM.hold(st, key, down, now) -> presses: a held Up / Down: one at the touch, then after 0.4 s six a second
  GM.drag(st, name, dy, row_h) -> steps (signed: + down, the cursor follows the finger): one row per row height the
      finger moved; none for the rest of the drag once the window in front changes. GM.drag_end(st) at the lift
  GM.edge(rows, p) -> 'up' | 'down' | nil: a tap just above the first row / just below the last
  GM.draw(dl, env) -> the cluster's rect: draws it, takes its taps; env adds K, material, hit, press (the guarded
      xi.ui.press path: up / down / enter / left / right), back (the Back rule: the game's cancel, watched for its
      release), flog, now, name, st (the caller's memory)

No packets: every input is xi.ui.press's (the host's modern_fullui_press: Full UI on, its arrows / Enter / Escape only). ]]
local GM = {};

GM.B, GM.GAP = 52, 6;          -- a button (>= 48 pt) and the gap between
GM.DELAY, GM.RATE = 0.4, 6;    -- a held Up / Down: the first repeat after DELAY, then RATE a second

local function over(a, b) return a[1] < b[1] + b[3] and b[1] < a[1] + a[3] and a[2] < b[2] + b[4] and b[2] < a[2] + a[4]; end
GM.over = over;

function GM.win_rect(rows, t, W, H)
    if (type(t) == 'table' and tonumber(t.wx0) and tonumber(t.wy1) and t.wx1 > t.wx0 and t.wy1 > t.wy0) then
        return { t.wx0, t.wy0, t.wx1 - t.wx0, t.wy1 - t.wy0 };
    end
    if (type(rows) ~= 'table' or #rows == 0) then return nil; end
    local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge;
    local rh = 0;
    for _, r in ipairs(rows) do
        x0, y0 = math.min(x0, r.x), math.min(y0, r.y);
        x1, y1 = math.max(x1, r.x + r.w), math.max(y1, r.y + r.h);
        rh = math.max(rh, r.h);
    end
    -- the game's frame round its rows (its border, title, scroll marks): a row's height, 14 pt at least
    local p = math.max(14, rh);
    x0, y0, x1, y1 = math.max(0, x0 - p), math.max(0, y0 - p), math.min(W or x1 + p, x1 + p), math.min(H or y1 + p, y1 + p);
    return { x0, y0, x1 - x0, y1 - y0 };
end

-- (fixes 12-11, Onzozo: "For the in game menus navigation that's in the right hand side. I need also to be able to navigate
-- horizontally") Left / Right always: the game's own keys page long lists, move between columns and tabs (trade,
-- equipment, quantities, map lists) even where the rows give no sign of it. GM.ALWAYS_LR false: the old guess
GM.ALWAYS_LR = true;
function GM.wants_lr(t, rows)
    if (GM.ALWAYS_LR) then return true; end
    if (type(t) == 'table' and t.pager) then return true; end
    local xs = {};
    for _, r in ipairs(rows or {}) do
        local k = math.floor(r.x / 8 + 0.5);
        xs[k] = true;
    end
    local n = 0;
    for _ in pairs(xs) do n = n + 1; end
    return n > 1;
end

-- the buttons in the cluster's own frame: a cross with OK in the middle (Left / Right only with lr), Back in a corner
-- toward the screen's edge; without lr a column Up / OK / Down and Back beside Down
local function shape(lr, side)
    local b, g = GM.B, GM.GAP;
    local s = b + g;
    local out = {};
    if (lr) then
        out = { { 'up', s, 0 }, { 'left', 0, s }, { 'enter', s, s }, { 'right', 2 * s, s }, { 'down', s, 2 * s },
            { 'escape', (side == 'right') and 2 * s or 0, 2 * s } };
        return out, 3 * b + 2 * g, 3 * b + 2 * g;
    end
    local cx, bx = (side == 'right') and 0 or s, (side == 'right') and s or 0;
    out = { { 'up', cx, 0 }, { 'enter', cx, s }, { 'down', cx, 2 * s }, { 'escape', bx, 2 * s } };
    return out, 2 * b + g, 3 * b + 2 * g;
end

-- (hotfix gm) where the cross does not fit (a big window on the cover turned: no 168 pt square clear of it) the same
-- six keys smaller (44 pt, the floor) and in other shapes: a cross, two rows (Back Up OK / Left Down Right), two columns,
-- one row. Never on the window: the cluster's place is found off it on every screen
local SMALL = 44;
local function alt_shapes(lr, side)
    local b, g = SMALL, 4;
    local s = b + g;
    local out = {};
    local cross = { { 'up', s, 0 }, { 'left', 0, s }, { 'enter', s, s }, { 'right', 2 * s, s }, { 'down', s, 2 * s }, { 'escape', (side == 'right') and 2 * s or 0, 2 * s } };
    out[#out + 1] = { cross, 3 * b + 2 * g, 3 * b + 2 * g };
    out[#out + 1] = { { { 'escape', 0, 0 }, { 'up', s, 0 }, { 'enter', 2 * s, 0 }, { 'left', 0, s }, { 'down', s, s }, { 'right', 2 * s, s } }, 3 * b + 2 * g, 2 * b + g };
    out[#out + 1] = { { { 'up', 0, 0 }, { 'enter', s, 0 }, { 'left', 0, s }, { 'right', s, s }, { 'down', 0, 2 * s }, { 'escape', s, 2 * s } }, 2 * b + g, 3 * b + 2 * g };
    out[#out + 1] = { { { 'escape', 0, 0 }, { 'left', s, 0 }, { 'up', 2 * s, 0 }, { 'down', 3 * s, 0 }, { 'right', 4 * s, 0 }, { 'enter', 5 * s, 0 } }, 6 * b + 5 * g, b };
    if (not lr) then   -- (no Left / Right: the four)
        for _, o in ipairs(out) do
            local k = {};
            for _, q in ipairs(o[1]) do if (q[1] ~= 'left' and q[1] ~= 'right') then k[#k + 1] = q; end end
            o[1] = k;
        end
    end
    return out;
end

local function clear(r, list)
    for _, a in ipairs(list or {}) do if (a and a[3] and over(r, a)) then return false; end end
    return true;
end

local function sig(env)
    local t = { env.W, env.H, env.M, env.top, env.foot, env.lr and 1 or 0 };
    for _, l in ipairs({ { env.win }, env.hard or {}, env.soft or {} }) do
        for _, r in ipairs(l) do if (r and r[3]) then for i = 1, 4 do t[#t + 1] = math.floor(r[i] + 0.5); end t[#t + 1] = '|'; end end
    end
    return table.concat(t, ',');
end

function GM.layout(env)
    local k = sig(env);
    if (GM.cache and GM.cache.k == k) then return GM.cache.L; end
    local L = GM.layout_now(env);
    GM.cache = { k = k, L = L };
    return L;
end

function GM.layout_now(env)
    local W, H, M = env.W, env.H, env.M or 8;
    local top, foot = env.top or M, env.foot or (H - M);
    local win = env.win;
    local side = 'right';
    if (win and win[1] + win[3] * 0.5 > W * 0.5) then side = 'left'; end
    local btns, cw, ch = shape(env.lr, side);
    local must = { win };
    local x_far = (side == 'right') and (W - M - cw) or M;
    local y_far = foot - ch;
    local B = GM.B;
    local function try(lists)
        -- the best clear place: nearest the far edge's foot (the thumb's corner), height counting a little more than width
        local best, bc = nil, math.huge;
        local xs = {};
        for x = M, W - M - cw, 8 do xs[#xs + 1] = x; end
        if (xs[#xs] ~= W - M - cw) then xs[#xs + 1] = W - M - cw; end   -- (the far right edge itself, off the 8 pt grid)
        for _, x in ipairs(xs) do
            for y = y_far, top, -8 do
                local c = math.abs(x - x_far) + 1.5 * (y_far - y);
                if (c < bc) then
                    local r = { x, y, cw, ch };
                    local good = true;
                    for _, l in ipairs(lists) do if (not clear(r, l)) then good = false; break; end end
                    if (good) then best, bc = r, c; end
                end
            end
        end
        return best;
    end
    local r = try({ must, env.hard, env.soft }) or try({ must, env.hard });
    if (r == nil) then   -- (hotfix gm) the smaller shapes before anything goes on the window or the hard parts
        for _, lv in ipairs({ { must, env.hard }, { must } }) do
            for _, a in ipairs(alt_shapes(env.lr, side)) do
                btns, cw, ch, B = a[1], a[2], a[3], SMALL;
                x_far, y_far = (side == 'right') and (W - M - cw) or M, foot - ch;
                r = try(lv);
                if (r) then break; end
            end
            if (r) then break; end
        end
    end
    if (r == nil) then btns, cw, ch, B = shape(env.lr, side); B = GM.B; x_far, y_far = (side == 'right') and (W - M - cw) or M, foot - ch; end
    r = r or try({ must }) or { (side == 'right') and (W - M - cw) or M, math.max(top, foot - ch), cw, ch };
    local out = {};
    for _, b in ipairs(btns) do out[#out + 1] = { b[1], r[1] + b[2], r[2] + b[3], B, B }; end
    return { rect = r, btns = out, side = side };
end

function GM.hold(st, key, down, now)
    if (not down) then if (st.hold_key == key) then st.hold_key = nil; end return 0; end
    if (st.hold_key ~= key) then st.hold_key, st.hold_t0, st.hold_next = key, now, now + GM.DELAY; return 1; end
    local n = 0;
    while (now >= st.hold_next and n < 4) do n = n + 1; st.hold_next = st.hold_next + 1 / GM.RATE; end
    return n;
end

function GM.drag(st, name, dy, row_h)
    if (st.drag_stopped) then return 0; end
    if (st.drag_name ~= nil and st.drag_name ~= name) then st.drag_stopped = true; return 0; end   -- (another window in front: this drag is over)
    st.drag_name = name;
    if (not row_h or row_h <= 0) then return 0; end
    st.drag_acc = (st.drag_acc or 0) + (dy or 0);
    local n = 0;
    while (st.drag_acc >= row_h) do st.drag_acc = st.drag_acc - row_h; n = n + 1; end
    while (st.drag_acc <= -row_h) do st.drag_acc = st.drag_acc + row_h; n = n - 1; end
    return n;
end

function GM.drag_end(st) st.drag_name, st.drag_acc, st.drag_stopped = nil, 0, nil; end

function GM.edge(rows, p)
    if (not p or type(rows) ~= 'table' or #rows == 0) then return nil; end
    local first, last = rows[1], rows[1];
    for _, r in ipairs(rows) do
        if (r.y < first.y) then first = r; end
        if (r.y > last.y) then last = r; end
    end
    local x0, x1 = math.huge, -math.huge;
    for _, r in ipairs(rows) do x0, x1 = math.min(x0, r.x), math.max(x1, r.x + r.w); end
    if (p[1] < x0 or p[1] >= x1) then return nil; end
    if (p[2] < first.y and p[2] >= first.y - first.h) then return 'up'; end
    if (p[2] >= last.y + last.h and p[2] < last.y + 2 * last.h) then return 'down'; end
    return nil;
end

local LABEL = { enter = 'OK', escape = 'Back' };
local GLYPH = { up = 'chevron_u', down = 'chevron_d', left = 'chevron_l', right = 'chevron_r' };

function GM.draw(dl, env)
    local K, st = env.K, env.st;
    local L = GM.layout(env);
    GM.last = L;
    local C = K.C or {};
    for _, b in ipairs(L.btns) do
        local key, x, y, w, h = b[1], b[2], b[3], b[4], b[5];
        env.hit(x, y, w, h);
        local z = K.zone('##fu_gm_' .. key, x, y, w, h);
        local down = K.hit(z, 'press', x, y, w, h) or (z.active and z.gest ~= nil and K.inside({ z.gest.sx, z.gest.sy }, x, y, w, h));
        if (env.material) then env.material(dl, x, y, w, h, w * 0.5, down and 235 or 190); end
        if (GLYPH[key]) then K.glyph(dl, GLYPH[key], x + w * 0.5, y + h * 0.5, 30, C.label, 2.4);
        else
            local fs = 16;
            local lab = LABEL[key];
            if (K.text_c and K.vc) then K.text_c(dl, x, K.vc(y, h, fs), w, fs, (key == 'enter') and C.tint or C.label, lab, 'semibold'); end
        end
        if (GLYPH[key]) then   -- (fixes 12-11) all four held: one at the touch, then six a second
            local n = GM.hold(st, key, down, env.now);
            for _ = 1, n do env.press(key); end
            if (n > 0) then env.flog(('gamemenu: %s on %s%s'):format(key, tostring(env.name), (st.hold_t0 and env.now - st.hold_t0 >= GM.DELAY) and ' (held)' or '')); end
        elseif (K.hit(z, 'tap', x, y, w, h)) then
            env.flog(('gamemenu: %s on %s'):format(LABEL[key] or key, tostring(env.name)));
            if (key == 'escape') then env.back(); else env.press(key); end
        end
    end
    return L.rect;
end

return GM;
