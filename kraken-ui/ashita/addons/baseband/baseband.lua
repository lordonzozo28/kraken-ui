--[[
  baseband -- one band for every job. It loads what your job can do from the game itself:
  the weapon skills of the weapon in hand, your job abilities at your main and sub levels, and
  the spells you learned that you can cast now. No setup, no profile, no lists to fill in.

  Pages (swipe across the band; tap the page name for the first page):
    WS        the weapon in hand's weapon skills, best first. Gold at 1000 TP; the ones that
              close the skillchain on your target glow and name what they make. Shoot first when
              a ranged weapon and ammo are on.
    ABILITY   your job abilities. SP abilities are violet and take two presses.
    PET PACTS READY ROLLS DANCE RUNES ARTS   when your jobs have them
    SKY       the elemental nukes as one field (xi_skygrid): element across, tier up, area
              nukes above the clouds, Ancient Magic below. CAST sends the pick.
    HEAL BUFF DEBUFF NUKE DARK DIVINE AVATAR NINJUTSU SONGS BLUE INDI GEO   your spells by kind,
              the two best tiers of each family (every ninjutsu tier). Big pages go on as "BUFF 2".
  A mage main opens on its magic, everyone else on WS.

  On every job: skillchain windows on your target (anyone's weapon skills), closers glowing in
  place, and magic burst nodules when your main or sub job can burst the chain.

  Gear is not this band's business: with LuAshitacast loaded your profile swaps as you act.
  Every tile is one tap, one action. Nothing acts by itself.

  Draws in Kraken UI's band (iPhone, iPad, Mac, Android). Without it (Ashita on PC) it is a
  window you can move and resize.

  Commands: /baseband (or /band)
    /band                  what is on, and the pages
    /band hide <PAGE>      hide a page for this job       /band show <PAGE>   bring it back
    /band off <JOB>        leave a job to another band     /band on <JOB>
    /band cols <4-8>       tiles across a page
    /band rescan           read the game again
--]]

addon.name    = 'baseband';
addon.author  = 'Lord Onzozo';
addon.version = '1.0';
addon.desc    = 'One band for every job: weapon skills, abilities and spells read from the game.';
addon.link    = 'https://github.com/lordonzozo28/kraken-ui';

require('common');
local imgui    = require('imgui');
local settings = require('settings');
local K        = require('xi_band');
local U        = require('xi_util');
local J        = require('xi_jobkit');
local okS, SG  = pcall(require, 'xi_skygrid');
if (not okS or type(SG) ~= 'table') then SG = nil; end

K.name = addon.name;
K.MOONSHADE = false;   -- no TP bonus from an earring the band cannot know you wear
local C = K.C;

local cfg = settings.load(T{ hidden = T{}, off = T{}, cols = 0, window = T{ x = 60, y = 520, w = 560, h = 210 } });

---------------------------------------------------------------------------
-- The catalogue and the pages
---------------------------------------------------------------------------
local cat, built, built_sig = nil, {}, nil;
local blue_set = {};          -- BLU's set spells (packet 0x044), by spell id
local scan_at, force = 0, true;

local function cols()
    local n = tonumber(cfg.cols) or 0;
    if (n >= 4 and n <= 8) then return n; end
    return (K.XS ~= nil and K.XS.on) and 4 or 6;   -- the Status box takes a column when it is there
end

local function shoot_ready()
    local r = U.equipped(2);
    local a = U.equipped(3);
    return r ~= nil and a ~= nil;
end

local function landscape() return K.XL ~= nil and (K.XL.on() or K.XL.fan()); end

-- the SKY field as a page; o: the frame's state
local function sky_page()
    return { name = 'SKY', draw = function (dl, x, y, w, rh, st)
        local burst = nil;
        if (st.chain ~= nil and st.chain.sc ~= nil) then
            local XC = require('xi_chain');
            local EL = { Fire = 1, Ice = 2, Wind = 3, Earth = 4, Thunder = 5, Water = 6 };
            burst = {};
            for _, e in ipairs(XC.burst[st.chain.sc] or {}) do if (EL[e]) then burst[EL[e]] = true; end end
        end
        SG.draw(dl, '##bb_sky', x, y, w, rh * 3 + 8, {
            now = st.now, mp = st.mp or 0, burst = burst, swiping = K.P.swiping,
            spell = J.sky_name,
            info = function (name)
                local can = U.can_cast(name);
                local id = U.spell_id(name);
                local r = id and AshitaCore:GetResourceManager():GetSpellById(id) or nil;
                return can and true or false, U.spell_cd(name), r and r.ManaCost or nil;
            end,
            cast = function (name) K.ma(name, '<t>'); end,
            refuse = function () K.haptic('error'); end,
            icon = function (name) return K.icon_ma(name); end,
        });
    end };
end

local function tile_page(name, tiles, per)
    local rows, row = {}, {};
    local across = math.ceil(per / 3);
    for _, t in ipairs(tiles) do
        row[#row + 1] = t;
        if (#row == across) then rows[#rows + 1] = row; row = {}; end
    end
    if (#row > 0) then rows[#rows + 1] = row; end
    return { name = name, rows = rows, draw = function (dl, x, y, w, rh, st)
        for r = 1, 3 do
            if (rows[r] ~= nil) then K.spec_row(dl, ('##bb_%s_r%d_'):format(name, r), x, y + (r - 1) * (rh + 4), w, rh, rows[r], st, across); end
        end
    end };
end

local function rebuild()
    local land = landscape();
    local o = { blue_set = blue_set, sky = SG ~= nil and SG.on ~= false and not land, shoot = shoot_ready() };
    local sig = J.sig(cat, o) .. ',' .. cols() .. ',' .. table.concat(cfg.hidden[cat.main or ''] or {}, '|');
    if (sig == built_sig) then return; end
    built_sig = sig;
    local hide = {};
    for _, n in ipairs(cfg.hidden[cat.main or ''] or {}) do hide[n] = true; end
    K.COLS = cols();   -- xi_band's portrait flow uses the same grid
    local per = K.COLS * 3;
    local list = {};
    for _, p in ipairs(J.cut(J.pages(cat, o), per)) do
        if (not hide[p.base or p.name]) then
            if (p.kind == 'sky') then list[#list + 1] = sky_page();
            else list[#list + 1] = tile_page(p.name, p.tiles, per); end
        end
    end
    built = list;
end

---------------------------------------------------------------------------
-- Pets: the out avatar (SMN), for its pacts and the burst nodules
---------------------------------------------------------------------------
local function avatar_of(pet)
    if (pet == nil or cat == nil) then return nil; end
    for _, s in ipairs(cat.sp) do if (s.type == 3 and s.n == pet.name) then return s.n; end end
    return nil;
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------
local ST = nil;
local function ws_names()
    local out = {};
    for _, w in ipairs(cat and cat.ws or {}) do out[#out + 1] = w.n; end
    return out;
end
local function draw(w, h)
    if (cat == nil or not cat.ready) then imgui.TextDisabled('baseband: waiting for the game to send your abilities.'); return; end
    if (#built == 0) then imgui.TextDisabled('baseband: nothing for this job yet.'); return; end
    K.draw_band(w, h, ST, built, { ws_list = ws_names() });
end

K.filter_dx = function (dx)
    if (SG ~= nil and SG.filter_dx ~= nil) then return SG.filter_dx(dx); end
    return dx;
end

-- Ashita on PC (no Kraken UI band): a window
local function window()
    local W = cfg.window;
    imgui.SetNextWindowPos({ W.x, W.y }, ImGuiCond_FirstUseEver);
    imgui.SetNextWindowSize({ W.w, W.h }, ImGuiCond_FirstUseEver);
    imgui.SetNextWindowBgAlpha(0.85);
    if (imgui.Begin('Band##baseband', true, bit.bor(ImGuiWindowFlags_NoTitleBar, ImGuiWindowFlags_NoScrollbar, ImGuiWindowFlags_NoScrollWithMouse))) then
        local aw, ah = imgui.GetContentRegionAvail();
        if (type(aw) == 'table') then aw, ah = aw[1] or aw.x, aw[2] or aw.y; end
        draw(aw, ah);
    end
    imgui.End();
end
local function has_panel() return xi ~= nil and xi.panel ~= nil and xi.panel.page ~= nil; end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local last_job, last_sub, last_lv = -1, -1, -1;
ashita.events.register('d3d_present', 'baseband_present', function ()
    local me = K.my_id();
    if (me == nil or me == 0) then K.sync(nil); return; end
    local mj, sj, ml, sl = U.levels();
    if (mj ~= last_job or sj ~= last_sub or ml + sl ~= last_lv) then
        if (mj ~= last_job) then K.reset(); blue_set = {}; end
        last_job, last_sub, last_lv, force = mj, sj, ml + sl, true;
    end
    local now = os.clock();
    if (force or now - scan_at > 4) then
        scan_at, force = now, false;
        local ok, c = pcall(J.scan, U);
        if (ok) then cat = c; else K.msg('scan: ' .. tostring(c)); end
    end
    local job = cat and cat.main or nil;
    if (job == nil or cfg.off[job]) then K.sync(nil); ST = nil; return; end
    if (cat.ready) then local ok, e = pcall(rebuild); if (not ok) then K.msg('pages: ' .. tostring(e)); end end
    local st = K.frame();
    st.avatar = avatar_of(st.pet);
    st.mp = AshitaCore:GetMemoryManager():GetParty():GetMemberMP(0) or 0;
    ST = st;
    if (has_panel()) then K.sync(job, draw); else window(); end
    pcall(K.draw_nodules, st, {});
end);

ashita.events.register('packet_in', 'baseband_packet_in', function (e)
    if (e.id == 0x028) then pcall(K.on_action, e);
    elseif (e.id == 0x029) then pcall(K.on_message, e);
    elseif (e.id == 0x00A) then K.st.chains = {}; force = true;
    elseif (e.id == 0x044) then   -- job extra data: BLU's set spells, a byte each (spell id - 512)
        if (e.data:byte(0x04 + 1) == 16) then
            local set = {};
            for i = 0, 19 do
                local b = e.data:byte(0x08 + 1 + i);
                if (b ~= nil and b > 0) then set[b + 512] = true; end
            end
            blue_set, force = set, true;
        end
    end
end);

local function page_names()
    local t = {};
    for _, p in ipairs(built) do t[#t + 1] = p.name; end
    return table.concat(t, ' ');
end

ashita.events.register('command', 'baseband_command', function (e)
    local args = e.command:args();
    if (#args == 0) then return; end
    local c = args[1]:lower();
    if (c ~= '/baseband' and c ~= '/band') then return; end
    e.blocked = true;
    local sub = (args[2] or ''):lower();
    local job = cat and cat.main or nil;
    if (sub == 'hide' or sub == 'show') then
        if (job == nil or args[3] == nil) then return K.msg('/band ' .. sub .. ' <PAGE>'); end
        local name = args[3]:upper();
        local list = cfg.hidden[job] or T{};
        local keep = T{};
        for _, n in ipairs(list) do if (n ~= name) then keep[#keep + 1] = n; end end
        if (sub == 'hide') then keep[#keep + 1] = name; end
        cfg.hidden[job] = keep;
        settings.save(); built_sig = nil;
        K.msg(('%s on %s: %s.'):format(name, job, sub == 'hide' and 'hidden' or 'shown'));
    elseif (sub == 'off' or sub == 'on') then
        local j = (args[3] or job or ''):upper();
        cfg.off[j] = (sub == 'off') or nil;
        settings.save();
        K.msg(('%s: %s.'):format(j, sub == 'off' and 'left to another band' or 'on'));
    elseif (sub == 'cols') then
        local n = tonumber(args[3]);
        if (n == nil or n < 4 or n > 8) then return K.msg('/band cols <4-8>'); end
        cfg.cols = n; settings.save(); built_sig = nil;
        K.msg(('%d tiles across.'):format(n));
    elseif (sub == 'rescan') then
        force, built_sig = true, nil;
        K.msg('Reading the game again.');
    else
        if (cat == nil or not cat.ready) then return K.msg('Waiting for the game.'); end
        K.msg(('%s%d/%s%d: %d weapon skills, %d abilities, %d spells.'):format(cat.main or '?', cat.ml or 0, cat.sub or '-', cat.sl or 0, #cat.ws, #cat.ab, #cat.sp));
        K.msg('Pages: ' .. page_names());
    end
end);

ashita.events.register('unload', 'baseband_unload', function () K.unload(); end);
