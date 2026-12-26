--[[ xi_ui_follow.lua (r17f): tap targets on the monsters themselves (Onzozo, 7 Dec: "is it possible to let the nameplate
... dynamically follow the target once you get within a certain range? ... so I can just click, got them?").

The host captures the world's camera every frame for its lighting effects (runtime/portable/d3d8.c, the scene's
camera: the frame's first fogged, depth-writing fixed-function draw); xi.ui.project(x, y, z) runs a point through it
and returns where it lands in the picture (u, v: 0..1) and its depth, or nothing when it is behind the eye.

Which of an entity's x, y, z is D3D's up is not assumed: the player's own position is projected with each of the
candidate orders each frame until one puts the player near the middle of the picture for 20 frames running (the
camera follows the player) - that order is kept for the zone and logged once ("follow: axes ..."). The head's side
of the up axis is the one that moves the player's point up the screen.

Each frame (drawer model, the Layout switch "Tap targets on monsters" on): monsters within FOLLOW_RANGE yalms, and an
NPC or object you have targeted, projected; those on screen get a small chip over the head - the name, HP% for a
monster, the claim colour - eased toward the point (no jitter), nudged apart when two would overlap, hidden where a
panel of ours is. The finger area is 44 pt even where the chip is smaller. A tap targets it (the game's own set
target, no packets); a tap on the target's chip is its action. Five at most, nearest first. --]]
local K = require('xi_ui_ios');
local G = require('xi_ui_game');
local Fo = {};

Fo.RANGE = 15;           -- yalms
Fo.MAX = 5;
-- (fixes 12-11, Onzozo: "I can't find a way to target a npc") the NPCs and objects near you get chips too (home points, doors,
-- ??? points): within talking distance, nearest first, a few at most, their names in teal (never a monster's HP bar);
-- Layout > Customize > NPC chips (env.npcs false: none but the one targeted)
Fo.NPC_RANGE = 6;
Fo.NPC_MAX = 3;
Fo.SMOOTH = 0.07;        -- (polish) seconds: the chips' critically damped follow (Fo.damp)
Fo.SNAP = 160;           -- points: a jump past this is taken at once
Fo.HEAD = 1.9;           -- yalms above the feet: the chip over the head
Fo.ORDERS = { { 1, 3, 2, 1 }, { 1, 3, 2, -1 }, { 1, 2, 3, 1 }, { 1, 2, 3, -1 } };   -- x, up, z from (x, y, z); the up's sign
Fo.order, Fo.votes, Fo.vote_for = nil, 0, nil;
Fo.pos = {};             -- idx -> { nudge x, nudge y, vx, vy } eased (visuals: only the nudge apart; kept: no new table a frame)
Fo.wpos = {};            -- (visuals) idx -> { x, y, z, vx, vy, vz }: the mob's position followed in yalms (packet steps)
Fo.chips_last = {};      -- (visuals) the last world-camera frame's wants (a frame without one keeps them)
Fo.WSNAP = 4;            -- (visuals) yalms: a jump past this (a warp, a new mob) is taken at once
Fo.chips = {};           -- this frame's: { idx, x, y, w, h, name } (the previews' checks; reused)
Fo.logged = false;

local function ent_pos(idx)
    local ent = G.call(AshitaCore and AshitaCore:GetMemoryManager() or nil, 'GetEntity');
    if (ent == nil) then return nil; end
    local x = G.call(ent, 'GetLocalPositionX', idx);
    if (type(x) ~= 'number') then return nil; end
    return x, tonumber(G.call(ent, 'GetLocalPositionY', idx)) or 0, tonumber(G.call(ent, 'GetLocalPositionZ', idx)) or 0;
end
Fo.ent_pos = ent_pos;

-- (visuals) the world-space follow: a mob's read position eased (critically damped, Fo.SMOOTH) so a server step is a
-- glide, while the camera stays exact (it projects the eased point with this frame's camera)
function Fo.world(idx, x, y, z, dt)
    local w = Fo.wpos[idx];
    if (w == nil or K.no_motion or math.abs(w[1] - x) + math.abs(w[2] - y) + math.abs(w[3] - z) > Fo.WSNAP) then
        Fo.wpos[idx] = { x, y, z, 0, 0, 0 };
        return x, y, z;
    end
    w[1], w[4] = Fo.damp(w[1], x, w[4], Fo.SMOOTH, dt);
    w[2], w[5] = Fo.damp(w[2], y, w[5], Fo.SMOOTH, dt);
    w[3], w[6] = Fo.damp(w[3], z, w[6], Fo.SMOOTH, dt);
    return w[1], w[2], w[3];
end
local function pick(i, x, y, z) if (i == 1) then return x; elseif (i == 2) then return y; end return z; end
local function d3d(o, x, y, z, head)   -- (no table a call: this runs every frame)
    return pick(o[1], x, y, z), pick(o[2], x, y, z) - (head or 0) * o[4], pick(o[3], x, y, z);   -- (up: FFXI's height grows downward when o[4] is 1)
end

local function project(order, x, y, z, head)
    if (not (xi and xi.ui and xi.ui.project)) then return nil; end
    local a, b, c = d3d(order, x, y, z, head);
    local ok, u, v, depth, age = pcall(xi.ui.project, a, b, c);
    if (not ok or u == nil) then return nil; end
    return u, v, depth, age;
end
Fo.project = project;

-- the axes, from the player: the order (and up sign) that puts the player near the middle, the head above the feet
function Fo.learn(me, flog)
    if (Fo.order and Fo.votes >= 20) then return Fo.order; end
    local x, y, z = ent_pos(me);
    if (x == nil) then return nil; end
    local best, score = nil, 1e9;
    for _, o in ipairs(Fo.ORDERS) do
        local u, v = project(o, x, y, z, 0);
        local hu, hv = project(o, x, y, z, Fo.HEAD);
        if (u and hu and u > 0.05 and u < 0.95 and v > 0.05 and v < 0.98 and hv < v) then
            local s = math.abs(u - 0.5) + math.abs(v - 0.6);
            if (s < score) then best, score = o, s; end
        end
    end
    if (best == nil) then Fo.votes = 0; return Fo.order; end
    if (best == Fo.vote_for) then Fo.votes = Fo.votes + 1; else Fo.vote_for, Fo.votes = best, 1; end
    if (Fo.votes >= 20) then
        Fo.order = best;
        if (not Fo.logged and flog) then
            Fo.logged = true;
            flog(('follow: axes %d,%d,%d up %s (the player at the middle %.2f)'):format(best[1], best[2], best[3], best[4] > 0 and '-' or '+', score));
        end
    end
    return Fo.order;
end
Fo.HOLD, Fo.held = 0.35, nil;
function Fo.reset() Fo.order, Fo.votes, Fo.vote_for, Fo.pos, Fo.wpos, Fo.chips_last = nil, 0, nil, {}, {}, {}; end

-- a critically damped follow toward target (Unity's SmoothDamp): returns the new value and velocity
function Fo.damp(cur, target, vel, smooth, dt)
    local omega = 2 / math.max(0.0001, smooth);
    local x = omega * dt;
    local e = 1 / (1 + x + 0.48 * x * x + 0.235 * x * x * x);
    local change = cur - target;
    local temp = (vel + omega * change) * dt;
    vel = (vel - omega * temp) * e;
    local out = target + (change + temp) * e;
    return out, vel;
end
-- (jobicons lane, Onzozo 8 Dec: "Apex B..." - a chip cut a long name) a name's fit, kept per name: one line at 12 pt,
-- else one line at 11, else two lines at 11 broken at a word (a chip up to Fo.MAXW wide, 34 tall); only a name past
-- two lines is cut. The HP slot is reserved at '100%''s width, so the chip does not breathe as HP falls.
Fo.MAXW = 216;
Fo.H1, Fo.H2 = 24, 34;
local fits, nfits = {}, 0;
function Fo.fit_name(name, has_right)
    local key = (has_right and '1' or '0') .. name;
    local f = fits[key];
    if (f ~= nil) then return f; end
    local rw = has_right and (K.tw('100%', 11, 'semibold') + 10) or 0;
    local room = Fo.MAXW - 26 - rw;
    local w12, w11 = K.tw(name, 12, 'semibold'), K.tw(name, 11, 'semibold');
    if (w12 <= room) then f = { size = 12, lines = { name }, w = w12 + 26 + rw, h = Fo.H1 };
    elseif (w11 <= room) then f = { size = 11, lines = { name }, w = w11 + 26 + rw, h = Fo.H1 };
    else
        local ls = K.wrap(name, 11, room, 'semibold');
        if (#ls > 2) then ls = { ls[1], K.fit(table.concat(ls, ' ', 2), 11, room, 'semibold') }; end
        local lw = 0;
        for _, l in ipairs(ls) do lw = math.max(lw, K.tw(l, 11, 'semibold')); end
        f = { size = 11, lines = ls, w = lw + 26 + rw, h = (#ls > 1) and Fo.H2 or Fo.H1 };
    end
    nfits = nfits + 1;
    if (nfits > 400) then fits, nfits = {}, 0; end
    fits[key] = f;
    return f;
end
-- the NPCs within Fo.NPC_RANGE, nearest first, Fo.NPC_MAX at most, never the one targeted (it is added as the target);
-- named ones only (a name of more than spaces; "???" counts). What the game won't target never reaches here (G.targetable)
function Fo.npcs_near(tidx)
    local out = Fo.npc_out or {};
    Fo.npc_out = out;
    for i = #out, 1, -1 do out[i] = nil; end
    local r = G.radar and G.radar(50) or nil;
    if (r == nil or r.list == nil) then return out; end
    for _, t in ipairs(r.list) do
        if (#out >= Fo.NPC_MAX) then break; end
        if (t.kind == 'npc' and (t.dist or 99) <= Fo.NPC_RANGE and t.idx ~= tidx and type(t.name) == 'string' and t.name:find('%S')) then out[#out + 1] = t; end
    end
    return out;
end
local function over(a, b) return a[1] < b[1] + b[3] and b[1] < a[1] + a[3] and a[2] < b[2] + b[4] and b[2] < a[2] + a[4]; end
-- a chip's finger area: 44 pt at least, centred on it
local function finger(r)
    local w, h = r[3], r[4];
    return { r[1] - math.max(0, (44 - w) * 0.5), r[2] - (44 - h) * 0.5, math.max(44, w), 44 };
end
Fo.finger = finger;

-- env: { W, H, PH (the picture's height, when a bar takes room off H's foot), top, me (the player's index), tidx, avoid = { rects }, hit, material, flog, on_tap(idx, is_target), left }
function Fo.draw(dl, env)
    local C = K.C;
    local n = 0;
    local order = Fo.learn(env.me, env.flog);
    if (order == nil) then return 0; end
    local list = G.mobs(Fo.RANGE);
    local cand = Fo.cand or {};
    Fo.cand = cand;
    for i = #cand, 1, -1 do cand[i] = nil; end
    for _, t in ipairs(list) do if (#cand < Fo.MAX and (t.dist or 0) <= Fo.RANGE) then cand[#cand + 1] = t; end end   -- (G.mobs' list is cached at its first range)
    -- an NPC or object targeted (no list of them: the one you picked)
    local tnpc = env.tidx ~= 0 and env.target and env.target.kind ~= 'mob' and env.target.kind ~= 'self';
    if (tnpc) then cand[#cand + 1] = env.target; end
    if (env.npcs ~= false) then
        local near = Fo.npcs_near(env.tidx);
        for _, t in ipairs(near) do if (#cand < Fo.MAX) then cand[#cand + 1] = t; end end   -- (the room the monsters left: five chips at most)
    end
    -- (hotfix tgt) in town (xi_ui_edge: a city, or no monster seen in the zone) no chips until the player taps someone:
    -- then the one tapped alone
    if (env.town) then
        for i = #cand, 1, -1 do if ((env.tidx or 0) == 0 or cand[i].idx ~= env.tidx) then table.remove(cand, i); end end
    end
    local placed = Fo.chips;
    for i = #placed, 1, -1 do placed[i] = nil; end
    Fo.target_chip = nil;
    -- (polish, Onzozo 8 Dec: the chips "jittering around the screen as it is trying to catch up with the monster") 1. where
    -- each chip wants to be: projected this frame, then nudged apart in a STABLE order (the target first, then by index:
    -- nearest-first flipped which chip moved as two walked past each other, a jump every flip); 2. the drawn place
    -- follows that with a critically damped spring on the wall clock (K.dt: the same feel at 30 or 60 fps, no
    -- overshoot), a big jump (a new chip, a warp, the camera swung) snapped; no rounding to whole points
    local want = Fo.want or {};
    Fo.want = want;
    for i = #want, 1, -1 do want[i] = nil; end
    -- (visuals, Onzozo 8 Dec: chip jitter, at the source) the host projects with the camera this frame's world was drawn
    -- with, in the same present as the positions are read (age 0). So the screen-space spring above only added lag: a
    -- swung camera left every chip trailing its mob. Now the smoothing is in the WORLD: a mob's position (packet steps)
    -- is followed by the spring in yalms, and that point is projected with this frame's camera, so the camera moving
    -- never lags; only the nudges apart are eased on screen. A frame with no world camera (age > 0: a menu, a fade)
    -- keeps the chips where they were.
    local dt0 = K.dt or (1 / 60);
    local stale = false;
    for _, t in ipairs(cand) do
        local x, y, z = ent_pos(t.idx);
        if (x) then x, y, z = Fo.world(t.idx, x, y, z, dt0); end
        local u, v, age = nil, nil, nil;
        if (x) then local _d; u, v, _d, age = project(order, x, y, z, Fo.HEAD); end
        if (age ~= nil and age > 0) then stale = true; end
        if (u and u > 0 and u < 1 and v > 0 and v < 1) then
            local name = t.name or '?';
            -- (visuals, Onzozo: "think of World of Warcraft ... I don't want tons of text floating around") the name (the
            -- jobicons lane's fit: smaller, then two lines) and, for a monster, a slim HP bar under it; nothing else
            local bar = t.kind ~= 'npc' and t.hpp ~= nil;
            local fit = Fo.fit_name(name, false);
            local w, h = math.max(56, fit.w - 8), fit.h + (bar and 5 or 0);
            local r = { u * env.W - w * 0.5, v * (env.PH or env.H) - h, w, h, t };
            r[1] = math.max(8, math.min(env.W - 8 - w, r[1]));
            r[2] = math.max(env.top, math.min(env.H - 8 - h, r[2]));
            want[#want + 1] = r;
        else
            Fo.pos[t.idx] = nil; Fo.wpos[t.idx] = nil;   -- (off screen: it comes back where it is, not sliding in from where it left)
        end
    end
    table.sort(want, function (a, b)
        local ta, tb = a[5].idx == env.tidx, b[5].idx == env.tidx;
        if (ta ~= tb) then return ta; end
        return a[5].idx < b[5].idx;
    end);
    local dt = K.dt or (1 / 60);
    if (stale and #Fo.chips_last > 0) then want = Fo.chips_last; end
    for _, r in ipairs(want) do
        local bx, by = r[1], r[2];   -- (visuals) where the projection puts it, before the nudges
        local h = r[4];
        -- nudged up past any chip already placed, by their finger areas (no two 44 pt areas share a point)
        for _ = 1, 8 do
            local moved = false;
            local fr = finger(r);
            for _, q in ipairs(placed) do
                local fq = finger(q);
                if (over(fr, fq)) then r[2] = fq[2] - 44 + (44 - h) * 0.5 - 1; fr = finger(r); moved = true; end
            end
            if (not moved) then break; end
        end
        -- the spring: p = { x, y, vx, vy }
        local t = r[5];
        local p = Fo.pos[t.idx];
        -- (visuals) p = { nudge x, nudge y, vx, vy }: only the nudge apart is eased; the chip sits on its projection
        local ox, oy = r[1] - bx, r[2] - by;
        if (p == nil or K.no_motion or K.still or math.abs(p[1] - ox) > Fo.SNAP or math.abs(p[2] - oy) > Fo.SNAP) then
            p = { ox, oy, 0, 0 }; Fo.pos[t.idx] = p;
        else
            p[1], p[3] = Fo.damp(p[1], ox, p[3], Fo.SMOOTH, dt);
            p[2], p[4] = Fo.damp(p[2], oy, p[4], Fo.SMOOTH, dt);
        end
        local shown = { bx + p[1], by + p[2], r[3], r[4], t };
        local fr = finger(shown);
        local hidden = fr[2] < env.top;
        for _, a in ipairs(env.avoid or {}) do if (a and a[3] and over(fr, a)) then hidden = true; end end
        -- (the layout's next chips keep clear of where this one wants to be, not where it is drawn mid-glide)
        if (not hidden) then placed[#placed + 1] = r; r.shown = shown; end
    end
    if (not stale) then   -- (visuals) the last frame with a world camera's wants: a stale frame keeps them
        local last = Fo.chips_last;
        for i = #last, 1, -1 do last[i] = nil; end
        for i, r in ipairs(want) do last[i] = r; end
    end
    for i, r in ipairs(placed) do placed[i] = r.shown; end
    -- (r17r2, Onzozo: "trouble accurately pressing on the enemies") a chip a finger is on stays where it was at the press
    -- (and Fo.HOLD s after the lift) while its monster walks: the lift lands on the chip it was pressed on
    local nowh = env.now or K.now or os.clock();
    local held = Fo.held;
    if (held and nowh >= held.till) then Fo.held, held = nil, nil; end
    for _, r in ipairs(placed) do
        if (held and r[5].idx == held.idx) then r[1], r[2] = held.x, held.y; end
    end
    for _, r in ipairs(placed) do
        local t = r[5];
        local x, y, w, h = r[1], r[2], r[3], r[4];
        local on = t.idx == env.tidx;
        local fa = finger(r);
        local fx, fy, fw, fh = fa[1], fa[2], fa[3], fa[4];   -- (the finger area)
        local z = K.zone('##fu_follow_' .. t.idx, fx, fy, fw, fh);
        if (z.active) then Fo.held = { idx = t.idx, x = x, y = y, till = nowh + Fo.HOLD }; end
        env.hit(fx, fy, fw, fh);
        local pressed = K.hit(z, 'press', fx, fy, fw, fh);
        local Tg = env.Tg;
        if (Tg) then Tg.glass(dl, x, y, w, h, math.min(h * 0.5, 12), nil, pressed); else K.glass(dl, x, y, w, h, math.min(h * 0.5, 12), pressed and 'ultrathin' or 'thin', 1); end
        if (pressed) then K.rect(dl, x, y, w, h, K.fade(C.tint, 0.22), math.min(h * 0.5, 12)); end   -- (r17r2) the finger's chip
        if (on) then
            local tk = (Tg and Tg.tok()) or {};
            K.rect(dl, x, y, w, h, tk.sel or K.fade(C.tint, 0.35), math.min(h * 0.5, 12));
            K.stroke(dl, x, y, w, h, tk.sel_ring or C.tint, math.min(h * 0.5, 12), tk.sel_ring_w or 2);
            Fo.target_chip = r;
        end
        -- (visuals, Onzozo 8 Dec: WoW's nameplates) the name, and for a monster a slim HP bar along the plate's foot whose
        -- length is the HP left and whose colour is whose it is, as WoW's: red your party's fight, grey another's
        -- (tapped), yellow nobody's yet. No dot, no percentage.
        local bar = t.kind ~= 'npc' and t.hpp ~= nil;
        local ncol = (t.kind == 'npc') and (C.teal or C.tint) or (t.claim == 'other') and C.label2 or C.label;   -- (fixes 12-11) an NPC's name teal
        local fit = Fo.fit_name((t.name or '?') .. (t.tag and (' ' .. t.tag) or ''), false);   -- (fixes 12-11b) the look-alike's letter, as on its strip chip
        local ls, fs = fit.lines, fit.size;
        local ly = K.vc(y, h - (bar and 6 or 0), #ls * (fs + 2) - 2);
        for li, l in ipairs(ls) do K.text_c(dl, x, ly + (li - 1) * (fs + 2), w, fs, ncol, l, 'semibold'); end
        if (bar) then
            local bc = (t.claim == 'party') and C.red or (t.claim == 'other') and (C.gray or C.label3) or (C.yellow or C.orange);
            K.bar(dl, x + 9, y + h - 7, w - 18, 3, t.hpp, bc);
        end
        if (K.hit(z, 'tap', fx, fy, fw, fh)) then env.on_tap(t, on); end
        n = n + 1;
    end
    return n;
end

-- (r17f targeting, Onzozo: "there's no cursor to tell me if I'm targeting it") the target's marker in the picture: a
-- small downward pointer over its head (or over its chip when it has one), whenever there is a target and it is on
-- screen; never a finger, hidden under our panels. env as Fo.draw's (tidx, avoid, top, W, H, Tg, now, still).
Fo.MARK_UP = 0.45;       -- yalms above the head
function Fo.marker(dl, env)
    Fo.mark = nil;
    if ((env.tidx or 0) == 0 or env.tidx == env.me) then return false; end
    local order = Fo.learn(env.me, env.flog);
    if (order == nil) then return false; end
    local mx, my;
    local c = Fo.target_chip;
    if (c and c[5] and c[5].idx == env.tidx) then mx, my = c[1] + c[3] * 0.5, c[2] - 4;
    else
        local x, y, z = ent_pos(env.tidx);
        if (x == nil) then return false; end
        local u, v = project(order, x, y, z, Fo.HEAD + Fo.MARK_UP);
        if (u == nil or u <= 0 or u >= 1 or v <= 0 or v >= 1) then return false; end
        mx, my = u * env.W, v * (env.PH or env.H);
    end
    local bob = (env.still and 0) or (math.sin((env.now or 0) * 4) * 2);
    local w, h = 14, 10;
    local r = { mx - w * 0.5 - 2, my - h - 2 + bob, w + 4, h + 4 };
    if (r[2] < env.top) then return false; end
    for _, a in ipairs(env.avoid or {}) do if (a and a[3] and over(r, a)) then return false; end end
    local C = K.C;
    local tk = (env.Tg and env.Tg.tok()) or {};
    local col = tk.sel_ring or C.tint;
    local sh = tk.text_shadow or K.fade(C.bg, 0.35);
    local ty = my - h + bob;
    dl:AddTriangleFilled({ mx - w * 0.5 - 1.5, ty - 1.5 }, { mx + w * 0.5 + 1.5, ty - 1.5 }, { mx, ty + h + 2 }, sh);
    dl:AddTriangleFilled({ mx - w * 0.5, ty }, { mx + w * 0.5, ty }, { mx, ty + h }, col);
    Fo.mark = { r[1], r[2], r[3], r[4] };
    return true;
end

return Fo;
