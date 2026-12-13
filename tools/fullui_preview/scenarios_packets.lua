-- scenarios_packets.lua (packets lane): the three things this lane sends, drawn in the four shapes.
--   Travel  "Warp from this Home Point": the destinations, the confirm card, the warp running; a Survival Guide.
--           By finger: a destination row, then Warp, and exactly the five packets of the home point sequence go out.
--   Merits  the Merits tab (in a Mog House, armed, away from one) and the Job Points tab.
--   Auction the Auction House's choices with packets on; Buy by name (search, chosen with a price, armed);
--           Sell (the list, the fee read, armed); and away from a counter.
-- run.lua's "packets page check" block calls this with T = { SCREENS, MOCK, REG, K, ERRORS, save, frame(press, keep, fn) }.
-- Recorded frames: <rec>/packets/<state>_<shape>.json. Returns the counts it checked.
return function (T)
    local MOCK, K, ERRORS = T.MOCK, T.K, T.ERRORS;
    local Page = require('xi_ui_page');
    local Tr = require('xi_pg_travel');
    local Pm = require('xi_pg_merits');
    local Au = require('xi_ui_auction');
    local Pk = require('xi_ui_aucpk');
    local AS = require('xi_auc_send');
    local W = require('xi_warp');
    local M = require('xi_merits');
    local S = require('xi_ui_send');
    local E = require('xi_ui_econ');
    local Theme = require('xi_ui_theme');
    local count = { states = 0, frames = 0, taps = 0, sent = 0 };

    -- the game's packet manager: what goes out is recorded, nothing else
    local SENT, INJ = {}, {};   -- (warps guard) INJ: incoming packets injected to our own client
    local keep_pm = rawget(AshitaCore, 'GetPacketManager');
    AshitaCore.GetPacketManager = function () return { AddOutgoingPacket = function (_, id, bytes)
        local t = {}; for i = 1, #bytes do t[i] = string.char(bytes[i]); end
        SENT[#SENT + 1] = { id = id, data = table.concat(t) };
    end, AddIncomingPacket = function (_, id, bytes) INJ[#INJ + 1] = id; end }; end;
    local function hex(s) return (s:gsub('.', function (c) return string.format('%02X', c:byte()); end)); end
    local function le(v, n) return S.le(v, n); end
    local function pkt(id, body) local size = math.ceil((#body + 4) / 4) * 4; body = body .. string.rep('\0', size - 4 - #body); return le(id + (size / 4) * 512, 2) .. '\0\0' .. body; end

    ---------------------------------------------------------------- the fake warp NPCs (as check_packets.lua)
    local function event(kind)
        W.on_packet('in', 0x00B, pkt(0x00B, string.rep('\0', 0x20)));   -- (any earlier menu closed)
        W.state = nil;
        local p = {}; for i = 1, 32 do p[i] = 0; end
        local function setbit(x) local b = math.floor(x / 8) + 1; p[b] = p[b] + 2 ^ (x % 8); end
        local function put(o, s) for i = 1, #s do p[o + i] = s:byte(i); end end
        local ev;
        if (kind == 'home') then
            W.sim = { names = { [303] = 'Home Point #3' }, me = 1024, ki = {} };
            for _, i in ipairs({ 31, 37, 0, 1, 2, 5, 8, 13, 19, 25, 65, 70 }) do setbit(32 + i); end
            setbit(24 * 8 + 3);
            put(20, le(184250, 4));
            ev = le(0x01000123, 4) .. string.char(unpack(p)) .. le(303, 2) .. le(243, 2) .. le(8701, 2) .. le(8, 2) .. le(243, 2) .. '\0\0';
        else
            W.sim = { names = { [77] = 'Survival Guide' }, me = 1024, ki = { ['Rhapsody in White'] = true } };
            for o = 0, 40 do setbit(96 + o); end
            put(8, le(9600, 4));
            put(6, le(0x3F, 2));
            ev = le(0x01000234, 4) .. string.char(unpack(p)) .. le(77, 2) .. le(230, 2) .. le(8500, 2) .. le(8, 2) .. le(230, 2) .. '\0\0';
        end
        W.on_packet('in', 0x034, pkt(0x034, ev));
        Tr.reset();
    end

    ---------------------------------------------------------------- merits: the server's lists, as read
    local function merits(mh)
        M.list, M.jps, M.jpi, M.check, M.broken, M.asked_jp = {}, {}, {}, nil, nil, true;
        local D = require('xi_merit_data');
        local lv = { 3, 5, 0, 1, 2, 0, 4, 5, 0, 1 };
        local k = 0;
        for c = 1, 4 do
            for _, r in ipairs(D.merits[c].list) do
                k = k + 1;
                local n = lv[(k - 1) % #lv + 1];
                M.list[r[1]] = { count = n, next = (n >= 5) and 0 or (n + 1) };
            end
        end
        M.pts = { merits = 7, limit = 41250 };
        M.sim = { mh = mh, job = 4 };
        M.jps[4] = {};
        for pt = 0, 9 do M.jps[4][pt] = { level = (pt * 3) % 20, next = (pt == 4) and 0 or ((pt * 3) % 20 + 1) }; end
        M.jpi[4] = { cp = 21000, jp = 118, spent = 1460 };
        Pm.tab, Pm.armed, Pm.msg = 1, nil, nil;
    end

    ---------------------------------------------------------------- the Auction House at a counter
    local function counter(at)
        AS.visit = at and { at = MOCK.clock - 5 } or nil;
        AS.result, AS.quote = { }, nil;
        Pk.sim = {
            names = { { id = 4112, name = 'Potion', low = 'potion', stack = 12 }, { id = 4113, name = 'Hi-Potion', low = 'hi-potion', stack = 12 },
                { id = 4114, name = 'Hi-Potion +1', low = 'hi-potion +1', stack = 12 }, { id = 4116, name = 'Hi-Potion +3', low = 'hi-potion +3', stack = 12 },
                { id = 4145, name = 'Elixir', low = 'elixir', stack = 1 }, { id = 4202, name = 'Daedalus Wing', low = 'daedalus wing', stack = 1 } },
            inv = { { slot = 3, id = 4096, name = 'Fire Crystal', count = 12, it = { Flags = 0, StackSize = 12 } },
                { slot = 5, id = 640, name = 'Copper Ore', count = 7, it = { Flags = 0, StackSize = 12 } },
                { slot = 9, id = 13014, name = 'Leaping Boots', count = 1, it = { Flags = 0, StackSize = 1 } },
                { slot = 12, id = 4112, name = 'Potion', count = 12, it = { Flags = 0, StackSize = 12 } } } };
        E.auc = { sales = {} };
        Pk.reset(); Pk.mode = nil; Pk.idx = nil;
        Au.mode = nil;
    end

    local function restore()
        AshitaCore.GetPacketManager = keep_pm;
        W.on_packet('in', 0x00B, pkt(0x00B, string.rep('\0', 0x20)));
        W.sim, W.state = nil, nil;
        M.sim, M.pts, M.list, M.jps, M.jpi = nil, nil, {}, {}, {};
        Pk.sim, AS.visit, AS.quote, AS.result = nil, nil, nil, {};
        Pk.reset(); Pk.mode = nil; Au.mode = nil; Au.last = nil;
        Tr.reset(); Theme.apply('dark');
        MOCK.clock = MOCK.clock + 10;
    end

    local ok_all, err_all = pcall(function ()
    for sname, scr in pairs(T.SCREENS) do
        local cur = '?';
        local function err(t) ERRORS[#ERRORS + 1] = 'packets ' .. cur .. ' ' .. sname .. ': ' .. t; end
        local last = {};
        local ctx = { pop_close = function () end, select = function () end };
        local function env_of()
            return { W = scr.W, H = scr.H, top = scr.sy + 8, foot = scr.H - scr.inset - 8, m = 8 + (scr.land and scr.side or 0), now = MOCK.clock,
                claim = function () end };
        end
        -- one frame of the page in front: 'travel' | 'merits' | 'auction'
        local page = 'travel';
        local function frame(press, keep_touch)
            ctx.now = MOCK.clock;
            local cmds, ok, e = T.frame(press, keep_touch, function (dl)
                K.frame(scr.W - 12);
                Tr.tick();
                local env = env_of();
                if (page == 'travel') then
                    K.spring_set('pg_travel', 1);
                    ctx.w = select(3, Page.rect(env, { id = 'travel' }));
                    local spec = Tr.spec(ctx);
                    local pg = Page.begin(dl, env, spec);
                    if (pg.ready) then imgui.SetCursorScreenPos({ pg.x, pg.y }); Tr.draw(ctx, pg.w, pg.h); end
                    Page.finish(dl, pg);
                    last.pg, last.spec = pg, spec;
                elseif (page == 'merits') then
                    local spec = Pm.spec(ctx);
                    local pg = Page.begin(dl, env, spec);
                    if (pg.ready) then Pm.draw(ctx, dl, pg); end
                    Pm.handle(ctx, pg);
                    Page.finish(dl, pg);
                    last.pg, last.spec = pg, spec;
                else
                    local m = env.m;
                    local aenv = { E = E, x = m, w = scr.W - 2 * m - 12, top = scr.sy + 8, bottom = scr.H - scr.inset - 8, now = MOCK.clock,
                        page = Page, hit = function () end, flog = function () end, material = function (d, px, py, pw, ph, pr) K.rect(d, px, py, pw, ph, K.C.bg2 or K.C.fill, pr); end, press = function () end, pick = function () end };
                    Au.draw(dl, aenv);
                    last.pg = { x0 = aenv.x, y0 = Au.last.rect[2], w0 = aenv.w, h0 = Au.last.rect[4] };
                end
            end);
            count.frames = count.frames + 1;
            if (not ok) then err('LUA ERROR ' .. tostring(e)); end
            last.cmds = cmds;
            return cmds;
        end
        local function frames(n) local c; for _ = 1, n do c = frame(); end return c; end
        local function texts() local t = {}; for _, c in ipairs(last.cmds or {}) do if (c[1] == 'text') then t[#t + 1] = tostring(c[5]); end end return '\n' .. table.concat(t, '\n') .. '\n'; end
        local function drawn(s) return texts():find(s, 1, true) ~= nil; end
        local shown = 0;
        local function want(s) if (not drawn(s)) then err('"' .. s .. '" not drawn'); if (shown < 3) then shown = shown + 1; io.stderr:write('[packets] drawn in ' .. cur .. ' ' .. sname .. ':' .. texts():gsub('\n', ' | ') .. '\n'); end end end
        local function begin(name, pg, theme)
            cur = name; page = pg;
            Theme.apply(theme or 'dark');
            K.scroll_reset('pg_travel'); K.scroll_reset('pg_merits1'); K.scroll_reset('pg_merits2');
            MOCK.clock = MOCK.clock + 10;
            AS.seen(MOCK.clock);
            frames(3);
            count.states = count.states + 1;
        end
        local function shot(name)
            AS.seen(MOCK.clock);
            local cmds = frames(1);
            local pg = last.pg;
            if (pg.x0 < 0 or pg.x0 + pg.w0 > scr.W or pg.y0 < scr.sy - 1 or pg.y0 + pg.h0 > scr.H - scr.inset + 0.5) then err(('the page %d,%d %dx%d leaves the safe band'):format(pg.x0, pg.y0, pg.w0, pg.h0)); end
            for _, c in ipairs(cmds) do
                if (c[1] == 'text' and (c[2][1] < pg.x0 - 0.5 or c[2][1] > pg.x0 + pg.w0)) then err('"' .. tostring(c[5]) .. '" drawn outside the page'); end
            end
            pcall(T.save, 'packets/' .. name .. '_' .. sname, scr, cmds, { travel = true, page = { pg.x0, pg.y0, pg.w0, pg.h0 } });
        end
        -- a travel row by finger
        local function row(key)
            local b = Tr.last and Tr.last.built;
            for _, sec in ipairs(b and b.secs or {}) do for _, r in ipairs(sec.rows) do if (r.key == key) then return r; end end end
            return nil;
        end
        local function tap_at(x, y) frame({ x, y }); frame(nil, true); count.taps = count.taps + 1; end

        ------------------------------------------------------------ Travel at a Home Point
        for _, th in ipairs({ { '', nil }, { '_light', 'light' } }) do
            event('home');
            begin('warp_home' .. th[1], 'travel', th[2]);
            want('WARP FROM THIS HOME POINT');
            want('Port Jeuno');
            shot('warp_home' .. th[1]);
        end
        -- by finger: Port Jeuno #1, then the card's Warp
        event('home');
        begin('warp_confirm', 'travel');
        local key;
        for _, s in ipairs(Tr.last.built.secs) do for _, r in ipairs(s.rows) do if (key == nil and tostring(r.key):find('^warp:Port Jeuno')) then key = r.key; end end end
        local r = key and row(key);
        if (r == nil or r._y == nil) then err('no Port Jeuno row');
        else
            local L = Tr.last;
            local n_before = #SENT;
            tap_at(L.x + L.w * 0.5, r._y + (r.h or 36) * 0.5);
            if (#SENT > n_before) then err('a destination tap sent a packet'); end
            frames(2);
            local c = row('warp:confirm');
            if (W.OFF) then   -- (r17k review) warps ship OFF: the rows grey with the reason, a tap opens no card and sends nothing
                if (c ~= nil) then err('warps are OFF but a confirm card opened'); end
                if (#SENT > n_before) then err('warps are OFF but a tap sent a packet'); end
                want('Warps are off (/fullui warps on)');
                shot('warp_off');
            elseif (c == nil) then err('no confirm card after the tap');
            else
                want('Warp to Port Jeuno');
                want('you have 184,250 gil');
                shot('warp_confirm');
                -- the card's Warp button
                local g = c.go_r;
                if (g == nil) then err('the card has no Warp button'); g = { 0, 0, 0, 0 }; end
                local bx, by = g[1] + g[3] * 0.5, g[2] + g[4] * 0.5;
                local n0 = #SENT;
                tap_at(bx, by);
                for _ = 1, 20 do MOCK.clock = MOCK.clock + 0.25; frame(); end
                if (#SENT - n0 ~= 3) then err(('Warp sent %d packets before the server\'s reply, not 3'):format(#SENT - n0)); end
                cur = 'warp_going';
                shot('warp_going');
                W.on_packet('in', 0x05C, pkt(0x05C, string.rep('\0', 0x20)));
                for _ = 1, 10 do MOCK.clock = MOCK.clock + 0.25; frame(); end
                if (#SENT - n0 ~= 5) then err(('the home point sequence was %d packets, not 5'):format(#SENT - n0));
                else
                    local ids = {}; for k = n0 + 1, #SENT do ids[#ids + 1] = ('%03X'):format(SENT[k].id); end
                    if (table.concat(ids, ' ') ~= '016 05B 114 05B 05B') then err('the sequence ' .. table.concat(ids, ' ')); end
                    if (hex(SENT[#SENT].data):sub(21, 24) ~= '2500') then err('the warp went to ' .. hex(SENT[#SENT].data):sub(21, 24) .. ', not Port Jeuno #1 (2500)'); end
                    count.sent = count.sent + (#SENT - n0);
                end
                -- one sequence a tap: nothing more goes out
                local n1 = #SENT;
                for _ = 1, 20 do MOCK.clock = MOCK.clock + 0.25; frame(); end
                if (#SENT ~= n1) then err('more packets after the sequence'); end
            end
        end
        ------------------------------------------------------------ (warps guard) a warp the server never answers
        -- (r17n) warps ship OFF (Onzozo: "let's not worry about the teleports"); the guard's states below run with the saved
        -- switch on (/fullui warps on), and it goes back off after them
        do local Flp = package.loaded['xi_ui_float']; if (Flp and Flp.cfg) then Flp.cfg.warps = true; end
           local okP, Pk = pcall(require, 'xi_ui_packets'); if (okP and Pk.warps_sync) then Pk.warps_sync(); end end
        event('home');
        begin('warp_stuck', 'travel');
        do
            local key2;
            for _, s_ in ipairs(Tr.last.built.secs) do for _, r_ in ipairs(s_.rows) do if (key2 == nil and tostring(r_.key):find('^warp:Port Jeuno')) then key2 = r_.key; end end end
            local r2 = key2 and row(key2);
            if (r2 and r2._y) then
                tap_at(Tr.last.x + Tr.last.w * 0.5, r2._y + (r2.h or 36) * 0.5);
                frames(2);
                local c2 = row('warp:confirm');
                local g2 = c2 and c2.go_r;
                if (g2) then
                    local n0, i0 = #SENT, #INJ;
                    tap_at(g2[1] + g2[3] * 0.5, g2[2] + g2[4] * 0.5);
                    for _ = 1, 40 do MOCK.clock = MOCK.clock + 0.25; frame(); end   -- no 0x05C: past W.TIMEOUT
                    local last = SENT[#SENT];
                    if (#SENT - n0 ~= 4 or not last or last.id ~= 0x05B or hex(last.data):sub(17, 24) ~= '00000040') then err(('a stuck warp: %d packets, the last not the cancel'):format(#SENT - n0)); end
                    if (#INJ - i0 ~= 4) then err(('a stuck warp freed the client with %d packets, not 4'):format(#INJ - i0)); end
                    want('Warp cancelled, menu released. Still stuck? Tap here');
                    shot('warp_stuck');
                    -- Release by hand: the row
                    local gr = row('warp:going');
                    if (gr == nil or gr._y == nil) then err('no Release row after a stuck warp');
                    else
                        local i1, n1 = #INJ, #SENT;
                        tap_at(Tr.last.x + Tr.last.w * 0.5, gr._y + gr.h * 0.5);
                        if (#INJ - i1 ~= 4 or #SENT ~= n1) then err(('Release by hand: %d injected, %d sent'):format(#INJ - i1, #SENT - n1)); end
                    end
                else err('no Warp button for the stuck warp'); end
            else err('no Port Jeuno row for the stuck warp'); end
        end
        ------------------------------------------------------------ a Survival Guide
        event('guide');
        begin('warp_guide', 'travel');
        want('WARP FROM THIS SURVIVAL GUIDE');
        shot('warp_guide');

        ------------------------------------------------------------ Merits
        W.on_packet('in', 0x00B, pkt(0x00B, string.rep('\0', 0x20)));
        merits(true);
        do local Flp = package.loaded['xi_ui_float']; if (Flp and Flp.cfg) then Flp.cfg.warps = nil; end
           local okP, Pk = pcall(require, 'xi_ui_packets'); if (okP and Pk.warps_sync) then Pk.warps_sync(); end end
        begin('merits', 'merits');
        want('7 merit points');
        want('Max HP');
        shot('merits');
        begin('merits_armed', 'merits');
        Pm.armed = { key = 'm64+', t = MOCK.clock };
        frames(1);
        want('Tap + again to raise');
        shot('merits_armed');
        merits(false);
        begin('merits_away', 'merits');
        want('Only in a Mog House');
        shot('merits_away');
        merits(true);
        Pm.tab = 2;
        begin('job_points', 'merits');
        want('118 job points');
        shot('job_points');
        Pm.tab = 1;

        ------------------------------------------------------------ the Auction House
        counter(true);
        begin('ah_choices', 'auction');
        want('Buy by name');
        shot('ah_choices');
        Au.mode = 'buy';
        begin('ah_buy_search', 'auction');
        Pk.query = 'potion';
        frames(1);
        want('Hi-Potion');
        shot('ah_buy_search');
        Pk.sel = Pk.sim.names[2]; Pk.price = 4800; Pk.single = false;
        begin('ah_buy_price', 'auction');
        want('Bid 4,800 gil (stack)');
        shot('ah_buy_price');
        Pk.armed = { key = 'bid4113k4800', t = MOCK.clock };
        begin('ah_buy_armed', 'auction');
        Pk.armed = { key = 'bid4113k4800', t = MOCK.clock };
        frames(1);
        want('Tap again to bid 4,800 gil');
        shot('ah_buy_armed');
        Pk.reset(); Au.mode = 'sell';
        begin('ah_sell_list', 'auction');
        want('Copper Ore x7');
        shot('ah_sell_list');
        Pk.sel = Pk.sim.inv[1]; Pk.price = 3800; Pk.single = false;
        AS.quote = { asked = MOCK.clock, at = MOCK.clock, inv = 3, id = 4096, single = false, price = 3800, fee = 77 };
        begin('ah_sell_fee', 'auction');
        AS.quote.at = MOCK.clock;
        frames(1);
        want('Fee 77 gil');
        want('Sell for 3,800 gil (stack)');
        shot('ah_sell_fee');
        -- (AH fix, Onzozo 2026-12-09 "I can set price but nothing happens") by finger, with iOS's lists off (this env has
        -- no nat, as on the phone): Set a price -> the pad -> its answer through the native bridge -> the fee asked at
        -- once -> the server's quote -> Sell twice -> one LotIn. Before the fix the price was never taken.
        do
            local Nat = require('xi_ui_native');
            local keep_nn = xi.ui.nat_number;
            local pads = {};
            xi.ui.nat_number = function (id) pads[#pads + 1] = id; return true; end;
            local function at_text(t)
                for _, c in ipairs(last.cmds or {}) do if (c[1] == 'text' and tostring(c[5]) == t) then return c[2][1] + 4, c[2][2] + 6; end end
                return nil;
            end
            local function tap_text(t)
                local tx, ty = at_text(t);
                if (tx == nil) then err('no "' .. t .. '" to tap'); return false; end
                tap_at(tx, ty); return true;
            end
            counter(true);
            Pk.sim.gil = 250000;
            Au.mode = 'sell';
            begin('ah_sell_finger', 'auction');
            Pk.sel = Pk.sim.inv[2];   -- Copper Ore x7: single only (fewer than a stack)
            frames(1);
            want('Set your price: the fee is asked next');
            local n0 = #SENT;
            MOCK.clock = MOCK.clock + 3;
            AS.seen(MOCK.clock);
            frames(1);
            if (tap_text('Set a price')) then
                if (pads[#pads] ~= 'aucpk_price') then err('Set a price did not open the pad'); end
                Nat.parse('aucpk_price\tnumber\t3800');   -- what the host's alert answers
                frames(2);
                want('3,800 gil');
                local ask = SENT[n0 + 1];
                if (#SENT ~= n0 + 1 or ask == nil or ask.id ~= 0x04E) then err(('the fee was not asked at once (%d sent)'):format(#SENT - n0));
                else
                    local h = hex(ask.data);
                    -- AskCommit 0x04, work 0, price 3800 (0x0ED8), inventory slot 5, Copper Ore 640 (0x0280), single 1
                    if (h:sub(9, 40) ~= '04000000D80E000005008002' .. '01000000') then err('AskCommit bytes ' .. h:sub(1, 40)); end
                end
                want('Asking the fee');
                -- another item's answer is not ours (AuctionHelper's check)
                AS.on_packet('in', 0x04C, pkt(0x04C, string.char(4, 0, 1, 0) .. le(99, 4) .. le(9, 2) .. le(13014, 2) .. le(1, 4) .. string.rep('\0', 0x2C)));
                if (AS.quote and AS.quote.fee) then err('a fee answer for another item was taken'); end
                AS.on_packet('in', 0x04C, pkt(0x04C, string.char(4, 0, 1, 0) .. le(77, 4) .. le(5, 2) .. le(640, 2) .. le(1, 4) .. string.rep('\0', 0x2C)));
                MOCK.clock = MOCK.clock + 3;   -- (the auction lane's burst window)
                AS.seen(MOCK.clock);
                frames(1);
                want('Fee 77 gil');
                shot('ah_sell_finger');
                if (tap_text('Sell for 3,800 gil')) then
                    frames(1);
                    want('Tap again to put it up');
                    tap_text('Tap again to put it up');
                    local lot = SENT[n0 + 2];
                    if (#SENT ~= n0 + 2 or lot == nil) then err(('Sell twice sent %d'):format(#SENT - n0));
                    elseif (hex(lot.data):sub(9, 40) ~= '0B000000D80E000005000000' .. '01000000') then err('LotIn bytes ' .. hex(lot.data):sub(1, 40)); end
                    AS.on_packet('in', 0x04C, pkt(0x04C, string.char(0x0B, 0, 1, 0) .. string.rep('\0', 0x4C)));
                    frames(1);
                    want('On sale for 3,800 gil');
                    shot('ah_sell_done');
                    count.sent = count.sent + 2;
                end
            end
            -- a bid by finger the same way: the pad's answer, then Bid twice
            counter(true);
            Pk.sim.gil = 250000;
            Au.mode = 'buy';
            begin('ah_buy_finger', 'auction');
            Pk.sel = Pk.sim.names[5];   -- Elixir, single only
            frames(1);
            want('Set your price, then tap Bid twice');
            n0 = #SENT;
            MOCK.clock = MOCK.clock + 3;
            AS.seen(MOCK.clock);
            frames(1);
            if (tap_text('Set a price')) then
                Nat.parse('aucpk_price\tnumber\t9000');
                frames(1);
                if (tap_text('Bid 9,000 gil')) then
                    frames(1);
                    tap_text('Tap again to bid 9,000 gil');
                    local b = SENT[n0 + 1];
                    if (#SENT ~= n0 + 1 or b == nil) then err(('Bid twice sent %d'):format(#SENT - n0));
                    elseif (hex(b.data):sub(9, 40) ~= '0E000000282300003110' .. '000001000000') then err('Bid bytes ' .. hex(b.data):sub(1, 40)); end
                    count.sent = count.sent + 1;
                end
            end
            -- more than you have: no Bid button
            Pk.sim.gil = 500;
            frames(1);
            want('You have 500 gil');
            xi.ui.nat_number = keep_nn;
        end
        counter(false);
        Au.mode = 'buy';
        begin('ah_away', 'auction');
        want('Open the Auction House at a counter first');
        shot('ah_away');
        Au.mode = nil;
    end
    end);
    restore();
    if (not ok_all) then error(err_all); end
    return count;
end
