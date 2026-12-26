-- check_stacks.lua (12-11e stacks, Onzozo: "2 smokestacks horizontally on the same plane, scrolling up, with the combat being
-- farthest left and then to the right being chat ... give more room to the chat"): on the REAL floating layer, a party of
-- six in a busy fight with chat arriving (scenarios_stacks.lua), every shape, the pad's drawer shut and out:
--   side by side   the combat column flush with the screen's edge (the safe inset), the chat column right beside it;
--                  the chat column wider than the combat one (combat 18-30% of the room); no row of one column over the
--                  other or over another element of ours; both columns' lowest rows on the same baseline (the foot)
--   display only   no hit area of ours on a combat row, ever; none on a chat row with the chat drawer in
--   every hit      the busy fight's combat lines one row each (none merged)
--   routing        the chat drawer's flow menu still picks the column (party -> combat: drawn in the combat column)
--   the old way    Stacks side by side off (cfg.log_stacks 'stacked'): combat above chat, as fixes 12-11
--   keep-off       a game window kept (F.game_keep) over the columns' room: no row over it
--   build/luajit tools/fullui_preview/check_stacks.lua [kraken-ui/ashita]
local STAGE = arg and arg[1] or 'kraken-ui/ashita';
local HERE = (arg and arg[0] or ''):match('^(.*)/') or 'tools/fullui_preview';
local f = assert(io.open(HERE .. '/run.lua', 'rb'));
local src = f:read('*a'); f:close();
local cut = src:find('\n%-+ scenarios\nlocal SC0');
assert(cut, 'check_stacks: run.lua has no scenarios marker to cut at');
local body = [==[
ERRORS = ERRORS or {};
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; io.stdout:write('FAIL ', what, '\n'); end end
local Fl = require('xi_ui_float');
local Lg = require('xi_ui_log');
local Flow = require('xi_ui_flow');
dofile(HERE .. '/scenarios_stacks.lua')(MOCK, F, REG, K, STAGE);
local O = { name = 'stacks', float = true, drawer_model = true, real_band = true };
local function frames(scr, n) for _ = 1, n or 1 do frame_float(scr, O); end end
local function over(a, b) return a[1] < b[1] + b[3] - 0.5 and b[1] < a[1] + a[3] - 0.5 and a[2] < b[2] + b[4] - 0.5 and b[2] < a[2] + a[4] - 0.5; end
local SKIP = { chat = true, follow = true, moments = true, logsplit = true, combat_stack = true };
local GEO = {};
for _, sn in ipairs({ 'cover', 'inner', 'inner_land', 'cover_land' }) do
    local scr = SCREENS[sn];
    K.frame(scr.W - 12);
    for _, drawer in ipairs({ false, true }) do
        local tag = sn .. (drawer and ' (drawer out)' or '');
        Fl.cfg.log_stacks, Fl.cfg.log_combine_hits, Fl.cfg.log_merge, Fl.cfg.chat_tap = 'side', false, nil, nil;
        STACKS.busy({ drawer = drawer });
        frames(scr, 3);
        local S = Lg.side;
        ok(S ~= nil, tag .. ': no side-by-side layout');
        if (S) then
            local cx, cw = S.combat[1], S.combat[3];
            local hx, hw = S.chat[1], S.chat[3];
            if (not drawer) then GEO[sn] = { W = scr.W, H = scr.H, combat = { cx, cw }, chat = { hx, hw }, foot = S.foot, ctop = S.combat[2], htop = S.chat[2] }; end
            -- combat flush with the edge (the left edge, the safe inset), chat right beside it
            if (S.combat[4] < 20) then goto roomless; end   -- (hot-stacks D: the turned cover, its pad open, under 35%: no room)
            ok(math.abs(cx - S.edge) < 0.5 and S.edge <= (Fl.inset and Fl.inset(S.combat[2], S.combat[4], 'left') or S.edge) + 0.5, ('%s: the combat column at %d, not the edge %d'):format(tag, cx, S.edge));
            ok(S.edge >= 0 and (S.edge <= 24 or ((Fl.SIDE or 0) > 0 and S.edge <= (Fl.SIDE or 0) + 8.5)), ('%s: the edge %d is not the screen\'s (nor its safe area: fix2, the phone gate)'):format(tag, S.edge));
            ok(hx >= cx + cw, ('%s: the chat column (%d) starts inside the combat one (%d..%d)'):format(tag, hx, cx, cx + cw));
            ok(hx - (cx + cw) <= 12, ('%s: a gap of %d between the columns'):format(tag, hx - (cx + cw)));
            ok(hw > cw, ('%s: the chat column (%d) not wider than combat (%d)'):format(tag, hw, cw));
            local share = cw / (cw + hw + (hx - cx - cw));
            ok(share >= 0.18 and share <= 0.30, ('%s: combat takes %.0f%% of the room'):format(tag, share * 100));
            ok(hx + hw <= scr.W, tag .. ': the chat column off the screen');
            -- the rows: each in its column, never over the other's, never over an element of ours; one baseline
            local low = { chat = -1, combat = -1 };
            local n = { chat = 0, combat = 0 };
            local merged = 0;
            for _, d in ipairs(Lg.drawn or {}) do
                local r = d.rect;
                local st = d.stack or 'chat';
                n[st] = n[st] + 1;
                low[st] = math.max(low[st], r[2] + r[4]);
                if (d.g and d.g.n > 1) then merged = merged + 1; end
                if (st == 'combat') then
                    ok(r[1] >= cx - 0.5 and r[1] + r[3] <= cx + cw + 0.5, ('%s: a combat row %d..%d outside its column %d..%d'):format(tag, r[1], r[1] + r[3], cx, cx + cw));
                    ok(math.abs(r[1] - cx) < 0.5, ('%s: a combat row not flush left (%d, the column %d)'):format(tag, r[1], cx));
                else
                    ok(r[1] >= hx - 0.5 and r[1] + r[3] <= hx + hw + 0.5, ('%s: a chat row %d..%d outside its column %d..%d'):format(tag, r[1], r[1] + r[3], hx, hx + hw));
                end
                for _, e in ipairs(Lg.drawn or {}) do
                    if (e ~= d and (e.stack or 'chat') ~= st and over(r, e.rect)) then ok(false, ('%s: a %s row over a %s row'):format(tag, st, e.stack or 'chat')); end
                end
                for _, c in ipairs((Fl.Slots and Fl.Slots.list) or {}) do
                    if (not SKIP[c.owner] and over(r, c)) then ok(false, ('%s: a %s row %d,%d %dx%d over %s'):format(tag, st, r[1], r[2], r[3], r[4], tostring(c.owner))); end
                end
                local D = REG.drawer;
                if (D and D.open) then ok(not over(r, { D.x, D.y, D.w, D.h }), tag .. ': a row over the pad\'s drawer'); end
                local b = CHAT_KEY();
                if (b) then ok(not over(r, { b[1] - b[3], b[2] - b[3], 2 * b[3], 2 * b[3] }), tag .. ': a row over the feather'); end
                if (Lg.grip) then ok(not over(r, Lg.grip), tag .. ': a row over the chat drawer\'s tab'); end
                -- display only: no hit area of ours on it (chat_tap 'drawer', the chat drawer in)
                local mx, my = r[1] + r[3] * 0.5, r[2] + r[4] * 0.5;
                for _, h in ipairs(REG.hits or {}) do
                    if (h[3] < scr.W * 0.9 and mx >= h[1] and mx < h[1] + h[3] and my >= h[2] and my < h[2] + h[4]) then ok(false, ('%s: a hit area on a %s row at %d,%d'):format(tag, st, mx, my)); break; end
                end
            end
            -- (a column with room for fewer than three rows - the turned cover screen with the drawer out - is let off)
            if (S.combat[4] >= 60) then ok(n.combat >= 3, ('%s: %d combat rows in a busy fight (room %d)'):format(tag, n.combat, S.combat[4])); end
            if (S.chat[4] >= 60) then ok(n.chat >= 2, ('%s: %d chat rows with chat arriving (room %d)'):format(tag, n.chat, S.chat[4])); end
            if (n.chat > 0 and n.combat > 0) then
            ok(merged == 0, ('%s: %d merged combat rows (combining is off)'):format(tag, merged));
            -- (hot-stacks A) the combat column on the baseline itself (S.cfoot), the chat column on it or just above the
            -- chat tab and the feather (or the tray's left end) beside it: never more than a tab's row (52 pt) higher
            ok(math.abs(low.combat - S.cfoot) < 0.5, ('%s: the combat column off its baseline (%d, the baseline %d)'):format(tag, low.combat, S.cfoot));
            ok(math.abs(low.chat - S.foot) < 0.5 and S.foot <= S.cfoot + 0.5, ('%s: the chat column off its foot (chat %d, foot %d, baseline %d)'):format(tag, low.chat, S.foot, S.cfoot));
            end
            ok(S.combat[4] <= scr.H / 3 + 0.5 and S.chat[4] <= scr.H / 3 + 0.5, tag .. ': a column past a third of the height');
            -- the combat rows never take a finger, even with the floating chat's taps on
            Fl.cfg.chat_tap = 'always';
            frames(scr, 2);
            for _, d in ipairs(Lg.drawn or {}) do
                if (d.stack == 'combat') then
                    local mx, my = d.rect[1] + d.rect[3] * 0.5, d.rect[2] + d.rect[4] * 0.5;
                    for _, h in ipairs(REG.hits or {}) do
                        if (h[3] < scr.W * 0.9 and mx >= h[1] and mx < h[1] + h[3] and my >= h[2] and my < h[2] + h[4]) then ok(false, tag .. ': a hit area on a combat row (taps always)'); break; end
                    end
                end
            end
            Fl.cfg.chat_tap = nil;
            ::roomless::
        end
        -- routing: party chat sent to the combat column
        Flow.set(Fl.cfg, 'party', 'combat');
        STACKS.busy({ drawer = drawer }); frames(scr, 3);
        local where = 'none';
        for _, d in ipairs(Lg.drawn or {}) do if (d.kind == 'chat' and d.b and d.b.e and d.b.e.ch == 'party') then where = d.stack or 'chat'; end end
        ok(where == 'combat' or (S and S.combat[4] < 20), tag .. ': party -> combat drawn in ' .. where);
        Flow.reset(Fl.cfg);
        -- a game window kept over the columns' room (the game's chat window, say): no row over it
        local S2 = Lg.side;
        if (S2) then
            local k = { S2.chat[1] + 30, S2.foot - 70, 200, 40, name = 'test' };
            local was = Fl.keep_now;
            Fl.keep_now = function () Fl.game_keep = { k }; end
            STACKS.busy({ drawer = drawer }); frames(scr, 3);
            for _, d in ipairs(Lg.drawn or {}) do ok(not over(d.rect, k), ('%s: a %s row over a kept game window'):format(tag, d.stack or 'chat')); end
            local kc = { S2.combat[1], S2.foot - 50, 40, 30, name = 'test2' };
            Fl.keep_now = function () Fl.game_keep = { kc }; end
            STACKS.busy({ drawer = drawer }); frames(scr, 3);
            for _, d in ipairs(Lg.drawn or {}) do ok(not over(d.rect, kc), ('%s: a %s row over a kept game window in the combat column'):format(tag, d.stack or 'chat')); end
            Fl.keep_now = was; Fl.game_keep = {};
        end
        -- the old arrangement: combat above chat
        Fl.cfg.log_stacks = 'stacked';
        STACKS.busy({ drawer = drawer }); frames(scr, 3);
        local ctop, cbot = math.huge, -1;
        local htop = math.huge;
        for _, d in ipairs(Lg.drawn or {}) do
            if (d.stack == 'combat') then cbot = math.max(cbot, d.rect[2] + d.rect[4]); else htop = math.min(htop, d.rect[2]); end
        end
        if (cbot > 0 and htop < math.huge) then ok(cbot <= htop + 0.5, tag .. ': stacked: the combat stack not above the chat'); end
        Fl.cfg.log_stacks = 'side';
        -- combining on: merged rows come back
        Fl.cfg.log_combine_hits = true;
        STACKS.busy({ drawer = drawer }); frames(scr, 3);
        local mg = 0; for _, gg in ipairs(Lg.groups(Fl, { Rinna = true }, {})) do if (gg.n > 1) then mg = mg + 1; end end
        ok(mg > 0, tag .. ': Combine repeated hits on, nothing combined');
        Fl.cfg.log_combine_hits = false;
    end
end
-- (12-11e cpk) the packet path on the real layer: the busy fight from its action packets, each packet before its line
-- and each line before its packet; the column's rows the same lines as the text path's (none twice, none lost), the
-- packet-backed ones from the packet; the defeat (0x029) and party chat by the text path; cfg.log_packets off: text only
do
    local scr = SCREENS.inner;
    K.frame(scr.W - 12);
    local Cf = require('xi_ui_combatfmt');
    ok(Fl.combat_packet ~= nil and Fl.cdedupe ~= nil, 'cpk: the float layer has no packet path');
    local npk = 0; for _ in pairs(STACKS.PK) do npk = npk + 1; end
    STACKS.busy(); local text_rows = #Fl.combat;
    local function sig(c) local p = c.cf or Cf.parse(c.e.text); return (p.ev or '?') .. '|' .. tostring(p.n or '') .. '|' .. (((p.ev == 'shadow' or p.ev == 'evade') and p.t) or p.a or p.t or ''):lower(); end
    local want = {}; for _, c in ipairs(Fl.combat) do want[#want + 1] = sig(c); end
    for _, order in ipairs({ 'packet_first', 'line_first' }) do
        local fed = STACKS.busy_pkt({ order = order });
        ok(fed == npk, ('cpk %s: %d packets fed, wanted %d'):format(order, fed, npk));
        local pk, tx = 0, 0;
        for _, c in ipairs(Fl.combat) do if (c.pkt) then pk = pk + 1; else tx = tx + 1; end end
        ok(#Fl.combat == text_rows, ('cpk %s: %d rows, the text path %d (a line twice or lost)'):format(order, #Fl.combat, text_rows));
        ok(pk == npk + 1, ('cpk %s: %d packet rows, wanted %d (one a result, the skillchain one more)'):format(order, pk, npk + 1));
        ok(tx == text_rows - npk - 1, ('cpk %s: %d text rows (the defeat), wanted %d'):format(order, tx, text_rows - npk - 1));
        local got = {}; for _, c in ipairs(Fl.combat) do got[sig(c)] = (got[sig(c)] or 0) + 1; end
        local need = {}; for _, k in ipairs(want) do need[k] = (need[k] or 0) + 1; end
        for k, n in pairs(need) do ok(got[k] == n, ('cpk %s: %s %d times, the text path %d'):format(order, k, got[k] or 0, n)); end
        for _, c in ipairs(Fl.combat) do if (not c.pkt) then local p = Cf.parse(c.e.text); ok(p.ev == 'kill', 'cpk ' .. order .. ': a text row that has a packet: ' .. c.e.text); end end
        frames(scr, 3);
        ok(Lg.side ~= nil and Lg.side.combat ~= nil, 'cpk ' .. order .. ': the combat column not drawn');
        ok(Fl.burst ~= nil and Fl.burst.name == 'Fusion', 'cpk ' .. order .. ': the skillchain\'s burst not set');
    end
    -- off: the text path alone
    Fl.cfg.log_packets = false;
    STACKS.busy_pkt();
    local pk = 0; for _, c in ipairs(Fl.combat) do if (c.pkt) then pk = pk + 1; end end
    ok(pk == 0 and #Fl.combat == text_rows, 'cpk: log_packets off, still packet rows or lines lost');
    Fl.cfg.log_packets = true;
    io.stdout:write(('  cpk: %d packets, %d rows (%d text: the defeat)\n'):format(npk, text_rows, text_rows - npk - 1));
end
-- (hot-stacks, Onzozo's phone log 14:10-14:13 and his 14:12 picture) an engaged state built from the log, the four shapes,
-- the pad drawer shut and open:
--   A  the stacks on the bottom-left baseline: the combat column's foot within 16 pt of the layer's foot (the pad half's
--      top with the drawer open; above the tray where the tray reaches the corner, upright), with the game's action menu
--      and chat window kept off as the phone kept them (playermo over logwindo chained the foot to mid-height); the own
--      cast bar centred directly above the action bar (the tray)
--   C  limit points and two Records of Eminence: no float of ours in the central 50% (the middle half of the width and
--      of the height), they enter the chat column at the bottom-left as one-line rows
--   D  the pad open, turned (inner): nothing of ours above 35% of the height from the bottom but the HUD's top pieces
--      (and the fight's round buttons / target chips, the fix2 lane's); the tray between the pad halves
--   E  the target dead (0 HP, or status 3): no target plate; F  no status at all: no "<" fold chip
--   B  one action packet's seven status results: one row; two packets of one status each: two rows; a packet's three
--      hits: three rows (never merged)
local PICS = os.getenv('STACK_PICS');
local LF = require('xi_ui_lootfloat');
-- (fix2, the phone gate) the middle of the area we lay out in: inside the 47 pt side insets when they are kept
local function centre_box(scr)
    local s = (scr.land and Fl.strict_inset and Fl.strict_inset()) and (Fl.SIDE or 0) or 0;
    local w = scr.W - 2 * s;
    return { s + w * 0.25, scr.H * 0.25, w * 0.5, scr.H * 0.5 };
end
local HUD_TOP = { plate = true, vitals = true, buffs = true, party = true, targets = true, nexttgt = true, capsule = true, fan = true,
    cluster = true, home = true, follow = true, moments = true, edge = true };
for _, sn in ipairs({ 'cover', 'inner', 'inner_land', 'cover_land' }) do
    local scr = SCREENS[sn];
    K.frame(scr.W - 12);
    for _, drawer in ipairs({ false, true }) do
        local tag = 'log14 ' .. sn .. (drawer and ' (pad open)' or '');
        Fl.cfg.log_stacks, Fl.cfg.log_combine_hits = 'side', false;
        -- A: the game's windows kept as on the phone
        local was = Fl.keep_now;
        Fl.keep_now = function () Fl.game_keep = STACKS.keep14(scr.W, scr.H); end
        STACKS.log14({ drawer = drawer });
        Fl.mem_rects = {};   -- (a piece's last place from another state: not this one's)
        local cm, g; for i = 1, 3 do MOCK.castpct = 0.46 + i * 0.001; cm, g = frame_float(scr, O); end
        Fl.keep_now = was;
        if (os.getenv('STK_DEBUG')) then local jr0 = Fl.frame_rects and Fl.frame_rects.job; io.stdout:write(tag, ' job ', jr0 and table.concat({ jr0[1], jr0[2], jr0[3], jr0[4] }, ',') or 'nil', ' base ', tostring(Fl.stack_base), ' cfoot ', tostring(Lg.side and Lg.side.cfoot), ' H ', tostring(Fl.H_full), '\n'); end
        local S = Lg.side;
        ok(S ~= nil, tag .. ': no stacks');
        if (S) then
            local D = Fl.drawer;
            local foot = (D and D.open) and D.y or (Fl.H_full - (Fl.land and 21 or 34) - 22);
            local jr = Lg.tray;
            local want = foot;
            if (jr and jr[1] < S.combat[1] + S.combat[3] + Lg.SIDE_GAP + 60 and jr[2] < foot and jr[2] + jr[4] > foot - 60) then want = jr[2] - 6; end
            if (not scr.land and Lg.grip) then want = math.min(want, Lg.grip[2] - 8); end   -- (upright: over the tab at the edge)
            local low = -1;
            for _, d in ipairs(Lg.drawn or {}) do if (d.stack == 'combat') then low = math.max(low, d.rect[2] + d.rect[4]); end end
            ok(math.abs(S.cfoot - want) <= 16, ('%s: the combat column\'s foot %d, the baseline %d (kept game windows lifted it?)'):format(tag, S.cfoot, want));
            if (low >= 0) then ok(math.abs(low - want) <= 16, ('%s: the combat rows end at %d, the baseline %d'):format(tag, low, want)); end
            ok(S.foot >= S.cfoot - 52 - 0.5 or (jr and S.foot <= jr[2]), ('%s: the chat column\'s foot %d far over the baseline %d'):format(tag, S.foot, S.cfoot));
            -- the cast bar: centred over the tray, directly above it
            local cr = Fl.frame_rects and Fl.frame_rects.cast;
            if (cr and jr) then
                -- (directly over the tray, or over the burst's nodules, the bottom bar, the pad handle or the capsule in its way)
                local under = jr[2] - (cr[2] + cr[4]) <= 12 + ((Fl.nodule_win and Fl.nodule_win[4] + 6) or 0);
                for _, r in ipairs({ Fl.frame_rects.home or false, Fl.pad_handle or false, Fl.capsule_rect or false }) do
                    if (r and r[1] < cr[1] + cr[3] and cr[1] < r[1] + r[3]) then
                        ok(not (r[2] < cr[2] + cr[4] and cr[2] < r[2] + r[4]), tag .. ': the cast bar over a control');
                        if (math.abs(r[2] - (cr[2] + cr[4]) - 6) <= 1) then under = true; end
                    end
                end
                ok(math.abs((cr[1] + cr[3] * 0.5) - (jr[1] + jr[3] * 0.5)) <= 2 and cr[2] + cr[4] <= jr[2] and under,
                    ('%s: the cast bar %d,%d %dx%d not centred over the tray %d,%d %dx%d (capsule %s, handle %s)'):format(tag, cr[1], cr[2], cr[3], cr[4], jr[1], jr[2], jr[3], jr[4], Fl.capsule_rect and table.concat(Fl.capsule_rect, ',') or '-', Fl.pad_handle and table.concat(Fl.pad_handle, ',') or '-'));
            end
            -- (fix2) no bottom bar now: the side pair, the tray and the cast bar never on each other
            local cur0 = Fl.cfg.menu_curated; Fl.cfg.menu_curated = true;
            for i = 1, 3 do MOCK.castpct = 0.45 + i * 0.001; frame_float(scr, O); end
            local sr, jr2, cr2 = Fl.side_rect, Fl.frame_rects and Fl.frame_rects.job, Fl.frame_rects and Fl.frame_rects.cast;
            local son = Fl.side_on();
            Fl.cfg.menu_curated = cur0;
            ok(son and (sr ~= nil or Fl.home_hidden), tag .. ': curated on and no side pair, nor a reason it yielded');
            jr, cr = jr2 or jr, cr2;
            if (sr and not Fl.home_hidden) then
                for nm, r in pairs({ tray = jr or false, cast = cr or false }) do
                    if (r) then ok(not over(sr, r), ('%s: the side pair %d,%d %dx%d over the %s %d,%d %dx%d'):format(tag, sr[1], sr[2], sr[3], sr[4], nm, r[1], r[2], r[3], r[4])); SIDE_N = (SIDE_N or 0) + 1; end
                end
            end
            -- (a cast bar over a kept game window waits, as everything of ours: only asked where it would be clear)
            local cw0 = math.min(200, scr.W - 16);
            local exp = jr and { jr[1] + jr[3] * 0.5 - cw0 * 0.5, jr[2] - 8 - 28, cw0, 28 } or nil;
            local blocked = false;
            if (exp) then for _, k in ipairs(STACKS.keep14(scr.W, scr.H)) do if (over(exp, k)) then blocked = true; end end end
            if (exp and not blocked) then ok(cr ~= nil, tag .. ': no cast bar (Aero V 46%)'); end
            -- the same without the kept windows (the fix2 lane drops the HUD keep-off): the rows drawn on the baseline
            STACKS.log14({ drawer = drawer }); Fl.mem_rects = {};
            for i = 1, 3 do MOCK.castpct = 0.47 + i * 0.001; cm, g = frame_float(scr, O); end
            local nk, lowk = 0, -1;
            for _, d in ipairs(Lg.drawn or {}) do if (d.stack == 'combat') then nk = nk + 1; lowk = math.max(lowk, d.rect[2] + d.rect[4]); end end
            if (Lg.side and Lg.side.combat[4] >= 60) then ok(nk >= 3 and math.abs(lowk - Lg.side.cfoot) < 0.5, ('%s (no kept windows): %d combat rows, ending at %d (baseline %d)'):format(tag, nk, lowk, Lg.side.cfoot)); end
            if (PICS and sn ~= 'cover_land') then pcall(save, ('stacks_%s_%s'):format(sn, drawer and 'pad' or 'nopad'), scr, cm, g); end
            -- D: the pad open, turned, the inner screen: nothing of ours above 35% from the bottom but the top pieces
            if (drawer and sn == 'inner_land') then
                local line = Fl.H_full * 0.65;
                local function low_ok(r, what) ok(r[2] >= line - 0.5, ('%s: %s at y %d, above 35%% from the bottom (%d)'):format(tag, what, r[2], line)); end
                for id, r in pairs(Fl.frame_rects or {}) do if (type(r) == 'table' and r[4] and not HUD_TOP[id] and r[2] + r[4] > Fl.H_full * 0.5) then low_ok(r, id); end end
                for _, d in ipairs(Lg.drawn or {}) do low_ok(d.rect, 'a ' .. (d.stack or 'chat') .. ' row'); end
                if (Lg.grip) then low_ok(Lg.grip, 'the chat tab'); end
                if (jr) then ok(jr[1] >= D.x + 2 * 56 and jr[1] + jr[3] <= D.x + D.w - 2 * 56 and jr[2] >= D.y, tag .. ': the tray not between the pad halves'); end
            end
        end
        -- C: the floats
        LF.clear();
        LF.push({ kind = 'limit', count = 4210 });
        LF.roe('roe', 'Vanquish Multiple Enemies I 50/200');
        LF.roe('roe', 'Deal 500+ Damage 26/200');
        frames(scr, 2); frames(scr, 1);
        local box = centre_box(scr);
        for _, r in ipairs(LF.rects) do ok(not over(r, box), ('%s: a float %d,%d %dx%d in the middle'):format(tag, r[1], r[2], r[3], r[4])); end
        local notes, newest = 0, nil;
        for _, d in ipairs(Lg.drawn or {}) do
            if (d.s and d.s.note) then
                notes = notes + 1;
                ok((d.stack or 'chat') == 'chat', tag .. ': a notice not on the chat side');
                if (newest == nil or d.rect[2] > newest[2]) then newest = d.rect; end
                ok(d.rect[4] <= 30, tag .. ': a notice more than one line');
            end
        end
        if (S and S.chat[4] >= 40) then ok(notes >= 1, ('%s: %d notices in the chat column'):format(tag, notes)); end
        if (newest and sn == 'inner_land') then
            local cx, cy = newest[1] + newest[3] * 0.5, newest[2] + newest[4] * 0.5;
            ok(not (cx > box[1] and cx < box[1] + box[3] and cy > box[2] and cy < box[2] + box[4]), ('%s: the newest notice enters in the middle (%d,%d)'):format(tag, cx, cy));
        end
        LF.clear();
        -- E: the target dead
        MOCK.mobs[210].hpp = 0; frames(scr, 2);
        ok(Fl.plate_rect == nil, tag .. ': a dead target (0 HP) still has its plate');
        MOCK.mobs[210].hpp = 46; MOCK.mobs[210].status = 3; frames(scr, 2);
        ok(Fl.plate_rect == nil, tag .. ': a dead target (status 3) still has its plate');
        MOCK.mobs[210].status = nil; frames(scr, 2);
        ok(Fl.plate_rect ~= nil, tag .. ': a living target lost its plate');
        MOCK.target_index = 0; frames(scr, 2);
        ok(Fl.plate_rect == nil, tag .. ': the target dropped, the plate stays');
        -- F: no status at all: no fold chip, nothing of the buffs
        local bw = MOCK.buffs; MOCK.buffs = {}; Fl.pins.buffs = { x = 20, y = 120 };
        frames(scr, 2);
        ok(Fl.frame_rects == nil or Fl.frame_rects.buffs == nil, tag .. ': the "<" chip alone with no status (pinned buffs)');
        Fl.pins.buffs = nil; frames(scr, 1);
        ok(Fl.frame_rects == nil or Fl.frame_rects.buffs == nil, tag .. ': the "<" chip alone with no status');
        MOCK.buffs = bw;
    end
end
-- B: one action's statuses one row; two packets two rows; hits never merged
do
    local scr = SCREENS.inner_land;
    K.frame(scr.W - 12);
    local pk, Ax, SID, MOB = STACKS.pkt, STACKS.Ax, STACKS.SID, STACKS.MOBID;
    local NAMES = { 'STR Boost', 'DEX Boost', 'VIT Boost', 'AGI Boost', 'INT Boost', 'MND Boost', 'CHR Boost' };
    local function sysn() local n, big = 0, nil; for _, x in ipairs(Lg.sys) do if (x.st) then n = n + 1; if ((x.n or 1) > 1) then big = x; end end end return n, big; end
    for _, mode in ipairs({ 'packets', 'text' }) do
        Fl.cfg.log_packets = (mode == 'packets');
        STACKS.log14();
        Lg.sys = {};
        local ts = {};
        for i = 1, 7 do ts[i] = { id = SID.Rinna, r = { { reaction = 8, animation = 0, message_id = (i == 1) and 230 or 266, damage = 80 + i } } }; end
        if (mode == 'packets') then Ax.feed(pk(SID.Kaito, 4, 479, ts)); end
        for i, nm in ipairs(NAMES) do
            local t = (i == 1) and ('Kaito casts Boost-STR. ' .. STACKS.ME .. ' gains the effect of ' .. nm .. '.') or (STACKS.ME .. ' gains the effect of ' .. nm .. '.');
            MOCK.clock = MOCK.clock + 0.02;
            Fl.add_line({ ch = 'battle', mode = 56, text = t }, STACKS.ME);
        end
        local n, big = sysn();
        ok(n == 1 and big and big.n == 7, ('B %s: seven statuses of one action, %d rows (want 1 of 7)'):format(mode, n));
        if (big) then ok(Lg.status_label(big.names) == 'All stats up', 'B ' .. mode .. ': the row says ' .. tostring(Lg.status_label(big.names))); end
        -- two actions of one status each: two rows
        Lg.sys = {};
        for k = 1, 2 do
            MOCK.clock = MOCK.clock + 0.05;
            if (mode == 'packets') then Ax.feed(pk(SID.Kaito, 4, 57, { { id = SID.Rinna, r = { { reaction = 8, animation = 0, message_id = 230, damage = 33 } } } })); end
            Fl.add_line({ ch = 'battle', mode = 56, text = 'Kaito casts Haste. ' .. STACKS.ME .. ' gains the effect of Haste.' }, STACKS.ME);
        end
        n = sysn();
        ok(n == 2, ('B %s: two actions of one status, %d rows (want 2)'):format(mode, n));
        frames(scr, 2);
    end
    -- with packets: two packets back to back whose lines are bare continuations still stay two rows
    Fl.cfg.log_packets = true;
    Lg.sys = {};
    for k = 1, 2 do
        MOCK.clock = MOCK.clock + 0.02;
        Ax.feed(pk(SID.Kaito, 4, 57, { { id = SID.Torvin, r = { { reaction = 8, animation = 0, message_id = 266, damage = 33 } } } }));
        Fl.add_line({ ch = 'battle', mode = 56, text = 'Torvin gains the effect of ' .. ((k == 1) and 'Haste' or 'Refresh') .. '.' }, STACKS.ME);
    end
    ok(sysn() == 2, ('B: two packets\' continuation lines merged (%d rows)'):format(sysn()));
    -- hits: a packet of three hits, three rows (never merged)
    Fl.combat = {}; Fl.cdedupe.rows = {};
    Ax.feed(pk(SID.Rinna, 1, 0, { { id = MOB, r = { { reaction = 8, animation = 0, message_id = 1, damage = 301 }, { reaction = 8, animation = 0, message_id = 1, damage = 288 }, { reaction = 8, animation = 0, message_id = 1, damage = 276 } } } }));
    local gs = Lg.groups(Fl, {}, {});
    ok(#Fl.combat == 3 and #gs == 3, ('B: a packet\'s three hits, %d rows %d groups (want 3, never merged)'):format(#Fl.combat, #gs));
    Lg.sys = {};
end
for _, sn in ipairs({ 'cover', 'inner', 'inner_land', 'cover_land' }) do
    local g = GEO[sn];
    if (g) then io.stdout:write(('  %-10s %dx%d  combat x %d w %d (top %d)  chat x %d w %d (top %d)  baseline %d\n'):format(sn, g.W, g.H, g.combat[1], g.combat[2], g.ctop, g.chat[1], g.chat[2], g.htop, g.foot)); end
end
Fl.bubbles, Fl.combat = {}, {}; Lg.clear();
io.stdout:write(('check_stacks: %d checks, %d failed\n'):format(checks, bad));
os.exit(bad == 0 and 0 or 1);
]==];
arg = { [0] = HERE .. '/run.lua', STAGE, (os.getenv('TMPDIR') or '/tmp') .. '/fullui_stacks' };
local chunk = assert(loadstring(src:sub(1, cut) .. body, '=run.lua+check_stacks'));
chunk();
