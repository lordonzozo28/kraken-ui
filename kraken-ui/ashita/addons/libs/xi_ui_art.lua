--[[
  xi_ui_art -- Full UI's pictures (addons/libs/xi_ui_art.lua), round 11: one place that answers "what does this
  action / job / effect look like", so no surface ever falls back to two initials in a coloured circle.

  An action's picture, in order:
    1. the phone's icon set (xi_icons: the generated pictures, then XIVHotbar2's) by name and kind
    2. the game's own icon where the host has one (an item's, a status effect's)
    3. a designed glyph: the action's element as a tinted disc / tile, the kind's glyph on it (a spell's
       sparkle, an ability's bolt, a weapon skill's sword, a pet's paw) - never letters
  A job: a role-tinted badge (tank blue, healer green, support purple, damage red) with the job's emblem in white
  (jobicons lane: addons/fullui/art/jobs/<job>.png); its three letters only where that picture is missing.

    local Art = require('xi_ui_art')
    Art.action(kind, name)                          -> texture ref | nil (1 and 2)
    Art.disc(dl, kind, name, cx, cy, r, dim)        a round slot's picture (the dock), clipped round
    Art.tile(dl, kind, name, x, y, s, dim)          a rounded-square picture (list rows, cards)
    Art.job(dl, job, x, y, s)                       a job badge, s points square
    Art.element(name) -> 'Fire' | ... | nil ;  Art.EL_COL[element]
    Art.status(dl, ref, x, y, s, debuff)            a status effect's icon, or the generic status glyph (never blank)
  Everything is pcall-guarded: a failure draws the designed glyph.
--]]

local K = require('xi_ui_ios');
local C = K.C;
local rgba = K.rgba;

local oki, XI = pcall(require, 'xi_icons');
if (not oki or type(XI) ~= 'table') then XI = nil; end

local Art = {};

-------------------------------------------------------------------------------- elements

Art.EL_COL = {
    Fire = rgba(255, 112, 67), Ice = rgba(110, 200, 255), Wind = rgba(80, 210, 130), Earth = rgba(210, 165, 90),
    Thunder = rgba(176, 120, 255), Water = rgba(64, 140, 255), Light = rgba(255, 220, 120), Dark = rgba(150, 100, 210),
};
-- a spell's element by its family's name (the game's names: tiers, -ga, -ja, -ra, -aga share it)
local EL_WORDS = {
    { 'Fir', 'Fire' }, { 'Flare', 'Fire' }, { 'Burn', 'Fire' }, { 'Enfire', 'Fire' }, { 'Katon', 'Fire' },
    { 'Blizz', 'Ice' }, { 'Freeze', 'Ice' }, { 'Frost', 'Ice' }, { 'Paralyz', 'Ice' }, { 'Bind', 'Ice' }, { 'Hyoton', 'Ice' },
    { 'Aer', 'Wind' }, { 'Tornado', 'Wind' }, { 'Choke', 'Wind' }, { 'Silence', 'Wind' }, { 'Gravity', 'Wind' }, { 'Huton', 'Wind' },
    { 'Ston', 'Earth' }, { 'Quake', 'Earth' }, { 'Rasp', 'Earth' }, { 'Slow', 'Earth' }, { 'Break', 'Earth' }, { 'Doton', 'Earth' },
    { 'Thund', 'Thunder' }, { 'Burst', 'Thunder' }, { 'Shock', 'Thunder' }, { 'Stun', 'Thunder' }, { 'Raiton', 'Thunder' },
    { 'Water', 'Water' }, { 'Flood', 'Water' }, { 'Drown', 'Water' }, { 'Poison', 'Water' }, { 'Suiton', 'Water' },
    { 'Cur', 'Light' }, { 'Protect', 'Light' }, { 'Shell', 'Light' }, { 'Regen', 'Light' }, { 'Raise', 'Light' }, { 'Banish', 'Light' },
    { 'Holy', 'Light' }, { 'Dia', 'Light' }, { 'Haste', 'Wind' }, { 'Refresh', 'Light' }, { 'Reraise', 'Light' }, { 'Erase', 'Light' },
    { 'Bio', 'Dark' }, { 'Drain', 'Dark' }, { 'Aspir', 'Dark' }, { 'Death', 'Dark' }, { 'Sleep', 'Dark' }, { 'Blind', 'Dark' },
    { 'Comet', 'Dark' }, { 'Dispel', 'Dark' }, { 'Absorb', 'Dark' }, { 'Stoneskin', 'Earth' }, { 'Blink', 'Wind' }, { 'Meteor', 'Dark' },
};
local el_cache = {};
function Art.element(name)
    if (type(name) ~= 'string') then return nil; end
    local e = el_cache[name];
    if (e ~= nil) then return e or nil; end
    e = false;
    for _, w in ipairs(EL_WORDS) do if (name:find(w[1], 1, true) == 1) then e = w[2]; break; end end
    el_cache[name] = e;
    return e or nil;
end

-- the kind's colour when there is no element (an ability orange, a weapon skill gold, a pet teal, a song pink)
local KIND_COL = { ja = C.orange, ws = rgba(232, 176, 64), pet = C.teal, ma = C.indigo, song = C.pink, item = C.teal, cmd = C.gray, page = C.blue or C.tint, x = C.gray };
local KIND_GLYPH = { ja = 'bolt', ws = 'sword', pet = 'paw', ma = 'sparkle', song = 'music', item = 'bag', cmd = 'keyboard', page = 'book', x = 'dot' };
function Art.col(kind, name) return Art.EL_COL[Art.element(name) or ''] or KIND_COL[kind] or C.tint; end

-------------------------------------------------------------------------------- pictures

local pic_cache = {};
Art.off = false;   -- (round 12) Layout -> Safety's Pictures off, safe mode: the designed glyphs only, no texture loaded
function Art.action(kind, name)
    if (Art.off) then return nil; end
    if (XI == nil or type(name) ~= 'string' or name == '') then return nil; end
    if (kind == 'cmd' or kind == 'page') then return nil; end   -- (fullui-tray) a command line, a page: their glyph, never a lookalike's picture
    local key = (kind or '') .. ':' .. name;
    local p = pic_cache[key];
    if (p ~= nil) then return p or nil; end
    if (kind == 'ma') then   -- (1211d polish) a trust: its own portrait (trustsets' pictures), never the one picture every trust shared
        local okT, Tr = pcall(require, 'xi_ui_trusts');
        local okP, ref = false, nil;
        if (okT and type(Tr) == 'table' and Tr.trust_portrait) then okP, ref = pcall(Tr.trust_portrait, name); end
        if (okP and ref ~= nil) then pic_cache[key] = ref; return ref; end
    end
    local f = (kind == 'ma' or kind == 'song') and XI.ma or (kind == 'ws') and XI.ws or (kind == 'item') and XI.item
        or (kind == 'x') and (XI.label or XI.x) or XI.ja;
    local ok, r = false, nil;
    if (f ~= nil) then ok, r = pcall(f, name); end
    if ((not ok or r == nil) and kind == 'x' and XI.x) then ok, r = pcall(XI.x, name); end
    p = (ok and r) or false;
    pic_cache[key] = p;
    return p or nil;
end

-- an image with rounded corners when the binding has it (ImGui's AddImageRounded), else square: K.image, the one
-- image path (a ref that is not a texture draws nothing, never the host's white square). True when drawn
function Art.image(dl, ref, x, y, w, h, r, tint)
    return K.image(dl, ref, x, y, w, h, tint, r);
end

-- the designed fallback: a disc (or tile) in the action's colour (r17f2: flat, no light from above), its kind's glyph in white
local function designed(dl, kind, name, x, y, s, round, dim)
    local col = Art.col(kind, name);
    local r = round and s * 0.5 or s * 0.24;
    K.rect(dl, x, y, s, s, K.fade(col, dim and 0.35 or 0.9), r);
    local g = KIND_GLYPH[kind] or 'sparkle';
    if (kind == 'ma' and Art.element(name) == 'Light') then g = 'plus'; end
    K.glyph(dl, g, x + s * 0.5, y + s * 0.5, s * 0.62, dim and C.label2 or C.on_color, math.max(1.4, s * 0.055));
end

-- (1211d polish, Onzozo: the tray editor's items all one bag) an item with no picture in the icon set: the game's own icon
-- (the host's, by the item's id from its name), on a plain disc / tile
local function game_item(kind, name)
    if (kind ~= 'item' or Art.off) then return nil; end
    local okG, G = pcall(require, 'xi_ui_game');
    if (not okG or type(G) ~= 'table' or G.item_id == nil) then return nil; end
    local okI, id = pcall(G.item_id, name);
    if (not okI or id == nil) then return nil; end
    return G.item_icon(id);
end
Art.game_item = game_item;

-- a round slot's picture, centred at (cx, cy), radius r
-- dim: true (105 of 255) or the picture's alpha itself (round 17d: a recast's dim, xi_ui_dock D.COOL_A)
function Art.disc(dl, kind, name, cx, cy, r, dim)
    local ref = Art.action(kind, name);
    if (ref ~= nil) then
        Art.image(dl, ref, cx - r, cy - r, 2 * r, 2 * r, r, dim and rgba(255, 255, 255, (type(dim) == 'number') and dim or 105) or nil);
        return true;
    end
    local gi = game_item(kind, name);
    if (gi ~= nil) then
        K.circle(dl, cx, cy, r, C.elevated);
        local d = r * 1.36;
        Art.image(dl, gi, cx - d * 0.5, cy - d * 0.5, d, d, 0, dim and rgba(255, 255, 255, (type(dim) == 'number') and dim or 105) or nil);
        return true;
    end
    designed(dl, kind, name, cx - r, cy - r, 2 * r, true, dim);
    return false;
end

-- a rounded-square picture at (x, y), s points
function Art.tile(dl, kind, name, x, y, s, dim)
    local ref = Art.action(kind, name);
    if (ref ~= nil) then
        Art.image(dl, ref, x, y, s, s, s * 0.24, dim and rgba(255, 255, 255, 105) or nil);
        K.stroke(dl, x, y, s, s, rgba(255, 255, 255, 22), s * 0.24, 1);
        return true;
    end
    local gi = game_item(kind, name);
    if (gi ~= nil) then
        K.rect(dl, x, y, s, s, C.elevated, s * 0.24);
        Art.image(dl, gi, x + s * 0.14, y + s * 0.14, s * 0.72, s * 0.72, 0, dim and rgba(255, 255, 255, 105) or nil);
        return true;
    end
    designed(dl, kind, name, x, y, s, false, dim);
    return false;
end

-------------------------------------------------------------------------------- an addon's own pictures

-- a PNG under addons\ by its path there without the extension ('trustsets/assets/portraits/aaev'): a texture ref or
-- nil (remembered either way), loaded as trustsets loads its own (D3DX from the file); the previews answer through
-- xi.preview_png (theirs only: the phone has none)
local png_cache, d3dlib, dev = {}, nil, nil;
function Art.png(rel)
    if (Art.off or type(rel) ~= 'string') then return nil; end
    local t = png_cache[rel];
    if (t ~= nil) then return t and t.ref or nil; end
    png_cache[rel] = false;
    if (xi and xi.preview_png) then local r = xi.preview_png(rel); png_cache[rel] = r and { ref = r } or false; return r; end
    local ok, res = pcall(function ()
        if (d3dlib == nil) then d3dlib = require('d3d8'); dev = d3dlib.get_device(); end
        if (dev == nil) then return nil; end
        local ffi = require('ffi');
        local path = ('%s\\addons\\%s.png'):format(AshitaCore:GetInstallPath(), (rel:gsub('/', '\\')));
        if (not ashita.fs.exists(path)) then return nil; end
        local ptr = ffi.new('IDirect3DTexture8*[1]');
        if (ffi.C.D3DXCreateTextureFromFileA(dev, path, ptr) ~= ffi.C.S_OK) then return nil; end
        local texture = d3dlib.gc_safe_release(ffi.cast('IDirect3DTexture8*', ptr[0]));
        return { texture = texture, ref = tonumber(ffi.cast('uint32_t', texture)) };
    end);
    if (ok and res ~= nil) then png_cache[rel] = res; return res.ref; end
    return nil;
end

-------------------------------------------------------------------------------- jobs

local ROLE = {
    PLD = 'tank', RUN = 'tank', NIN = 'tank',
    WHM = 'heal', SCH = 'heal',
    BRD = 'sup', COR = 'sup', GEO = 'sup', RDM = 'sup',
};
local ROLE_COL = { tank = rgba(48, 128, 255), heal = rgba(40, 180, 96), sup = rgba(160, 96, 230), dps = rgba(214, 64, 70) };
function Art.role_col(job) return ROLE_COL[ROLE[job or ''] or 'dps']; end
-- (jobicons lane, Onzozo 8 Dec: "real job icon art", not coloured letters) each job's emblem: a white pictogram
-- (addons/fullui/art/jobs/<job>.png, 128 px, white on clear: xoa-art/jobicons) on the role colour, in every theme; the
-- three letters only where the picture is missing (Pictures off, an unknown job)
Art.JOB_ICON = 0.72;   -- the picture's share of the badge
function Art.job_pic(job)
    if (type(job) ~= 'string' or not job:match('^%u%u%u$')) then return nil; end
    return Art.png('fullui/art/jobs/' .. job:lower());
end
function Art.job(dl, job, x, y, s)
    job = (type(job) == 'string' and job ~= '') and job or nil;
    local col = job and Art.role_col(job) or C.gray;
    K.rect(dl, x, y, s, s, col, s * 0.26);
    local pic = job and Art.job_pic(job:sub(1, 3)) or nil;
    if (pic) then
        local d = s * Art.JOB_ICON;
        Art.image(dl, pic, x + (s - d) * 0.5, y + (s - d) * 0.5, d, d, 0, C.on_color);
    elseif (job) then
        local size = math.max(8, math.floor(s * 0.36));
        local jt = job:sub(1, 3);
        while (size > 7 and K.tw(jt, size, 'bold') > s * 0.84) do size = size - 1; end   -- (polish r1: WHM / COR spilled past a small badge)
        K.text_c(dl, x, K.vc(y, s, size), s, size, C.on_color, jt, 'bold');   -- (r17f: white on the role colour in every theme)
    else
        K.glyph(dl, 'person', x + s * 0.5, y + s * 0.5, s * 0.7, C.on_color, 1.5);
    end
end

-------------------------------------------------------------------------------- status effects

-- a status effect's picture (the game's icon), or the generic status glyph (a ring with an arrow up for a buff,
-- down for a debuff): a chip is never blank
-- (round 15) Onzozo's audit: two unknown effects looked the same. With its name: its initials (Elemental Seal: ES; one
-- word: its first two letters) on the generic disc, a hue of its own from the name; without: the up/down chevron
function Art.status_abbr(name)
    if (type(name) ~= 'string' or name == '' or name:find('^Status %d+$')) then return nil; end   -- (G.buff_name's stand-in: no name)
    local words = {};
    for w in name:gmatch('[%a]+') do words[#words + 1] = w; end
    if (#words == 0) then return nil; end
    if (#words == 1) then return words[1]:sub(1, 1):upper() .. words[1]:sub(2, 2):lower(); end
    local tail = name:match('([IVX]+)$');
    return (words[1]:sub(1, 1) .. ((tail and #words > 1 and words[#words] == tail) and tail or words[2]:sub(1, 1))):upper():sub(1, 3);
end
local HUES = { C.teal, C.green, C.indigo or C.tint, C.yellow, C.orange, C.purple, C.tint };
function Art.status(dl, ref, x, y, s, debuff, name)
    if (ref ~= nil) then
        if (K.image(dl, ref, x, y, s, s)) then return true; end
    end
    local ab = Art.status_abbr(name);
    local col = debuff and C.red or C.teal;
    if (ab and not debuff) then local h = 0; for i = 1, #name do h = (h * 31 + name:byte(i)) % 997; end col = HUES[(h % #HUES) + 1]; end
    local cx, cy, r = x + s * 0.5, y + s * 0.5, s * 0.46;
    K.circle(dl, cx, cy, r, K.fade(col, 0.3));
    K.circle(dl, cx, cy, r, col, false, 1.4);
    if (ab) then
        local fs = (#ab >= 3) and math.floor(s * 0.38) or math.floor(s * 0.46);
        K.text_c(dl, x, K.vc(y, s, fs), s, fs, C.label, ab, 'bold');
    elseif (debuff) then K.glyph(dl, 'chevron_d', cx, cy + 1, s * 0.9, col, 1.8); else K.glyph(dl, 'chevron_u', cx, cy - 1, s * 0.9, col, 1.8); end
    return false;
end

return Art;
