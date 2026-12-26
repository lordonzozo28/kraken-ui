--[[
  xi_ui_compare -- an item's whole text beside the one it would replace, and what changes (r17o, Onzozo on his level 75
  BST: "Need to know the equipment stats and need to be able to compare equipment"). Drawn inside the page that opened
  it (the Equipment picker, Items, Gear Builder's item picker): no layer of its own, nothing held from the game (the
  picture and the pad take touches as before; it works while moving).

    local Cmp = require('xi_ui_compare')
    Cmp.entry(id, it, extra, more)   -> an entry { id, name, it, extra, where, ... } (more: fields to add)
    Cmp.draw(dl, x, y, w, h, a, b, opts)  -> 'equip' | 'close' | nil
        a: the candidate (an entry), b: what it would replace (an entry or nil)
        opts: { title_a = 'This one', title_b = 'Worn now', equip = label or false, why = text (Equip greyed),
                scroll = id (default 'fu_cmp'), zone = id }

  Text: the game's own (xi_item_info: the item's description, its level and jobs, its augments); the differences only
  from the stat lines the parser reads, a stat only one item has said so; conditional lines (latent, set, enchantment,
  ...) and lines it does not read shown as written, never totalled.
--]]

local K = require('xi_ui_ios');
local I = require('xi_item_info');
local okG, G = pcall(require, 'xi_ui_game');
if (not okG) then G = nil; end

local Cmp = {};
Cmp.last = nil;   -- (previews) the last card drawn: { rects = { equip, close }, rows = diff rows, cols = ... }

-- the main job (id) and level now
function Cmp.me()
    local job, lvl = 0, 0;
    pcall(function ()
        local p = AshitaCore:GetMemoryManager():GetPlayer();
        job, lvl = tonumber(p:GetMainJob()) or 0, tonumber(p:GetMainJobLevel()) or 0;
    end);
    return job, lvl;
end

-- the item's 28 extra bytes where it lies (nil: not read)
function Cmp.extra_at(bag, slot)
    if (bag == nil or slot == nil) then return nil; end
    local x;
    pcall(function () local it = AshitaCore:GetMemoryManager():GetInventory():GetContainerItem(bag, slot); x = it and it.Extra; end);
    return x;
end

function Cmp.entry(id, it, extra, more)
    local e = { id = id, it = it, extra = extra };
    for k, v in pairs(more or {}) do e[k] = v; end
    if (e.name == nil) then e.name = (G and G.item_name and G.item_name(id)) or ('Item ' .. tostring(id)); end
    return e;
end

-- an entry's reading, once per entry
local function read(e)
    if (e == nil) then return nil; end
    if (e._r == nil) then
        local job, lvl = Cmp.me();
        e._r = I.read(e.it, e.extra, job, lvl);
    end
    return e._r;
end
Cmp.read = read;

-- the lines shown as written (conditional ones and those not read), a's that b lacks and b's that a lacks
local function unshared(ra, rb)
    local function set(r)
        local s = {};
        for _, l in ipairs(r and r.parsed.cond or {}) do s[l] = true; end
        for _, l in ipairs(r and r.parsed.text or {}) do s[l] = true; end
        return s;
    end
    local sa, sb = set(ra), set(rb);
    local oa, ob = {}, {};
    local function each(r, other, out)
        for _, k in ipairs({ 'cond', 'text' }) do
            for _, l in ipairs(r and r.parsed[k] or {}) do if (not other[l]) then out[#out + 1] = l; end end
        end
    end
    each(ra, sb, oa); each(rb, sa, ob);
    return oa, ob;
end

-------------------------------------------------------------------------------- layout: a list of things to draw

local function col_ops(ops, e, r, x, y, w, title, C, T)
    local y0 = y;
    local function add(size, col, s, weight) ops[#ops + 1] = { 't', x, y, size, col, s, weight }; y = y + size + 3; end
    local function wrapped(s, size, col, weight) for _, l in ipairs(K.wrap(s, size, w, weight)) do add(size, col, l, weight); end end
    ops[#ops + 1] = { 't', x, y, T.caption, C.label2, title:upper(), 'semibold' };
    y = y + T.caption + 6;
    if (e == nil) then
        wrapped('Nothing worn here', T.caption, C.label3);
        return y - y0;
    end
    wrapped(e.name or '?', 12, C.label, 'semibold');
    if (r.jobs) then wrapped(r.jobs, T.caption, C.label2); end
    if (r.wear_ok == false) then wrapped("Can't wear: " .. tostring(r.wear_why), T.caption, C.orange, 'semibold'); end
    y = y + 2;
    if (#r.lines == 0) then wrapped('No description', T.caption, C.label3); end
    for _, l in ipairs(r.lines) do wrapped(l, T.caption, C.label); end
    if (r.augs) then
        y = y + 2;
        add(T.caption, C.teal, 'Augments', 'semibold');
        for _, l in ipairs(r.augs) do wrapped(l, T.caption, C.teal); end
    end
    return y - y0;
end

function Cmp.layout(a, b, w, opts)
    local C, T = K.C, K.T;
    opts = opts or {};
    local ra, rb = read(a), read(b);
    local ops = {};
    local m = 10;
    local y = 0;
    -- the candidate's picture and name, where it is
    local icon = G and G.item_icon and a and G.item_icon(a.id) or nil;
    local tx = m;
    if (icon) then ops[#ops + 1] = { 'img', icon, m, y + 2, 32 }; tx = m + 32 + 10; end
    ops[#ops + 1] = { 't', tx, y + 1, T.headline, C.label, K.fit(a and a.name or '?', T.headline, w - tx - m, 'semibold'), 'semibold' };
    if (a and a.where) then ops[#ops + 1] = { 't', tx, y + T.headline + 5, T.caption, C.label2, K.fit(a.where, T.caption, w - tx - m) }; end
    y = y + 40;
    if (opts.why) then
        for _, l in ipairs(K.wrap(opts.why, T.footnote, w - 2 * m, 'semibold')) do ops[#ops + 1] = { 't', m, y, T.footnote, C.orange, l, 'semibold' }; y = y + T.footnote + 3; end
        y = y + 4;
    end
    -- what changes
    ops[#ops + 1] = { 't', m, y, T.caption, C.label2, (b and 'IF YOU SWAP' or 'WHAT IT ADDS'), 'semibold' };
    y = y + T.caption + 6;
    local rows = I.diff(ra and ra.parsed, rb and rb.parsed);
    local shown = {};
    for _, r in ipairs(rows) do if (r.d ~= 0 or r.only) then shown[#shown + 1] = r; end end
    local same = #rows - #shown;
    if (#shown == 0) then
        ops[#ops + 1] = { 't', m, y, T.footnote, C.label3, (#rows == 0) and 'No stats either one lists' or 'The same stats' };
        y = y + T.footnote + 6;
    end
    local RH = 20;
    local tagw = K.tw('worn only', T.caption) + 8;
    for i, r in ipairs(shown) do
        if (i % 2 == 0) then ops[#ops + 1] = { 'band', m - 4, y - 2, w - 2 * m + 8, RH }; end
        local up = r.d > 0;
        local col = up and C.green or C.red;
        local val = I.fmt(r.d, r.pct);
        local vw = K.tw(val, T.footnote, 'semibold');
        local tag = (r.only == 'a') and 'this only' or (r.only == 'b') and (opts.tag_b or 'worn only') or nil;
        if (r.only == 'a' and b == nil) then tag = nil; end
        ops[#ops + 1] = { 't', m, y + 1, T.footnote, C.label, K.fit(r.label, T.footnote, w - 2 * m - vw - tagw - 14) };
        if (tag) then ops[#ops + 1] = { 'tr', w - m - vw - 8, y + 2, T.caption, C.label3, tag }; end
        ops[#ops + 1] = { 'tr', w - m, y + 1, T.footnote, col, val, 'semibold' };
        y = y + RH;
    end
    if (same > 0 and #shown > 0) then
        ops[#ops + 1] = { 't', m, y + 2, T.caption, C.label3, ('%d more the same'):format(same) };
        y = y + T.caption + 6;
    end
    -- shown as written, never totalled
    local oa, ob = unshared(ra, rb);
    if (#oa + #ob > 0) then
        y = y + 8;
        ops[#ops + 1] = { 't', m, y, T.caption, C.label2, 'AS WRITTEN (NOT TOTALLED)', 'semibold' };
        y = y + T.caption + 6;
        local function lines(list, who, col)
            for _, l in ipairs(list) do
                for _, wl in ipairs(K.wrap(who .. l, T.caption, w - 2 * m)) do
                    ops[#ops + 1] = { 't', m, y, T.caption, col, wl };
                    y = y + T.caption + 3;
                end
            end
        end
        lines(oa, b and 'This one: ' or '', C.label);
        lines(ob, (opts.title_b or 'Worn now') .. ': ', C.label2);
    end
    y = y + 6;
    -- the two texts side by side
    local gap = 10;
    local cw = math.floor((w - 2 * m - gap) * 0.5);
    ops[#ops + 1] = { 'card', m - 4, y, w - 2 * m + 8, 0 };   -- (its height set below)
    local card = ops[#ops];
    y = y + 8;
    local ha = col_ops(ops, a, ra, m + 4, y, cw - 6, opts.title_a or 'This one', C, T);
    local hb = col_ops(ops, b, rb, m + cw + gap + 2, y, cw - 6, opts.title_b or 'Worn now', C, T);
    ops[#ops + 1] = { 'vline', m + cw + gap * 0.5, y, y + math.max(ha, hb) };
    y = y + math.max(ha, hb) + 6;
    card[5] = y - card[3];
    y = y + 10;
    return ops, y, shown;
end

-------------------------------------------------------------------------------- draw

local FOOT = 56;
function Cmp.draw(dl, x, y, w, h, a, b, opts)
    local C, T = K.C, K.T;
    opts = opts or {};
    local sid = opts.scroll or 'fu_cmp';
    local ops, total, rows = Cmp.layout(a, b, w, opts);
    local bh = h - FOOT;
    local z = K.zone(opts.zone or '##fu_cmp', x, y, w, h);
    local s = K.scroll(sid);
    local off = K.scroll_apply(s, z, 'y', total - bh);
    K.clip(dl, x, y, w, bh);
    for _, o in ipairs(ops) do
        local k = o[1];
        if (k == 't' or k == 'tr') then
            local oy = y + o[3] - off;
            if (oy + o[4] > y and oy < y + bh) then
                if (k == 't') then K.text(dl, x + o[2], oy, o[4], o[5], o[6], o[7]);
                else K.text_r(dl, x + o[2], oy, o[4], o[5], o[6], o[7]); end
            end
        elseif (k == 'img') then
            local oy = y + o[4] - off;
            K.image(dl, o[2], x + o[3], oy, o[5], o[5]);
        elseif (k == 'card' or k == 'band') then
            local oy = y + o[3] - off;
            if (oy + o[5] > y and oy < y + bh) then   -- (only what shows: nothing drawn wholly under the clip)
                if (k == 'card') then K.rect(dl, x + o[2], oy, o[4], o[5], C.grouped, 10);
                else K.rect(dl, x + o[2], oy, o[4], o[5], K.fade(C.label, 10 / 255), 6); end
            end
        elseif (k == 'vline') then
            dl:AddLine({ x + o[2], y + o[3] - off }, { x + o[2], y + o[4] - off }, C.sep, 1);
        end
    end
    K.unclip(dl);
    if (off < total - bh - 1) then K.edge_fade(dl, x, y + bh - 14, w, 14, 'bottom'); end
    K.scrollbar(dl, x + w - 4, y, bh, off, total);
    -- the foot: Equip (the page's own path) and Close
    local fy = y + h - FOOT + 6;
    K.hairline(dl, x + 8, fy - 6, x + w - 8, C.sep);
    local m, gap = 10, 10;
    local bw = (w - 2 * m - gap) * 0.5;
    local res;
    local rects = {};
    if (opts.equip ~= false) then
        local lbl = opts.equip or 'Equip';
        if (opts.why or opts.equip_off) then
            K.rect(dl, x + m, fy, bw, 40, K.fade(C.fill, 0.5), 20);
            K.text_c(dl, x + m, K.vc(fy, 40, T.body), bw, T.body, C.label3, K.fit(lbl, T.body, bw - 12, 'semibold'), 'semibold');
            rects.equip = { x + m, fy, bw, 40, off = true };
        else
            if (K.button(dl, z, x + m, fy, bw, 40, lbl, 'filled', T.body)) then res = 'equip'; end
            rects.equip = { x + m, fy, bw, 40 };
        end
    end
    local cx = (opts.equip ~= false) and (x + m + bw + gap) or (x + m);
    local cw = (opts.equip ~= false) and bw or (w - 2 * m);
    if (K.button(dl, z, cx, fy, cw, 40, 'Close', 'gray', T.body)) then res = 'close'; end
    rects.close = { cx, fy, cw, 40 };
    if (z.swipe == 'right') then res = 'close'; end
    Cmp.last = { rects = rects, rows = rows, total = total, x = x, y = y, w = w, h = h, ops = ops, off = off };
    return res;
end

return Cmp;
