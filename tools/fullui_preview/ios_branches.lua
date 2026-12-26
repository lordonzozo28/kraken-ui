-- ios_branches.lua (round 9): every Full UI iOS branch of the staged shared code drawn with the iOS look ON on
-- phone-shaped mocks (xi.panel.font an ImFont userdata whose CalcTextSizeA gives an ImVec2 userdata; imgui's
-- free CalcTextSize / GetCursorScreenPos two numbers, as host/addons/gui_lua_gen.inc), in the states the phone
-- meets. FAILS on any Lua error: one thrown, an error drawn as text, or a fail-safe fallback taken.
-- Round 8's readout / trustsets errors passed the old previews because their mock font measured into a table.
-- Run from the worktree's root: luajit tools/fullui_preview/ios_branches.lua
local HERE = 'tools/fullui_preview';
local FONTW = dofile(HERE .. '/fontw.lua');
local function textw(s, wt) local t = FONTW[wt] or FONTW.bold; local w = 0; for i = 1, #s do w = w + (t[s:byte(i)] or 10); end return w; end
local B = dofile(HERE .. '/band_real.lua');
local BA = dofile(HERE .. '/band_addon.lua');
local STAGE = 'kraken-ui/ashita/addons/';

local bad, runs = 0, 0;
local function check(name, fn)
    runs = runs + 1;
    local texts, logs = {}, {};
    local function emit(kind, ...)
        local a = { ... };
        if (kind == 'text') then texts[#texts + 1] = tostring(a[4]); end
    end
    local ok, err = xpcall(function () fn(emit, logs); end, debug.traceback);
    local why = nil;
    if (not ok) then why = 'threw: ' .. tostring(err); end
    for _, t in ipairs(texts) do
        if (why == nil and (t:find('%.lua:%d+:') or t:find('attempt to') or t:find('error'))) then why = 'drew an error: ' .. t; end
    end
    for _, l in ipairs(logs) do
        if (why == nil and (l:find('failed') or l:find('%.lua:%d+:'))) then why = 'logged: ' .. l; end
    end
    if (why == nil and #texts == 0) then why = 'drew no text at all'; end
    if (why) then bad = bad + 1; print('FAIL  ' .. name .. ': ' .. why);
    else print(('ok    %s (%d texts)'):format(name, #texts)); end
end

-- the readout: its own iOS card, a target from xi_util.target_info
local TARGETS = {
    none = nil,
    mob = { id = 0x010A2B3C, index = 300, name = 'Locus Colibri', hpp = 64, monster = true },
    player = { id = 0x00112233, index = 1200, name = 'Rinnaarian', hpp = 100, monster = false, player = true },
    npc = { id = 0x01001122, index = 80, name = 'Home Point #1', hpp = 0, monster = false, npc = true },
    casting = { id = 0x010A2B3D, index = 301, name = 'Apex Bat', hpp = 37, monster = true, casting = 'Blood Drain' },
    far = { id = 0x010A2B3E, index = 302, name = 'A Very Long Name For A Monster In Escha', hpp = 3, monster = true },
};
for _, k in ipairs({ 'none', 'mob', 'player', 'npc', 'casting', 'far' }) do
    for _, hit in ipairs({ false, true }) do
        check(('readout %s%s'):format(k, hit and ' +hit' or ''), function (emit, logs)
            local state = {};
            local env, imgui = B.make_env(emit, textw, true, state);
            env.print = function (...) local t = {}; for i, v in ipairs({ ... }) do t[i] = tostring(v); end logs[#logs + 1] = table.concat(t, ' '); end
            env.xi.log = function (s) logs[#logs + 1] = tostring(s); end
            env.xi.panel.readout_card = function () end;
            string.args = string.args or function (str) local t = {}; for a in str:gmatch('%S+') do t[#t + 1] = a; end return t; end
            local U = env.require('xi_util');
            local t = TARGETS[k];
            U.target_info = function () if (t == nil) then return nil; end local c = {}; for a, b in pairs(t) do c[a] = b; end return c; end
            B.load_in(STAGE .. 'readout/readout.lua', env);
            if (state.events and state.events.d3d_present) then state.events.d3d_present(); end
            assert(state.readout, 'readout: not registered');
            if (hit) then state.events.command({ command = '/readout test' }); end
            imgui.SetCursorScreenPos({ 0, 0 });
            local dl = B.proxy(emit, 10, 600, 1, imgui);
            imgui.GetWindowDrawList = function () return dl; end
            for _ = 1, 2 do state.readout(220, 80); end
        end);
    end
end

-- xi_band's header and tiles (every tile state in band_real's SPELLS), iOS on
check('xi_band header + tiles', function (emit, logs)
    B.page(STAGE .. 'libs/xi_band.lua', emit, textw, 300, 400, 300, 166, 0.8, true);
end);

-- the job bands' own iOS tiles, floating (Full UI) and not
for _, b in ipairs({ 'geoband', 'meleeband', 'bardband', 'archmage' }) do
    for _, fl in ipairs({ true, false }) do
        check(('%s iOS float=%s'):format(b, tostring(fl)), function (emit, logs)
            local L = BA.load(STAGE .. b .. '/' .. b .. '.lua', STAGE .. 'libs/xi_band.lua', emit, textw, true, fl, true);
            L.env.print = function (...) logs[#logs + 1] = table.concat({ ... }, ' '); end
            BA.draw(L, emit, 300, 400, 300, 166, 0.8, BA.geo_state());
        end);
    end
end

-- trustsets: 0 / 2 / 5 out, on each of its sets (pages)
local function upv(f, name)
    for i = 1, 200 do local n, v = debug.getupvalue(f, i); if (n == nil) then return nil; end if (n == name) then return v; end end
end
for _, out in ipairs({ 0, 2, 5 }) do
    for pg = 1, 2 do
        check(('trustsets %d out, set %d'):format(out, pg), function (emit, logs)
            local L = BA.load(STAGE .. 'trustsets/trustsets.lua', STAGE .. 'libs/xi_band.lua', emit, textw, true, true, false);
            L.env.print = function (...) logs[#logs + 1] = table.concat({ ... }, ' '); end
            L.env.xi.log = function (s) logs[#logs + 1] = tostring(s); end
            BA.draw(L, emit, 300, 400, 300, 166, 0.8, nil, { out = out, set = pg });
        end);
    end
end

-- (round 11) xi_ui_art's own-PNG loader as the phone meets it with no picture: no preview hook, d3d8 there or
-- not, the file missing; nil every time, never a throw (the Trusts page falls back to role art or a job badge)
check('xi_ui_art png: missing / no d3d8', function (emit, logs)
    package.path = STAGE .. 'libs/?.lua;' .. package.path;
    local saved = { xi = rawget(_G, 'xi'), imgui = rawget(_G, 'imgui'), AC = rawget(_G, 'AshitaCore'), ashita = rawget(_G, 'ashita') };
    xi = {}; imgui = imgui or {};
    if (package.loaded['imgui'] == nil and package.preload['imgui'] == nil) then package.preload['imgui'] = function () return setmetatable({}, { __index = function () return function () return 0, 0; end; end }); end; end
    AshitaCore = { GetInstallPath = function () return 'C:\\nowhere'; end };
    ashita = { fs = { exists = function () return false; end } };
    package.loaded['xi_ui_art'] = nil;
    local okA, Art = pcall(require, 'xi_ui_art');
    if (not okA) then error('xi_ui_art did not load: ' .. tostring(Art)); end
    package.preload['d3d8'] = function () return { get_device = function () return {}; end, gc_safe_release = function (x) return x; end }; end
    local r1 = Art.png('trustsets/assets/portraits/aaev');
    local r2 = Art.png('trustsets/assets/portraits/aaev');   -- (remembered)
    package.preload['d3d8'] = function () error('no d3d8 here'); end
    package.loaded['d3d8'] = nil;
    if (r1 ~= nil or r2 ~= nil) then error('a picture from nowhere'); end
    emit('text', 0, 0, 0, 'png nil as expected');
    xi, imgui, AshitaCore, ashita = saved.xi, saved.imgui, saved.AC, saved.ashita;
    package.loaded['xi_ui_art'] = nil;
end);

print(('ios_branches: %d of %d clean'):format(runs - bad, runs));
os.exit(bad == 0 and 0 or 1);
