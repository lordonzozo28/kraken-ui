-- theme_check.lua (r17f, the themes lane): the three themes (xi_ui_theme) drawn and checked, headless.
--
-- 1) Renders: every v19 state and a sample of the earlier rounds' states under Dark glass, FFXI blue and Light glass, in
--    the four shapes, recorded as <OUT>/v20/th_<theme>_<state>_<shape>.json (render_v20_themes.py draws them).
-- 2) No colour outside the token table: every colour a draw call uses while a theme is in effect must be in
--    T.palette(theme) by its RGB (an alpha-faded key, K.fade / K.alpha, counts as the key). Offenders are reported by
--    file:line (the innermost Full UI frame, and the first frame outside xi_ui_ios when that differs). Offenders in the
--    shared helpers (xi_ui_ios, xi_ui_float, xi_ui_dock) fail the run; the rest are listed for their owners.
-- 3) Contrast: body text (K.C.label) at least 4.5:1 on each glass the helpers draw (K.surface at its alphas, with the
--    theme's least glass K.glass_min applied, and the token glass T.tok.glass / glass_strong), over a bright, a dark and a
--    sky-blue backdrop; secondary text (label2) reported against 3:1.
-- Called from run.lua's "theme check (r17f)" block with the harness's locals in `H`.
local TC = {};

-- the states rendered in each theme (v19's all; a sample of the rest: HUD, fight, panels, lists, cards, band, chat)
TC.SAMPLE = {
    'v7/idle_buffs', 'v7/engaged_buffs', 'v7/actions_mob', 'v7/talk_choices', 'v7/talk_card', 'v7/magic_white',
    'v7/equipment_grid', 'v7/status_tab', 'v7/map_page', 'v7/compose_kb_party', 'v7/layout_page', 'v7/trusts_page',
    'v7/party_tab', 'v7/key_items', 'v6/chat_mixed', 'v12/zone_card', 'v12/deck', 'v12/defeated', 'v14/fight',
    'v14/side_menu', 'v14/hud_party_low', 'v14/side_magic', 'v15/coach_drawer_1', 'v16/type_party', 'v17/band_full',
    'v17/band_callout', 'v17/band_row', 'v18/logout_alert', 'v18/items', 'v18/equip', 'v18/hud_menu', 'v18/layout',
    'v18/menu_search',
};
TC.THEMES = { 'dark', 'ffxi', 'light' };
TC.SWEPT = { xi_ui_ios = true, xi_ui_float = true, xi_ui_dock = true };

-------------------------------------------------------------------------- colour maths
local function split(c)
    return c % 256, math.floor(c / 256) % 256, math.floor(c / 65536) % 256, math.floor(c / 16777216) / 255;
end
local function over(c, under)   -- c (u32) over an opaque { r, g, b }
    local r, g, b, a = split(c);
    return { r * a + under[1] * (1 - a), g * a + under[2] * (1 - a), b * a + under[3] * (1 - a) };
end
local function lum(p)
    local function ch(v) v = v / 255; return (v <= 0.03928) and v / 12.92 or ((v + 0.055) / 1.055) ^ 2.4; end
    return 0.2126 * ch(p[1]) + 0.7152 * ch(p[2]) + 0.0722 * ch(p[3]);
end
local function ratio(p, q)
    local a, b = lum(p), lum(q);
    if (a < b) then a, b = b, a; end
    return (a + 0.05) / (b + 0.05);
end
TC.ratio, TC.over = ratio, over;
TC.BACKDROPS = { bright = { 236, 236, 232 }, dark = { 16, 16, 20 }, sky = { 110, 160, 230 } };

-- the worst body / secondary contrast on a glass of colour `fill` (u32) with the sheen over its top (both with and
-- without the sheen counted) over every backdrop
local function worst(K, fill, label, label2, sheen)
    local wb, w2, at = 99, 99, nil;
    sheen = sheen or K.C.sheen;
    for bname, bd in pairs(TC.BACKDROPS) do
        local g = over(fill, bd);
        for _, gg in ipairs({ g, sheen and over(sheen, g) or g }) do
            local r1, r2 = ratio(over(label, gg), gg), ratio(over(label2, gg), gg);
            if (r1 < wb) then wb, at = r1, bname; end
            if (r2 < w2) then w2 = r2; end
        end
    end
    return wb, w2, at;
end

-- the contrast check for the theme in effect; returns lines, failures
function TC.contrast(K, T)
    local lines, fails = {}, {};
    local alphas = { 150, 160, 196, 200, 214, 220, 228, 238, 246 };
    local min_b, min_2, min_a = 99, 99, nil;
    for _, a in ipairs(alphas) do
        local ea = a;
        if (K.glass_min and ea < K.glass_min) then ea = K.glass_min; end
        local b, s2, at = worst(K, K.alpha(K.C.surface, ea), K.C.label, K.C.label2);
        if (b < min_b) then min_b, min_a = b, a .. '@' .. at; end
        if (s2 < min_2) then min_2 = s2; end
    end
    lines[#lines + 1] = ('%-5s K.surface (alpha 150..246%s): body %.2f:1 (worst at %s), secondary %.2f:1'):format(T.name,
        K.glass_min and (', least ' .. K.glass_min) or '', min_b, tostring(min_a), min_2);
    if (min_b < 4.5) then fails[#fails + 1] = ('%s: body text %.2f:1 on K.surface (alpha %s), under 4.5'):format(T.name, min_b, tostring(min_a)); end
    if (min_2 < 3.0) then lines[#lines + 1] = ('  note: %s secondary text %.2f:1 (under 3:1) on the thinnest glass'):format(T.name, min_2); end
    for _, key in ipairs({ 'glass', 'glass_strong' }) do
        local b, s2, at = worst(K, T.tok[key], T.tok.text, T.tok.text2, T.tok.sheen and T.tok.sheen[2]);   -- (the sheen where text sits)
        lines[#lines + 1] = ('%-5s T.tok.%-12s: body %.2f:1 (worst at %s), secondary %.2f:1'):format(T.name, key, b, at, s2);
        if (b < 4.5) then fails[#fails + 1] = ('%s: body text %.2f:1 on T.tok.%s over %s, under 4.5'):format(T.name, b, key, at); end
    end
    -- on the accent: the text colour on a filled accent control (K.button 'filled', a chosen chip, Send, the fan's X)
    local oa, fill = T.tok.on_accent, K.C.accent_fill;
    local r = ratio(over(oa, { 0, 0, 0 }), over(fill, { 0, 0, 0 }));
    lines[#lines + 1] = ('%-5s on_accent on the accent fill: %.2f:1'):format(T.name, r);
    if (oa ~= K.C.on_tint) then fails[#fails + 1] = T.name .. ': T.tok.on_accent is not K.C.on_tint (what the helpers draw)'; end
    if (r < 4.5) then
        if (T.name == 'dark') then   -- (white on #0A84FF, iOS's own: kept, Dark glass must draw byte for byte as before)
            lines[#lines + 1] = '  known: Dark glass white on #0A84FF is 3.65:1 (iOS system blue; Dark glass is held byte-identical)';
        else fails[#fails + 1] = ('%s: on_accent %.2f:1 on the accent fill, under 4.5'):format(T.name, r); end
    end
    return lines, fails;
end

-------------------------------------------------------------------------- colour capture
-- the draw list's methods wrapped while a theme is checked: each colour with where it came from
local SLOTS = { AddRectFilled = { 3 }, AddRect = { 3 }, AddLine = { 3 }, AddCircle = { 3 }, AddCircleFilled = { 3 },
    AddEllipse = { 3 }, AddRectFilledMultiColor = { 3, 4, 5, 6 }, PathStroke = { 1 }, AddTriangleFilled = { 4 } };
local function origin()
    local at, from;
    for lv = 4, 40 do
        local info = debug.getinfo(lv, 'Sl');
        if (info == nil) then break; end
        local file = tostring(info.source):match('([%w_]+)%.lua$');
        if (file and (file:find('^xi_ui_') or file == 'xi_band' or file == 'fullui')) then
            local site = file .. '.lua:' .. tostring(info.currentline);
            if (at == nil) then at = { file, site }; end
            if (file ~= 'xi_ui_ios') then from = { file, site }; break; end
        end
    end
    return at, from;
end
function TC.capture(dl, palette, found)
    local saved = {};
    local function note(c)
        if (type(c) ~= 'number' or c < 16777216) then return; end   -- (fully clear: nothing drawn)
        if (palette[c % 16777216]) then return; end
        local at, from = origin();
        local key = string.format('%06X', c % 16777216) .. ' ' .. (at and at[2] or '?') .. ' ' .. (from and from[2] or '');
        local f = found[key];
        if (f == nil) then f = { n = 0, rgb = c % 16777216, at = at, from = from }; found[key] = f; end
        f.n = f.n + 1;
    end
    for name, idx in pairs(SLOTS) do
        local orig = dl[name];
        saved[name] = orig;
        dl[name] = function (self, ...)
            local args = { ... };
            for _, i in ipairs(idx) do note(args[i]); end
            return orig(self, ...);
        end
    end
    saved.AddText = dl.AddText;
    dl.AddText = function (self, a, b, c, d, e)
        if (type(a) == 'table' and a.weight == nil) then note(b); else note(d); end   -- (pos, col, s) or (font, size, pos, col, s)
        return saved.AddText(self, a, b, c, d, e);
    end
    return function () for name, fn in pairs(saved) do dl[name] = fn; end end
end

-------------------------------------------------------------------------- the run
function TC.run(H)
    local K, Fl, ERRORS = H.K, H.Fl, H.ERRORS;
    local T = require('xi_ui_theme');
    local want = {};
    for _, n in ipairs(TC.SAMPLE) do want[n] = true; end
    local states = {};
    for _, sc in ipairs(H.SC(H.MOCK, H.F, H.REG, K)) do
        if (sc.float and (want[sc.name] or sc.name:find('^v19/'))) then states[#states + 1] = sc; end
    end
    local missing = {};
    for _, n in ipairs(TC.SAMPLE) do
        local seen = false;
        for _, sc in ipairs(states) do if (sc.name == n) then seen = true; end end
        if (not seen) then missing[#missing + 1] = n; end
    end
    local frames, report, owners = 0, {}, {};
    local all_lines = {};
    for _, th in ipairs(TC.THEMES) do
        T.apply(th);
        local pal = T.palette(th, true);
        local found = {};
        local restore = TC.capture(H.dl, pal, found);
        for _, sc in ipairs(states) do
            for sname, scr in pairs(H.SCREENS) do
                local ok, err = pcall(function ()
                    local cmds, g = H.state(sc, scr, function () Fl.cfg.theme = th; end);
                    H.save('v20/th_' .. th .. '_' .. sc.name:gsub('/', '_') .. '_' .. sname, scr, cmds, g);
                    if (T.name ~= th) then ERRORS[#ERRORS + 1] = ('theme check %s %s %s: drawn in %s'):format(th, sc.name, sname, tostring(T.name)); end
                end);
                if (sc.teardown) then pcall(sc.teardown, scr); end
                if (not ok) then ERRORS[#ERRORS + 1] = ('theme check %s %s %s: %s'):format(th, sc.name, sname, tostring(err)); end
                frames = frames + 1;
            end
        end
        restore();
        -- offenders: by site
        local keys = {};
        for k in pairs(found) do keys[#keys + 1] = k; end
        table.sort(keys);
        for _, k in ipairs(keys) do
            local f = found[k];
            local who = (f.from and f.from[1]) or (f.at and f.at[1]) or '?';
            local swept = TC.SWEPT[who] or (f.from == nil and f.at and TC.SWEPT[f.at[1]]);
            local line = ('%s: #%06X (rgb %d,%d,%d) at %s%s, %d draws'):format(th, f.rgb, f.rgb % 256, math.floor(f.rgb / 256) % 256,
                math.floor(f.rgb / 65536), f.at and f.at[2] or '?', (f.from and f.at and f.from[2] ~= f.at[2]) and (' from ' .. f.from[2]) or '', f.n);
            if (swept) then ERRORS[#ERRORS + 1] = 'theme check: a colour outside the token table in a shared helper: ' .. line;
            else owners[who] = owners[who] or {}; table.insert(owners[who], line); end
            report[#report + 1] = line;
        end
        local lines, fails = TC.contrast(K, T);
        for _, l in ipairs(lines) do all_lines[#all_lines + 1] = l; end
        for _, e in ipairs(fails) do ERRORS[#ERRORS + 1] = 'contrast check: ' .. e; end
    end
    -- the host's line (xi_ui_native's theme line) per theme, and Automatic following iOS
    local okN, Nm = pcall(require, 'xi_ui_native');
    local wantl = { dark = 'theme\tdark\tglass\t', ffxi = 'theme\tdark\tglass\t30,52,140,0.62', light = 'theme\tlight\tglass\t' };
    for th, w in pairs(wantl) do
        T.apply(th);
        local l = okN and Nm.theme_line and Nm.theme_line();
        if (l ~= w) then ERRORS[#ERRORS + 1] = ('theme check: the native line in %s is %q, %q wanted'):format(th, tostring(l), w); end
    end
    if (T.resolve('auto', false) ~= 'light' or T.resolve('auto', true) ~= 'dark' or T.resolve('auto', nil) ~= 'dark') then
        ERRORS[#ERRORS + 1] = 'theme check: Automatic does not follow iOS (light when nat_env says not dark, else dark)';
    end
    -- back to Dark glass (what every other check draws in)
    Fl.cfg.theme = nil;
    T.apply('dark');
    -- the report: <OUT>/v20/theme_check.txt
    local f = io.open(H.OUT .. '/v20/theme_check.txt', 'w');
    if (f) then
        f:write('contrast (body >= 4.5:1, secondary noted under 3:1)\n', table.concat(all_lines, '\n'), '\n\n');
        f:write('colours outside the token table, by owner (not the shared helpers: those fail the run)\n');
        local ws = {};
        for w in pairs(owners) do ws[#ws + 1] = w; end
        table.sort(ws);
        for _, w in ipairs(ws) do f:write('== ', w, '\n', table.concat(owners[w], '\n'), '\n'); end
        f:close();
    end
    for _, l in ipairs(all_lines) do io.stderr:write('  ', l, '\n'); end
    local no = 0;
    for _, l in pairs(owners) do no = no + #l; end
    local nw = 0;
    for _ in pairs(owners) do nw = nw + 1; end
    io.stderr:write(('theme check (r17f): %d frames in 3 themes (%d states), %d colours outside the table in other modules (%d owners, v20/theme_check.txt)%s\n'):format(
        frames, #states, no, nw, (#missing > 0) and (', sample states not found: ' .. table.concat(missing, ' ')) or ''));
end

return TC;
