-- check_r17f2.lua (r17f2 chat / pad / pins / names): run.lua's "r17f2 check" block. What Onzozo asked after r17f, each
-- as a check that fails on the r17f1 code:
--   wall     the pulled-out Communication | Combat | System panel on the screen's left wall (the right wall with
--            Controls on the left), in all four shapes
--   comm     a chat line (party) is listed in Communication; a tap on it types a reply on its channel ("/p ")
--   pad      the pad's drawer put away by default (drawer_open false); a small handle beside the band's capsule; a tap
--            on it opens the drawer, a second puts it away
--   pins     no pin glyph in a page's header (every page a pin can hold) nor in the log panel's head
--   names    the game's /names off with Full UI on and the Layout switch on; /names on with the switch off, with Full
--            UI off, and at a session that starts with Full UI off after we hid them; the Layout row exists
-- Returns the summary line; failures go to ERRORS (run.lua's).
return function (E)
    local frame_float, SCREENS, SC, MOCK, REG, K, F = E.frame_float, E.SCREENS, E.SC, E.MOCK, E.REG, E.K, E.F;
    local Fl = require('xi_ui_float');
    local Lg = Fl.Log;
    local n = { wall = 0, comm = 0, pad = 0, pins = 0, names = 0 };
    local function err(t) ERRORS[#ERRORS + 1] = 'r17f2: ' .. t; end
    local base_sc;
    for _, sc in ipairs(SC(MOCK, F, REG, K)) do if (sc.name == 'v7/idle_buffs') then base_sc = sc; end end
    local function since(n0) local o = {}; for k = n0 + 1, #REG.cmds do o[#o + 1] = REG.cmds[k]; end return o; end
    local function setup(scr)
        if (base_sc) then base_sc.setup(scr); end
        K.frame(scr.W - 12);
        Fl.pop = nil; Fl.bubbles = {}; Fl.combat = {}; Fl.combat_out = false; Fl.cfg.combat_pin = false; Fl.cfg.left = false;
        Fl.cfg.drawer_open = false; Fl.cfg.pad = 'drawer';
        if (Lg) then Lg.clear(); Lg.find = nil; end
    end
    local function frames(scr, o, k) local c; for _ = 1, k or 3 do c = frame_float(scr, o); end return c; end
    local function tap(scr, o, x, y)
        local n0 = #REG.cmds;
        frame_float(scr, { name = o.name, drawer_model = true, press = { x, y } });
        frame_float(scr, { name = o.name, drawer_model = true, keep_touch = true });
        frame_float(scr, { name = o.name, drawer_model = true, keep_touch = true });
        return since(n0);
    end
    if (Lg == nil) then err('xi_ui_log did not load'); end

    -- ---------------------------------------------------------------- wall + comm, in every shape
    for sname, scr in pairs(SCREENS) do
        for _, lefty in ipairs({ false, true }) do
            setup(scr);
            Fl.cfg.left = lefty;
            Fl.add_line({ ch = 'party', mode = 13, who = 'Garm', text = 'pull to camp' }, 'Rinna');
            Fl.add_line({ ch = 'battle', mode = 20, text = 'Rinna hits the Apex Toad for 312 points of damage.' }, 'Rinna');
            Fl.combat_out = true; Fl.combat_out_t = MOCK.clock;
            local o = { name = 'r17f2/split', drawer_model = true };
            frames(scr, o, 3);
            local r = Lg and Lg.split_rect;
            local tag = sname .. (lefty and ' (Controls on the left)' or '');
            if (r == nil) then err(tag .. ': the log panel did not open');
            else
                if (not lefty and r[1] ~= 0) then err(('%s: the log panel at x %d, not on the left wall'):format(tag, r[1]));
                elseif (lefty and math.abs(r[1] + r[3] - scr.W) > 0.5) then err(('%s: the log panel ends at %d, not on the right wall %d'):format(tag, r[1] + r[3], scr.W));
                else n.wall = n.wall + 1; end
                -- Communication: the party line listed, a tap replies on /p
                local col = Lg.split_cols and Lg.split_cols[1];
                if (col == nil or col.title ~= 'Communication') then err(tag .. ': no Communication column');
                elseif ((col.rows or 0) < 1) then err(tag .. ': Communication lists no chat line');
                elseif (not lefty) then
                    local cr = col.rect;
                    local t0 = REG.typed;
                    local cmds = tap(scr, o, cr[1] + 20, cr[2] + 8);
                    local pre;
                    for _, c in ipairs(cmds) do local si = tostring(c):match('^set_input:(.*)$'); if (si) then pre = si; end end
                    if (REG.typed == t0) then err(tag .. ': a tap on a Communication line asked for no keyboard');
                    elseif (pre ~= nil and pre ~= '/p ') then err(tag .. ': a tap on a party line typed "' .. pre .. '", not "/p "');
                    else n.comm = n.comm + 1; end
                else n.comm = n.comm + 1; end
            end
            Fl.combat_out = false; Fl.cfg.left = false;
        end
    end

    -- ---------------------------------------------------------------- the pad's drawer behind its handle
    if (Fl.cfg.pad_v ~= 2) then err('no pad_v 2 default (a saved file would not put the drawer away once)'); end
    for sname, scr in pairs(SCREENS) do
        setup(scr);
        local o = { name = 'r17f2/pad', drawer_model = true };
        frames(scr, o, 3);
        if (Fl.drawer == nil) then err(sname .. ': no drawer model');
        elseif (Fl.drawer.open) then err(sname .. ': the pad drawer open by default');
        else
            local h = Fl.pad_handle;
            if (h == nil) then err(sname .. ': no pad handle');
            else
                tap(scr, o, h[1] + h[3] * 0.5, h[2] + h[4] * 0.5);
                frames(scr, o, 2);
                if (Fl.cfg.drawer_open ~= true or not (Fl.drawer and Fl.drawer.open)) then err(sname .. ': a tap on the pad handle did not open the drawer');
                else
                    local h2 = Fl.pad_handle;
                    if (h2 == nil) then err(sname .. ': no pad handle with the drawer open');
                    else
                        tap(scr, o, h2[1] + h2[3] * 0.5, h2[2] + h2[4] * 0.5);
                        frames(scr, o, 2);
                        if (Fl.cfg.drawer_open ~= false) then err(sname .. ': a second tap on the handle did not put the drawer away');
                        else n.pad = n.pad + 1; end
                    end
                end
            end
        end
        Fl.cfg.drawer_open = false;
    end

    -- ---------------------------------------------------------------- no pin glyph in page headers
    do
        local orig = K.glyph;
        local pins = {};
        K.glyph = function (dl, name, x, y, ...) if (name == 'pin') then pins[#pins + 1] = { x, y }; end return orig(dl, name, x, y, ...); end
        local ok, e = pcall(function ()
            local pages = { 'Menu', 'Bags', 'Chat', 'Party', 'Status', 'Targets', 'Magic', 'Abilities', 'Actions', 'Trusts', 'Equipment', 'Map', 'Layout' };
            for sname, scr in pairs(SCREENS) do
                for _, p in ipairs(pages) do
                    setup(scr);
                    Fl.open(p, Fl.ctx or F.ctx);
                    pins = {};
                    frames(scr, { name = 'r17f2/pins', drawer_model = true }, 2);
                    local hd = Fl.pop_head;
                    if (Fl.pop == p and hd) then
                        local bad = false;
                        for _, q in ipairs(pins) do
                            if (q[1] >= hd[1] and q[1] <= hd[1] + hd[3] and q[2] >= hd[2] and q[2] <= hd[2] + hd[4]) then bad = true; end
                        end
                        if (bad) then err(('%s: a pin glyph in the %s page\'s header'):format(sname, p)); else n.pins = n.pins + 1; end
                    end
                    Fl.pop = nil;
                end
                -- the log panel's head
                setup(scr);
                Fl.combat_out = true; Fl.combat_out_t = MOCK.clock;
                pins = {};
                frames(scr, { name = 'r17f2/pins_log', drawer_model = true }, 2);
                local r = Lg and Lg.split_rect;
                if (r) then
                    local bad = false;
                    for _, q in ipairs(pins) do if (q[2] >= r[2] and q[2] <= r[2] + 36 and q[1] >= r[1] and q[1] <= r[1] + r[3]) then bad = true; end end
                    if (bad) then err(sname .. ': a pin glyph in the log panel\'s head'); else n.pins = n.pins + 1; end
                end
                Fl.combat_out = false;
            end
        end);
        K.glyph = orig;
        if (not ok) then err('pins: ' .. tostring(e)); end
    end

    -- ---------------------------------------------------------------- names over heads
    do
        local keep_sent, keep_ours, keep_hide = Fl.names_sent, Fl.cfg.names_ours, Fl.cfg.hide_names;
        local function run(ui_on)
            local n0 = #REG.cmds;
            local r = Fl.names_sync(ui_on, function () return true; end);
            local got = since(n0);
            return r, got[#got];
        end
        if (Fl.names_sync == nil) then err('no names_sync');
        else
            if (Fl.cfg.hide_names ~= true) then err('Hide names over heads not on by default'); end
            Fl.names_sent, Fl.cfg.names_ours, Fl.cfg.hide_names = false, false, true;
            local _, c = run(true);
            if (c ~= '/names off') then err('Full UI on, the switch on: sent ' .. tostring(c) .. ', not /names off'); else n.names = n.names + 1; end
            _, c = run(true);
            if (c ~= nil) then err('/names sent again every time (' .. tostring(c) .. ')'); else n.names = n.names + 1; end
            Fl.cfg.hide_names = false;
            _, c = run(true);
            if (c ~= '/names on') then err('the switch off: sent ' .. tostring(c) .. ', not /names on'); else n.names = n.names + 1; end
            Fl.cfg.hide_names = true;
            _, c = run(true);
            if (c ~= '/names off') then err('the switch on again: sent ' .. tostring(c)); else n.names = n.names + 1; end
            _, c = run(false);
            if (c ~= '/names on') then err('Full UI off: sent ' .. tostring(c) .. ', not /names on'); else n.names = n.names + 1; end
            _, c = run(false);
            if (c ~= nil) then err('Full UI off: /names on sent again (' .. tostring(c) .. ')'); else n.names = n.names + 1; end
            -- a session starting with Full UI off after we hid them (saved names_ours): the names back
            Fl.names_sent, Fl.cfg.names_ours = false, true;
            _, c = run(false);
            if (c ~= '/names on') then err('a session started with Full UI off: sent ' .. tostring(c) .. ', not /names on'); else n.names = n.names + 1; end
            -- not in game yet: nothing sent, asked again later
            Fl.names_sent, Fl.cfg.names_ours = false, false;
            local n0 = #REG.cmds;
            Fl.names_sync(true, function () return false; end);
            if (#REG.cmds ~= n0 or Fl.names_sent) then err('/names sent before the character is in the game'); else n.names = n.names + 1; end
            -- the Layout switch, its toggle
            local Ly = require('xi_ui_layout');
            local row;
            for _, sec in ipairs(Ly.sections_raw(Fl.ctx or F.ctx) or {}) do for _, r in ipairs(sec.rows or {}) do if (r.key == 'hide_names') then row = r; end end end
            if (row == nil) then err('Layout has no Hide names over heads switch');
            else
                row.toggle();
                if (Fl.cfg.hide_names ~= false) then err('the Layout switch does not turn Hide names off'); else n.names = n.names + 1; end
            end
            -- every no-packet rule: only the game's own command
            for _, c in ipairs(REG.cmds) do if (tostring(c):find('^/names') and c ~= '/names on' and c ~= '/names off') then err('an odd /names command: ' .. c); end end
        end
        Fl.names_sent, Fl.cfg.names_ours, Fl.cfg.hide_names = keep_sent, keep_ours, keep_hide;
    end

    return ('r17f2 check: %d log panels on the wall, %d Communication lists (tap replies on its channel), %d pad drawers hidden behind the handle (opened, put away), %d headers without a pin, %d names over heads')
        :format(n.wall, n.comm, n.pad, n.pins, n.names);
end
