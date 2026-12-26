--[[ xi_ui_targeting.lua (r17f, lane "targeting"): the pieces of Onzozo's targeting items 3, 6, 7, 8 and 9 that do not need
the float layer's locals - sizes, the thumb zone, the theme's primary / glass buttons, the round fan's layout (a
pure function, so the previews can check it) and the fan's items per target.

Onzozo (7 Dec): "the monsters in vicinity target nameplates ... should be on the right-hand pane up against the right
wall, so they're easy to reach with a thumb. So if I press River Crab, I can press attack right next to it"; "if I
just tap the screen, I get the game menu ... maybe they're just bigger circle buttons fanned out"; "an X to hit the
back button, so I don't need to pull up the D-pad"; "there's no cursor to tell me if I'm targeting it".

docs/fullui-theme-spec.md, components: mob chips 40 high, at least 150 wide, 8 apart, a claim dot, the distance at
the right, a 2.5 pt HP bar; the fan's buttons Attack 68, the others 54, X 38 (always there on a target), round
glass on an arc in thumb reach with small glass label capsules under each; Attack is the primary (the flat red,
a hairline, a red glow; r17f2: flat, no inner top highlight). Every colour from K.C or the theme's tokens (xi_ui_theme).

xi_ui_float reaches this as F.Targeting (pcall-required: a broken file never takes the layer down). --]]
local K = require('xi_ui_ios');
local okT, T = pcall(require, 'xi_ui_theme');
if (not okT) then T = nil; end
local Tg = {};

-- sizes (the theme spec's; T.size when the theme module is there)
Tg.CHIP_H, Tg.CHIP_GAP, Tg.CHIP_W, Tg.CHIPS = 40, 8, 150, 3;
-- (visuals, Onzozo 8 Dec: "when I'm running around ... my right hand is doing the camera control, the attack icons ...
-- get into where I would naturally put my thumb") the chips sit HIGH on the right, above where the camera thumb rests
-- (its lower third), under the party; Tg.ZONE_LOW is the old thumb zone, used only when the party leaves no room up there
Tg.ZONE = { up = { 0.30, 0.52 }, land = { 0.14, 0.46 } };
Tg.ZONE_LOW = { up = { 0.45, 0.75 }, land = { 0.35, 0.80 } };
Tg.CAPSULE_S = 5;
Tg.ZONE_MAX = 0.62;   -- (visuals) the furthest down the high chips go to stay under a long party   -- (visuals) seconds the actions stay out beside a newly picked target (tap its chip again: Attack)
Tg.FAN = { primary = 68, other = 54, x = 38, max = 5, label_h = 18, label_gap = 4, margin = 6, labels = false };   -- (visuals: icons alone)
if (T and T.size) then
    local s = T.size;
    if (s.mob_chip) then Tg.CHIP_W, Tg.CHIP_H = s.mob_chip[1], s.mob_chip[2]; end
    if (s.fan) then Tg.FAN.primary, Tg.FAN.other, Tg.FAN.x = s.fan.primary, s.fan.other, s.fan.x; end
end
Tg.CHIP_W = 136;   -- (visuals, Onzozo: "they're kind of wide") narrower, flush against the screen's side
-- (r17r3, Onzozo: "lets not make it taller, but still make it less protruding out") 86 wide (was 136), the same 40 tall
-- and 8 apart (the touch rows 48, meeting: no dead strip between)
Tg.CHIP_W, Tg.CHIP_H, Tg.CHIP_GAP = 86, 40, 8;

function Tg.zone(land, low) local Z = low and Tg.ZONE_LOW or Tg.ZONE; local z = land and Z.land or Z.up; return z[1], z[2]; end

local function tok() return (T and T.tok) or {}; end
Tg.tok = tok;

-- a colour between two (ImGui's u32: A B G R), for the gradients: computed from the tokens, never a literal
local function parts(c)
    local a = math.floor(c / 16777216); c = c - a * 16777216;
    local b = math.floor(c / 65536); c = c - b * 65536;
    local g = math.floor(c / 256);
    return c - g * 256, g, b, a;
end
function Tg.mix(c1, c2, t)
    local r1, g1, b1, a1 = parts(c1);
    local r2, g2, b2, a2 = parts(c2);
    return K.rgba(r1 + (r2 - r1) * t, g1 + (g2 - g1) * t, b1 + (b2 - b1) * t, a1 + (a2 - a1) * t);
end

-- the primary button (Attack): the theme's red (tok.primary; tok.pill for Talk / Tell) as one flat fill, a soft glow in
-- its own colour, a hairline. (r17f2 flat: no vertical gradient, no inner top highlight; the deeper stop [2] is the
-- fill so white text on it reads as before at its bottom)
function Tg.primary(dl, x, y, w, h, r, pressed, grad)
    local t = tok();
    grad = grad or t.primary or { K.C.red, K.C.red };
    for k = 3, 1, -1 do K.rect(dl, x - k * 1.5, y - k * 1.5 + 1.5, w + k * 3, h + k * 3, K.fade(grad[2], 0.08), r + k * 1.5); end
    K.rect(dl, x, y, w, h, pressed and K.fade(grad[2], 0.75) or grad[2], r);
    K.stroke(dl, x, y, w, h, t.stroke or K.C.rim, r, 1);
end

-- a glass button in the theme (two layers of the theme's glass: readable over a bright sky and a dark cave), an
-- optional colour through it, the selection fill while pressed
function Tg.glass(dl, x, y, w, h, r, col, pressed)
    local t = tok();
    if (T and T.glass and t.glass) then
        K.rect(dl, x, y, w, h, t.glass, r);
        T.glass(dl, x, y, w, h, r, true);
    else K.glass(dl, x, y, w, h, r, 'thin', 1); end
    if (col) then K.rect(dl, x, y, w, h, K.fade(col, pressed and 0.8 or 0.55), r); end
    if (pressed) then K.rect(dl, x, y, w, h, t.sel or K.C.fill, r); end
end

-- the label capsule under a round button: small glass, 11 semibold
function Tg.label_w(text) return K.tw(text, 11, 'semibold') + 14; end
function Tg.label(dl, cx, y, text)
    local w, h = Tg.label_w(text), Tg.FAN.label_h;
    local x = cx - w * 0.5;
    Tg.glass(dl, x, y, w, h, h * 0.5, nil, false);
    K.text_c(dl, x, K.vc(y, h, 11), w, 11, K.C.label, text, 'semibold');
end

-- (fanicons, Onzozo 11 Dec: "I'm not in love with these icons. Can you use the API to make some better ones?") painted
-- emblems on the fan's round buttons: cfg.fan_icons = 'painted' (the default: Onzozo picked it, 11 Dec) | 'line' (Layout >
-- Customize "Action button icons", /fullui use fan_icons). The picture is addons/fullui/art/fan_<name>.png (an emblem
-- on a clear ground, art/fanicons in the repo); a missing picture, Pictures off or safe mode: the line glyph as ever.
-- Tg.PAINT: how it sits - 'fill' (fan_<name>_medal.png, a painted medallion, in place of the glass) or 'disc' (the
-- glass as it is, the emblem inside a thin rim); the red Attack and the blue Menu / Talk / Tell keep their colour, the
-- emblem on top. Cancel's X ships no picture: the white x stays; Disengage is a sword going into its sheath
Tg.ART = { Menu = 'Menu', Magic = 'Magic', Abilities = 'Abilities', Items = 'Items', Attack = 'Attack', Check = 'Check',
    Talk = 'Talk', Trade = 'Trade', Tell = 'Tell', Invite = 'Invite', Leader = 'Leader', More = 'More', Cancel = 'Cancel',
    Disengage = 'Disengage', Join = 'Accept' };
Tg.PAINT = 'fill';   -- (Onzozo's pick, treatment (a): art/fanicons/mockups)
local art_mod = nil;
function Tg.painted()
    local Fl = package.loaded['xi_ui_float'];
    return type(Fl) == 'table' and type(Fl.cfg) == 'table' and Fl.cfg.fan_icons == 'painted';
end
local function png(rel)
    if (art_mod == nil) then local ok, A = pcall(require, 'xi_ui_art'); art_mod = (ok and type(A) == 'table' and A.png) and A or false; end
    if (not art_mod) then return nil; end
    local ok, ref = pcall(art_mod.png, rel);
    return ok and ref or nil;
end
-- (12-11e, Onzozo: "The abilities ... a sword plus the ability one icon", "the magic ... more magical looking, not a
-- crystal", "I don't like the attack icon", the 3x3 grid and the cross on the bar) numbered alternates ship beside the
-- picks as fan_alt_<Name>_<n>.png (+ _medal): cfg.fan_alt[<Name>] = n picks one (/fullui icon <Name> <n>, 0 = the
-- default). Tg.base(name) -> the picture's base name for the pick
-- the alternates each picture has (0 = the default picture) and what they show, for Layout -> Button pictures
Tg.ALTS = {
    { 'Shortcuts', 'Shortcuts (foot capsule)', { [0] = 'Gold star', 'Gold star', 'Gem bar', 'Potion belt', 'Spell cards', 'Hourglass' } },
    { 'Pad', 'Pad switch', { [0] = 'Steel controller', 'Steel controller', 'Mythril controller', 'Dark controller', 'Joystick' } },
    { 'Menu', 'Menu', { [0] = 'Compass', 'Compass', 'Tome with star', 'Shield with star', 'Compass star' } },
    { 'Abilities', 'Abilities', { [0] = 'Gauntlet, sword and lightning', 'Gauntlet, sword and lightning', 'Sword and lightning', 'Sword in a burst' } },
    { 'Magic', 'Magic', { [0] = 'Staff with a star orb', 'Staff with a star orb', 'Arcane circle', 'Blue flame wisp', 'Star wand', 'Crescent staff' } },
    { 'Attack', 'Attack', { [0] = 'Crossed swords', 'Crossed swords', 'Sword swing', 'Sword with claw marks', 'Sword with red slash' } },
    { 'Disengage', 'Disengage', { [0] = 'Sheathed sword, turning back', 'Sheathed sword, turning back', 'Sword into its scabbard', 'Shield stepping back' } },
    { 'Check', 'Check', { [0] = 'Gold lens, centred eye', 'Gold lens, centred eye', 'Silver lens, centred eye' } },
};
function Tg.base(name)
    local Fl = package.loaded['xi_ui_float'];
    local alt = type(Fl) == 'table' and type(Fl.cfg) == 'table' and type(Fl.cfg.fan_alt) == 'table' and tonumber(Fl.cfg.fan_alt[name]) or nil;
    if (alt and alt > 0) then return 'alt_' .. name .. '_' .. math.floor(alt); end
    return name;
end
function Tg.pic(it)
    if (not Tg.painted()) then return nil; end
    local name = Tg.ART[it.label or ''];
    if (name == nil) then return nil; end
    local base = Tg.base(name);
    local ref = png('fullui/art/fan_' .. base);
    if (ref == nil and base ~= name) then base = name; ref = png('fullui/art/fan_' .. name); end   -- (a missing alternate: the default)
    return ref, base;
end
local function draw_pic(dl, ref, name, cx, cy, d, it, pressed)
    local r = d * 0.5;
    local t = tok();
    local coloured = it.style ~= nil or (it.col ~= nil and not it.disengage);   -- (12-11e) Disengage: its medallion, the gold arrow reads on navy, not on orange
    local tint = pressed and K.fade(K.C.label, 0.75) or nil;   -- (pressed: a touch dimmer)
    if (Tg.PAINT == 'fill') then
        -- the whole medallion (its own steel ring) in place of the glass; the coloured ones keep their fill, the emblem on it
        local medal = (not coloured) and png('fullui/art/fan_' .. name .. '_medal') or nil;
        if (medal ~= nil) then
            art_mod.image(dl, medal, cx - r, cy - r, d, d, 0, tint);
            if (it.disengage and it.col) then K.circle(dl, cx, cy, r - 1, it.col, false, 2); end   -- (its warning colour kept as a ring)
            return;
        end
        local s = d * 0.86;
        art_mod.image(dl, ref, cx - s * 0.5, cy - s * 0.5, s, s, 0, tint);
        K.circle(dl, cx, cy, r - 0.5, t.stroke or K.C.rim, false, 1);
    else
        local s = d * (it.x and 0.74 or 0.78);
        art_mod.image(dl, ref, cx - s * 0.5, cy - s * 0.5, s, s, 0, tint);
        K.circle(dl, cx, cy, r - 2.5, K.fade(K.C.label, 0.22), false, 1);   -- (the inner rim: the emblem set in the glass)
    end
end

-- (fanicons) the small controls by the chat in the same family while painted: Chat and the "/" key as medallions
-- (fan_Chat_medal, fan_Command_medal), the log's grip (fan_Grip, fan_Grip_r mirrored), the pad's handle (fan_Pad), the
-- shortcuts capsule (fan_Shortcuts) as emblems in place of their glyphs. Draws fan_<name> s points across at (cx, cy)
-- and returns true; false (nothing drawn: the caller's line glyph) when line, or the picture is missing
function Tg.small(dl, name, cx, cy, s, pressed)
    if (not Tg.painted()) then return false; end
    local ref = png('fullui/art/fan_' .. Tg.base(name)) or png('fullui/art/fan_' .. name);
    if (ref == nil) then return false; end
    return (pcall(art_mod.image, dl, ref, cx - s * 0.5, cy - s * 0.5, s, s, 0, pressed and K.fade(K.C.label, 0.75) or nil));
end

-- (fanicons) a round button's painted picture over the background already drawn (the fan, the chip's capsule):
-- true when drawn, false (draw the line glyph) when line or the picture is missing. The X never has one
function Tg.paint(dl, it, cx, cy, d, pressed)
    if (it.x and not it.disengage) then return false; end   -- (12-11e, Onzozo: "I don't like the X": Disengage is painted; Cancel's x stays)
    local ref, name = Tg.pic(it);
    return ref ~= nil and (pcall(draw_pic, dl, ref, name, cx, cy, d, it, pressed)) == true;
end

-- one round button: it = { label, style = 'primary' | 'pill' | nil, glyph, col, x (the X) }
function Tg.round(dl, cx, cy, d, it, pressed)
    local r = d * 0.5;
    local x, y = cx - r, cy - r;
    local t = tok();
    if (it.style == 'primary') then Tg.primary(dl, x, y, d, d, r, pressed);
    elseif (it.style == 'pill') then Tg.primary(dl, x, y, d, d, r, pressed, t.pill);
    else Tg.glass(dl, x, y, d, d, r, it.col, pressed); end
    if (Tg.paint(dl, it, cx, cy, d, pressed)) then
        if (it.label and Tg.FAN.labels and not it.nolabel) then Tg.label(dl, cx, cy + r + Tg.FAN.label_gap, it.label); end
        return;
    end
    -- (visuals, Onzozo 8 Dec: "get rid of the text if you're going to use icons") solid icons, no word under them
    local fg = (it.style and K.on(K.C.red)) or (it.col and K.on(it.col)) or K.C.label;
    local bg = (it.style == 'primary') and (t.primary or {})[2] or (it.style == 'pill') and (t.pill or {})[2] or it.col or K.C.surface;
    if (it.glyph) then K.glyph(dl, it.glyph, cx, cy, math.floor(d * (it.x and 0.4 or 0.48)), fg, d >= 60 and 2.6 or 2.2, bg); end
    if (it.label and Tg.FAN.labels and not it.nolabel) then Tg.label(dl, cx, cy + r + Tg.FAN.label_gap, it.label); end
end

-- Attack's glyph: one sword point up (crossed swords read as an X at this size, next to the real X)
function Tg.sword(dl, cx, cy, s, col, t)
    local k = s * 0.5;
    K.line(dl, cx, cy - k, cx, cy + k * 0.45, col, t);                       -- the blade
    dl:AddTriangleFilled({ cx - t * 0.9, cy - k + 1 }, { cx + t * 0.9, cy - k + 1 }, { cx, cy - k - t * 1.6 }, col);   -- its point
    K.line(dl, cx - k * 0.42, cy + k * 0.45, cx + k * 0.42, cy + k * 0.45, col, t);   -- the guard
    K.line(dl, cx, cy + k * 0.45, cx, cy + k * 0.85, col, t * 1.3);          -- the grip
end

-- a button's box with its label and its finger area (44 at least): x0, y0, x1, y1
local function box(cx, cy, d, label)
    local hd = math.max(d, 44) * 0.5;
    if (not Tg.FAN.labels) then label = nil; end
    local lw = label and Tg.label_w(label) or 0;
    local half = math.max(hd, lw * 0.5);
    local y1 = cy + math.max(hd, d * 0.5 + Tg.FAN.label_gap + (label and Tg.FAN.label_h or 0));
    return { cx - half, cy - hd, cx + half, y1 };
end
Tg.box = box;
local function clash(a, b, m) return a[1] < b[3] + m and b[1] < a[3] + m and a[2] < b[4] + m and b[2] < a[4] + m; end

-- the fan's places: the first item (the main action) at the thumb's corner, the X next nearest, the rest on rings
-- around it from straight across to straight up (mirrored on the left), the nearest free place first, no two (with
-- their labels and finger areas) touching, inside [M, W - M] x [top, foot]. env = { W, M, top, foot, left, a (0..1:
-- the appear spring, every place drawn in from the corner) }. Returns { { cx, cy, d, box } } by item (nil: no room).
local cache_key, cache_out = nil, nil;
function Tg.fan_layout(items, env)
    -- (the same items in the same room as last frame: the same places; the search runs only on a change)
    local kt = { env.W, env.M, env.top, env.foot, env.left and 1 or 0 };
    for _, it in ipairs(items) do kt[#kt + 1] = (it.x and '*' or '') .. tostring(it.label); end
    for _, r in ipairs(env.avoid or {}) do if (r and r[3]) then kt[#kt + 1] = math.floor(r[1]) .. ',' .. math.floor(r[2]) .. ',' .. math.floor(r[3]) .. ',' .. math.floor(r[4]); end end
    local key = table.concat(kt, '|');
    local base = (key == cache_key) and cache_out or nil;
    if (base == nil) then base = Tg.fan_places(items, env); cache_key, cache_out = key, base; end
    local a = env.a or 1;
    if (a >= 0.999 or base[1] == nil) then return base; end
    local ax, ay = base[1][1], base[1][2];
    local out = {};   -- (drawn out of the corner: the places, not the boxes the checks read)
    for i, p in pairs(base) do out[i] = (i == 1) and p or { ax + (p[1] - ax) * a, ay + (p[2] - ay) * a, p[3], p[4], anim = true }; end
    return out;
end
function Tg.fan_places(items, env)
    local P = Tg.FAN;
    local out, placed = {}, {};
    if (#items == 0) then return out; end
    local hud = {};
    for _, r in ipairs(env.avoid or {}) do if (r and r[3]) then hud[#hud + 1] = { r[1], r[2], r[1] + r[3], r[2] + r[4] }; end end

    local d1 = items[1].x and P.x or P.primary;
    local b1 = box(0, 0, d1, items[1].label);
    local ax = env.left and (env.M - b1[1] + 2) or (env.W - env.M - b1[3] - 2);
    local ay = env.foot - b1[4] - 2;
    -- (the corner taken by a control of ours - the chat button, a stack's grip, the chips: the main action rises
    -- above it, in its column)
    for _ = 1, 60 do
        local b = box(ax, ay, d1, items[1].label);
        local hit_ = false;
        for _, q in ipairs(hud) do if (clash(b, q, 2)) then hit_ = true; ay = math.min(ay - 4, q[2] - 2 - (b[4] - ay)); break; end end
        if (not hit_) then break; end
    end
    out[1] = { ax, ay, d1, box(ax, ay, d1, items[1].label) };
    placed[1] = out[1][4];
    local order = {};
    for i = 2, #items do if (items[i].x) then order[#order + 1] = i; end end   -- (the X first: next to the main action)
    for i = 2, #items do if (not items[i].x) then order[#order + 1] = i; end end
    local function fits(b)
        if (b[1] < env.M or b[3] > env.W - env.M or b[2] < env.top or b[4] > env.foot) then return false; end
        for _, q in ipairs(placed) do if (clash(b, q, P.margin)) then return false; end end
        for _, q in ipairs(hud) do if (clash(b, q, 2)) then return false; end end
        return true;
    end
    local function at(deg, rr)
        local ang = math.rad(deg);
        local dx, dy = math.cos(ang) * rr, math.sin(ang) * rr;
        if (env.left) then dx = -dx; end
        return ax + dx, ay + dy;
    end
    -- one arc round the main action, evenly from straight across to straight up, its radius the least that keeps them
    -- apart (the thumb's sweep); more than four: two arcs, the X and the first ones on the inner, the rest between
    -- them on the outer; where neither fits (a short turned screen), the nearest free places
    local n = #order;
    local function try(rings)
        local got, saved, ok = {}, #placed, true;
        for _, ring in ipairs(rings) do
            local m = #ring.ids;
            for k, i in ipairs(ring.ids) do
                local d = items[i].x and P.x or P.other;
                local deg = (m == 1) and ring.one or (180 + ring.off + (90 - 2 * ring.off) * (k - 1) / (m - 1));
                local cx, cy = at(deg, ring.r);
                local b = box(cx, cy, d, items[i].label);
                if (not fits(b)) then ok = false; break; end
                got[i] = { cx, cy, d, b }; placed[#placed + 1] = b;
            end
            if (not ok) then break; end
        end
        for k = #placed, saved + 1, -1 do placed[k] = nil; end
        return ok and got or nil;
    end
    local arc = nil;
    local r0 = d1 * 0.5 + P.other * 0.5 + 10;
    for rr = r0, 210, 4 do
        arc = try({ { ids = order, r = rr, off = 0, one = 180 } });
        if (arc) then break; end
    end
    if (arc == nil and n >= 4) then
        local inner, outer = {}, {};
        local ni = math.ceil(n / 2) + ((n % 2 == 0) and 1 or 0);
        for k, i in ipairs(order) do if (k <= ni) then inner[#inner + 1] = i; else outer[#outer + 1] = i; end end
        for r1 = r0, 170, 4 do
            for r2 = r1 + 50, r1 + 110, 4 do
                arc = try({ { ids = inner, r = r1, off = 0, one = 180 }, { ids = outer, r = r2, off = 90 / (2 * #inner), one = 225 } });
                if (arc) then break; end
            end
            if (arc) then break; end
        end
    end
    if (arc) then
        for _, i in ipairs(order) do out[i] = arc[i]; placed[#placed + 1] = arc[i][4]; end
    else
        for _, i in ipairs(order) do
            local it = items[i];
            local d = it.x and P.x or P.other;
            local rr = d1 * 0.5 + d * 0.5 + 8;
            while (out[i] == nil and rr < 420) do
                for deg = 180, 270, 6 do
                    local cx, cy = at(deg, rr);
                    local b = box(cx, cy, d, it.label);
                    if (fits(b)) then out[i] = { cx, cy, d, b }; placed[#placed + 1] = b; break; end
                end
                rr = rr + 4;
            end
        end
    end
    return out;
end

-- the fan's items for the moment: what the target is (or nothing), whether the game's own action menu was replaced
-- (open: the hub's rows too), the context's temporary actions (an invite's Join ...); five at most and then More;
-- the X (the game's Escape) on any target. fns = { act(kind), cmd(s), open(page), tell(name), check() }.
--   nothing (open):  Menu, Magic, Abilities, Items, X
--   monster:         Attack (primary), Check, X              engaged: Attack lit on the one you fight (switch on another),
--                                                            the X is Disengage (r17r1, Onzozo: "the x button next to attack")
--   NPC / object:    Talk, Trade, Check, X                   player: Tell, Trade, Check, Invite, X
--   (fixes 12-11, Onzozo: "I can't find a way to target a npc and open a trade menu") Trade on an NPC: the game's own main
--   menu's Trade (the menu driver, as a player); on a player the game's /trade <t>
Tg.KEEP = { Attack = true, Check = true, Talk = true, Tell = true, Invite = true, Leader = true, Trade = true };
function Tg.fan_items(t, sit, open, temp, fns, is_leader)
    local C = K.C;
    local items = {};
    local function add(label, style, glyph, fn, col) items[#items + 1] = { label = label, style = style, glyph = glyph, fn = fn, col = col }; end
    local kind = t and t.kind or nil;
    if (kind == 'self') then t, kind = nil, nil; end
    if (kind == 'mob') then
        -- Attack in its place always; engaged on the one you fight it is lit (a tap does nothing: /attack there would be the
        -- game's toggle); another monster: the game's /attack <t> switches to it
        add('Attack', 'primary', 'attack', function () fns.act('mob'); end);
        if ((sit == 'engaged' or fns.engaged) and fns.fighting) then items[#items].lit = true; end
        add('Check', nil, 'eye', fns.check);
    elseif (kind == 'npc') then
        add('Talk', 'pill', 'bubble', function () fns.act('npc'); end);
        if (fns.trade) then add('Trade', nil, 'sync', function () fns.trade('npc'); end); end
        add('Check', nil, 'eye', fns.check);
    elseif (kind == 'pc' or kind == 'party') then
        add('Tell', 'pill', 'mail', function () fns.act(kind); end);
        if (fns.trade) then add('Trade', nil, 'sync', function () fns.trade(kind); end); end
        add('Check', nil, 'eye', fns.check);
        if (kind == 'pc') then add('Invite', nil, 'hand', fns.cmd('/pcmd add ' .. tostring(t.name))); end
        if (kind == 'party' and is_leader) then add('Leader', nil, 'crown', fns.cmd('/pcmd leader ' .. tostring(t.name))); end
    end
    for _, a in ipairs(temp or {}) do
        if (not Tg.KEEP[a.label]) then
            local col = (a.style == 'red') and C.red or (a.style == 'green') and C.green or (a.style == 'filled') and (C.blue or C.tint) or nil;
            add(a.label, nil, (a.style == 'green') and 'check' or 'dot', a.fn, col);
        end
    end
    -- (r17r1, Onzozo: "I can't open the main menu while engaged") the Menu on every open fan, a target or none: fighting
    -- there is always a target, and the fan had no way to the Menu (since r17f); six at most with the X: Check gives way
    -- to it (Check stays on the chip's buttons and the Actions page)
    -- (hotfix fix2, Onzozo: the big compass button on the fan for self) under the Curated preset the bottom bar's Menu is the
    -- one place: no Menu on the fan (fns.no_menu); the fan for self is Magic, Abilities, Items and the X
    local extra = 0;
    if (open) then
        if (t == nil) then if (not fns.no_menu) then add('Menu', 'pill', 'compass', function () fns.open('Menu'); end); end
        elseif (not fns.no_menu) then extra = 1; end
        add('Magic', nil, 'sparkle', function () fns.open('Magic'); end);
        add('Abilities', nil, 'bolt', function () fns.open('Abilities'); end);
        if (not fns.no_menu) then add('Items', nil, 'bag', function () local B = package.loaded['xi_ui_bags']; if (B and B.show_usable) then B.show_usable(); end fns.open('Bags'); end); end   -- (r17f1) the usable list; (fix2) Curated: the bar's Items
    end
    local room = Tg.FAN.max - extra;   -- (the Menu's place kept: it is added last, after any More)
    if (extra == 1 and #items > room) then
        for i, it in ipairs(items) do if (it.label == 'Check') then table.remove(items, i); break; end end
    end
    if (#items > room) then
        while (#items > room - 1) do table.remove(items); end
        add('More', nil, 'dots_grid', function () fns.open((t ~= nil or fns.no_menu) and 'Actions' or 'Menu'); end);
    end
    if (extra == 1) then   -- (next to the main action: placed second, kept where room is short)
        table.insert(items, math.min(2, #items + 1), { label = 'Menu', glyph = 'compass', fn = function () fns.open('Menu'); end });
    end
    -- (r17r1, Onzozo: "The disengagement should be the x button next to attack when actively engaged") the X on a monster
    -- while engaged is Disengage: same place, same size, a calm warning tint (flat); otherwise the game's Escape
    -- (fix2, Onzozo's 14:12 phone: a blue x while engaged) engaged by the player's status too (a menu up turns sit away)
    if (kind == 'mob' and (sit == 'engaged' or fns.engaged) and fns.disengage) then items[#items + 1] = { label = 'Disengage', x = true, disengage = fns.disengage, glyph = 'xmark', col = C.orange };
    elseif (t ~= nil or open) then items[#items + 1] = { label = 'Cancel', x = true, glyph = 'xmark', col = C.blue or C.tint }; end
    return items;
end

-- the capsule beside the selected chip: its buttons from the chip outward (the main action next to the chip, Onzozo:
-- "I can press attack right next to it"), then Check, then the blue X (the game's Escape)
function Tg.capsule_items(kind, sit, fighting)
    local C = K.C;
    local bs = {};
    if (kind == 'mob') then bs[#bs + 1] = { label = 'Attack', style = 'primary', act = true, lit = (sit == 'engaged' and fighting) or nil };
    elseif (kind == 'npc') then bs[#bs + 1] = { label = 'Talk', style = 'pill', act = true }; bs[#bs + 1] = { label = 'Trade', trade = true };
    elseif (kind == 'pc' or kind == 'party') then bs[#bs + 1] = { label = 'Tell', style = 'pill', act = true }; bs[#bs + 1] = { label = 'Trade', trade = true }; end
    bs[#bs + 1] = { label = 'Check', check = true };
    if (kind == 'mob' and sit == 'engaged') then bs[#bs + 1] = { x = true, disengage = true, label = 'Disengage', col = C.orange };   -- (r17r1) the X: Disengage
    else bs[#bs + 1] = { x = true, col = C.blue or C.tint }; end
    return bs;
end

-- the chip's claim colour: red yours (claimed by the party), purple another's, grey nobody's
function Tg.claim_col(claim)
    local C = K.C;
    return (claim == 'party') and C.red or (claim == 'other') and C.purple or C.gray or C.label3;
end

return Tg;
