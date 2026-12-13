-- check_images.lua (12-11 nofl, Onzozo: "the weapon skills during either that or some other combat pop up was showing a
-- white box"): every picture the Lua names is in the kit and is a PNG, and a ref that is not a texture draws NOTHING.
--   1. the names: every string literal under kraken-ui/ashita/addons naming a picture under fullui/art/ (whole names, and
--      the families built with ..: fi_ from xi_ui_floaticons' registry, fan_ from xi_ui_targeting's buttons, small
--      controls and alternates, ffxi_ and sym_ from the main menu's entries, jobs/ from the 22 jobs) exists under
--      kraken-ui/ashita/addons (the kit copies kraken-ui/ashita, so it ships) and decodes as a PNG. A family prefix this check
--      does not know fails (register it here). Pictures the phone brings itself (xi_icons' set, trustsets' portraits)
--      are not in the kit: counted, not checked.
--   2. every .png under kraken-ui/ashita/addons decodes (signature, chunk CRCs, IHDR, IDAT inflating to the size IHDR says).
--   3. by construction: no xi_ui_* / xi_pg_* / fullui code calls AddImage or AddImageRounded but K.image (xi_ui_ios).
--   4. in the preview harness (run.lua's draw list): K.image draws nothing for nil, 0, a picture's NAME (the flurry's
--      white box: Fi.icon's first return handed over as the texture), a table, false; logs a refused ref once; draws a
--      real ref; on the phone (no preview refs) a tagged string is refused too. Art.image / Art.status / Fi.draw the same.
--   build/luajit tools/fullui_preview/check_images.lua [kraken-ui/ashita]
local STAGE = arg and arg[1] or 'kraken-ui/ashita';
local HERE = (arg and arg[0] or ''):match('^(.*)/') or 'tools/fullui_preview';
local f = assert(io.open(HERE .. '/run.lua', 'rb'));
local src = f:read('*a'); f:close();
local cut = src:find('\n%-+ scenarios\nlocal SC0');
assert(cut, 'check_images: run.lua has no scenarios marker to cut at');
local body = [==[
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; io.stdout:write('FAIL ', what, '\n'); end return c; end
local ADD = STAGE .. '/addons/';
local function read(p) local h = io.open(p, 'rb'); if (h == nil) then return nil; end local s = h:read('*a'); h:close(); return s; end
local function lines(cmd) local t = {}; local p = io.popen(cmd); for l in p:lines() do t[#t + 1] = l; end p:close(); return t; end

-------------------------------------------------------------------------------- a PNG decoder's checks (zlib, ffi)
local ffi = require('ffi');
local z = ffi.load('z');
pcall(ffi.cdef, [[ int uncompress(uint8_t *dest, unsigned long *destLen, const uint8_t *source, unsigned long sourceLen); ]]);
pcall(ffi.cdef, [[ unsigned long crc32(unsigned long crc, const uint8_t *buf, unsigned int len); ]]);
local function be32(s, o) local a, b, c, d = s:byte(o, o + 3); return ((a * 256 + b) * 256 + c) * 256 + d; end
local CH = { [0] = 1, [2] = 3, [3] = 1, [4] = 2, [6] = 4 };
local png_memo = {};
local function png_ok(path)
    if (png_memo[path] ~= nil) then return png_memo[path] == true, png_memo[path]; end
    local why = (function ()
        local s = read(path);
        if (s == nil) then return 'missing'; end
        if (s:sub(1, 8) ~= '\137PNG\r\n\26\n') then return 'not a PNG (signature)'; end
        local o, w, h, depth, ct, inter, idat, iend = 9, nil, nil, 0, 0, 0, {}, false;
        while (o + 11 <= #s) do
            local len, typ = be32(s, o), s:sub(o + 4, o + 7);
            if (o + 11 + len > #s) then return 'chunk ' .. typ .. ' runs past the end'; end
            local crc = tonumber(z.crc32(0, ffi.cast('const uint8_t *', s) + o + 3, len + 4));
            if (crc ~= be32(s, o + 8 + len)) then return 'bad CRC in ' .. typ; end
            local d = s:sub(o + 8, o + 7 + len);
            if (typ == 'IHDR') then w, h, depth, ct, inter = be32(d, 1), be32(d, 5), d:byte(9), d:byte(10), d:byte(13);
            elseif (typ == 'IDAT') then idat[#idat + 1] = d;
            elseif (typ == 'IEND') then iend = true; break; end
            o = o + 12 + len;
        end
        if (w == nil or w == 0 or h == 0) then return 'no IHDR'; end
        if (not iend) then return 'no IEND'; end
        if (CH[ct] == nil) then return 'colour type ' .. ct; end
        local all = table.concat(idat);
        if (#all == 0) then return 'no IDAT'; end
        local stride = math.ceil(w * CH[ct] * depth / 8);
        local n = (inter == 0) and (stride + 1) * h or (stride + 1) * h * 2 + 64;   -- (interlaced: inflates, size not exact)
        local out = ffi.new('uint8_t[?]', n);
        local ol = ffi.new('unsigned long[1]', n);
        if (z.uncompress(out, ol, all, #all) ~= 0) then return 'IDAT does not inflate'; end
        if (inter == 0) then
            if (tonumber(ol[0]) ~= (stride + 1) * h) then return ('IDAT inflates to %d bytes, IHDR says %d'):format(tonumber(ol[0]), (stride + 1) * h); end
            for r = 0, h - 1 do if (out[r * (stride + 1)] > 4) then return 'row ' .. r .. ': filter ' .. out[r * (stride + 1)]; end end
        end
        return true;
    end)();
    png_memo[path] = why;
    return why == true, why;
end

-------------------------------------------------------------------------------- 1. the names the Lua uses
local files = lines(('find %q -name "*.lua" -type f | sort'):format(ADD));
ok(#files > 50, 'the stage has its Lua (' .. #files .. ' files)');
local whole, families, external = {}, {}, 0;
for _, p in ipairs(files) do
    local s = read(p) or '';
    for q, lit, rest in s:gmatch('([\'"])([^\'"\n]-)%1(%s*%.?%.?)') do
        if (not lit:find(' ', 1, true) and not lit:find('%', 1, true)) then
            local rel = p:sub(#ADD + 1);
            if (lit:match('^fullui/art/')) then
                if (rest:match('%.%.') or lit:match('[_/]$')) then families[lit] = families[lit] or rel;
                else whole[lit] = whole[lit] or rel; end
            elseif (lit:match('^trustsets/assets/') or lit:match('portraits')) then external = external + 1; end
        end
    end
end
-- the families: prefix -> { names that must ship }, optional (a missing one has a designed fallback, the same picture)
local Fi = require('xi_ui_floaticons');
local Tg = require('xi_ui_targeting');
local Menu = require('xi_ui_menu');
local FAM = {};
FAM['fullui/art/fi_'] = function ()
    local t = {}; for _, c in pairs(Fi.CAT) do t[#t + 1] = c[1]; end return t;
end
FAM['fullui/art/fan_'] = function ()
    local t = {};
    for _, v in pairs(Tg.ART) do if (v ~= 'Cancel') then t[#t + 1] = v; end end   -- (Cancel's X ships no picture: the white x stays)
    for _, v in ipairs({ 'Grip', 'Grip_r', 'Chat_medal', 'Command_medal', 'Pad', 'Shortcuts' }) do t[#t + 1] = v; end   -- (Tg.small's)
    for _, a in ipairs(Tg.ALTS) do   -- (Layout > Button pictures: alternate n ships unless it is the default's own picture)
        local list = a[3];
        for n = 1, #list do if (list[n] ~= list[0]) then t[#t + 1] = 'alt_' .. a[1] .. '_' .. n; end end
    end
    return t;
end
FAM['fullui/art/ffxi_'] = function ()
    local t = {}; for _, e in ipairs(Menu.ENTRIES) do t[#t + 1] = (e.label:gsub(' ', '_')); end return t;
end
FAM['fullui/art/ffxi_alt_'] = function () return {}; end   -- (optional: Menu.tile_art asks first, else the default)
FAM['fullui/art/sym_'] = function ()
    local t = {}; for _, v in pairs(Menu.SYM) do t[#t + 1] = v; end return t;
end
FAM['fullui/art/'] = function ()   -- (hotfix fix2) the bottom bar's painted pictures by their whole names (xi_ui_bar B.ART)
    local t, seen = {}, {}; for _, v in pairs(require('xi_ui_bar').ART) do if (not seen[v]) then seen[v] = true; t[#t + 1] = v; end end return t;
end
FAM['fullui/art/jobs/'] = function ()
    local t = {};
    for j in ('war mnk whm blm rdm thf pld drk bst brd rng sam nin drg smn blu cor pup dnc sch geo run'):gmatch('%a+') do t[#t + 1] = j; end
    return t;
end
local names, nfam = 0, 0;
for lit, rel in pairs(whole) do
    names = names + 1;
    local good, why = png_ok(ADD .. lit .. '.png');
    ok(good, ('%s (named in %s): %s'):format(lit .. '.png', rel, tostring(why)));
end
for pre, rel in pairs(families) do
    nfam = nfam + 1;
    if (ok(FAM[pre] ~= nil, ('a picture family check_images does not know: %q (in %s): register it'):format(pre, rel))) then
        for _, n in ipairs(FAM[pre]()) do
            names = names + 1;
            local good, why = png_ok(ADD .. pre .. n .. '.png');
            ok(good, ('%s%s.png (the %s family, %s): %s'):format(pre, n, pre, rel, tostring(why)));
        end
    end
end
ok(nfam >= 5, 'the families found in the source (' .. nfam .. ')');
ok(names >= 150, 'the pictures checked by name (' .. names .. ')');

-------------------------------------------------------------------------------- 2. every PNG in the stage decodes
local pngs = lines(('find %q -name "*.png" -type f | sort'):format(ADD));
for _, p in ipairs(pngs) do local good, why = png_ok(p); ok(good, p:sub(#ADD + 1) .. ': ' .. tostring(why)); end

-------------------------------------------------------------------------------- 3. one image path
local raw = 0;
for _, p in ipairs(files) do
    local rel = p:sub(#ADD + 1);
    local b = rel:match('([^/]+)%.lua$');
    if (b and (b:match('^xi_ui_') or b:match('^xi_pg_') or rel:match('^fullui/'))) then
        local n = 0;
        for l in (read(p) or ''):gmatch('[^\n]*') do
            n = n + 1;
            local code = l:gsub('%-%-.*$', '');
            if (code:find('AddImage', 1, true) and not (b == 'xi_ui_ios' and (code:find('dl.AddImage', 1, true)))) then
                raw = raw + 1; ok(false, ('%s:%d draws a picture without K.image: %s'):format(rel, n, (l:gsub('^%s+', ''))));
            end
        end
    end
end

-------------------------------------------------------------------------------- 4. a ref that is not a texture: nothing
require('xi_ui_float');   -- (the fonts and the theme, as the layer sets them)
local K = require('xi_ui_ios');
K.frame(900);   -- (a frame's fonts and sizes, as the layer starts one)
local Art = require('xi_ui_art');
local logged = {};
local log0 = xi.log;
xi.log = function (s) logged[#logged + 1] = s; end
local function images_since(n0) local c = 0; for i = n0 + 1, #CMDS do if (CMDS[i][1] == 'image') then c = c + 1; end end return c; end
local function draws(fn) local n0 = #CMDS; local r = fn(); return images_since(n0), #CMDS - n0, r; end
local fname, fref = Fi.icon('ws');
ok(type(fname) == 'string' and fref ~= nil, 'Fi.icon(ws): its name and, in the preview, its texture');
for _, c in ipairs({ { 'nil', nil }, { 'zero', 0 }, { 'NaN', 0 / 0 }, { 'the picture name (the flurry bug)', fname }, { 'an empty string', '' },
                     { 'a table', {} }, { 'false', false }, { 'true', true } }) do
    local img, all, r = draws(function () return K.image(dl, c[2], 10, 10, 18, 18); end);
    ok(img == 0 and all == 0 and r == false, ('K.image(%s): nothing drawn, false (images %d, calls %d, %s)'):format(c[1], img, all, tostring(r)));
end
local before = #logged;
K.image(dl, 'ws', 1, 1, 2, 2); K.image(dl, 'ws', 1, 1, 2, 2);
ok(#logged == before + 1, 'a refused ref at one place: logged once (' .. (#logged - before) .. ')');
ok(K.img_refused >= 3, 'the refusals counted (' .. K.img_refused .. ')');
ok(#logged >= 1 and logged[1]:find('not a texture', 1, true) ~= nil, 'the log line says why: ' .. tostring(logged[1]));
do local img, _, r = draws(function () return K.image(dl, fref, 10, 10, 18, 18); end); ok(img == 1 and r == true, 'K.image(the painted ws icon\'s texture): drawn'); end
do local img, _, r = draws(function () return K.image(dl, 4242, 10, 10, 18, 18, nil, 6); end); ok(img == 1 and r == true, 'K.image(a number, rounded): drawn once'); end
do local img = draws(function () return Art.image(dl, fname, 0, 0, 20, 20, 4); end); ok(img == 0, 'Art.image(a name): nothing'); end
do local img, all, r = draws(function () return Art.status(dl, 'ws', 0, 0, 20, false, 'Haste'); end); ok(img == 0 and all > 0 and r ~= true, 'Art.status(a name): its abbreviation, no image'); end
do local img, _, r = draws(function () return Fi.draw(dl, 'ws', 0, 0, 20); end); ok(img == 1 and r == true, 'Fi.draw(ws): the painted icon'); end
do  -- the phone: no preview refs, so a tagged string is no texture either
    local pp = xi.preview_png; xi.preview_png = nil;
    local img, _, r = draws(function () return K.image(dl, fref, 10, 10, 18, 18); end);
    ok(img == 0 and r == false, 'on the phone a string ref (' .. tostring(fref) .. ') draws nothing');
    xi.preview_png = pp;
end
xi.log = log0;
-- the flurry is gone, nothing of it left to run a frame
ok(read(ADD .. 'libs/xi_ui_flurry.lua') == nil, 'xi_ui_flurry.lua is gone');
local fsrc = read(ADD .. 'libs/xi_ui_float.lua') or '';
ok(not fsrc:find('flurry%s*=') and not fsrc:find('Flurry', 1, true) and not fsrc:find('draw_flurry', 1, true), 'xi_ui_float: no flurry defaults, hooks or draw');
io.stdout:write(('check_images: %d checks, %d failed (%d named pictures, %d families, %d PNGs decoded, %d raw image calls, %d phone-side refs not checked)\n')
    :format(checks, bad, names, nfam, #pngs, raw, external));
os.exit(bad == 0 and 0 or 1);
]==];
arg = { [0] = HERE .. '/run.lua', STAGE, (os.getenv('TMPDIR') or '/tmp') .. '/fullui_images' };
local chunk = assert(loadstring(src:sub(1, cut) .. body, '=run.lua+check_images'));
chunk();
