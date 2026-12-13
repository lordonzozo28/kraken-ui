--[[
  xi_ui_native -- (round 17, step 2) Full UI's native pieces from Lua (addons/libs/xi_ui_native.lua): iOS's own search
  fields, menus, alerts, collection views (grids and lists, native reorder, context menus) and panel chrome, built
  and kept by the host (host/ios_native.m; the spec is in host/ios_native.h) over the game view.

  Immediate mode, as ImGui: each frame the layer says what is up (N.search, N.list, N.panel, ...), N.finish sends
  it all as one spec; a kept piece not said for 3 frames goes away (and the host hides everything when no frame
  comes for 0.3 s: Full UI off, the addon gone). Menus and alerts are one shot: N.menu / N.alert with a function
  that gets the picked index (nil: dismissed). What the views report comes back as events, read with N.take(id).

  Every piece has its Layout switch (cfg.nat_search, nat_menus, nat_lists, nat_panels, nat_alerts; Layout ->
  iOS controls) and the drawn version stays for each: N.use(kind) is false with the switch off, in safe mode, off
  iOS (xi.ui.nat missing or false) and in the previews unless they ask (their stand-ins are drawn by render.py).

    N.begin(W, H, cfg, on)    N.finish()    N.use(kind)    N.take(id)
    N.search(id, x, y, w, h, placeholder, text, focus)
    N.menu(id, x, y, w, h, title, items, fn)          items: { title, sf, flags ('d' destructive, 'x' disabled,
                                                      'c' checked, '-' a separator before it) }
    N.alert(id, style, title, message, actions, fn)   style 'alert' | 'sheet'; actions: { title, kind }
    N.list(id, x, y, w, h, layout, cell, reorder, ver, sections)
                                                      sections: { key, title, rows = { key, title, sub, trailing,
                                                      image, flags, menu = { items as N.menu's } } }
    N.live(id, rowkey, trailing, flags)               a row's changing parts without a rebuild
    N.panel(id, x, y, w, h, title, hole, buttons)     hole { x, y, w, h }; buttons 'pin:pin,xmark:close'
    N.env                                             { reduce_motion, reduce_transparency, bold, type_scale, dark }
  (r17f)
    theme line (N.THEME_LINE, off until the host reads it): 'theme\t<style>\t<material>\t<tint>' second in the spec,
      style 'dark' | 'light' (overrideUserInterfaceStyle), material 'glass' (UIGlassEffect, iOS 26+) or 'thin' (the
      systemThinMaterial blur of that style), tint 'r,g,b,a' (0..255, a 0..1) over the material or '' (FFXI blue's
      overlay); from xi_ui_theme's T.native(). N.env.dark: iOS's dark / light (xi.ui.nat_env's 5th value) for Automatic.
    layout 'rows': compact rows (N.row_h: 36 cover / 38 inner) in rounded groups, a real picture (N.item_image),
      small badges (a row's sub: 'E,Rare,Ex,Aug'), the count trailing; flags 's' selecting (an empty circle),
      'c' picked (a filled tick). layout 'grid': sections one under another across the whole width, each its own
      header line (never two headers side by side), the columns centred. N.layout(kind, w, cell, sections) is the
      geometry the host lays out (the previews draw from it and run.lua checks it).
    N.record(id, info, actions, fn)                   one shot: an item's own record as an iOS sheet (picture,
                                                      name, badges, where, its words) and its actions: { title, sf,
                                                      flags ('x' disabled, 'd' destructive, 'k' asks first), reason
                                                      (shown under a disabled one), confirm (the question asked) }
    N.bar(id, x, y, w, h, title, buttons)             kept: a bottom action bar (UIToolbar): buttons { title, sf, flags }
    N.item_image(id)                                  'item:<id>': the game's own item picture, sent once as bytes
--]]

local N = {};
N.on = false;
N.cfg = nil;
N.ev = {};
N.lines = {};
N.sent = nil;          -- the last frame's spec lines (the previews read them)
N.cbs = {};            -- one-shot pieces waiting for their pick: id -> fn
N.done = {};           -- one-shot pieces answered: id -> true until their second end event
N.up_at = {};          -- one-shot pieces sent: id -> the time (no second one while it is up)
N.env = { reduce_motion = false, reduce_transparency = false, bold = false, type_scale = 1 };
N.KINDS = { 'search', 'menus', 'lists', 'panels', 'alerts' };
local idle = 0;        -- frames sent with nothing up (a few, so the host hides what was)
local kept_now, kept_prev = {}, {};   -- the kept pieces said this frame and the last: one not said again goes at once
local env_t = -10;

local function clean(s) return (tostring(s == nil and '' or s):gsub('[\t\r\n]', ' ')); end
local function num(v) return ('%.1f'):format(tonumber(v) or 0); end
local function now() return (os.clock and os.clock()) or 0; end
N.clean = clean;

-- (r17f) off iOS xi.ui.nat is there but answers false (lua_xi.c): then no native piece is ever asked for
N.no_host = false;
function N.available() return (not N.no_host) and xi ~= nil and xi.ui ~= nil and type(xi.ui.nat) == 'function'; end

function N.use(kind)
    if (not N.on) then return false; end
    return N.cfg ~= nil and N.cfg['nat_' .. kind] == true; -- off until switched on (Layout -> iOS controls): not yet tried on the phone
end

local function parse(text)
    for line in tostring(text):gmatch('[^\n]+') do
        local f = {};
        for part in (line .. '\t'):gmatch('(.-)\t') do f[#f + 1] = part; end
        local id, kind = f[1], f[2];
        if (id and kind) then
            if (N.cbs[id] and (kind == 'pick' or kind == 'dismiss')) then
                local fn = N.cbs[id];
                N.cbs[id], N.up_at[id] = nil, nil;
                N.done[id] = true;   -- its other end event (a pick, then the dismiss) is dropped
                pcall(fn, (kind == 'pick') and tonumber(f[3]) or nil);
            elseif (N.done[id] and (kind == 'pick' or kind == 'dismiss')) then
                N.done[id] = nil;
            else
                -- a list's context menu reports as 'id\tmenu\trowkey' then its pick: kept for N.take
                local q = N.ev[id];
                if (q == nil) then q = {}; N.ev[id] = q; end
                if (#q < 64) then q[#q + 1] = { kind = kind, f[3], f[4], f[5], f[6] }; end
            end
        end
    end
end
N.parse = parse;

-- the frame's start: what the views said since the last, iOS's settings (once a second), the spec's first line
function N.begin(W, H, cfg, on)
    N.cfg = cfg;
    N.on = (on ~= false) and N.available();
    if (N.available()) then
        local ok, text = pcall(xi.ui.nat_poll);
        if (ok and type(text) == 'string' and text ~= '') then parse(text); end
        if (xi.ui.nat_env and now() - env_t > 1) then
            env_t = now();
            local ok2, rm, rt, bold, scale, dark = pcall(xi.ui.nat_env);
            if (ok2) then
                N.env.reduce_motion, N.env.reduce_transparency, N.env.bold = rm == true, rt == true, bold == true;
                N.env.type_scale = tonumber(scale) or 1;
                -- (r17f) iOS's appearance for the Automatic theme: nil until the host reports it (then Dark glass)
                if (dark ~= nil) then N.env.dark = dark == true; end
            end
        end
    end
    -- a one-shot piece the host never answered in 60 s (the app went away under it): forgotten
    for id, t in pairs(N.up_at) do
        if (now() - t > 60) then local fn = N.cbs[id]; N.up_at[id], N.cbs[id] = nil, nil; if (fn) then pcall(fn, nil); end end
    end
    N.lines = { ('frame\t%d\t%d'):format(math.floor(W + 0.5), math.floor(H + 0.5)) };
    kept_prev, kept_now = kept_now, {};
end
-- the previews' way to put a one-shot piece up in a state (a menu or an alert as a tap would): run in the frame's draw
N.inject = nil;
function N.run_inject() local f = N.inject; N.inject = nil; if (f) then pcall(f); end end

-- (r17f) the theme's line for the host's UIKit pieces (xi_ui_theme T.native()); off until the host parses it
N.THEME_LINE = false;
function N.theme_line()
    local ok, T = pcall(require, 'xi_ui_theme');
    if (not ok or type(T) ~= 'table' or not T.native) then return nil; end
    local t = T.native();
    local tint = t.tint and ('%d,%d,%d,%.2f'):format(t.tint[1], t.tint[2], t.tint[3], t.tint[4]) or '';
    return table.concat({ 'theme', t.style or 'dark', t.material or 'glass', tint }, '\t');
end
function N.finish()
    if (N.THEME_LINE and #N.lines > 1) then local tl = N.theme_line(); if (tl) then table.insert(N.lines, 2, tl); end end
    for id, _ in pairs(kept_prev) do if (not kept_now[id]) then N.lines[#N.lines + 1] = 'hide\t' .. clean(id); end end
    N.sent = N.lines;
    if (not N.available()) then return; end
    if (#N.lines > 1) then idle = 0; else idle = idle + 1; end
    if (idle <= 5) then
        local ok, took = pcall(xi.ui.nat, table.concat(N.lines, '\n'));
        if (ok and took == false) then N.no_host = true; end
    end
end

function N.take(id)
    local q = N.ev[id];
    N.ev[id] = nil;
    return q or {};
end

local function add(s) N.lines[#N.lines + 1] = s; end

function N.search(id, x, y, w, h, placeholder, text, focus)
    kept_now[id] = true;
    add(table.concat({ 'search', clean(id), num(x), num(y), num(w), num(h), clean(placeholder), clean(text), focus and '1' or '0' }, '\t'));
end

local function items_of(items, out, prefix)
    for i, it in ipairs(items or {}) do
        out[#out + 1] = table.concat({ prefix or 'i', tostring(i), clean(it.title or it[1]), clean(it.sf or it[2] or ''), clean(it.flags or it[3] or '') }, '\t');
    end
end

function N.is_up(id) return N.up_at[id] ~= nil; end

function N.menu(id, x, y, w, h, title, items, fn)
    if (N.up_at[id]) then return false; end
    local out = { table.concat({ 'menu', clean(id), num(x), num(y), num(w), num(h), clean(title) }, '\t') };
    items_of(items, out);
    for _, l in ipairs(out) do add(l); end
    N.cbs[id], N.up_at[id] = fn or function () end, now();
    return true;
end

function N.alert(id, style, title, message, actions, fn)
    if (N.up_at[id]) then return false; end
    add(table.concat({ 'alert', clean(id), (style == 'sheet') and 'sheet' or 'alert', clean(title), clean(message) }, '\t'));
    for i, a in ipairs(actions or {}) do add(table.concat({ 'a', tostring(i), clean(a.title or a[1]), clean(a.kind or a[2] or 'default') }, '\t')); end
    N.cbs[id], N.up_at[id] = fn or function () end, now();
    return true;
end

-- the rows go only when ver changes (the host rebuilds then); a frame with the same ver sends the frame line alone
local list_ver = {};
function N.list(id, x, y, w, h, layout, cell, reorder, ver, sections)
    ver = tostring(ver or '');
    kept_now[id] = true;
    add(table.concat({ 'list', clean(id), num(x), num(y), num(w), num(h), layout or 'list', num(cell or 0), reorder and '1' or '0', clean(ver) }, '\t'));
    local L = N.layouts[id];
    if (L == nil or list_ver[id] ~= ver or L.w ~= w or L.cell ~= cell) then
        L = { geo = N.layout(layout, w, cell, sections or (L and L.sections)), sections = sections or (L and L.sections) };
        N.layouts[id] = L;
    end
    L.x, L.y, L.w, L.h, L.kind, L.cell = x, y, w, h, layout, cell;
    if (list_ver[id] == ver) then return; end
    list_ver[id] = ver;
    for _, s in ipairs(sections or {}) do
        add(table.concat({ 's', clean(s.key or s.title), clean(s.title) }, '\t'));
        for _, r in ipairs(s.rows or {}) do
            add(table.concat({ 'r', clean(r.key or r.title), clean(r.title), clean(r.sub), clean(r.trailing), clean(r.image), clean(r.flags) }, '\t'));
            for i, m in ipairs(r.menu or {}) do
                add(table.concat({ 'm', clean(r.key or r.title), tostring(i), clean(m.title or m[1]), clean(m.sf or m[2] or ''), clean(m.flags or m[3] or ''), clean(m.reason or m[4] or '') }, '\t'));
            end
        end
    end
end
function N.forget(id) list_ver[id] = nil; end   -- (the rows again next frame)
function N.reset() list_ver, kept_now, kept_prev, N.up_at, N.cbs, N.ev, N.layouts = {}, {}, {}, {}, {}, {}, {}; end   -- (the previews: a state from nothing)

function N.live(id, rowkey, trailing, flags)
    add(table.concat({ 'live', clean(id), clean(rowkey), clean(trailing), clean(flags) }, '\t'));
end

function N.panel(id, x, y, w, h, title, hole, buttons)
    hole = hole or { 0, 0, 0, 0 };
    kept_now[id] = true;
    add(table.concat({ 'panel', clean(id), num(x), num(y), num(w), num(h), clean(title),
        num(hole[1]), num(hole[2]), num(hole[3]), num(hole[4]), clean(buttons or '') }, '\t'));
end

function N.hide(id) add('hide\t' .. clean(id)); end

-- (r17f) an item's own record: the sheet's lines, then its actions; fn(i) with the action picked (nil: closed)
function N.record(id, info, actions, fn)
    if (N.up_at[id]) then return false; end
    add(table.concat({ 'record', clean(id), clean(info.title), clean(info.sub), clean(info.image), clean(info.body), clean(info.badges) }, '\t'));
    for i, a in ipairs(actions or {}) do
        add(table.concat({ 'a', tostring(i), clean(a.title or a[1]), clean(a.sf or a[2] or ''), clean(a.flags or a[3] or ''),
            clean(a.reason or a[4] or ''), clean(a.confirm or a[5] or '') }, '\t'));
    end
    N.cbs[id], N.up_at[id] = fn or function () end, now();
    return true;
end

-- (r17f) a bottom action bar (kept while sent): its events are 'button' with the index
function N.bar(id, x, y, w, h, title, buttons)
    kept_now[id] = true;
    add(table.concat({ 'bar', clean(id), num(x), num(y), num(w), num(h), clean(title) }, '\t'));
    for i, b in ipairs(buttons or {}) do add(table.concat({ 'b', tostring(i), clean(b.title or b[1]), clean(b.sf or b[2] or ''), clean(b.flags or b[3] or '') }, '\t')); end
end

-- (r17f) the compact row's height: about the game's own list density (Onzozo: "less padding on every menu")
function N.row_h(compact) return compact and 36 or 38; end
N.ROWS = { inset = 8, head = 22, gap = 8, radius = 10 };
N.GRID = { head = 22, gap = 8 };

-- (r17f) the geometry the host's compositional layouts give (host/ios_native.m layout_for: the same numbers), in the
-- list's own coordinates: { h = content height, heads = { { x, y, w, h, title } }, cells = { { x, y, w, h, key } } }
function N.layout(kind, w, cell, sections)
    local out = { h = 0, heads = {}, cells = {} };
    local y = 0;
    if (kind == 'rows') then
        local R = N.ROWS;
        local rh = (cell and cell > 0) and cell or 38;
        for _, s in ipairs(sections or {}) do
            if ((s.title or '') ~= '') then out.heads[#out.heads + 1] = { R.inset + 8, y, w - 2 * R.inset - 8, R.head, s.title }; y = y + R.head; end
            for _, r in ipairs(s.rows or {}) do out.cells[#out.cells + 1] = { R.inset, y, w - 2 * R.inset, rh, r.key or r.title }; y = y + rh; end
            y = y + R.gap;
        end
    elseif (kind == 'grid') then
        local p = (cell and cell > 0) and cell or 46;
        local cols = math.max(1, math.floor(w / p));
        local lead = math.floor((w - cols * p) * 0.5);
        for _, s in ipairs(sections or {}) do
            out.heads[#out.heads + 1] = { lead + 4, y, cols * p - 8, N.GRID.head, s.title or '' };
            y = y + N.GRID.head;
            local n = #(s.rows or {});
            for i, r in ipairs(s.rows or {}) do
                local c, rr = (i - 1) % cols, math.floor((i - 1) / cols);
                out.cells[#out.cells + 1] = { lead + c * p, y + rr * p, p, p, r.key or r.title };
            end
            y = y + math.max(1, math.ceil(n / cols)) * p + N.GRID.gap;
        end
    end
    out.h = y;
    return out;
end
N.layouts = {};        -- id -> { x, y, w, h, kind, cell, geo }: the last one sent (the previews and run.lua read it)

-- (r17f) the game's own picture of an item for iOS's views: its resource's bitmap (a BMP) sent to the host once, under
-- the key 'item:<id>' (the host keys opaque black out, as the game's D3DX load does); the key either way
local sent_img = {};
function N.item_image(id)
    id = tonumber(id) or 0;
    if (id <= 0) then return ''; end
    local key = 'item:' .. id;
    if (sent_img[id] == nil and xi and xi.ui and type(xi.ui.nat_image) == 'function') then
        sent_img[id] = false;
        pcall(function ()
            local ffi = require('ffi');
            local it = AshitaCore:GetResourceManager():GetItemById(id);
            if (it ~= nil and it.Bitmap ~= nil and (tonumber(it.ImageSize) or 0) > 0) then
                xi.ui.nat_image(key, ffi.string(it.Bitmap, tonumber(it.ImageSize)));
                sent_img[id] = true;
            end
        end);
    end
    return key;
end

-- an action's picture as a file the host can open (the generated icon set under addons/libs/xi_icons), or nil:
-- xi_icons' own lookup asked with xi_skin's loader swapped for one that only says where the file is
local path_cache = {};
function N.icon_path(kind, name)
    if (type(name) ~= 'string' or name == '') then return nil; end
    local key = (kind or '') .. ':' .. name;
    local p = path_cache[key];
    if (p ~= nil) then return p or nil; end
    p = false;
    local okI, I = pcall(require, 'xi_icons');
    local okS, skin = pcall(require, 'xi_skin');
    local root = N.icon_root or (xi and xi.info and xi.info.root);   -- (icon_root: the previews' read-only copy)
    if (okI and okS and type(I) == 'table' and type(skin) == 'table' and type(root) == 'string') then
        local real = skin.file;
        local found;
        skin.file = function (rel)
            local f = root .. 'addons/libs/' .. rel .. '.png';
            local fh = io.open(f, 'rb');
            if (fh) then fh:close(); found = f; return f; end
            return nil;
        end
        local fn = (kind == 'ma' or kind == 'song') and I.ma or (kind == 'ws') and I.ws or (kind == 'x') and (I.label or I.x) or I.ja;
        pcall(fn, name);
        skin.file = real;
        p = found or false;
    end
    path_cache[key] = p;
    return p or nil;
end

return N;
