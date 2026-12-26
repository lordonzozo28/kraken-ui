--[[ xi_ui_prompts.lua (r17f, lane prompts): the cards a game question becomes, so Onzozo always sees what he is
answering (Onzozo: "the dialog boxes that have a question, it's yes or no. It doesn't tell me what I'm saying yes or
no to") and never a pop-up asking whether to open a pop-up (Onzozo: "I feel like it's all or nothing").

xi_ui_generic (the safety net) decides what the front window is and hands its rows here (Gen.draw); P picks a shape:

  talk    - a choice / query / a short yes-no-maybe, in an event or out of one (docs/fullui-theme-spec.md "Talk card"):
            content-width (470 pt at most), centred above the band; the NPC's name and a 36 pt portrait slot; the
            question at 16 pt in full (wrapped); the choices as full-width 42 pt pills (the game's cursor on one:
            tok.sel with its ring); an X at the top right (the game's Escape); a swipe down closes (Escape)
  alert   - a two-item yes / no (one a cancel): the spec's Alert - a scrim, the question as the 17 pt bold title,
            the speaker / window in 14 pt text2, two side-by-side 46 pt pills (Cancel: fill, the other: tok.pill, solid)
  number  - a number's entry: a big number (the host's t.value when it gives one, else how far it has been moved),
            -10 - + +10, OK and Back
  (nil)   - anything else stays the safety net's list sheet (long lists, whole windows)

Every card: the question is never empty (the window's own words, else the NPC's last line, else what it is); every
choice is xi.ui.pick(item) through env.pick; X / Back / a swipe down is env.press('escape'); "Show original" is a
small plain secondary button at the foot, never asked about first. Rows read r.cap when the host gives a caption (host
request B: the event's option text), else "Choice N".

P.draw returns the record the previews check (Gen.last): { shape, kind, name, question, rows, tappable, taps =
{ { item, rect } }, x = rect, back = rect, original = true, keys = { { label, key, n, rect } }, rect }. --]]
local K = require('xi_ui_ios');
local okTh, Th = pcall(require, 'xi_ui_theme');
if (not okTh) then Th = nil; end
local P = {};

P.TALK_MAX = 8;        -- more choices than this: the list sheet (it scrolls)
P.TALK_W = 470;        -- the talk card's width at most (the inner screen)
P.ALERT_W = 330;
P.NUM_W = 380;
P.CHOICE_H = 42;       -- the spec's talk choices
P.PILL_H = 46;         -- the spec's alert pills
P.num = { key = nil, moved = 0 };   -- the number card's own count of the presses (when the host gives no value)

-- two ImGui colours (u32) mixed, channel by channel (a pressed / faded mix)
function P.lerp(a, b, f)
    local out, m = 0, 1;
    for _ = 1, 4 do
        local ca, cb = a % 256, b % 256;
        out = out + math.floor(ca + (cb - ca) * f + 0.5) * m;
        a, b, m = math.floor(a / 256), math.floor(b / 256), m * 256;
    end
    return out;
end

local function tok() return (Th and Th.tok) or {}; end
local function white() return (Th and Th.BASE and Th.BASE.label) or K.C.label; end   -- text on the blue pill

-- which card: nil keeps the list sheet
function P.shape(kind, rows, has_question, event, name)
    local n = #rows;
    if (kind == 'number') then return 'number'; end
    if (kind == 'whole' or n == 0) then return nil; end
    if (kind == 'yesno' and n == 2) then return 'alert'; end
    local q = tostring(name or ''):lower();
    local asks = q:find('query', 1, true) or q:find('yn', 1, true);
    if (n <= P.TALK_MAX and (event or has_question or kind == 'yesno' or asks)) then return 'talk'; end
    return nil;
end

-- a pill: the theme's fill or (primary) the pill's solid blue, the cursor's selection and ring, pressed dimmed
local function pill(dl, z, x, y, w, h, label, o)
    local C, t = K.C, tok();
    local pressed = K.hit(z, 'press', x, y, w, h);
    local r = h * 0.5;
    local fg = o.dim and C.label2 or C.label;
    if (o.primary and t.pill) then
        -- (r17f2 flat) one solid fill, the pill's deeper stop (no vertical gradient bands)
        local b = t.pill[2];
        K.rect(dl, x, y, w, h, pressed and K.fade(b, 0.6) or b, r);
        fg = white();
    else
        K.rect(dl, x, y, w, h, pressed and C.fill2 or (t.fill or C.fill), r);
        if (o.sel and t.sel) then
            K.rect(dl, x, y, w, h, t.sel, r);
            dl:AddRect({ x, y }, { x + w, y + h }, t.sel_ring or C.tint, r, 0, t.sel_ring_w or 2);
        end
    end
    local size = o.size or 15;
    local s = K.fit(label, size, w - 28, 'semibold');
    K.text_c(dl, x, K.vc(y, h, size), w, size, fg, s, 'semibold');
    return K.hit(z, 'tap', x, y, w, h);
end
P.pill = pill;

-- the X at a card's top right: a 30 pt disc in a 44 pt target
local function close_x(dl, z, cx, cy)
    local C = K.C;
    local pressed = K.hit(z, 'press', cx - 22, cy - 22, 44, 44);
    K.circle(dl, cx, cy, 15, pressed and C.fill2 or (tok().fill or C.fill));
    K.glyph(dl, 'xmark', cx, cy, 20, C.label2, 2);
    return K.hit(z, 'tap', cx - 22, cy - 22, 44, 44), { cx - 22, cy - 22, 44, 44 };
end

-- "Show original": the small plain secondary button (never a question about it)
local function original(dl, z, cx, y, env, rec)
    if (not env.show_original_on) then return; end   -- (r17f1) Show original gone (Onzozo: "it kind of wrecks the game")
    local C = K.C;
    local label = 'Show original';
    local w = K.tw(label, 13, 'regular') + 28;
    local x = cx - w * 0.5;
    local pressed = K.hit(z, 'press', x, y, w, 44);
    K.text_c(dl, x, K.vc(y, 44, 13), w, 13, pressed and C.label3 or C.label2, label);
    rec.original, rec.original_rect, rec.original_style = true, { x, y, w, 44 }, 'plain';
    if (K.hit(z, 'tap', x, y, w, 44)) then env.show_original(); end
end

local function panel(dl, env, x, y, w, h, r)
    if (Th and Th.glass) then
        if (K.shadow) then K.shadow(dl, x, y, w, h, r, 2); end
        Th.glass(dl, x, y, w, h, r, true);
    else env.material(dl, x, y, w, h, r, 248); end
end

-- where a card may sit: its width at most `want`, centred over the band (turned: in the gap between the pads)
local function place(env, want)
    local x0, w0 = env.x, env.w;
    if (not env.land and env.W) then x0, w0 = 12, env.W - 24; end
    local w = math.min(want, w0);
    return math.floor(x0 + (w0 - w) * 0.5), w;
end

local function speaker_line(info)
    if (info.who and info.who ~= '') then return info.who; end
    return info.title or 'A question';
end

-------------------------------------------------------------------------------- talk

function P.talk(dl, env, info)
    local C = K.C;
    local rows = info.rows;
    local x, w = place(env, P.TALK_W);
    local pad = 16;
    local qlines = K.wrap(info.question, 16, w - 2 * pad, 'regular');
    local n = #rows;
    local ch = n * P.CHOICE_H + (n - 1) * 6;
    -- tight (turned on the cover): Show original moves up into the head beside the X, the foot goes
    local tight = false;
    local foot = env.show_original_on and (4 + 44) or 16;   -- (polish: no empty Show original row: it is off, Onzozo's r17f1 call)
    local function height(nq) return 12 + 36 + (tight and 6 or 10) + nq * 21 + (tight and 8 or 12) + ch + (tight and 12 or foot); end
    local room = env.bottom - env.top;
    -- the question in full where it fits; else as many lines as do (the last one ...), never fewer than two
    local nq = #qlines;
    while (nq > 2 and height(nq) > room) do nq = nq - 1; end
    if (height(nq) > room) then tight = true; end
    while (nq > 2 and height(nq) > room) do nq = nq - 1; end
    if (height(nq) > room) then return nil; end   -- (the list sheet then: it scrolls)
    if (nq < #qlines) then
        local rest = table.concat(qlines, ' ', nq);
        qlines[nq] = K.fit(rest, 16, w - 2 * pad, 'regular');
    end
    local h = height(nq);
    local y = env.bottom - h;
    local a = K.appear('fu_prompt_talk', true);
    y = y + math.floor((1 - a) * 40);
    env.hit(x, y, w, h);
    if (env.claim) then env.claim('prompt', x, y, w, h); end
    panel(dl, env, x, y, w, h, Th and Th.radius and Th.radius.talk or 28);
    local z = K.zone('##fu_prompt', x, y, w, h);
    local rec = { shape = 'talk', kind = info.kind, name = info.name, question = info.question, rows = n, tappable = 0, taps = {}, rect = { x, y, w, h } };
    -- the head: the portrait slot (36), the speaker, the X
    local py = y + 12;
    K.circle(dl, x + pad + 18, py + 18, 18, tok().fill or C.fill);
    if (info.who and info.who ~= '') then
        K.text_c(dl, x + pad, K.vc(py, 36, 16), 36, 16, C.label, info.who:sub(1, 1):upper(), 'semibold');
    else
        K.glyph(dl, 'chat', x + pad + 18, py + 18, 20, C.label2);
    end
    local ow = tight and (K.tw('Show original', 13, 'regular') + 28) or 0;
    K.text(dl, x + pad + 46, K.vc(py, 36, 13), 13, C.label2, K.fit(speaker_line(info), 13, w - 2 * pad - 46 - 44 - ow, 'semibold'), 'semibold');
    local xt, xr = close_x(dl, z, x + w - pad - 15, py + 18);
    rec.x, rec.back = xr, xr;
    -- the question, in full
    local qy = py + 36 + (tight and 6 or 10);
    for i = 1, nq do K.text(dl, x + pad, qy + (i - 1) * 21, 16, C.label, qlines[i]); end
    -- the choices
    local cy = qy + nq * 21 + (tight and 8 or 12);
    for i, r in ipairs(rows) do
        local ry = cy + (i - 1) * (P.CHOICE_H + 6);
        if (pill(dl, z, x + pad, ry, w - 2 * pad, P.CHOICE_H, r.title, { sel = r.cursor, dim = not r.known })) then env.pick(r.item, r.title); end
        rec.taps[i] = { item = r.item, rect = { x + pad, ry, w - 2 * pad, P.CHOICE_H } };
    end
    rec.tappable = n;
    if (tight) then original(dl, z, x + w - pad - 30 - 4 - ow * 0.5, py - 4, env, rec);
    else original(dl, z, x + w * 0.5, cy + ch + 4, env, rec); end
    rec.tight = tight;
    if (xt or z.swipe == 'down') then env.press('escape'); end
    return rec;
end

-------------------------------------------------------------------------------- alert

function P.alert(dl, env, info)
    local C, t = K.C, tok();
    local rows = info.rows;
    local x, w = place(env, P.ALERT_W);
    local pad = 20;
    local tl = K.wrap(info.question, 17, w - 2 * 44, 'bold');   -- (centred clear of the X on both sides)
    -- the message: who asks (or the window's name); nothing when that is only "A question" again
    local msg = speaker_line(info);
    local ml = (msg ~= 'A question' and msg ~= 'Game window') and K.wrap(msg, 14, w - 2 * pad, 'regular') or {};
    if (#ml > 2) then ml = { ml[1], K.fit(table.concat(ml, ' ', 2), 14, w - 2 * pad) }; end
    local foot = env.show_original_on and (4 + 44) or 18;   -- (polish: the card ends under its pills)
    local function height(nt) return 20 + nt * 22 + 6 + #ml * 18 + 18 + P.PILL_H + foot; end
    local room = env.bottom - env.top;
    local nt = #tl;
    while (nt > 2 and height(nt) > room) do nt = nt - 1; end
    if (height(nt) > room) then return nil; end
    if (nt < #tl) then tl[nt] = K.fit(table.concat(tl, ' ', nt), 17, w - 2 * 44, 'bold'); end
    local h = height(nt);
    local y = math.floor(env.top + (room - h) * 0.5);
    -- the scrim (the whole screen is the alert's, as iOS's)
    if (env.W and env.H and t.scrim) then K.rect(dl, 0, 0, env.W, env.H, t.scrim, 0); end
    if (env.hit_screen) then env.hit_screen(); else env.hit(x, y, w, h); end
    if (env.claim) then env.claim('prompt', x, y, w, h); end
    panel(dl, env, x, y, w, h, Th and Th.radius and Th.radius.alert or 30);
    local z = K.zone('##fu_prompt', x, y, w, h);
    local rec = { shape = 'alert', kind = info.kind, name = info.name, question = info.question, rows = #rows, tappable = 0, taps = {}, rect = { x, y, w, h } };
    local xt, xr = close_x(dl, z, x + w - 12 - 15, y + 12 + 15);
    rec.x = xr;
    local ty = y + 20;
    for i = 1, nt do K.text_c(dl, x + 44, ty + (i - 1) * 22, w - 88, 17, C.label, tl[i], 'bold'); end
    local my = ty + nt * 22 + 6;
    for i, s in ipairs(ml) do K.text_c(dl, x + pad, my + (i - 1) * 18, w - 2 * pad, 14, C.label2, s); end
    -- the pills: Cancel (the window's cancel row) left in fill, the other the pill's solid blue
    local order = { rows[1], rows[2] };
    if (rows[1].cancel and not rows[2].cancel) then order = { rows[1], rows[2] };
    elseif (rows[2].cancel and not rows[1].cancel) then order = { rows[2], rows[1] }; end
    local py = my + #ml * 18 + 18;
    local pw = (w - 2 * 16 - 10) * 0.5;
    for k, r in ipairs(order) do
        local px = x + 16 + (k - 1) * (pw + 10);
        local primary = (k == 2);
        if (pill(dl, z, px, py, pw, P.PILL_H, r.title, { primary = primary, sel = (not primary) and r.cursor, size = 16 })) then env.pick(r.item, r.title); end
        local idx = (r == rows[1]) and 1 or 2;
        rec.taps[idx] = { item = r.item, rect = { px, py, pw, P.PILL_H } };
        if (not primary) then rec.back = { px, py, pw, P.PILL_H }; rec.back_pick = r.item; end
    end
    rec.tappable = 2;
    original(dl, z, x + w * 0.5, py + P.PILL_H + 4, env, rec);
    if (xt or z.swipe == 'down') then env.press('escape'); end
    return rec;
end

-------------------------------------------------------------------------------- number

P.KEYS = { { '-10', 'down', 10 }, { '-', 'down', 1 }, { '+', 'up', 1 }, { '+10', 'up', 10 } };

function P.number(dl, env, info)
    local C = K.C;
    local x, w = place(env, P.NUM_W);
    local pad = 16;
    local key = tostring(info.name);
    if (P.num.key ~= key) then P.num.key, P.num.moved = key, 0; end
    local ql = K.wrap(info.question, 14, w - 2 * pad - 44, 'regular');
    if (#ql > 3) then ql = { ql[1], ql[2], K.fit(table.concat(ql, ' ', 3), 14, w - 2 * pad - 44) }; end
    local h = 16 + 22 + 4 + #ql * 18 + 10 + 52 + 10 + 46 + 10 + P.PILL_H + 4 + 44;
    local room = env.bottom - env.top;
    local tight = h > room;
    if (tight) then h = h - 52 - 10; end   -- (turned on the cover: the number shares the head's line)
    if (h > room) then return nil; end
    local y = env.bottom - h;
    local a = K.appear('fu_prompt_num', true);
    y = y + math.floor((1 - a) * 40);
    env.hit(x, y, w, h);
    if (env.claim) then env.claim('prompt', x, y, w, h); end
    panel(dl, env, x, y, w, h, 28);
    local z = K.zone('##fu_prompt', x, y, w, h);
    local rec = { shape = 'number', kind = info.kind, name = info.name, question = info.question, rows = 0, tappable = 0, taps = {}, keys = {}, rect = { x, y, w, h } };
    K.text(dl, x + pad, y + 16, 17, C.label, K.fit(info.title or 'How many?', 17, w - 2 * pad - 44, 'bold'), 'bold');
    local xt, xr = close_x(dl, z, x + w - pad - 15, y + 16 + 11);
    rec.x = xr;
    local qy = y + 16 + 22 + 4;
    for i, s in ipairs(ql) do K.text(dl, x + pad, qy + (i - 1) * 18, 14, C.label2, s); end
    -- the big number: the game's (the host's t.value) when known, else how far the keys have moved it
    local big, cap;
    if (info.value ~= nil) then big, cap = tostring(info.value), nil;
    elseif (P.num.moved == 0) then big, cap = '-', 'The game\'s amount';
    else big, cap = ('%+d'):format(P.num.moved), 'from the game\'s amount'; end
    rec.value = big;
    local ny = qy + #ql * 18 + 10;
    if (tight) then
        K.text_r(dl, x + w - pad - 44, y + 14, 22, C.label, big, 'bold');
    else
        local bw = K.tw(big, 40, 'bold');
        K.text(dl, x + (w - bw) * 0.5, ny, 40, C.label, big, 'bold');
        if (cap) then K.text_c(dl, x, ny + 42, w, 11, C.label3, cap); end
        ny = ny + 52 + 10;
    end
    local kw = (w - 2 * pad - 3 * 8) / 4;
    for i, k in ipairs(P.KEYS) do
        local kx = x + pad + (i - 1) * (kw + 8);
        if (pill(dl, z, kx, ny, kw, 46, k[1], { size = 18 })) then
            for _ = 1, k[3] do env.press(k[2]); end
            P.num.moved = P.num.moved + (k[2] == 'up' and k[3] or -k[3]);
        end
        rec.keys[i] = { label = k[1], key = k[2], n = k[3], rect = { kx, ny, kw, 46 } };
    end
    local by = ny + 46 + 10;
    local bw = (w - 2 * pad - 10) * 0.5;
    if (pill(dl, z, x + pad, by, bw, P.PILL_H, 'Back', { size = 16 })) then env.press('escape'); end
    rec.back = { x + pad, by, bw, P.PILL_H };
    if (pill(dl, z, x + pad + bw + 10, by, bw, P.PILL_H, 'OK', { primary = true, size = 16 })) then env.press('enter'); P.num.moved = 0; end
    rec.ok = { x + pad + bw + 10, by, bw, P.PILL_H };
    original(dl, z, x + w * 0.5, by + P.PILL_H + 4, env, rec);
    if (xt or z.swipe == 'down') then env.press('escape'); end
    return rec;
end

function P.draw(shape, dl, env, info)
    if (shape == 'talk') then return P.talk(dl, env, info); end
    if (shape == 'alert') then return P.alert(dl, env, info); end
    if (shape == 'number') then return P.number(dl, env, info); end
    return nil;
end

return P;
