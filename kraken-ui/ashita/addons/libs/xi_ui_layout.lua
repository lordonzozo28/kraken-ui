--[[
  xi_ui_layout -- Full UI's Layout page (addons/libs/xi_ui_layout.lua), round 10: how the floating layer is laid
  out and behaves, as iOS's settings (inset grouped rows, switches, a tick for a choice). Saved with the pins
  (xi_ui_float's file, a character's own).
    Controls       Action dock (else the band's 3-row grid) · Classic view sheet (else game windows lifted at once)
                   · Hand (the cluster, the job's page and the popover at the right or the left)
    Fighting       the pad's Confirm on a mob you are not fighting: Attack, or the game's own menu
    Chat           bubbles over the picture, or the Chat page only; the combined log, hide others' combat, hide misses
    Reset          positions (every pin), Favourites of this job, the first-run tips again
    Controller     (fullui-pad) the Bluetooth controller's page, xi_pg_pad (L.pad)
--]]

local imgui = require('imgui');
local K = require('xi_ui_ios');
local G = require('xi_ui_game');

local L = {};
local C = K.C;

local function F() return package.loaded['xi_ui_float']; end

local function switch_row(id, title, sub, on, fn)
    return { key = id, title = title, sub = sub, h = sub and 46 or nil, switch = on, toggle = fn,   -- (r17f) two lines, trimmed (was 60)
        draw = function (dl, x, y, w, h, row)
            K.switch(dl, id, x + w - 51, y + (h - 31) * 0.5, row.switch);
            local T = K.T;
            local tw = w - 51 - 12;
            if (row.sub) then
                local ty = y + (h - T.body - T.footnote - 3) * 0.5;
                K.text(dl, x, ty, T.body, C.label, K.fit(row.title, T.body, tw));
                K.text(dl, x, ty + T.body + 3, T.footnote, C.label2, K.fit(row.sub, T.footnote, tw));
            else
                K.text(dl, x, K.vc(y, h, T.body), T.body, C.label, K.fit(row.title, T.body, tw));
            end
        end };
end

-- (toggles) Layout > Customize: every piece Full UI changes, one switch each, built from xi_ui_parts. On: Full UI's;
-- off: the game's own (or the piece off). A row that cannot be switched yet is greyed with its reason, never hidden.
L.cust = false;
-- (fixes 12-11, Onzozo: "I thought I could choose what shows up in the flow through the chat drawer menu") what floats
-- over the picture, kind by kind: Chat, Combat or Hidden (a tap moves it on), and when the floating chat takes a finger.
-- The chat drawer's sliders (xi_ui_log) show the same rows; one setting (cfg.flow, cfg.chat_tap: xi_ui_flow)
function L.flow_rows(ctx, cfg, save)
    local Flow = require('xi_ui_flow');
    local rows = {};
    for _, r in ipairs(Flow.ROWS) do
        local w = Flow.where(cfg, r[1]);
        rows[#rows + 1] = { key = 'flow_' .. r[1], title = r[2], value = Flow.WHERE_LABEL[w], value_col = (w == 'off') and C.label3 or (w == 'combat') and C.orange or C.tint,
            sub = (r[1] == 'tell' and w == 'off') and 'Still a banner when one comes' or nil, h = (r[1] == 'tell' and w == 'off') and 46 or nil,
            toggle = function ()
                local nx = Flow.cycle(cfg, r[1]);
                if (save) then save(); end
                if (L.flog) then pcall(L.flog, 'flow: ' .. r[1] .. ' -> ' .. nx); end
            end };
    end
    return rows;
end
function L.flow_sections(ctx, cfg)
    local Flow = require('xi_ui_flow');
    local f = F();
    local function save() if (f and f.save and not L.preview_cfg) then f.save(ctx); end end
    local m = Flow.tap_mode(cfg);
    local taps = {};
    for _, k in ipairs(Flow.TAP) do
        taps[#taps + 1] = { key = 'ctap_' .. k, title = Flow.TAP_LABEL[k], check = (k == m), toggle = function ()
            cfg.chat_tap = (k ~= 'drawer') and k or nil; save();
            if (L.flog) then pcall(L.flog, 'flow: chat taps ' .. k); end
        end };
    end
    return {
        { header = 'In the flow', rows = L.flow_rows(ctx, cfg, save), footer = 'Tap a row: Chat, Combat, Hidden. Hidden lines stay in the chat drawer and the Chat page.' },
        { header = 'Tap floating chat', rows = taps, footer = 'Otherwise every touch on the lines is the game\'s: running and the camera never type.' },
    };
end

function L.customize_sections(ctx)
    local okP, Parts = pcall(require, 'xi_ui_parts');
    if (not okP or type(Parts) ~= 'table') then return { { header = 'Customize', rows = { { key = 'c_none', title = 'Not available' } } } }; end
    local f = F();
    local cfg = L.preview_cfg or (f and f.cfg) or {};   -- (previews: a copy, never the real settings)
    local out = { { key = 'c_back', rows = {
        { key = 'c_back', title = 'Back to Layout', title_col = C.tint, toggle = function () L.cust = false; K.scroll_reset('fu_layout'); end },
    }, footer = 'Customize. On: Full UI\'s. Off: the game\'s own, or off.' } };
    -- (curate 2) Preset: Curated (the default since its first run) / Everything / Custom (shown once a switch is changed
    -- by hand). xi_ui_parts P.apply_preset; Curated remembers what it changed, Everything puts it back exactly
    if (Parts.apply_preset) then
        local now = Parts.preset_now(cfg);
        local rows = {};
        local function check_row(key, title, sub, on, fn)
            return { key = key, title = title, sub = sub, h = 46, toggle = fn,
                draw = function (dl, x, y, w, h, row)
                    local T = K.T;
                    local ty = y + (h - T.body - T.footnote - 3) * 0.5;
                    K.text(dl, x, ty, T.body, C.label, K.fit(title, T.body, w - 40));
                    K.text(dl, x, ty + T.body + 3, T.footnote, C.label2, K.fit(sub, T.footnote, w - 40));
                    if (on) then K.glyph(dl, 'check', x + w - 14, y + h * 0.5, 16, C.tint, 2); end
                end };
        end
        for _, pr in ipairs(Parts.PRESETS) do
            rows[#rows + 1] = check_row('c_preset_' .. pr.id, pr.name, pr.sub, now == pr.id, function ()
                local w = Parts.apply_preset(pr.id, ctx);
                if (L.flog) then pcall(L.flog, 'customize: preset ' .. pr.id .. (w and (' (' .. w .. ')') or '')); end
            end);
        end
        if (now == 'custom') then rows[#rows + 1] = check_row('c_preset_custom', 'Custom', 'Your own switches, below', true, function () end); end
        out[#out + 1] = { header = 'Preset', rows = rows,
            footer = 'Curated: bars, party, target, tray, chat, Items, Equipment, Map, Magic, Abilities ours; quests, RoE, linkshell, merits, shops, NPC menus the game\'s own, with the Touch Controller for them.' };
    end
    for _, g in ipairs(Parts.GROUPS) do
        local rows = {};
        for _, p in ipairs(Parts.LIST) do
            if (p.group == g) then
                local why = Parts.why_not(p, cfg);
                if (why) then
                    rows[#rows + 1] = { key = 'c_' .. p.id, title = p.name, sub = why, h = 46, title_col = C.label3 };
                else
                    local on = Parts.is_ours(p, cfg);
                    rows[#rows + 1] = switch_row('c_' .. p.id, p.name, on and p.ours or p.game, on, function ()
                        local w = Parts.set(p.id, not on, ctx);
                        if (L.flog) then pcall(L.flog, 'customize: ' .. p.id .. ' -> ' .. tostring(not on) .. (w and (' (' .. w .. ')') or '')); end
                    end);
                end
            end
        end
        out[#out + 1] = { header = g, rows = rows };
    end
    -- (hot-flap) Transition: Zoom (default) / Fade / None - how a game menu session switches to the Touch Controller and back
    do
        local T = Parts.TRANSITION;
        local rows = {};
        local why = T and T.avail and T.avail() or nil;
        if (T and why) then
            rows[1] = { key = 'c_transition', title = T.name, sub = why, h = 46, title_col = C.label3 };
        elseif (T) then
            local now = T.get();
            for _, ch in ipairs(T.choices) do
                rows[#rows + 1] = { key = 'c_transition_' .. ch.id, title = ch.name, sub = ch.sub, h = 46, check = (now == ch.id), toggle = function ()
                    T.set(ch.id);
                    if (L.flog) then pcall(L.flog, 'customize: transition -> ' .. ch.id); end
                end };
            end
        end
        if (#rows > 0) then out[#out + 1] = { header = 'Transition', rows = rows, footer = 'When a game menu brings the Touch Controller up, and when it goes.' }; end
    end
    for _, sec in ipairs(L.flow_sections(ctx, cfg)) do out[#out + 1] = sec; end
    out[#out + 1] = { header = 'All at once', rows = {
        { key = 'c_all_ours', title = 'Reset all to Full UI', sub = 'One-tap warps stay as they are', h = 46, title_col = C.tint, toggle = function () Parts.all('ours', ctx); end },
        { key = 'c_all_game', title = 'Everything to the game\'s own', title_col = C.tint, toggle = function () Parts.all('game', ctx); end },
    }, footer = 'Saved for this character. Pad and Game mode switch it all.' };
    return out;
end

function L.sections_raw(ctx)
    local f = F();
    if (f == nil) then return {}; end
    if (L.cust) then return L.customize_sections(ctx); end
    -- (fullui-pad) Layout > Controller: the Bluetooth controller's page (xi_pg_pad), in this list as Customize is
    if (L.pad) then
        local okP, Pad = pcall(require, 'xi_pg_pad');
        if (okP and type(Pad) == 'table') then
            Pad.flog = Pad.flog or L.flog;
            return Pad.sections(ctx, function () L.pad = false; K.scroll_reset('fu_layout'); end);
        end
        L.pad = false;
    end
    local cfg = f.cfg;
    local function set(k, v) return function () cfg[k] = v; f.save(ctx); if (L.flog) then pcall(L.flog, 'layout: ' .. k .. ' = ' .. tostring(v)); end end; end
    return {
        -- (Kraken UI, Onzozo 13 Dec: "only one menu") no Mode section here: the Kraken button's menu is the one place
        { key = 'cust', rows = {
            { key = 'customize', title = 'Customize', sub = 'Full UI\'s or the game\'s own, piece by piece', h = 46, chevron = true,
              toggle = function () L.cust = true; K.scroll_reset('fu_layout'); end },
            -- (fullui-pad) the Bluetooth controller: its buttons live, the face buttons by position, a remap, saved by its name
            { key = 'controller', title = 'Controller', sub = 'Your Bluetooth controller\'s buttons', h = 46, chevron = true,
              toggle = function () L.pad = true; K.scroll_reset('fu_layout'); end },
        } },
        { header = 'Controls', rows = {
            -- (round 14) the drawer model (the picture whole, invisible sticks, the pad in a drawer), or the classic pad under it
            switch_row('drawer', 'Pad in a drawer', 'The whole screen is the game; drag left to move, right to look', cfg.pad ~= 'classic', function ()
                cfg.pad = (cfg.pad == 'classic') and 'drawer' or 'classic'; f.save(ctx);
                if (xi and xi.panel and xi.panel.drawer) then pcall(xi.panel.drawer, cfg.pad ~= 'classic', cfg.drawer_open == true); end
                if (L.flog) then pcall(L.flog, 'layout: pad = ' .. cfg.pad); end
            end),
            -- (r17r3) the Full UI switch is the Mode section's Touch Controller now (/ui pad: Full UI off, saved as the mode)
            -- (r17f1) from the tray's old Utility section: labelled rows, never bare icons
            { key = 'sound_reset', title = 'Sound reset', sub = 'Starts the game\'s sound again if it stopped', h = 46, chevron = false,
                toggle = function () if (L.flog) then pcall(L.flog, 'layout: sound reset'); end
                    if (xi and xi.panel and xi.panel.sound_reset) then pcall(xi.panel.sound_reset); end end },
            (function ()
                local muted = false;
                if (xi and xi.panel and xi.panel.mute) then local ok, m = pcall(xi.panel.mute); muted = ok and m == true; end
                return switch_row('mute', 'Mute', 'The game\'s sound off', muted, function ()
                    if (L.flog) then pcall(L.flog, 'layout: mute = ' .. tostring(not muted)); end
                    if (xi and xi.panel and xi.panel.mute) then pcall(xi.panel.mute, not muted); end end);
            end)(),
            -- (round 16) the drawer model's first-run tips (the sticks, the capsule, the band, the pages, the way out)
            switch_row('coach_drawer', 'Tips for the new controls', 'Shown once at the start; Reset shows them again', cfg.coach_drawer ~= false, set('coach_drawer', cfg.coach_drawer == false)),
            -- (round 17) iOS's own text field on a bar over the system keyboard; off: the drawn bar
            switch_row('native_keyboard', 'iOS keyboard bar', 'Type in iOS\'s own text field; the keyboard covers the picture', cfg.native_keyboard ~= false, set('native_keyboard', cfg.native_keyboard == false)),
            -- (r17f1) switch removed (Onzozo: "that kind of wrecked the game"): 'Names under actions'
            -- (r17f) the drawer model's tap targets over the monsters (xi_ui_follow) and the round action buttons
            switch_row('follow', 'Tap targets on monsters', 'Names over nearby monsters; tap one to target it', cfg.follow ~= false, set('follow', cfg.follow == false)),
            -- (r17f2) the game's own names over heads off while Full UI is on (/names off; on again when this or Full UI goes off)
            switch_row('hide_names', 'Hide names over heads', 'While the tap targets show: the chips name monsters, no double names', cfg.hide_names ~= false, set('hide_names', cfg.hide_names == false)),
            -- (r17f1) switch removed (Onzozo: "that kind of wrecked the game"): 'Round action buttons'
            -- (r17f petbar) the pet's commands beside the band while a pet is out (xi_ui_petbar), the call button when none is
            switch_row('petbar', 'Pet bar', 'Your pet\'s commands beside the band; off: favourite them yourself', cfg.petbar ~= false, set('petbar', cfg.petbar == false)),
            -- (r17r, Onzozo: "if I have the 4 axe weapon skills laid out, there's no way to tell between them") a short name under
            -- every tile of the band (unique in the tray: "Rampage", "Decim.", "Utsu. Ni"), on by default
            switch_row('tile_names', 'Names on tiles', 'A short name under each action in the band', cfg.tile_names ~= false, set('tile_names', cfg.tile_names == false)),
            switch_row('dock', 'Action dock', 'One row of your actions; off: the job\'s 3-row page', cfg.dock, set('dock', not cfg.dock)),
            -- (r17f) no "Ask before original menus": all or nothing (Onzozo) - a window Full UI has no page for is its generic list
            { key = 'right', title = 'Controls on the right', check = not cfg.left, toggle = set('left', false) },
            { key = 'left', title = 'Controls on the left', check = cfg.left, toggle = set('left', true) },
        } },
        -- (r17f) the themes (xi_ui_theme, docs/fullui-theme-spec.md): live, saved per character
        { header = 'Appearance', rows = {
            { key = 'th_dark', title = 'Dark glass', check = (cfg.theme or 'dark') == 'dark', toggle = set('theme', 'dark') },
            { key = 'th_ffxi', title = 'FFXI blue', check = cfg.theme == 'ffxi', toggle = set('theme', 'ffxi') },
            { key = 'th_light', title = 'Light glass', check = cfg.theme == 'light', toggle = set('theme', 'light') },
            { key = 'th_auto', title = 'Automatic', sub = 'Follows iOS: Dark glass or Light glass', check = cfg.theme == 'auto', toggle = set('theme', 'auto') },
            switch_row('glass', 'Blurred glass', 'The game shows blurred under panels, as iOS does; off: a plain tint', cfg.glass == true, set('glass', cfg.glass ~= true)),
        } },
        -- (main menu) the Menu's look, live and saved (also /fullui menu list | grid | type | type_icons | tiles)
        { header = 'Main menu', rows = {
            { key = 'mm_type_icons', title = 'Two columns with icons', sub = 'The default', check = (cfg.menu_style or 'type_icons') == 'type_icons', toggle = set('menu_style', 'type_icons') },
            { key = 'mm_list', title = 'List', sub = 'Settings-style rows with icons', check = cfg.menu_style == 'list', toggle = set('menu_style', 'list') },
            { key = 'mm_grid', title = 'Grid', sub = 'Glass tiles, one symbol each', check = cfg.menu_style == 'grid', toggle = set('menu_style', 'grid') },
            { key = 'mm_type', title = 'Text', sub = 'Two columns of names, no icons', check = cfg.menu_style == 'type', toggle = set('menu_style', 'type') },
            { key = 'mm_tiles', title = 'Coloured tiles', sub = 'The earlier look', check = cfg.menu_style == 'tiles', toggle = set('menu_style', 'tiles') },
            { key = 'mm_ffxi', title = 'Icons: fantasy art', sub = 'Painted icons in the game\'s feel', check = (cfg.menu_icons or 'ffxi') == 'ffxi', toggle = set('menu_icons', 'ffxi') },
            { key = 'mm_sf', title = 'Icons: Apple symbols', sub = 'SF Symbols on coloured squares', check = cfg.menu_icons == 'sf', toggle = set('menu_icons', 'sf') },
        } },
        -- (12-11e, Onzozo: the 3x3 grid, the cross, Abilities, Magic, Attack, Disengage) each painted button's picture: a tap
        -- steps to the next numbered alternate (also /fullui icon <Name> <n>); Action button icons off: line symbols
        (function ()
            local okT, Tg = pcall(require, 'xi_ui_targeting');
            if (not okT or type(Tg) ~= 'table' or type(Tg.ALTS) ~= 'table') then return nil; end
            local rows = {};
            for _, a in ipairs(Tg.ALTS) do
                local name, title, opts = a[1], a[2], a[3];
                local cur = type(cfg.fan_alt) == 'table' and tonumber(cfg.fan_alt[name]) or 0;
                rows[#rows + 1] = { key = 'pic_' .. name, title = title, sub = string.format('%d of %d: %s', cur > 0 and cur or 1, #opts, opts[cur] or opts[0]),
                    chevron = true, toggle = function ()
                        cfg.fan_alt = type(cfg.fan_alt) == 'table' and cfg.fan_alt or {};
                        local n = (tonumber(cfg.fan_alt[name]) or 1) + 1; if (n > #opts) then n = 1; end
                        cfg.fan_alt[name] = (n == 1) and nil or n; f.save(ctx);
                    end };
            end
            return { header = 'Button pictures', rows = rows, footer = 'Tap to try the next picture. Shown while Action button icons is on.' };
        end)(),
        -- (round 17, step 2) iOS's own controls over the game (host ios_native.m), each with the drawn version behind
        -- its switch; the master switch and safe mode draw them all
        { key = 'adv', rows = {
            { key = 'advanced', title = 'Advanced', sub = 'iOS controls, piece by piece (for testing)', chevron = not L.advanced, check = L.advanced == true,
              toggle = function () L.advanced = not L.advanced; end },
        } },
        L.advanced and { header = 'iOS controls', rows = {
            switch_row('native', 'Use iOS\'s own controls', 'Off: every control below drawn by Full UI', not cfg.no_native, set('no_native', not cfg.no_native)),
            switch_row('nat_search', 'Search fields', 'The band\'s and the Menu\'s', cfg.nat_search == true, set('nat_search', cfg.nat_search ~= true)),
            switch_row('nat_menus', 'Menus', 'Hold an element, the Bags filter', cfg.nat_menus == true, set('nat_menus', cfg.nat_menus ~= true)),
            switch_row('nat_lists', 'Lists and grids', 'Items, and the band in Edit (drag to reorder)', cfg.nat_lists == true, set('nat_lists', cfg.nat_lists ~= true)),
            switch_row('nat_panels', 'Panel headers', 'The pages\' and the Equipment drawer\'s', cfg.nat_panels == true, set('nat_panels', cfg.nat_panels ~= true)),
            switch_row('nat_alerts', 'Alerts', 'Log out, Shut down, leaving or removing from the party', cfg.nat_alerts == true, set('nat_alerts', cfg.nat_alerts ~= true)),
        }, footer = 'iOS\'s Reduce Motion, Reduce Transparency and text size apply to them.' } or nil,
        -- (round 12) a switch for each piece new since the build played on the phone; Safe mode turns them all off
        { header = 'Safety', rows = {
            switch_row('safe', 'Safe mode', 'No dock, sheet, map, pictures or motion', f.safe and f.safe() or cfg.safe,
                function () cfg.safe = not (f.safe and f.safe() or cfg.safe); if (not cfg.safe) then f.auto_safe = false; f.broken = {}; f.errs = {}; end f.save(ctx);
                    if (L.flog) then pcall(L.flog, 'layout: safe = ' .. tostring(cfg.safe)); end end),
            switch_row('map', 'Map page', 'Off: Map opens the game\'s own map', not cfg.no_map, set('no_map', not cfg.no_map)),
            switch_row('art', 'Pictures', 'Icons and trust portraits; off: drawn symbols', not cfg.no_art, set('no_art', not cfg.no_art)),
            switch_row('motion', 'Animations', 'Sheets and banners slide; off: they just appear', not cfg.no_motion, set('no_motion', not cfg.no_motion)),
            switch_row('moments', 'Moments', 'Zone titles, the fight starting, a foe defeated', not cfg.no_moments, set('no_moments', not cfg.no_moments)),
            switch_row('haptics', 'Haptics', 'A light tap under your thumb', not cfg.no_haptics, set('no_haptics', not cfg.no_haptics)),
        }, footer = (f.safe and f.safe() and not cfg.safe) and 'Safe mode came on by itself: something failed. Turn it off to try again.' or nil },
        { header = 'Confirm on a monster', rows = {
            { key = 'attack', title = 'Attack it', check = cfg.confirm ~= 'menu', toggle = set('confirm', 'attack') },
            { key = 'menu', title = 'The game\'s own menu', check = cfg.confirm == 'menu', toggle = set('confirm', 'menu') },
        } },
        { header = 'Chat', rows = {
            { key = 'float', title = 'Bubbles over the picture', check = cfg.chat ~= 'page', toggle = set('chat', 'float') },
            { key = 'page', title = 'On the Chat page only', check = cfg.chat == 'page', toggle = set('chat', 'page') },
            -- (r17f logchat) the combined log (xi_ui_log): chat, combat and system lines in one stack at the left
            switch_row('log_combined', 'Combined log', 'Chat, combat and system lines in one stack; swipe it out to split them', cfg.log_combined ~= false, set('log_combined', cfg.log_combined == false)),
            switch_row('log_hide_others', 'Hide others\' combat', 'Only fights you or your party are in', cfg.log_hide_others == true, set('log_hide_others', cfg.log_hide_others ~= true)),
            switch_row('log_hide_miss', 'Hide misses', 'Misses and evasions left out of the log', cfg.log_hide_miss == true, set('log_hide_miss', cfg.log_hide_miss ~= true)),
            -- (12-11e) the stacks side by side, hits never combined unless asked, the combat column's names
            switch_row('log_side', 'Stacks side by side', 'Combat at the edge, chat beside it; off: combat above chat', cfg.log_stacks ~= 'stacked', set('log_stacks', (cfg.log_stacks ~= 'stacked') and 'stacked' or 'side')),
            switch_row('log_combine_hits', 'Combine repeated hits', 'Off: every hit and miss its own line', cfg.log_combine_hits == true, set('log_combine_hits', cfg.log_combine_hits ~= true)),
            switch_row('log_names_icons', 'Names in log: Icons', 'Off: names. On: party members as their job, trusts as their portrait', cfg.log_names_mode == 'icons', set('log_names_mode', (cfg.log_names_mode ~= 'icons') and 'icons' or nil)),   -- (hot-chat icons)
            { key = 'actor3', title = 'Combat names: 3 letters', check = (tonumber(cfg.log_actor) or 3) == 3, toggle = set('log_actor', 3) },
            { key = 'actor2', title = 'Combat names: 2 letters', check = tonumber(cfg.log_actor) == 2, toggle = set('log_actor', 2) },
            { key = 'actor0', title = 'Combat names: whole', check = tonumber(cfg.log_actor) == 0, toggle = set('log_actor', 0) },
        } },
        -- (hot-chat2: no function by a hold alone) the elements' long press menu (Pin / Unpin, Move) by taps
        { header = 'Move and pin', footer = 'Move: drag it where you want it, it snaps to the nearer side. A long press on it does the same.', rows = (function ()
            local rows = {};
            for _, mv in ipairs(f.MOVABLE or {}) do
                local id, name = mv[1], mv[2];
                rows[#rows + 1] = { key = 'pin_' .. id, title = 'Pin ' .. name, check = f.pins[id] ~= nil, toggle = function () f.pin_set(id, f.pins[id] == nil, ctx); end };
                rows[#rows + 1] = { key = 'move_' .. id, title = 'Move ' .. name, title_col = C.tint, toggle = function () f.start_move(id, ctx); if (ctx.pop_close) then ctx.pop_close(); end end };
            end
            for pid, _ in pairs(f.pins or {}) do
                local name = tostring(pid):match('^pop_(.+)$');
                if (name) then rows[#rows + 1] = { key = 'unpin_' .. pid, title = 'Unpin ' .. name, title_col = C.tint, toggle = function () f.pin_set(pid, false, ctx); end }; end
            end
            return rows;
        end)() },
        { header = 'Reset', rows = {
            { key = 'pins', title = 'Put everything back in place', title_col = C.tint, toggle = function () f.clear_pins(ctx); end },
            { key = 'favs', title = 'Clear this job\'s Favourites', title_col = C.tint, toggle = function ()
                local D = package.loaded['xi_ui_dock'];
                local me = ctx.party and ctx.party[1];
                if (D and me) then D.favs[(me.name or '?') .. ':' .. (me.job or '?')] = nil; f.save(ctx); end
            end },
            { key = 'coach', title = 'Show the tips again', title_col = C.tint, toggle = function () cfg.coached = false; cfg.coached_drawer = false; f.coach_i = 1; f.save(ctx); if (ctx.pop_close) then ctx.pop_close(); end end },
        }, footer = 'Saved for this character.' },
    };
end

function L.want_h(ctx, w)
    local n, hh = 0, 0;
    for _, s in ipairs(L.sections(ctx)) do
        hh = hh + 34 + (s.footer and 26 or 0);
        for _, r in ipairs(s.rows) do n = n + (r.h or (K.T and K.T.row or 44)); end
    end
    return n + hh + 12;
end

function L.draw(ctx, w, h)
    local dl = imgui.GetWindowDrawList();
    local x0, y0 = K.v2(imgui.GetCursorScreenPos());
    local z = K.zone('##fu_layout', x0, y0, w, h);
    if (L.gallery_scroll == 'foot') then K.scroll('fu_layout').y = math.max(0, L.want_h(ctx, w) - h); end   -- (toggles) previews: the page's foot
    local r = K.list(dl, z, K.scroll('fu_layout'), x0, y0, w, h, L.sections(ctx), { top = -2 });   -- (r17f) the first header clear of the title bar
    if (r and r.toggle) then r.toggle(); end
end

-- (r17f) the sections with the Advanced one's children only while it is open (a nil in the table: skipped)
function L.sections(ctx)
    local raw, out = L.sections_raw(ctx), {};
    for i = 1, 40 do if (raw[i] ~= nil) then out[#out + 1] = raw[i]; end end
    return out;
end

return L;
