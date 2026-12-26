--[[
  readout -- the box above the sticks, where the Target button was (XI on Anything, portrait).
  Nothing to press. Four lines, the same on every job:

      target name                         distance
      HP bar                              HP %
      open skillchain, what bursts on it  seconds left
      your last hit: what landed, burst / chain, the damage

  The last hit is your own spell, weapon skill, ranged attack or the skillchain it closed, kept for
  12 s, so the log need not be read. Drawn only when the app has the box (xi.panel.readout): on an
  older app this addon loads and does nothing.

  Commands: /readout          on / off
            /readout test     a made-up target and hit for 10 s (to see the box without a fight)
--]]

addon.name    = 'readout';
addon.author  = 'Lord Onzozo';
addon.version = '0.1-phone';
addon.desc    = 'The pad\'s target readout: target, distance, HP, the open skillchain and your last hit.';
addon.link    = '';

require('common');
local imgui = require('imgui');
local skin  = require('xi_skin');
local U     = require('xi_util');
local XA    = require('xi_actions');
local XC    = require('xi_chain');

local C, v2, rgba = skin.C, skin.v2, skin.rgba;
local TH = (function () local ok, t = pcall(require, 'xi_theme'); return ok and t or nil; end)();   -- jobskin: the skin's colours (crystal: as before)
local MT = (function () local ok, t = pcall(require, 'xi_matte'); return ok and type(t) == 'table' and t or nil; end)();   -- the Matte black pad's look
local HOST = xi ~= nil and xi.panel ~= nil and xi.panel.readout ~= nil;
-- (Full UI, round 7) iOS's look while Full UI is on with its iOS pad (the host's xi.ui.fullui_ios; an older host
-- has none: false): the host draws the card, this its text and bars in the system colours. Off: as ever.
local IOS_BROKEN = false;   -- (round 9) set when the iOS card threw once
local function ios_on()
    local f = xi and xi.ui and xi.ui.fullui_ios;
    if (f == nil) then return false; end
    local ok, on = pcall(f);
    return ok and on == true;
end
local IOS = { label = { 255, 255, 255 }, label2 = { 235, 235, 245 }, label3 = { 150, 150, 158 }, green = { 48, 209, 88 }, red = { 255, 69, 58 },
    orange = { 255, 159, 10 }, blue = { 100, 210, 255 }, track = { 72, 72, 74 }, sep = { 84, 84, 88 } };

local S = { on = true, shown = false, chains = XC.tracker(), hit = nil, test_till = 0 };
local KEEP = 12;   -- seconds a hit stays up

local DMG_MSG   = { [1] = true, [2] = true, [67] = true, [110] = true, [185] = true, [187] = true, [252] = true, [264] = true, [265] = true,
    [317] = true, [352] = true, [353] = true, [576] = true, [577] = true, [802] = true };
local BURST_MSG = { [252] = true, [265] = true, [268] = true, [271] = true, [274] = true, [275] = true, [379] = true };
local MISS_MSG  = { [15] = true, [31] = true, [63] = true, [188] = true, [354] = true };
local RESIST    = { [85] = true, [284] = true, [653] = true, [654] = true, [655] = true, [656] = true };
local EL_COLOR  = { Fire = { 255, 120, 90 }, Ice = { 150, 220, 255 }, Wind = { 140, 235, 150 }, Earth = { 225, 190, 110 },
    Thunder = { 215, 150, 255 }, Water = { 110, 160, 255 }, Light = { 255, 250, 205 }, Dark = { 170, 130, 215 } };

local function mm() return AshitaCore:GetMemoryManager(); end
local function ability_name(id)
    local ok, r = pcall(function () return AshitaCore:GetResourceManager():GetAbilityById(id); end);
    return (ok and r ~= nil and r.Name ~= nil and U.clean(r.Name[1])) or nil;
end
local function is_monster_id(id)
    local idx = U.entity_by_id(id);
    return idx ~= nil and U.is_monster(idx);
end
local function commas(n)
    local s = tostring(math.floor(n));
    local out = s:reverse():gsub('(%d%d%d)', '%1,'):reverse();
    return (out:gsub('^,', ''));
end

local function on_action(e)
    local me = U.my_id();
    if (me == nil or me == 0) then return; end
    local act = XA.parse(e);
    local now = os.clock();
    S.chains:on_action(act, now, is_monster_id);
    if (act.actor ~= me) then return; end
    local cat = act.category;
    if (cat ~= 2 and cat ~= 3 and cat ~= 4) then return; end   -- ranged attack, weapon skill, spell
    local name = (cat == 4 and U.spell_name(act.param)) or (cat == 3 and ability_name(act.param)) or (cat == 2 and 'Ranged attack') or nil;
    local total, n, burst, miss, resist, any = 0, 0, false, false, false, false;
    for _, t in ipairs(act.targets or {}) do
        local a = t.actions and t.actions[1] or nil;
        if (a ~= nil and is_monster_id(t.id)) then
            any = true;
            if (DMG_MSG[a.message]) then total = total + (a.param or 0); n = n + 1; end
            if (BURST_MSG[a.message]) then burst = true; end
            if (MISS_MSG[a.message]) then miss = true; end
            if (RESIST[a.message]) then resist = true; end
        end
    end
    if (not any or name == nil) then return; end
    local sc, sc_dmg = nil, 0;
    for _, l in ipairs(XC.landed(act)) do sc = l.sc; sc_dmg = sc_dmg + (l.add_param or 0); end
    if (n == 0 and not miss and not resist and not burst) then return; end   -- a buff, a cure, an enfeeble that landed: not a hit
    S.hit = { at = now, name = name, dmg = total, targets = n, burst = burst, miss = (n == 0 and miss), resist = (n == 0 and resist),
        sc = sc, sc_dmg = sc_dmg };
end

local function target()
    local now = os.clock();
    if (now < S.test_till) then return { id = -1, name = 'Locus Colibri', hpp = 78, monster = true, dist = 12.4 }; end
    local ok, t = pcall(U.target_info);
    if (not ok or t == nil) then return nil; end
    pcall(function ()
        local d2 = mm():GetEntity():GetDistance(t.index);
        if (d2 ~= nil and d2 >= 0) then t.dist = math.sqrt(d2); end
    end);
    return t;
end

-- (round 8) Full UI's iOS look: its own grouped card, only as tall as what it shows (one line with no target),
-- the system font (xi.panel.font): the name semibold, the numbers regular; an HP bar; the open chain and your
-- last hit on one line under it. Off (or an older host): draw() below as ever.
local function ifont(wt)
    if (not (xi and xi.panel and xi.panel.font)) then return nil; end
    local ok, f = pcall(xi.panel.font, wt);
    return ok and f or nil;
end
local function itw(f, size, str)
    if (f == nil or f.CalcTextSizeA == nil) then return skin.text_w(str); end
    -- (round 9) the font's measure: an ImVec2 (a userdata on the phone, a table elsewhere) or two numbers
    local ok, a = pcall(f.CalcTextSizeA, f, size, 1e9, 0, str);
    if (not ok) then return 0; end
    if (type(a) == 'number') then return a; end
    if (type(a) == 'table' or type(a) == 'userdata') then return tonumber(a.x or a[1]) or 0; end
    return 0;
end
local function itext(dl, f, size, x, y, c, str, alpha)
    local col = rgba(c[1], c[2], c[3], alpha or 255);
    if (f ~= nil) then dl:AddText(f, size, { math.floor(x + 0.5), math.floor(y + 0.5) }, col, str);
    else dl:AddText({ math.floor(x + 0.5), math.floor(y + 0.5) }, col, str); end
end
local function ifit(f, size, str, room)
    if (itw(f, size, str) <= room) then return str; end
    while (#str > 1 and itw(f, size, str .. '...') > room) do str = str:sub(1, -2); end
    return str .. '...';
end
-- (round 11) Full UI's combat ticker: Full UI's target plate shows the target's name and HP over the picture, so
-- the card here never repeats them. It holds what the plate does not: your own HP, MP and TP (three compact bars,
-- the numbers over them), and under them the open skillchain on your target (its name, what bursts on it in its
-- elements' colours, the seconds left) and your last hit (what landed and the damage). Nothing to say under the
-- bars: the card is the bars alone.
local function me_vitals(now)
    if (now < S.test_till) then return { hp = 1840, mp = 1712, tp = 640, hpp = 92, mpp = 81 }; end
    local ok, v = pcall(function ()
        local p = mm():GetParty();
        return { hp = p:GetMemberHP(0), mp = p:GetMemberMP(0), tp = p:GetMemberTP(0), hpp = p:GetMemberHPPercent(0), mpp = p:GetMemberMPPercent(0) };
    end);
    return ok and v or nil;
end
local function hp_rgb(f) if (f > 0.5) then return IOS.green; elseif (f > 0.25) then return { 255, 214, 10 }; end return IOS.red; end
local function draw_ios(dl, x, y, w, h, now)
    local fs, fr = ifont('semibold'), ifont('regular');
    local pad = 12;
    local t = target();
    local ch_ = nil;
    if (now < S.test_till) then ch_ = { sc = 'Fusion', till = S.test_till };
    elseif (t ~= nil) then ch_ = S.chains:active(t.id, now); end
    local hit = S.hit;
    if (now < S.test_till) then hit = { at = now, name = 'Black Halo', dmg = 31482, targets = 1, sc = 'Fusion', sc_dmg = 9120 }; end
    if (hit ~= nil and not (now - hit.at < KEEP and now >= hit.at)) then hit = nil; end
    local chain = ch_ ~= nil and (ch_.sc ~= nil or ch_.props ~= nil);
    local two = chain or hit ~= nil;
    local ch = math.min(h, two and 58 or 38);
    dl:AddRectFilled({ x, y }, { x + w, y + ch }, rgba(28, 28, 30, 255), 14);
    dl:AddLine({ x + 14, y + 0.5 }, { x + w - 14, y + 0.5 }, rgba(255, 255, 255, 26), 1);
    -- your HP, MP and TP: a caption, the number, a bar under them
    local v = me_vitals(now) or {};
    local cols = {
        { 'HP', v.hp or 0, (v.hpp or 0) / 100, hp_rgb((v.hpp or 0) / 100) },
        { 'MP', v.mp or 0, (v.mpp or 0) / 100, { 10, 132, 255 } },
        { 'TP', v.tp or 0, math.min(1, (v.tp or 0) / 1000), (v.tp or 0) >= 1000 and { 255, 214, 10 } or IOS.orange },
    };
    local gap = 10;
    local cw = (w - pad * 2 - gap * 2) / 3;
    for i, c in ipairs(cols) do
        local cx = x + pad + (i - 1) * (cw + gap);
        itext(dl, fs, 10, cx, y + 7, IOS.label3, c[1]);
        local num = tostring(c[2]);
        itext(dl, fs, 13, cx + cw - itw(fs, 13, num), y + 5, IOS.label, num);
        local by = y + 24;
        dl:AddRectFilled({ cx, by }, { cx + cw, by + 4 }, rgba(IOS.track[1], IOS.track[2], IOS.track[3], 255), 2);
        local f = math.max(0, math.min(1, c[3]));
        if (f > 0) then dl:AddRectFilled({ cx, by }, { cx + math.max(4, cw * f), by + 4 }, rgba(c[4][1], c[4][2], c[4][3], 255), 2); end
    end
    if (not two or ch < 52) then return; end
    dl:AddLine({ x + pad, y + 35 }, { x + w - pad, y + 35 }, rgba(IOS.sep[1], IOS.sep[2], IOS.sep[3], 120), 1);
    local ly = y + 40;
    local hw = 0;
    if (hit ~= nil) then   -- your last hit: its name (secondary) and its damage at the right
        local alpha = (now - hit.at > KEEP - 2) and math.floor(255 * (KEEP - (now - hit.at)) / 2) or 255;
        local hr = commas(hit.dmg);
        local hc = IOS.label;
        if (hit.miss) then hr, hc = 'miss', IOS.label3; elseif (hit.resist) then hr, hc = 'resisted', IOS.label3; end
        if ((hit.targets or 1) > 1) then hr = hr .. (' x%d'):format(hit.targets); end
        if (hit.burst) then hr = 'Burst ' .. hr; end
        hw = itw(fs, 13, hr);
        itext(dl, fs, 13, x + w - pad - hw, ly - 1, hit.burst and IOS.orange or hc, hr, alpha);
        local room = w - pad * 2 - hw - 8 - (chain and math.floor((w - pad * 2) * 0.5) or 0);
        if (room > 30) then
            local nm = ifit(fr, 12, hit.name or '', room);
            hw = hw + 6 + itw(fr, 12, nm);
            itext(dl, fr, 12, x + w - pad - hw, ly, IOS.label2, nm, alpha);
        end
    end
    if (chain) then   -- the open chain: its name and seconds in orange, a dot in each element that bursts on it
        local sc = ch_.sc or (ch_.props and ch_.props[1]) or 'Chain';
        local left = ('%ds'):format(math.max(0, math.ceil((ch_.till or now) - now)));
        local str = ifit(fs, 12, sc .. ' ' .. left, w - pad * 2 - hw - 40);
        itext(dl, fs, 12, x + pad, ly, IOS.orange, str);
        local bx = x + pad + itw(fs, 12, str) + 8;
        for _, el in ipairs((ch_.sc and XC.burst and XC.burst[ch_.sc]) or {}) do
            local c = EL_COLOR[el];
            if (c and bx + 8 < x + w - pad - hw - 6) then
                dl:AddCircleFilled({ bx + 3, ly + 7 }, 3.5, rgba(c[1], c[2], c[3], 255), 12);
                bx = bx + 10;
            end
        end
    end
end

local function draw(w, h)
    local ok, err = pcall(function ()
        local dl = imgui.GetWindowDrawList();
        local x, y = v2(imgui.GetCursorScreenPos());
        local now = os.clock();
        local lh = math.floor(h / 4);
        imgui.SetWindowFontScale(math.max(0.5, math.min(0.9, (lh - 2) / 16)));
        local fs = imgui.GetFontSize();
        local pad = 6;
        local th = TH and TH() or { well = { 6, 8, 28 }, well_rim = { 120, 136, 190 } };
        local ios = ios_on() and not IOS_BROKEN;
        if (ios) then   -- (round 8) its own card and fonts
            if (xi.panel.readout_card) then pcall(xi.panel.readout_card, true); end
            -- (round 9) fail safe: an error in the iOS card is logged once and the classic card is drawn for the rest of the session
            local iok, ierr = pcall(draw_ios, dl, x, y, w, h, now);
            if (iok) then
                imgui.SetCursorScreenPos({ x, y });
                imgui.Dummy({ w, 1 });
                return;
            end
            IOS_BROKEN = true;
            ios = false;
            if (xi.panel.readout_card) then pcall(xi.panel.readout_card, false); end
            local msg = 'readout: the iOS card failed, using the classic card: ' .. tostring(ierr);
            if (xi.log) then pcall(xi.log, msg); end
            print('[readout] ' .. msg);
        end
        if (MT ~= nil and MT.on()) then   -- the Matte black pad's painted window (xi_matte): the name, HP and its bar, nothing else
            local mok, merr = pcall(MT.target, dl, x, y, w, h, target());
            if (mok) then
                imgui.SetCursorScreenPos({ x, y });
                imgui.Dummy({ w, 1 });
                return;
            end
            MT = nil;
            print('[readout] the matte look failed, using the classic card: ' .. tostring(merr));
        end
        local fr = TH and TH.frame and TH.frame(skin) or nil;   -- a job's skin: its frame picture
        if (fr ~= nil) then
            TH.nine(dl, fr, x, y, w, h, 8);
        else
            dl:AddRectFilled({ x, y }, { x + w, y + h }, skin.with_alpha(th.well, 225), 6);
            dl:AddRect({ x, y }, { x + w, y + h }, skin.with_alpha(th.well_rim, 170), 6, 0, 1);
        end
        local function line(i) return y + (i - 1) * lh + math.floor((lh - fs) / 2); end
        local t = target();
        if (t == nil) then
            skin.text(dl, x + pad, line(1), ios and IOS.label3 or C.dim, 'No target');
        else
            local dist = t.dist and ('%.1f\''):format(t.dist) or '';
            local dc = (t.dist ~= nil and t.dist > 21) and { 255, 120, 100 } or { 130, 230, 150 };
            if (ios) then dc = (t.dist ~= nil and t.dist > 21) and IOS.red or IOS.label2; end
            skin.text_right(dl, x + w - pad, line(1), dc, dist);
            skin.text(dl, x + pad, line(1), ios and (t.monster and IOS.label or IOS.blue) or (t.monster and C.white or C.cyan), skin.fit(t.name, w - pad * 3 - skin.text_w(dist)));
            local pct = ('%d%%'):format(t.hpp or 0);
            local bw = w - pad * 3 - skin.text_w('100%');
            local by = y + lh + math.floor(lh / 2) - 3;
            local f = math.max(0, math.min(1, (t.hpp or 0) / 100));
            if (ios) then   -- iOS's progress bar: a grey capsule, the HP in red (green for a friend)
                dl:AddRectFilled({ x + pad, by }, { x + pad + bw, by + 6 }, skin.with_alpha(IOS.track, 255), 3);
                if (f > 0) then dl:AddRectFilled({ x + pad, by }, { x + pad + math.max(6, bw * f), by + 6 }, skin.with_alpha(t.monster and IOS.red or IOS.green, 255), 3); end
            else
            skin.strip(dl, x + pad, by, bw, 6, f, { 235, 96, 96 }, { 150, 40, 48 });
            end
            skin.text_right(dl, x + w - pad, line(2), ios and IOS.label2 or C.white, pct);
        end
        -- the open skillchain on the target (in the test: a made-up one)
        local ch = nil;
        if (now < S.test_till) then ch = { sc = 'Fusion', till = S.test_till };
        elseif (t ~= nil) then ch = S.chains:active(t.id, now); end
        if (ch ~= nil and (ch.sc ~= nil or ch.props ~= nil)) then
            local sc = ch.sc or (ch.props and ch.props[1]) or 'Chain';
            local left = ('%ds'):format(math.max(0, math.ceil((ch.till or now) - now)));
            skin.text_right(dl, x + w - pad, line(3), C.gold, left);
            skin.text(dl, x + pad, line(3), { 255, 170, 90 }, sc);
            local bx = x + pad + skin.text_w(sc) + 8;
            for _, el in ipairs((ch.sc and XC.burst[ch.sc]) or {}) do   -- what bursts on it, in its element's colour
                if (bx + skin.text_w(el) < x + w - pad - skin.text_w(left) - 6) then
                    skin.text(dl, bx, line(3), EL_COLOR[el] or C.white, el);
                    bx = bx + skin.text_w(el) + 6;
                end
            end
        end
        -- your last hit
        local hit = S.hit;
        if (now < S.test_till) then hit = { at = now, name = 'Black Halo', dmg = 31482, targets = 1, sc = 'Fusion', sc_dmg = 9120 }; end
        if (hit ~= nil and now - hit.at < KEEP and now >= hit.at) then
            if (ios) then dl:AddLine({ x + pad, y + lh * 3 }, { x + w - pad, y + lh * 3 }, rgba(IOS.sep[1], IOS.sep[2], IOS.sep[3], 160), 1);
            else dl:AddLine({ x + pad, y + lh * 3 }, { x + w - pad, y + lh * 3 }, rgba(90, 105, 160, 200), 1); end
            local alpha = (now - hit.at > KEEP - 2) and math.floor(255 * (KEEP - (now - hit.at)) / 2) or 255;
            local right, rc = commas(hit.dmg), C.gold;
            if (hit.miss) then right, rc = 'miss', C.dim; elseif (hit.resist) then right, rc = 'resisted', C.dim; end
            if ((hit.targets or 1) > 1) then right = right .. (' x%d'):format(hit.targets); end
            skin.text_right(dl, x + w - pad, line(4), rc, right, alpha);
            local tag, tc = nil, nil;
            if (hit.burst) then tag, tc = 'BURST', { 255, 215, 130 };
            elseif (hit.sc ~= nil) then tag, tc = hit.sc .. ((hit.sc_dmg or 0) > 0 and (' +' .. commas(hit.sc_dmg)) or ''), { 255, 170, 90 }; end
            local room = w - pad * 3 - skin.text_w(right);
            local name = skin.fit(hit.name, tag and math.floor(room * 0.55) or room);
            skin.text(dl, x + pad, line(4), C.white, name, alpha);
            if (tag ~= nil) then skin.text(dl, x + pad + skin.text_w(name) + 6, line(4), tc, skin.fit(tag, room - skin.text_w(name) - 6), alpha); end
        end
        imgui.SetCursorScreenPos({ x, y });
        imgui.Dummy({ w, 1 });
    end);
    if (not ok) then imgui.TextColored({ 1, 0.5, 0.4, 1 }, 'readout: ' .. tostring(err)); end
end

local function sync()
    if (not HOST) then return; end
    local want = S.on and (U.my_id() or 0) ~= 0;
    if (want and not S.shown) then S.shown = xi.panel.readout(draw) and true or false;
    elseif (not want and S.shown) then xi.panel.readout(nil); S.shown = false; end
end

ashita.events.register('d3d_present', 'readout_present', function () pcall(sync); end);
ashita.events.register('packet_in', 'readout_packet_in', function (e)
    if (e.id == 0x028) then pcall(on_action, e);
    elseif (e.id == 0x00A) then S.chains:clear(); S.hit = nil; end
end);
ashita.events.register('command', 'readout_command', function (e)
    local args = e.command:args();
    if (#args == 0 or args[1]:lower() ~= '/readout') then return; end
    e.blocked = true;
    local sub = args[2] and args[2]:lower() or '';
    if (sub == 'test') then S.test_till = os.clock() + 10; U.msg(addon.name, 'A made-up target and hit for 10 s.');
    else S.on = not S.on; U.msg(addon.name, S.on and 'on' or 'off'); end
    if (not HOST) then U.msg(addon.name, 'This app has no readout box yet (it comes with the next app build).'); end
end);
ashita.events.register('unload', 'readout_unload', function ()
    if (HOST and S.shown) then pcall(xi.panel.readout, nil); end
end);
