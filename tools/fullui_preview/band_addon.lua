-- band_addon.lua (round 8): a job band addon itself (geoband, meleeband, bardband, archmage) loaded on band_real's
-- stubs with the given xi_band, its phone page (the function it hands xi.panel.page) found and drawn into the
-- recorder at the float page's place. Also equal(a, b, xi_band): the phone's copy and the staged one, the iOS
-- look off (false, and an older host without it): the same draw calls, one by one.
-- Preview tooling only (never shipped to the phone).
local HERE = 'tools/fullui_preview';
local B = dofile(HERE .. '/band_real.lua');
local M = {};

-- a deep stub: any field, any call, gives another; numbers where arithmetic asks
local deep;
deep = function ()
    local t = {};
    return setmetatable(t, { __index = function () return deep(); end, __call = function () return deep(); end,
        __add = function () return 0; end, __sub = function () return 0; end, __mul = function () return 0; end, __div = function () return 0; end,
        __unm = function () return 0; end, __concat = function (a, b) return tostring(type(a) == 'table' and '' or a) .. tostring(type(b) == 'table' and '' or b); end,
        __len = function () return 0; end, __tostring = function () return ''; end });
end

-- the band's page function and its state: from the d3d_present handler's upvalues (phone_sync -> phone_draw)
local function upv(f, name)
    for i = 1, 200 do
        local n, v = debug.getupvalue(f, i);
        if (n == nil) then return nil; end
        if (n == name) then return v; end
    end
end

-- load the band at path (its xi_band from kb_path), ios_on as xi.ui.fullui_ios gives it; floating as xi.panel.floating
function M.load(path, kb_path, emit, textw, ios_on, floating, gear)
    local st = {};
    local env, imgui = B.make_env(emit, textw, ios_on, st);
    local kb;
    local base_require = env.require;
    local extra = { xi_lac = deep(), xi_land = nil, xi_layout = nil };
    env.require = function (n)
        if (n == 'xi_band') then
            if (kb == nil) then kb = B.load_in(kb_path, env); end
            return kb;
        end
        if (gear and n == 'xi_equip') then   -- (previews) the worn gear: 16 wells at the right, items in them
            return { on = true, gap = 4, draw = function (dl, x, y, w, h)
                local sz = math.floor(math.min(h / 4, (w * 0.30) / 4));
                local gx, gy = math.floor(x + w - sz * 4), math.floor(y + (h - sz * 4) / 2);
                for i = 1, 16 do
                    local cx, cy = gx + ((i - 1) % 4) * sz, gy + math.floor((i - 1) / 4) * sz;
                    dl:AddRectFilled({ cx + 1, cy + 1 }, { cx + sz - 1, cy + sz - 1 }, 0xeb1c0806, 3);
                    if (i ~= 4 and i ~= 14) then dl:AddImage('ITEM:' .. i, { cx + 2, cy + 2 }, { cx + sz - 2, cy + sz - 2 }); end
                end
                return w - sz * 4 - 4;
            end };
        end
        if (gear and n == 'xi_stats') then   -- (previews) the Status box
            return { on = true, refresh = function () end, draw = function (dl, x, y, w, h)
                dl:AddRectFilledMultiColor({ x, y + 5 }, { x + w, y + h }, 0xf5502a1c, 0xf5502a1c, 0xf5200c0a, 0xf5200c0a);
                dl:AddRect({ x, y + 5 }, { x + w, y + h }, 0xebbe8878, 5, 0, 1.5);
                dl:AddText({ x + w / 2 - 14, y }, 0xfff6ecec, 'Status');
                local rows = { { 'Acc', '1180' }, { 'Atk', '1032' }, { 'Haste', '26%' }, { 'DT', '-38%' }, { 'MAB', '+412' }, { 'Def', '1210' } };
                local step = (h - 22) / #rows;
                for i, r in ipairs(rows) do
                    dl:AddText({ x + 4, y + 16 + (i - 1) * step }, 0xffd2c8aa, r[1]);
                    dl:AddText({ x + w - 4 - textw(r[2], 'semibold') * 0.62, y + 16 + (i - 1) * step }, 0xffffffff, r[2]);
                end
            end };
        end
        if (n == 'settings') then return { load = function (d) return d; end, save = function () end, register = function () end }; end
        if (n == 'ffi') then return require('ffi'); end
        if (n == 'xi.crystal' or n == 'xi_equip' or n == 'xi_stats' or n == 'xi_vfx'
            or n == 'xi_layout' or n == 'xi_skygrid' or n == 'xi_skillchains' or n == 'xi_burstq' or n == 'xi_theme' or n == 'lockstyle') then error('none in the preview'); end
        if (extra[n] ~= nil) then return extra[n]; end
        local ok, v = pcall(base_require, n);
        if (ok) then return v; end
        return deep();
    end
    env.AshitaCore = deep();
    do   -- a party of you and two trusts (trustsets counts them)
        local NAMES = { [0] = 'Rinna', 'Shantotto II', 'Joachim' };
        local party = setmetatable({
            GetMemberIsActive = function (_, i) return (i <= 2) and 1 or 0; end,
            GetMemberServerId = function (_, i) return (i == 0) and 1 or (0x01000000 + i); end,
            GetMemberName = function (_, i) return NAMES[i] or ''; end,
            GetMemberZone = function () return 133; end, GetMemberTargetIndex = function (_, i) return 100 + i; end,
            GetMemberHPPercent = function () return 100; end, GetMemberMPPercent = function () return 80; end, GetMemberTP = function () return 0; end,
        }, { __index = function () return function () return 0; end; end });
        local mm = setmetatable({ GetParty = function () return party; end }, { __index = function () return function () return deep(); end; end });
        env.AshitaCore = setmetatable({ GetMemoryManager = function () return mm; end }, { __index = function () return function () return deep(); end; end });
    end
    env.bit = bit;
    env.T = function (t) return t or {}; end
    env.ImGuiWindowFlags_NoTitleBar = 1;
    env.xi.panel.page = function (name, fn) st.page = fn; return true; end
    env.xi.panel.remove = function () end;
    env.xi.panel.floating = function () return floating == true; end
    imgui.PushClipRect = function () end; imgui.PopClipRect = function () end;
    imgui.TextDisabled = function (s) emit('text', { 0, 0 }, 12, 0xff8080ff, 'disabled: ' .. s, 'regular'); end
    imgui.GetIO = function () return { DisplaySize = { 640, 480 } }; end
    imgui.IsItemHovered = function () return false; end
    imgui.CalcTextSize = function (str) local w = textw(tostring(str), 'semibold') * imgui.GetFontSize() / 18; return w, imgui.GetFontSize(); end   -- (round 9) two numbers, as the host's binding
    imgui.BeginTooltip = function () end; imgui.EndTooltip = function () end;
    local skin = base_require('xi_skin');
    local grey = setmetatable({}, { __index = function () return { 200, 200, 200 }; end });
    for _, k in ipairs({ 'ELEMENT_COLOR', 'ELEM', 'EL_COLOR' }) do rawset(skin, k, grey); end
    local main = B.load_in(path, env);
    local present = st.events and st.events.d3d_present;
    assert(present, 'no d3d_present');
    local sync = upv(present, 'phone_sync');
    local draw = sync and upv(sync, 'phone_draw');
    local state = upv(present, 'state') or (draw and upv(draw, 'state'));
    return { draw = draw, state = state, env = env, imgui = imgui, kb = kb, present = present };
end

-- the GEO page: idle, an Indi up, a luopan, TP 640 (s: the band's state for its page)
function M.geo_state(now)
    return { now = now or 100, pulse = 0.5, me = 1, buffs = {}, target = nil, members = {}, tp = 640, tp_bonus = 0, mp = 1180, mpp = 82,
        luopan = { hp = 74, effect = 'Geo-Frailty' }, indi_left = 142, ent_left = nil, chain = nil, chain_any = nil,
        status = {}, player = { tp = 640, mp = 1180, mp_max = 1440, mpp = 82, hp = 1900, hp_max = 2000, hpp = 100 }, songs = {}, recast = {} };
end

-- draw the band's page at (x, y, w, h) scaled s into emit
function M.draw(L, emit, x, y, w, h, s, phone_s, tr)   -- tr (round 9): { out = trusts out, set = the set shown }
    if (L.state) then
        for k, v in pairs(L.state) do if (type(k) == 'string' and k:match('^is_') and type(v) == 'boolean') then L.state[k] = true; end end
        L.state.phone_s = phone_s;
        if (L.state.job == nil) then L.state.job = 'MNK'; end
    end
    local cat = upv(L.draw, 'catalog');
    local page = upv(L.draw, 'phone_page_ios') or upv(L.draw, 'phone_page');
    local store = page and upv(page, 'store');
    if (store and store.sets and (store.sets[1] == nil or #store.sets[1].trusts == 0)) then
        store.sets[1] = { name = 'Exp party', trusts = { 'Shantotto II', 'Joachim', 'Kupipi' } };
        store.sets[2] = { name = 'Healers', trusts = { 'Apururu', 'Ygnas' } };
    end
    if (cat ~= nil) then
        cat.built = true;
        -- (trustsets) the catalog's entries for the set, and the party out: Shantotto II and Joachim
        local function norm(x) return (x:lower():gsub('[^a-z0-9]', '')); end
        for i, nm in ipairs({ 'Shantotto II', 'Joachim', 'Kupipi', 'Apururu', 'Ygnas' }) do
            local key = nm:lower();
            cat.by_name[key] = cat.by_name[key] or { name = nm, key = key, pkey = norm((nm:gsub(' II$', ''))), base = norm((nm:gsub(' II$', ''))), id = 900 + i, owned = true, role = 'other',
                job = ({ 'BLM', 'BRD', 'WHM', 'WHM', 'WHM' })[i] };
        end
        local pg = upv(L.draw, 'phone_page_ios') or upv(L.draw, 'phone_page');
        local pt = pg and upv(pg, 'party');
        if (pt ~= nil) then pt.trusts = 2; pt.names = { 'shantotto', 'joachim' }; pt.at = 1e9; end
        if (pt ~= nil and tr ~= nil) then
            local names = { 'shantotto', 'joachim', 'kupipi', 'apururu', 'ygnas' };
            pt.trusts = tr.out; pt.names = {}; for i = 1, tr.out do pt.names[i] = names[i]; end
        end
        local cfg = pg and upv(pg, 'cfg');
        if (cfg ~= nil and tr ~= nil) then cfg.active = tr.set; end
    end
    local dl = B.proxy(emit, x, y, s, L.imgui);
    L.imgui.GetWindowDrawList = function () return dl; end
    L.imgui.SetCursorScreenPos({ 0, 0 });
    L.draw(w / s, h / s);
end

-- the phone's copy (with the phone's xi_band) and the staged one (with the staged xi_band), the iOS look off:
-- false, and an older host without it; floating either way. Equal draw calls, one by one?
function M.equal(a, a_kb, b, b_kb, textw, phone_s)
    local function rec(path, kb, ios, fl)
        local out = {};
        local function emit(...) local t = { ... }; for i, v in ipairs(t) do if (type(v) == 'table') then local o = {}; for _, z in ipairs(v) do o[#o + 1] = ('%.3f'):format(z); end t[i] = table.concat(o, ','); else t[i] = tostring(v); end end out[#out + 1] = table.concat(t, ' '); end
        local L = M.load(path, kb, emit, textw, ios, fl);
        M.draw(L, emit, 300, 400, 300, 166, 0.8, phone_s or M.geo_state());
        return out;
    end
    local n = 0;
    for _, mode in ipairs({ false, 'none' }) do
        for _, fl in ipairs({ false, true }) do
            local on = (mode ~= 'none') and mode or nil;
            local x, y = rec(a, a_kb, on, fl), rec(b, b_kb, on, fl);
            if (#x ~= #y) then return false, ('%s %s float %s: %d calls, %d'):format(b, tostring(mode), tostring(fl), #x, #y); end
            for i = 1, #x do if (x[i] ~= y[i]) then return false, ('%s %s: call %d: %s | %s'):format(b, tostring(mode), i, x[i], y[i]); end end
            for i = 1, #x do if (x[i]:find('%.lua:%d+:')) then return false, b .. ': its page errored: ' .. x[i]; end end
            n = #x;
        end
    end
    return true, ('%s: equal (%d calls a pass)'):format(b, n);
end

return M;
