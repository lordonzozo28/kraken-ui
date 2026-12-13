--[[ xi_ui_jobs.lua (r17f): the Mog House's job change as Full UI's own panel (Onzozo, 7 Dec: "We need the job change to
have to be tight, compact, and show the icons of the jobs").

The game's two windows, seen in the r17d phone log (09:35): jobchang (2 items: Main Job, Support Job) and jobcselu
(22 items, Warrior .. Rune Fencer, item n = job n). While either is in front, the host keeps it hidden
(xi.ui.claim) and this panel stands in its place.

The panel (docs/fullui-conventions.md, Panel conventions): a slide panel at the right edge (mirrored with the controls
on the left), a third of the width (never under four 44 pt columns), its height hugging the content:
  - a header: "Change job" (on the job list: "< Back", the game's Escape back to Main / Sub) and an X (closes);
  - Main / Sub: a segmented control;
  - the 22 jobs: Art.job badges in a compact grid, each job's level under it; the main job ringed in the accent, the
    sub in grey, a job not unlocked dimmed (not tappable); the job being changed to lit until the game takes it.
Every tap goes through the game's own windows, never a packet: on jobchang its Main or Sub row is chosen
(xi.ui.pick 1 / 2), then on jobcselu the job (xi.ui.pick n); whatever the game asks next (its own confirm) is its own
window and the alert card / safety net shows it. Never stuck: a pending choice is dropped after 3 s, X closes from
either window (on the list: Escape, then Escape again once jobchang is back), a swipe toward the edge closes too.
Colours are theme tokens only (K.C, xi_ui_theme's tok). --]]
local K = require('xi_ui_ios');
local G = require('xi_ui_game');
local okA, Art = pcall(require, 'xi_ui_art');
if (not okA) then Art = nil; end
local okS, Sl = pcall(require, 'xi_ui_slots');
if (not okS) then Sl = nil; end
local okT, Th = pcall(require, 'xi_ui_theme');
if (not okT) then Th = nil; end
local J = {};

J.WINDOWS = { jobchang = true, jobcselu = true };
J.seg = 1;            -- 1 main, 2 sub
J.pending = nil;      -- { job =, seg =, at = } a job tapped on jobchang, waiting for jobcselu
J.list_for = nil;     -- the segment the job list was opened for (by us)
J.closing = nil;      -- X on the list: the time, a second Escape due once jobchang is back
J.TIMEOUT = 3;        -- seconds a pending choice (or a close) waits for the game
-- the metrics (points): a cell 44 wide (the touch target) and 48 tall (badge 30, its level under it)
-- the header 44 (X's whole target), the Main / Sub row 42 (its zone 40, the track 30 in it)
J.CW, J.CH, J.BADGE, J.PAD, J.HEAD, J.SEGZ, J.SEGH = 44, 48, 30, 10, 44, 42, 30;

function J.short(front) return (tostring(front or ''):gsub('^menu%s+', ''):gsub('%s+$', '')); end
function J.claims(front)
    local okP, P = pcall(require, 'xi_ui_parts');   -- (curate) Customize: Other game windows, the game's own
    if (okP and type(P) == 'table' and P.windows_game and P.windows_game()) then return false; end
    return J.WINDOWS[J.short(front)] == true;
end

-- the panel's height for c columns
local function height(c) return J.HEAD + J.SEGZ + math.ceil(22 / c) * J.CH + J.PAD; end
J.height = height;

-- the geometry: x, y, w, h, cols. A third of the width, at least four columns; more columns while it is too tall
-- (three quarters of the screen, or the room between top and foot); anchored at the foot (the thumb's reach), at the right edge or mirrored
function J.rect(W, H, top, foot, left, m)
    m = m or 8;
    local room = W - 2 * m;
    local pw = math.min(room, math.max(4 * J.CW + 2 * J.PAD, math.floor(W / 3)));
    local cols = math.max(4, math.floor((pw - 2 * J.PAD) / J.CW));
    -- (more columns while it would be taller than three quarters of the screen, or than the room: turned, five across)
    while (height(cols) > math.min(foot - top, H * 0.75) and (cols + 1) * J.CW + 2 * J.PAD <= room and cols < 11) do cols = cols + 1; end
    -- (no lone job on a last row: the fewest columns that give the same number of rows)
    local rows = math.ceil(22 / cols);
    while (cols > 4 and math.ceil(22 / (cols - 1)) == rows) do cols = cols - 1; end
    pw = math.min(room, math.max(pw, cols * J.CW + 2 * J.PAD));
    local ph = math.min(foot - top, height(cols));
    local x, y = left and m or (W - m - pw), foot - ph;
    -- (hot-island) iOS's status corner: the page frame's exclusion zone (xi_ui_page P.clear_of, the layer's keep-out)
    local Pg = package.loaded['xi_ui_page'];
    if (Pg and Pg.clear_of) then x, y, pw, ph = Pg.clear_of(x, y, pw, ph, nil, { m, top, W - m, foot }); end
    return x, y, pw, ph, cols;
end

local function flog_(env, s) if (env and env.flog) then env.flog(s); end end

-- the game's step for a tap on job j (front: its name); returns what it did (the previews' check)
function J.choose(j, front, now, pick, press)
    local s = J.short(front);
    J.closing = nil;
    if (s == 'jobchang') then
        J.pending = { job = j, seg = J.seg, at = now };
        J.list_for = J.seg;
        pick(J.seg);
        return 'row ' .. J.seg;
    elseif (s == 'jobcselu') then
        if (J.list_for ~= nil and J.list_for ~= J.seg) then   -- (the list is the other kind's: back, then through jobchang)
            J.pending = { job = j, seg = J.seg, at = now };
            press('escape');
            return 'back';
        end
        J.pending = nil;
        J.list_for = J.list_for or J.seg;
        pick(j);
        return 'job ' .. j;
    end
    return nil;
end

-- Back (the job list only): the game's Escape, to jobchang; nothing pending
function J.back(press)
    J.pending, J.closing = nil, nil;
    J.list_for = nil;
    press('escape');
end

-- X: the game's Escape; on the list once more when jobchang is back (J.step)
function J.close(front, now, press)
    J.pending = nil;
    if (J.short(front) == 'jobcselu') then J.closing = now; else J.closing = nil; end
    J.list_for = nil;
    press('escape');
end

-- each frame (F.claim_sync): a pending job sent once its list is in front; a close finished; either dropped after
-- J.TIMEOUT seconds (never stuck waiting for a window that did not come)
function J.step(front, now, pick, press, flog)
    local s = J.short(front);
    if (J.closing) then
        if (now - J.closing > J.TIMEOUT or not J.claims(front)) then J.closing = nil;
        elseif (s == 'jobchang') then J.closing = nil; if (press) then press('escape'); end end
    end
    local p = J.pending;
    if (p == nil) then
        if (s == 'jobchang') then J.list_for = nil; end   -- (Main / Sub showing: no list open)
        return;
    end
    if (now - p.at > J.TIMEOUT) then
        J.pending = nil;
        if (flog) then flog(('jobs: %s %s not taken by the game in %d s; dropped (front %s)'):format(p.seg == 1 and 'main' or 'sub',
            G.JOB_NAMES[p.job] or tostring(p.job), J.TIMEOUT, s ~= '' and s or '-')); end
        return;
    end
    if (s == 'jobchang' and J.list_for ~= p.seg) then J.list_for = p.seg; pick(p.seg);
    elseif (s == 'jobcselu' and J.list_for == p.seg) then J.pending = nil; pick(p.job); end
end

function J.draw(dl, env)
    local C = K.C;
    local front = J.short(env.front);
    local x, y, w, h, cols = J.rect(env.W, env.H, env.top, env.foot, env.left, env.m);
    local a = K.appear('fu_jobs', true);
    x = x + math.floor((1 - a) * 40) * (env.left and -1 or 1);
    env.hit(x, y, w, h);
    if (not env.page) then env.material(dl, x, y, w, h, K.R.sheet, 248); end   -- (the layer's glass: in the theme, K.surface_themed)
    if (Sl) then Sl.claim('sheet', x, y, w, h); end
    local levels, main, sub = G.job_levels();
    local P = J.PAD;
    -- the header: the title (on the list: Back) and X
    local on_list = front == 'jobcselu';
    local pg;
    if (env.page) then   -- (router) the one page frame's title bar: Back on the list, the title, Close
        pg = env.page.begin(dl, { material = function (d, px, py, pw, ph) env.material(d, px, py, pw, ph, K.R.sheet, 248); end },
            { id = 'jobs', title = 'Change job', back = on_list and 'Back' or nil, rect = { x, y, w, h }, frame_only = true });
        J.back_rect = on_list and { x + 4, y, K.tw('Back', K.T.body) + 30, J.HEAD } or nil;
        J.x_rect = { x + w - 48, y, 48, J.HEAD };
        if (pg.back) then flog_(env, 'jobs: Back (Escape, to Main / Sub)'); K.haptic('light'); J.back(env.press); end
        if (pg.close) then flog_(env, 'jobs: X (closed, ' .. front .. ')'); J.close(front, env.now, env.press); end
    end
    local zh = (not pg) and K.zone('##fu_jobs_head', x, y, w, J.HEAD) or nil;
    if (pg) then
    elseif (on_list) then
        local bw = K.tw('Back', 15) + 30;
        local pressed = K.hit(zh, 'press', x, y, bw, J.HEAD);
        local col = pressed and C.label2 or C.tint;
        K.glyph(dl, 'chevron_l', x + P + 6, y + J.HEAD * 0.5, 14, col, 2);
        K.text(dl, x + P + 16, K.vc(y, J.HEAD, 15), 15, col, 'Back');
        J.back_rect = { x, y, bw, J.HEAD };
        if (K.hit(zh, 'tap', x, y, bw, J.HEAD)) then
            flog_(env, 'jobs: Back (Escape, to Main / Sub)');
            K.haptic('light');
            J.back(env.press);
        end
    else
        J.back_rect = nil;
        K.text(dl, x + P + 4, K.vc(y, J.HEAD, 15), 15, C.label, K.fit('Change job', 15, w - 2 * P - 44, 'semibold'), 'semibold');
    end
    local xr = x + w - P - 12;   -- (the title or Back holds the left: X at the right on either side of the screen)
    if (not pg) then J.x_rect = { xr - 22, y, 44, J.HEAD }; end
    if (not pg and K.round_button(dl, zh, xr, y + J.HEAD * 0.5, 13, 'xmark', C.fill, C.label2)) then
        flog_(env, 'jobs: X (closed, ' .. front .. ')');
        J.close(front, env.now, env.press);
    end
    -- Main / Sub
    local sy = y + J.HEAD;
    local zs = K.zone('##fu_jobs_seg', x + P, sy, w - 2 * P, J.SEGZ - 2);
    local t = K.segmented(dl, zs, x + P, sy + 5, w - 2 * P, J.SEGH,
        { 'Main ' .. (G.JOBS[main] or ''), 'Sub ' .. (G.JOBS[sub] or '') }, J.seg);
    J.seg_rect = { x + P, sy, w - 2 * P, J.SEGZ - 2 };
    if (t and t ~= J.seg) then
        J.seg = t;
        J.pending = nil;
        flog_(env, 'jobs: ' .. (t == 1 and 'Main' or 'Sub'));
        -- (on the list made for the other kind: back to jobchang, so the next tap opens the right one)
        if (on_list and J.list_for ~= nil and J.list_for ~= t) then J.back(env.press); end
    end
    -- the grid
    local gy = sy + J.SEGZ;
    local cw = math.floor((w - 2 * P) / cols);
    local gx = x + math.floor((w - cols * cw) * 0.5);
    local zg = K.zone('##fu_jobs_grid', x, gy, w, y + h - gy);
    local tok = Th and Th.tok or {};
    local bs = J.BADGE;
    J.cells = {};
    for j = 1, 22 do
        local c, r = (j - 1) % cols, math.floor((j - 1) / cols);
        local cx, cy = gx + c * cw, gy + r * J.CH;
        local lvl = levels[j] or 0;
        local open = lvl > 0;
        local bx, by = math.floor(cx + (cw - bs) * 0.5), cy + 2;
        local rr = bs * 0.26;
        local pend = J.pending and J.pending.job == j;
        local pressed = open and K.hit(zg, 'press', cx, cy, cw, J.CH);
        if (pend or pressed) then K.rect(dl, cx + 1, cy, cw - 2, J.CH - 1, tok.sel or C.fill, 8); end
        if (Art) then Art.job(dl, G.JOBS[j], bx, by, bs); else K.rect(dl, bx, by, bs, bs, C.fill, rr); end
        if (not open) then K.rect(dl, bx, by, bs, bs, K.fade(C.surface, 0.72), rr); end
        if (j == main) then K.stroke(dl, bx - 3, by - 3, bs + 6, bs + 6, C.tint, rr + 3, 2);
        elseif (j == sub) then K.stroke(dl, bx - 3, by - 3, bs + 6, bs + 6, C.gray, rr + 3, 2); end
        -- (jobicons lane) the badge is a picture now: its three letters ride with the level ("WAR 75"), a locked job's alone
        local ab = G.JOBS[j] or '';
        local lab = K.fit(open and (ab .. ' ' .. lvl) or ab, 10, cw - 2, (j == main or j == sub) and 'semibold' or nil);
        local lc = (j == main) and C.tint or (open and C.label2 or C.label3);
        K.text_c(dl, cx, by + bs + 3, cw, 10, lc, lab, (j == main or j == sub) and 'semibold' or nil);
        J.cells[j] = { cx, cy, cw, J.CH, open };
        if (open and K.hit(zg, 'tap', cx, cy, cw, J.CH)) then
            flog_(env, ('jobs: %s %s (on %s)'):format(J.seg == 1 and 'main' or 'sub', G.JOB_NAMES[j], front));
            K.haptic('medium');
            J.choose(j, env.front, env.now, env.pick, env.press);
        end
    end
    -- a swipe toward the edge closes, as a side panel does
    local away = env.left and 'left' or 'right';
    if (zg.swipe == away) then flog_(env, 'jobs: swiped away'); J.close(front, env.now, env.press); end
    if (pg) then env.page.finish(dl, pg); end
    J.last = { x, y, w, h, cols = cols, front = front, framed = pg ~= nil };
    return J.last;
end

return J;
