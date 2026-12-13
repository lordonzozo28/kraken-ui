-- check_burstdock.lua (hot-burst, Onzozo 11 Dec: "i love the magic burst pop up nodules but i think they need to be smaller
-- and move up to the action bar edge"; "the speach bubble and the pull out duplicative"): on the REAL floating layer,
-- engaged with the band's row (the tray) up, every shape, the pad's drawer shut and out, idle and an alliance:
--   nodules   Full UI's window for the bands' magic burst nodules (xi_ui_burstdock, F.nodule_win): its foot on the
--             tray's top edge, inside the screen, over the tray's middle; r about 70% of the old (xi_land's) and never
--             under 22 (44 pt across: a tap casts), the window 44 pt tall at least; never over the cluster, the vitals,
--             the chat controls, the fan, a chip, the home capsule, iOS's status items or another element of ours;
--             the bands' side (BD.install over a stand-in xi_land) reads it back in the picture's units, and falls back
--             to xi_land's own when Full UI says off or goes quiet
--   chat      ONE control for the chat drawer at the left edge (the tab, Lg.grip): no round speech-bubble button
--             (F.chat_btn nil); the compose button (the feather) beside it; the tab's tap pulls the drawer out and its
--             hold types nothing; (hot-chat2) the feather's TAP a plain chat line on the channel last used (none or a
--             search: Say; "/p ", "/t Kaito "), its hold (a shortcut) an empty "/" command line
--   pictures  BURST_PICS=<dir>: burst_<shape>_before / _after and chat_<shape>_<CHAT_TAG or after> recordings there
--             (render_hotfix.py draws them over lighting2.jpg:dark)
--   build/luajit tools/fullui_preview/check_burstdock.lua [kraken-ui/ashita]
local STAGE = arg and arg[1] or 'kraken-ui/ashita';
local HERE = (arg and arg[0] or ''):match('^(.*)/') or 'tools/fullui_preview';
local f = assert(io.open(HERE .. '/run.lua', 'rb'));
local src = f:read('*a'); f:close();
local cut = src:find('\n%-+ scenarios\nlocal SC0');
assert(cut, 'check_burstdock: run.lua has no scenarios marker to cut at');
local body = [==[
ERRORS = {};
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; io.stdout:write('FAIL ', what, '\n'); end end
local Fl = require('xi_ui_float');
local Lg = require('xi_ui_log');
local G = require('xi_ui_game');
local okbd, BD = pcall(require, 'xi_ui_burstdock');
if (not okbd) then BD = nil; end
local PICS = os.getenv('BURST_PICS');
local CHAT_TAG = os.getenv('CHAT_TAG') or 'after';
local function since(n0) local o = {}; for k = n0 + 1, #REG.cmds do o[#o + 1] = tostring(REG.cmds[k]); end return table.concat(o, ','); end
local function over(a, b) return a[1] < b[1] + b[3] - 0.5 and b[1] < a[1] + a[3] - 0.5 and a[2] < b[2] + b[4] - 0.5 and b[2] < a[2] + a[4] - 0.5; end
local function rs(r) return ('%d,%d %dx%d'):format(r[1], r[2], r[3], r[4]); end

-- the nodules as xi_burst.lua's B.body draws them (the phone's libs, 12-05), for the pictures only: the window clips the
-- lower halves; four Fusion picks
local ITEMS = { { 'Fire', 'V' }, { 'Fire', 'ja' }, { 'Flare', 'II' }, { 'Fire', 'IV' } };
local function nodules(x, y, w, h, r)
    local rgba = K.rgba;
    local k = r / 25;
    dl:PushClipRect({ x, y }, { x + w, y + h });
    local n = #ITEMS;
    for i, it in ipairs(ITEMS) do
        local cx, base = math.floor(x + w * (i - 0.5) / n), y + h;
        dl:AddCircleFilled({ cx, base }, r + 2 * k, rgba(8, 10, 28, 255));
        dl:AddCircleFilled({ cx, base }, r, rgba(240, 222, 170, 255));
        dl:AddCircleFilled({ cx, base }, r - math.max(1, 1.2 * k), rgba(226, 84, 52, 255));
        dl:AddCircleFilled({ cx, base }, r - 4 * k, rgba(140, 52, 32, 255));
        dl:PathClear(); dl:PathArcTo({ cx, base }, r + 3 * k, math.pi, math.pi * 1.6, 24); dl:PathStroke(rgba(255, 236, 170, 255), false, math.max(2, 2 * k));
        local lift = math.min(22 * k, r * 0.88);
        local s1, s2 = math.max(7, r * 0.38), math.max(8, r * 0.46);
        local w1, w2 = K.tw(it[1], s1, 'bold'), K.tw(it[2], s2, 'bold');
        dl:AddText({ weight = 'bold' }, s1, { cx - w1 * 0.5, base - lift }, rgba(255, 255, 255, 255), it[1]);
        dl:AddText({ weight = 'bold' }, s2, { cx - w2 * 0.5, base - lift + s1 }, rgba(255, 213, 74, 255), it[2]);
    end
    dl:PopClipRect();
end
-- xi_land's own window (the phone's libs, 12-05): upright the picture's foot across its width; turned layout B's strip
local function old_window(scr)
    local dw, dh = scr.W, scr.H;
    if (scr.land) then
        local kx, ky = dw / 678, dh / 466;
        local k = 15 * math.min(kx, ky) / 25;
        local x0, x1, base = 240 * kx, 438 * kx, (466 - 24) * ky;
        local h = math.floor(28 * k);
        return math.floor(x0), math.floor(base) - h, math.floor(x1 - x0), h, 25 * k;
    end
    local k = math.max(1, dw / 466);
    local h = math.floor(28 * k);
    return 0, dh - h, dw, h, 25 * k;
end

local O = { name = 'burstdock', drawer_model = true, float = true, real_band = true };
local function fr(scr, x) x = x or {}; for k, v in pairs(O) do if (x[k] == nil) then x[k] = v; end end return frame_float(scr, x); end
for _, sn in ipairs({ 'cover', 'inner', 'cover_land', 'inner_land' }) do
    local scr = SCREENS[sn];
    K.frame(scr.W - 12);
    for _, drawer in ipairs({ false, true }) do
        for _, ally in ipairs({ false, true }) do
            local tag = ('%s %s%s'):format(sn, drawer and 'drawer' or 'no drawer', ally and ' alliance' or '');
            MOCK.my_status, MOCK.target_index, MOCK.battle_index = 1, 210, 210;
            MOCK.solo, MOCK.alliance_on = false, ally;
            MOCK.clock = (MOCK.clock or 0) + 5;
            Fl.pop, Fl.fan_open, Fl.job_up, Fl.band_full, Fl.dock_full = nil, nil, false, false, false;
            Fl.cfg.drawer_open = drawer;
            Fl.bubbles = {};
            Fl.burst = { name = 'Fusion', els = { Fire = true, Light = true }, t = G.now() };
            local cm, g;
            for _ = 1, 4 do cm, g = fr(scr); end
            -- ---------------------------------------------------------------- the nodules
            local tray = Fl.frame_rects and Fl.frame_rects.job;
            -- (fix2, the phone gate) turned with the pad open the pad is the controls: no tray, so no nodules on it
            local low = Fl.pad_low_band ~= nil;
            ok(tray ~= nil or low, tag .. ': no tray (the band\'s row) up, engaged');
            local n = Fl.nodule_win;
            ok((BD ~= nil and n ~= nil) or low, tag .. ': no nodule window (F.nodule_win)');
            if (n == nil and BD and tray and os.getenv('BD_DEBUG')) then for _, a in ipairs(BD.avoid_of(Fl)) do if (a[2] < tray[2] and a[2] + a[4] > tray[2] - 40) then io.stdout:write('  avoid ', a[1], ',', a[2], ' ', a[3], 'x', a[4], '\n'); end end io.stdout:write('  tray ', tray[1], ',', tray[2], ' ', tray[3], '\n'); end
            if (tray and n) then
                local x, y, w, h, r = n[1], n[2], n[3], n[4], n[5];
                local r0 = BD.r_old(scr.W, scr.H, scr.land);
                ok(y + h == tray[2], ('%s: the window\'s foot %d is not the tray\'s top edge %d'):format(tag, y + h, tray[2]));
                ok(x >= 0 and x + w <= scr.W and y >= 0, tag .. ': the window off the screen ' .. rs(n));
                local cx = tray[1] + tray[3] * 0.5;
                ok(x < cx and x + w > cx - 0.5 * r, ('%s: the window %s not over the tray\'s middle %d'):format(tag, rs(n), cx));
                ok(x + w > tray[1] and x < tray[1] + tray[3], tag .. ': the window beside the tray, not over it');
                ok(2 * r >= 44, ('%s: a nodule %d pt across (a tap target: 44 at least)'):format(tag, 2 * r));
                ok(h >= 44, ('%s: the window %d pt tall (the tap: 44 at least)'):format(tag, h));
                ok(r <= math.max(22, 0.7 * r0 + 1), ('%s: r %d, more than 70%% of the old %.1f'):format(tag, r, r0));
                ok(w >= 2 * (2 * r + 6), tag .. ': room for fewer than two nodules');
                -- never over anything of ours but the tray's own top edge (and the chat's display rows)
                local function keep(q, what) if (q and q[3] and q[4]) then ok(not over(n, q), ('%s: the nodules %s over the %s %s'):format(tag, rs(n), what, rs(q))); end end
                for id, q in pairs(Fl.frame_rects or {}) do if (type(q) == 'table' and id ~= 'chat' and id ~= 'combat_stack' and id ~= 'logsplit' and id ~= 'follow' and id ~= 'moments') then keep(q, tostring(id)); end end
                keep(Fl.cluster_rect, 'cluster'); keep(Fl.plate_rect, 'plate'); keep(Fl.rest_rect, 'Rest pill'); keep(Fl.pad_handle, 'pad handle');
                for _, b in ipairs(Fl.fan_rects or {}) do keep(b, 'fan ' .. tostring(b[5])); end
                for _, c in ipairs(Fl.chip_rects or {}) do keep(c, 'chip'); end
                for _, q in ipairs(Fl.keepout or {}) do keep(q, 'status items'); end
                for _, q in ipairs(Lg.controls or {}) do keep(q, 'chat control'); end
                local hx, hy, hw, hh = Fl.home_rect_of(); keep({ hx, hy, hw, hh }, 'home capsule');
                if (Fl.frame_rects.vitals) then keep(Fl.frame_rects.vitals, 'vitals'); end
                -- the tray's buttons: the window ends where the tray starts
                ok(not over(n, tray), tag .. ': the nodules over the tray\'s buttons');
                -- the bands' side: told, read back in the picture's units (a picture twice the points: twice the window)
                local XL = { nodules = function () return 1, 2, 3, 4, 5; end };
                BD.install(XL);
                ok(BD.sent and BD.sent:match('^%d+ %d+ %d+ %d+ %d+ %d+ %d+$') ~= nil, tag .. ': not told to the bands (' .. tostring(BD.sent) .. ')');
                BD.take(BD.sent, os.clock());
                local bx, by, bw, bh, bk = XL.nodules(scr.W * 2, scr.H * 2, true);
                ok(bx == 2 * x and by == 2 * y and bw == 2 * w and bh == 2 * h and math.abs(bk - 2 * r / 25) < 1e-6, ('%s: the band reads %s,%s %sx%s k %s'):format(tag, tostring(bx), tostring(by), tostring(bw), tostring(bh), tostring(bk)));
                BD.take('off', os.clock());
                ok(XL.nodules(scr.W, scr.H, true) == 1, tag .. ': Full UI off, the band not back on xi_land\'s own');
                BD.take(BD.sent, os.clock() - 10);
                ok(XL.nodules(scr.W, scr.H, true) == 1, tag .. ': a stale window kept');
                BD.got = nil;
            end
            -- ---------------------------------------------------------------- the chat controls
            local left = {};
            if (Fl.chat_btn) then left[#left + 1] = 'speech bubble'; end
            if (Lg.grip) then left[#left + 1] = 'tab'; end
            ok(Fl.chat_btn == nil, tag .. ': a round speech-bubble button still drawn beside the tab');
            ok(#left == 1 and Lg.grip ~= nil, tag .. ': chat drawer controls: ' .. table.concat(left, ', ') .. ' (one: the tab)');
            ok(Lg.slash ~= nil, tag .. ': the feather ("/") gone');
            if (Lg.grip and Lg.slash) then
                local gq = Lg.grip;
                -- (hot-stacks A) side by side: on the baseline just inside the combat column (under the chat column's start)
                local Sd = Lg.side;
                local at = Sd and (Sd.combat[1] + Sd.combat[3] + Lg.SIDE_GAP) or nil;
                local gs = Fl.pad_gap_slot and Fl.pad_gap_slot(10);   -- (the pad open, turned: in the gap at the tray's left end)
                ok(gq[1] <= 24 + (scr.side or 0) or (at and math.abs(gq[1] - at) <= 12) or (gs and math.abs(gq[1] - gs) < 1), tag .. ': the tab not at the left edge or beside the combat column (' .. gq[1] .. ')');
                local sq = { Lg.slash[1] - Lg.slash[3], Lg.slash[2] - Lg.slash[3], 2 * Lg.slash[3], 2 * Lg.slash[3] };
                ok(not over(gq, sq), tag .. ': the tab under the feather');
                ok(sq[1] >= gq[1] + gq[3], tag .. ': the feather not beside the tab');
                if (PICS and not drawer and not ally) then pcall(save, ('chat_%s_%s'):format(sn, CHAT_TAG), scr, cm, g); end
                -- the tab: a tap pulls the drawer out; a hold types a chat line (the bubble's tap). What the line was
                -- opened with: the last set_input since (REG.cmds), and REG.typed counted up
                local function typed(t0, n0)
                    if (REG.typed == t0) then return nil; end
                    local pre = '';
                    for k = n0 + 1, #REG.cmds do local si = tostring(REG.cmds[k]):match('^set_input:(.*)$'); if (si) then pre = si; end end
                    return pre;
                end
                local function hold(x, y)
                    local t0, n0 = REG.typed, #REG.cmds;
                    fr(scr, { press = { x, y } });
                    for _ = 1, 35 do fr(scr, { press = { x, y }, keep_touch = true }); end
                    fr(scr, { keep_touch = true }); fr(scr, { keep_touch = true });
                    return typed(t0, n0);
                end
                local function tap(x, y)
                    local t0, n0 = REG.typed, #REG.cmds;
                    fr(scr, { press = { x, y } }); fr(scr, { keep_touch = true }); fr(scr, { keep_touch = true });
                    return typed(t0, n0);
                end
                local cx, cy = gq[1] + gq[3] * 0.5, gq[2] + gq[4] * 0.5;
                Fl.combat_out = false;
                local got = tap(cx, cy);
                ok(Fl.combat_out == true and got == nil, tag .. ': a tap on the tab did not pull the drawer out (typed ' .. tostring(got) .. ')');
                Fl.combat_out, Fl.cfg.combat_pin = false, false; fr(scr); fr(scr);
                -- (hot-chat2) the tab has no hold of its own: a hold types nothing
                got = hold(cx, cy);
                ok(got == nil, tag .. ': a hold on the tab typed ' .. tostring(got));
                Fl.combat_out, Fl.cfg.combat_pin = false, false; fr(scr); fr(scr);
                -- the feather: a TAP a plain chat line on the channel last used (none: Say), a hold (a shortcut) "/"
                local ctxs = { F.ctx, Fl.ctx };
                local function last(p) for _, c in ipairs(ctxs) do if (c) then c.last_prefix = p; end end end
                local s = Lg.slash;
                ok(s ~= nil, tag .. ': the feather gone after the tab');
                if (s) then
                    last(nil);
                    got = tap(s[1], s[2]);
                    ok(got == '', tag .. ': a tap on the feather (no channel yet) gave ' .. tostring(got) .. ', not a plain line');
                    fr(scr); fr(scr);
                    last('/p ');
                    s = Lg.slash or s;
                    got = tap(s[1], s[2]);
                    ok(got == '/p ', tag .. ': a tap on the feather after party gave ' .. tostring(got) .. ', not "/p "');
                    fr(scr); fr(scr);
                    last('/t Kaito ');
                    s = Lg.slash or s;
                    got = tap(s[1], s[2]);
                    ok(got == '/t Kaito ', tag .. ': a tap on the feather after a tell gave ' .. tostring(got) .. ', not "/t Kaito "');
                    fr(scr); fr(scr);
                    last('/fullui logfind ');
                    s = Lg.slash or s;
                    got = tap(s[1], s[2]);
                    ok(got == '', tag .. ': a tap on the feather after a search gave ' .. tostring(got) .. ', not a plain line');
                    fr(scr); fr(scr);
                    last(nil);
                    s = Lg.slash;
                    if (s) then
                        got = hold(s[1], s[2]);
                        ok(got == '/', tag .. ': a hold on the feather gave ' .. tostring(got) .. ', not "/"');
                    end
                end
                Fl.combat_out = false;
            elseif (PICS and not drawer and not ally) then pcall(save, ('chat_%s_%s'):format(sn, CHAT_TAG), scr, cm, g); end
            -- ---------------------------------------------------------------- the pictures (drawer shut, a party)
            if (PICS and not drawer and not ally) then
                local hinted = Fl.cfg.hinted; Fl.cfg.hinted = true;   -- (the first run's coach card off: the nodules in sight)
                for _ = 1, 3 do cm, g = fr(scr); end
                Fl.cfg.hinted = hinted;
                local base = {}; for i, c in ipairs(cm) do base[i] = c; end
                local ox, oy, ow, oh, orr = old_window(scr);
                CMDS = {}; for i, c in ipairs(base) do CMDS[i] = c; end
                nodules(ox, oy, ow, oh, orr);
                pcall(save, ('burst_%s_before'):format(sn), scr, CMDS, g);
                local nw = Fl.nodule_win;
                if (nw) then
                    CMDS = {}; for i, c in ipairs(base) do CMDS[i] = c; end
                    nodules(nw[1], nw[2], nw[3], nw[4], nw[5]);
                    pcall(save, ('burst_%s_after'):format(sn), scr, CMDS, g);
                end
                -- (hot-chat2) the feather's tap after a party line: the compose bar open on Party, its channel chip showing it
                if (sn == 'inner' or sn == 'cover') then
                    REG.front, REG.chat_text = 'inline', '/p ';
                    local KB = { cover = 336, inner = 373, cover_land = 238, inner_land = 238 };
                    local cmc, gc; for _ = 1, 3 do cmc, gc = fr(scr, { kb = KB }); end
                    pcall(save, ('chat_%s_compose'):format(sn), scr, cmc, gc);
                    REG.front, REG.chat_text = nil, nil;
                    for _ = 1, 2 do fr(scr); end
                end
                io.stdout:write(('  %-10s old r %.1f at %d,%d %dx%d   new %s\n'):format(sn, orr, ox, oy, ow, oh, nw and ('r %d at %s (tray top %d)'):format(nw[5], rs(nw), tray and tray[2] or -1) or 'none'));
            end
        end
    end
end
MOCK.alliance_on = false; Fl.burst = nil;
ok(#ERRORS == 0, 'no guarded errors: ' .. table.concat(ERRORS, ' | '));
io.stdout:write(('check_burstdock: %d checks, %d failed\n'):format(checks, bad));
os.exit(bad == 0 and 0 or 1);
]==];
local chunk = assert(loadstring(src:sub(1, cut) .. body, '=run.lua+check_burstdock'));
arg = { [0] = HERE .. '/run.lua', STAGE, os.getenv('BURST_PICS') or ((os.getenv('TMPDIR') or '/tmp') .. '/fullui_burstdock') };
chunk();
