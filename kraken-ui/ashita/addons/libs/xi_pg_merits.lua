--[[ xi_pg_merits.lua (packets lane): Merit Points and Job Points on the one page frame (xi_ui_page), in place of the
game's merit windows (r17f1 sent those back to the game: "slow, then garbled").

  Merits      your merit and limit points at the top; then the game's categories, each merit with its level and the
              points the next level costs; a row's + and - spend or refund one level. Each is two taps: the first
              arms it ("Raise?"), the second sends one 0x0BE (xi_merits). Only in a Mog House, as in the game.
  Job Points  your main job's points (job points to spend, spent so far), each with its level and the next cost; + is
              two taps and one 0x0BF. Job points can not be taken back, so its armed label says so.

The data is the server's own (0x08C, 0x08D, 0x063); nothing here guesses a level. See xi_merits.lua.
--]]
local K = require('xi_ui_ios');
local G = require('xi_ui_game');
local M = require('xi_merits');
local C = K.C;

local P = { tab = 1, armed = nil, msg = nil };
P.ARM = 3;
local ROW = 52;

local function now() return G.now(); end
local function armed(key) return P.armed and P.armed.key == key and now() - P.armed.t < P.ARM; end
local function main_job()
    if (M.sim and M.sim.job) then return M.sim.job; end
    local ok, _, mj = pcall(G.job_levels);
    return ok and mj or nil;
end

local function job_name(j) return (G.JOB_NAMES and G.JOB_NAMES[j]) or ('Job ' .. tostring(j)); end

function P.spec(ctx)
    local mh, why = M.in_mog_house();
    local spec = { id = 'merits', title = 'Merits', back = 'Menu', tabs = { 'Merits', 'Job Points' }, tab = P.tab };
    if (P.tab == 1 and #M.merits() == 0) then
        spec.state = 'empty';
        spec.empty = { glyph = 'trophy', title = mh and 'Reading your merits' or 'Merits are spent in a Mog House', sub = why or 'Your merit list comes from the game when you enter.' };
    end
    return spec;
end

-- a row: name, level and next cost on the left; - and + at the right (two taps each)
local function draw_row(dl, x, y, w, h, row)
    local T = K.T;
    local z = row.z;
    local bw, bh = 44, 32;
    local by = y + (h - bh) * 0.5;
    local right = x + w;
    row.plus_r, row.minus_r = nil, nil;
    local can_up = row.can_up;
    local px = right - bw;
    local pa = armed(row.key .. '+');
    if (z) then
        local pressed = K.hit(z, 'press', px, by - 6, bw, bh + 12);
        K.rect(dl, px, by, bw, bh, pa and C.red or (can_up and (pressed and K.fade(C.accent_fill, 0.7) or C.accent_fill) or C.fill), bh * 0.5);
        K.text_c(dl, px, K.vc(by, bh, T.body), bw, T.body, (pa or can_up) and K.on(pa and C.red or C.accent_fill) or C.label3, pa and '?' or '+', 'semibold');
    end
    row.plus_r = { px, by - 6, bw, bh + 12 };
    right = px - 8;
    if (row.minus ~= false) then
        local mx = right - bw;
        local ma = armed(row.key .. '-');
        local can_down = (row.level or 0) > 0;
        if (z) then
            K.rect(dl, mx, by, bw, bh, ma and C.red or C.fill, bh * 0.5);
            K.text_c(dl, mx, K.vc(by, bh, T.body), bw, T.body, ma and K.on(C.red) or (can_down and C.label or C.label3), ma and '?' or '-', 'semibold');
        end
        row.minus_r = { mx, by - 6, bw, bh + 12 };
        right = mx - 8;
    end
    local tw = right - x;
    local ty = y + (h - T.body - T.footnote - 3) * 0.5;
    K.text(dl, x, ty, T.body, C.label, K.fit(row.title, T.body, tw));
    local sub = pa and (row.minus == false and 'Tap + again: job points can not be taken back' or 'Tap + again to raise')
        or (armed(row.key .. '-') and 'Tap - again to lower (the point comes back)' or row.sub);
    K.text(dl, x, ty + T.body + 3, T.footnote, (pa or armed(row.key .. '-')) and C.red or (row.sub_col or C.label2), K.fit(sub, T.footnote, tw));
end

local function merit_secs(z)
    local pts = M.points();
    local secs = {};
    local mh, why = M.in_mog_house();
    local top = { { title = ('%d merit point%s  ·  %d limit points'):format(pts.merits or 0, (pts.merits == 1) and '' or 's', pts.limit or 0),
        sub = M.broken or (mh and 'Each change is two taps' or why), sub_col = M.broken and C.red or nil, h = ROW } };
    if (P.msg and now() - P.msg.t < 5) then top[#top + 1] = { title = P.msg.s, title_col = C.red, h = 40 }; end
    if (M.check and now() - M.check.at > 3) then   -- (r17k review) no answer in 3 s: say so once, never sent again
        top[#top + 1] = { title = 'Did not go through: no answer in 3 s', title_col = C.red, h = 40 };
    end
    secs[1] = { rows = top };
    for _, c in ipairs(M.merits()) do
        local rows = {};
        for _, r in ipairs(c.rows) do
            local sub = ('Level %d'):format(r.count) .. ((r.next and r.next > 0) and ('  ·  next costs %d'):format(r.next) or (mh and '  ·  at its cap' or ''));
            rows[#rows + 1] = { key = 'm' .. r.id, title = r.name, sub = sub, h = ROW, draw = draw_row, z = z, id = r.id, level = r.count,
                sub_col = (mh and r.next == 0) and K.cap_col() or nil,   -- (r17n) the server's "next" 0 in a Mog House: at its cap, in the cap blue
                can_up = mh and r.next and r.next > 0 and (pts.merits or 0) >= r.next, act = 'merit' };
        end
        secs[#secs + 1] = { header = c.cat, rows = rows };
    end
    return secs;
end

local function jp_secs(z)
    local job = main_job();
    local mh, why = M.in_mog_house();
    if (mh) then M.ask_jp(); end
    local info = job and M.jp_info(job);
    local head = info and ('%d job points  ·  %d spent'):format(info.jp, info.spent) or 'Job points';
    local top = { { title = job and (job_name(job) .. ': ' .. head) or head, sub = M.JP_OFF and 'Spending job points: not in this build yet' or (mh and 'Each point is two taps' or why), h = ROW } };
    if (P.msg and now() - P.msg.t < 5) then top[#top + 1] = { title = P.msg.s, title_col = C.red, h = 40 }; end
    local secs = { { rows = top } };
    if (job == nil) then return secs; end
    local rows = {};
    for _, r in ipairs(M.jp(job)) do
        local sub = (r.level ~= nil) and (('Level %d'):format(r.level) .. ((r.next or 0) > 0 and ('  ·  next costs %d'):format(r.next) or '  ·  at its cap')) or 'Not read yet';
        rows[#rows + 1] = { key = 'j' .. r.pt, title = r.name, sub = sub, h = ROW, draw = draw_row, z = z, job = job, pt = r.pt, minus = false,
            sub_col = (r.level ~= nil and (r.next or 0) == 0) and K.cap_col() or nil,   -- (r17n) "at its cap" (0x08D next 0) in the cap blue
            can_up = (not M.JP_OFF) and mh and (r.next or 0) > 0 and (info == nil or info.jp >= r.next), act = 'jp' };
    end
    secs[#secs + 1] = { header = job_name(job), rows = rows };
    return secs;
end

local function tap(row, tp)
    local function inr(r) return r and tp and K.inside(tp, r[1], r[2], r[3], r[4]); end
    local which = inr(row.plus_r) and '+' or (inr(row.minus_r) and '-' or nil);
    if (which == nil) then return; end
    local key = row.key .. which;
    if (not armed(key)) then P.armed = { key = key, t = now() }; K.haptic('light'); return; end
    P.armed = nil;
    local ok, why;
    if (row.act == 'merit') then
        if (which == '+') then ok, why = M.raise(row.id); else ok, why = M.lower(row.id); end
    elseif (row.act == 'jp' and which == '+') then ok, why = M.spend_jp(row.job, row.pt); end
    if (ok) then K.haptic('medium'); P.msg = nil;
    else K.haptic('warning'); P.msg = { s = tostring(why or 'Not sent'), t = now() }; end
end

function P.draw(ctx, dl, pg)
    local z = K.zone('##pg_merits', pg.x, pg.y, pg.w, pg.h);
    local secs = (P.tab == 2) and jp_secs(z) or merit_secs(z);
    local r = K.list(dl, z, K.scroll('pg_merits' .. P.tab), pg.x, pg.y, pg.w, pg.h, secs, { top = -6 });
    if (r and r.act) then tap(r, z.tap); end
    P.last = { secs = secs };
end

function P.handle(ctx, pg)
    if (pg.tab and pg.tab ~= P.tab) then P.tab = pg.tab; P.armed = nil; end
    if (pg.close) then P.armed = nil; return 'close'; end
    if (pg.back) then P.armed = nil; return 'menu'; end
    return nil;
end

return P;
