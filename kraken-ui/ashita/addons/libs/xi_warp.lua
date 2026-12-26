--[[ xi_warp.lua (packets lane): one tap warps from a Home Point, a Survival Guide or a Waypoint the player is talking to.

Onzozo approved (2026-12-08) warps "done the way Superwarp does it, with a confirm showing the cost". Only while the
player stands at that NPC with its menu really open: the game itself opened the event (the server's 0x034 to us, for an
NPC whose name and menu number say what it is), and nothing has closed it since. We never poke an NPC, never open a
menu anywhere else, never move the character; the packets are the ones the client sends when the player picks the
same destination in the game's own menu (Superwarp's recorded sequence), once per confirmed tap.

    local W = require('xi_warp')
    W.on_packet(dir, id, data, injected)   every packet_in ('in') / packet_out ('out')
    W.tick()                               every frame: a running warp's next step, timeouts
    W.event()                              the open warp menu: { kind, title, npc, zone, menu, ... } or nil
    W.places()                             its destinations: { name, d, ok, why, cost, here } sorted, a way home first
    W.go(place)                            the confirmed tap: runs the sequence; true or false + why
    W.state                                nil | { step, place, at, msg, done, failed }

Events (each checked in LandSandBoat s2c and Windower's fields.lua):
  in 0x034 EVENTNUM   0x04 UniqueNo u32 (NPC server id), 0x08 num[8] (32 bytes: the menu's parameters), 0x28 ActIndex
                      u16 (NPC index), 0x2A EventNum u16 (zone), 0x2C EventPara u16 (menu id), 0x2E Mode
  in 0x032 EVENT      the same without parameters (a warp menu always comes as 0x034, so 0x032 only closes ours)
  in 0x052 EVENTUCOFF 0x04 mode: 1 after every update (ignored), 0 / 2 the event is over
  in 0x00A / 0x00B    zone in / out
  out 0x05B mode 0 from the game itself (not ours): the player ended the menu; out 0x01A not ours: the player acted
  in 0x05C            the server's event update (the reply the sequence waits for after 0x114)

The menu's parameters (Superwarp's readings, each confirmed on the spot: the NPC we stand at must read as unlocked,
else the list is not trusted and nothing can be sent):
  home point  menus 8700-8704; unlocked bit 32 + index; gil i32 at byte 20; expansions: bits from byte 24
  guide       menus 8500 (8501 Thrifty Transit: free); unlocked bit 96 + offset; gil u32 at byte 8; tabs u16 at 6
  waypoint    menus 5000-5008, 10121: LISTED but not sent (W.WAYPOINTS_LIVE false) until the game's own packets for one
              are captured: Superwarp packs its option with Windower bit packing whose order we have not seen live.
--]]
local okG, G = pcall(require, 'xi_ui_game');
if (not okG) then G = nil; end
local S = require('xi_ui_send');
local D = require('xi_warp_data');

local W = { ev = nil, state = nil, WAYPOINTS_LIVE = false, flog = nil, sim = nil };
-- (r17k review) warps were OFF for want of Superwarp's reset(). (warps guard) Now written: W.reset() ends the server's
-- event with the client's own cancel (0x05B EndPara 0x40000000, mode 0: what the game sends when the player backs out,
-- atom0s XiPackets world/client/0x005B "PTR_CancelEvent") and gives the client back its control (incoming 0x052 mode 0,
-- 1, 2 | menu << 8, as Superwarp's general_release + release(menu); LSB s2c/0x052_eventucoff, XiPackets 0x0052). It runs
-- on every stop, timeout, refused step and player action mid-warp, and from the Travel page's "Release" after any
-- failure. W.OFF stays as the switch.
W.OFF = true;   -- (r17n) off by default: /fullui warps on (xi_ui_packets.warps_sync sets it from the saved switch)
W.OFF_WHY = 'Warps are off (/fullui warps on)';
W.TIMEOUT = 6;          -- seconds a step waits for the server before the warp gives up (the game's menu stays open)
W.EVENT_LIFE = 600;     -- an event older than this is not trusted
W.HOME_FEE = 1000;      -- a home point charges up to 1,000 gil (500 to a town, free inside one town)

local function now() return (G and G.now()) or os.clock(); end
local function note(s) if (W.flog) then pcall(W.flog, s); end end
local function u8(s, o) return s:byte(o + 1) or 0; end
local function u16(s, o) return u8(s, o) + u8(s, o + 1) * 256; end
local function u32(s, o) return u16(s, o) + u16(s, o + 2) * 65536; end
local function i32(s, o) local v = u32(s, o); return v >= 2147483648 and v - 4294967296 or v; end
function W.bit(s, x) return math.floor(u8(s, math.floor(x / 8)) / 2 ^ (x % 8)) % 2 == 1; end

W.KINDS = {
    home  = { title = 'Home Point', npc = 'Home Point', menus = function (m) return m >= 8700 and m <= 8704; end, data = D.homepoints },
    guide = { title = 'Survival Guide', npc = 'Survival Guide', menus = function (m) return m == 8500 or m == 8501; end, data = D.survivalguides },
    way   = { title = 'Waypoint', npc = 'Waypoint', menus = function (m) return (m >= 5000 and m <= 5008) or m == 10121; end, data = D.waypoints },
};

local function npc_name(idx)
    if (W.sim and W.sim.names) then return W.sim.names[idx]; end
    if (G and G.entity) then local ok, e = pcall(G.entity, idx); if (ok and e) then return e.name, e.dist; end end
    return nil;
end
local function my_index()
    if (W.sim) then return W.sim.me or 1; end
    local ok, v = pcall(function () return AshitaCore:GetMemoryManager():GetParty():GetMemberTargetIndex(0); end);
    return ok and tonumber(v) or nil;
end
local function has_ki(name)
    if (W.sim) then return W.sim.ki and W.sim.ki[name]; end
    if (not (G and G.key_items)) then return false; end
    local ok, list = pcall(G.key_items);
    for _, k in ipairs(ok and list or {}) do if (k.name == name) then return true; end end
    return false;
end

local reset;
local function close(why)
    if (W.ev) then note('warp: menu closed (' .. why .. ')'); end
    W.ev = nil;
    local st = W.state;
    if (st and not st.done and not st.failed) then
        -- a zone while warping is the warp working; anything else ends it
        if (why == 'zone' and st.final) then st.done = true; st.msg = 'Arrived';
        elseif (why == 'the player acted' and st.pending and not st.final) then reset('You moved on mid-warp');   -- (Superwarp: a poke mid-warp resets)
        else st.failed = true; st.msg = 'The menu closed'; end
    end
end

function W.on_packet(dir, id, data, injected)
    if (type(data) ~= 'string') then return; end
    if (dir == 'in') then
        if (id == 0x034 and #data >= 0x30) then
            local menu, idx = u16(data, 0x2C), u16(data, 0x28);
            local kind = nil;
            for k, K in pairs(W.KINDS) do if (K.menus(menu)) then kind = k; end end
            local nm, dist = npc_name(idx);
            if (kind and nm and nm:sub(1, #W.KINDS[kind].npc) == W.KINDS[kind].npc) then
                W.ev = { kind = kind, sid = u32(data, 4), idx = idx, zone = u16(data, 0x2A), menu = menu,
                    params = data:sub(9, 40), at = now(), name = nm, dist = dist };
                W.state = nil;
                note(('warp: %s menu %d open (npc %d %s, zone %d)'):format(kind, menu, idx, nm, W.ev.zone));
            elseif (W.ev) then close('another event');
            end
        elseif (id == 0x032 and W.ev) then close('another event');
        elseif (id == 0x052 and W.ev and u8(data, 4) % 16 ~= 1 and not (W.state and W.state.final)) then
            -- mode 1 (EventRecvPending) follows every update the event gets; 0 (standard control back) or 2 (cancel)
            -- mean the event is over (LandSandBoat GP_SERV_COMMAND_EVENTUCOFF_MODE; Superwarp watches 2)
            close('released');
        elseif (id == 0x05C and W.state and W.state.wait == 0x05C) then W.state.wait = nil; W.state.at = now();
        elseif (id == 0x00A or id == 0x00B) then close('zone');
        end
    elseif (dir == 'out' and W.ev and not injected and not S.ours()) then
        if (id == 0x05B and #data >= 0x14 and u16(data, 0x0E) == 0) then close('the game ended it');
        elseif (id == 0x01A) then close('the player acted');
        end
    end
end

function W.event()
    local e = W.ev;
    if (e == nil) then return nil; end
    if (now() - e.at > W.EVENT_LIFE) then W.ev = nil; return nil; end
    local K = W.KINDS[e.kind];
    return { kind = e.kind, title = K.title, npc = e.name, zone = e.zone, menu = e.menu,
        thrifty = (e.kind == 'guide' and e.menu == 8501) };
end

local function fmt(n)
    local s = tostring(math.floor(n or 0));
    while true do local r, k = s:gsub('^(%d+)(%d%d%d)', '%1,%2'); s = r; if (k == 0) then break; end end
    return s;
end
W.fmt = fmt;

-- the money this menu says the player has, and the fee
local function purse(e)
    local p = e.params;
    if (e.kind == 'home') then return { gil = i32(p, 20) }; end
    if (e.kind == 'guide') then return { gil = u32(p, 8), tabs = u16(p, 6) }; end
    return { ku = u16(p, 2) };
end

local function unlocked(e, d)
    if (e.kind == 'home') then return W.bit(e.params, 32 + d.index); end
    if (d.offset ~= nil) then return W.bit(e.params, (e.kind == 'guide' and 96 or 32) + d.offset); end
    if (d.invoffset ~= nil) then return not W.bit(e.params, 32 + d.invoffset); end
    return false;
end

-- the list, each with why it can not be used now (nil: it can)
function W.places()
    local e = W.ev;
    if (e == nil) then return {}, 'No warp menu is open'; end
    local K = W.KINDS[e.kind];
    local p = purse(e);
    local out, here_ok, here_seen = {}, false, false;
    local rhap = has_ki('Rhapsody in White');
    for _, d in ipairs(K.data) do
        local ok = unlocked(e, d);
        local here = (d.zone == e.zone) and (e.kind ~= 'home' or d.npc == e.idx or d.npc == nil);
        if (here) then here_seen = true; if (ok) then here_ok = true; end end
        if (ok) then
            local row = { name = d.name, d = d, here = here };
            if (e.kind == 'home') then
                row.cost, row.fee = 'Up to 1,000 gil', W.HOME_FEE;
                if (d.expac and d.expac > 0 and not W.bit(e.params, 24 * 8 + d.expac)) then row.why = 'Needs its expansion'; end
                if (p.gil < W.HOME_FEE) then row.why = row.why or 'Not enough gil'; end
            elseif (e.kind == 'guide') then
                local fee = (e.menu == 8501) and 0 or (rhap and 200 or 1000);
                row.fee = fee;
                row.cost = (fee == 0) and 'Free (Thrifty Transit)' or (fmt(fee) .. ' gil');
                if (p.gil < fee) then row.why = 'Not enough gil'; end
            else
                row.cost = 'Kinetic units';
                row.why = W.WAYPOINTS_LIVE and nil or 'Use the game\'s menu for waypoints';
            end
            if (d.zone == e.zone) then row.why = row.why or 'You are in this area: use the game\'s menu'; end
            out[#out + 1] = row;
        end
    end
    table.sort(out, function (a, b)
        if ((a.why == nil) ~= (b.why == nil)) then return a.why == nil; end
        return a.name < b.name;
    end);
    -- the check on our reading: where we stand must be unlocked (you are touching it)
    if (here_seen and not here_ok) then return {}, 'The unlocked list did not read right here; use the game\'s menu', p; end
    if (#out == 0) then return {}, 'No destinations unlocked yet', p; end
    return out, nil, p;
end

------------------------------------------------------------------------------- the sequence
local function eventend(e, option, extra, mode)
    return S.le(e.sid, 4) .. S.le(option, 2) .. S.le(extra, 2) .. S.le(e.idx, 2) .. S.le(mode, 2) .. S.le(e.zone, 2) .. S.le(e.menu, 2);
end

-- the client's own steps for one destination (Superwarp's recording): { id, body, delay before, wait after, final }
local function steps(e, d, me)
    local menu_opt, pick_opt = 8, 2;            -- home point: "warp" page 8, then destination option 2
    if (e.kind == 'guide') then menu_opt, pick_opt = 7, 1; end   -- guide: page 7, option 1 (gil)
    return {
        { id = 0x016, body = S.le(me, 2) .. '\0\0', delay = 0.4, what = 'update request' },
        { id = 0x05B, body = eventend(e, menu_opt, 0, 1), delay = 0.5, what = 'menu page' },
        { id = 0x114, body = '', delay = 0.4, wait = 0x05C, what = 'map request' },
        { id = 0x05B, body = eventend(e, pick_opt, d.index, 1), delay = 0.2, what = 'destination' },
        { id = 0x05B, body = eventend(e, pick_opt, d.index, 0), delay = 0.5, final = true, what = 'warp' },
    };
end
W.steps = steps;

function W.go(place)
    if (W.OFF) then return false, W.OFF_WHY; end
    local e = W.ev;
    if (e == nil) then return false, 'No warp menu is open'; end
    if (W.state and not W.state.done and not W.state.failed) then return false, 'A warp is already going'; end
    if (place == nil or place.why) then return false, (place and place.why) or 'Nothing chosen'; end
    -- the place again, from the live menu (the list may have changed under the finger)
    local list, err = W.places();
    local live = nil;
    for _, r in ipairs(list) do if (r.d == place.d) then live = r; end end
    if (err or live == nil or live.why) then return false, err or (live and live.why) or 'No longer on the list'; end
    if (e.kind == 'way' and not W.WAYPOINTS_LIVE) then return false, 'Waypoints are not on yet'; end
    if (e.dist and e.dist > 6) then return false, 'Too far from the ' .. W.KINDS[e.kind].title; end
    local me = my_index();
    if (me == nil or me <= 0) then return false, 'Could not read your own index'; end
    W.state = { list = steps(e, live.d, me), i = 1, at = now(), place = live, msg = 'Warping to ' .. live.name,
        ev = { sid = e.sid, idx = e.idx, zone = e.zone, menu = e.menu } };   -- (warps guard) kept for a reset after the menu record closes
    note(('warp: go %s %s (index %d, %s)'):format(e.kind, live.name, live.d.index, live.cost or ''));
    return true;
end

-- (warps guard) the client's own release of the client: 0x052 mode 0 (control back), 1 (not waiting), 2 | menu << 8
-- (that event over), 1 again, as Superwarp's general_release + release(menu)
local function release_client(menu)
    local ok = S.release('warp', 0x052, S.le(0, 4));
    ok = S.release('warp', 0x052, S.le(1, 4)) and ok;
    if (menu) then ok = S.release('warp', 0x052, S.le(2 + menu * 256, 4)) and ok; ok = S.release('warp', 0x052, S.le(1, 4)) and ok; end
    return ok;
end

-- (warps guard) undo a warp that stopped half way: once any update step reached the server (st.pending), its event is
-- still open there: send the game's own cancel for it, then free the client. After the last step (the server already
-- ended its event) only the client is freed. Never more than once a warp (st.reset).
reset = function (why)
    local st = W.state;
    if (st == nil or st.reset) then return false; end
    st.reset = true;
    st.failed, st.msg = true, why or 'Stopped';
    local e = st.ev;
    local sent = false;
    if (e and st.pending and not st.final) then
        sent = S.send('warp', 0x05B, eventend(e, 0, 0x4000, 0));
        st.cancel_sent = sent;
        st.cancel_tries, st.cancel_at = 1, now();   -- refused (the shared gap): W.tick tries again, 3 times in all
        note(('warp: reset (%s): cancel 0x05B %s'):format(why or '', sent and 'sent' or 'REFUSED'));
    end
    st.msg = why or 'Stopped';   -- (the Travel row's second line says what was undone)
    -- (r17l review) the client is freed only once the server's event is ended too (or it needs no cancel): a client freed
    -- while the server still holds its event would be stuck the other way. A refused cancel waits for W.tick's retries;
    -- if they all fail the game's own menu stays open, so the player backs out of it as always (its own cancel).
    if (e and st.pending and not st.final and not sent) then st.release_wait = true; return true; end
    local freed = release_client(e and e.menu);
    note(('warp: reset (%s): client released %s'):format(why or '', freed and 'ok' or 'FAILED'));
    st.released = freed;
    return true;
end
W.reset = function (why) return reset(why); end

function W.cancel()
    -- before the last step: stop sending, end the server's event if a step reached it, free the client
    local st = W.state;
    if (st and not st.done and not st.failed and not st.final) then
        note('warp: stopped by the player');
        if (st.pending) then reset('Stopped'); else st.failed, st.msg = true, 'Stopped'; end
    end
end

-- (warps guard) the Travel page's "Release" after a failure, or `/fullui warp release`: free the client from a warp of
-- ours that stopped, whatever state it was left in (a second release does no harm: 0x052 only clears flags)
function W.release()
    local st = W.state;
    if (st == nil) then return false, 'No warp of ours to release'; end
    if (st.done) then return false, 'The warp arrived'; end
    if (not st.failed) then return false, 'A warp is going; stop it first'; end
    if (st.ev and st.pending and not st.final and not st.cancel_sent) then
        st.cancel_sent = S.send('warp', 0x05B, eventend(st.ev, 0, 0x4000, 0));
        -- (r17l review) never free the client while the server still holds the event: the game's menu stays for the player
        if (not st.cancel_sent) then note('warp: release by hand: the cancel was refused; menu left open'); return false, 'Could not cancel (packets off?): back out of the game\'s menu'; end
    end
    local ok = release_client(st.ev and st.ev.menu);
    note('warp: release by hand ' .. (ok and 'ok' or 'FAILED'));
    st.released = ok;
    return ok;
end

-- (r17l review) Full UI switched off or the addon reloaded mid-warp (fullui.lua disable): undo what went out, now; W.tick
-- stops with it, so a cancel the gap refuses is not retried and the game's menu is left open for the player instead
function W.stop_all(why)
    local st = W.state;
    if (st == nil or st.done or st.failed) then return false; end
    if (st.final) then return false; end   -- (the warp itself went out: the zone change comes from the server)
    note('warp: stopped (' .. tostring(why) .. ')');
    if (st.pending) then return reset(why or 'Stopped'); end
    st.failed, st.msg = true, why or 'Stopped';
    return true;
end

function W.tick()
    local st = W.state;
    -- (warps guard) a cancel the sender refused (another lane's packet within the shared gap): again, 3 tries in all
    if (st and st.reset and st.pending and not st.final and not st.cancel_sent and (st.cancel_tries or 0) < 3 and now() - (st.cancel_at or 0) > 0.6) then
        st.cancel_tries, st.cancel_at = (st.cancel_tries or 0) + 1, now();
        st.cancel_sent = S.send('warp', 0x05B, eventend(st.ev, 0, 0x4000, 0));
        note('warp: cancel again ' .. (st.cancel_sent and 'sent' or 'REFUSED'));
        if (st.cancel_sent and st.release_wait) then
            st.release_wait = nil;
            st.released = release_client(st.ev and st.ev.menu);
            note('warp: client released after the cancel ' .. (st.released and 'ok' or 'FAILED'));
        elseif (not st.cancel_sent and st.cancel_tries >= 3) then
            st.release_wait = nil;
            st.msg = 'Not cancelled: back out of the game\'s menu';
            note('warp: cancel refused 3 times; the game\'s menu is left open for the player');
        end
    end
    if (st == nil or st.done or st.failed) then return; end
    local t = now();
    if (st.wait) then
        if (t - st.at > W.TIMEOUT) then note('warp: timed out waiting for 0x05C'); reset('The game did not answer'); end
        return;
    end
    if (st.final) then
        if (t - st.at > W.TIMEOUT * 2) then note('warp: no zone after the last step'); reset('No zone change'); end
        return;
    end
    local step = st.list[st.i];
    if (step == nil) then return; end
    if (t - st.at < (step.delay or 0)) then return; end
    if (W.ev == nil) then st.failed, st.msg = true, 'The menu closed'; return; end
    local ok, why = S.send('warp', step.id, step.body);
    if (not ok) then note('warp: step ' .. step.what .. ' refused: ' .. tostring(why)); reset('Not sent: ' .. tostring(why)); return; end
    if (step.id == 0x05B) then st.pending = true; end   -- the server's event now has an update from us
    st.i, st.at = st.i + 1, t;
    if (step.wait) then st.wait = step.wait; end
    if (step.final) then st.final = true; st.msg = 'Warping to ' .. st.place.name .. '…'; end
end

return W;
